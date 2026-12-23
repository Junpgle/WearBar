"""FastAPI application combining Sync API and authenticated Remote MCP."""

from __future__ import annotations

import hmac
from contextlib import asynccontextmanager
from typing import Any
from urllib.parse import parse_qs

from fastapi import Depends, FastAPI, Header, HTTPException, status
from fastapi.responses import JSONResponse

from .config import load_settings
from .db import WearBarDB
from .mcp_server import create_mcp_server
from .schemas import SyncPayload, SyncResponse


def _token_matches(provided: str, expected: str) -> bool:
    if not expected:
        return False
    return hmac.compare_digest(provided.encode("utf-8"), expected.encode("utf-8"))


def _extract_bearer(authorization: str | None) -> str:
    if not authorization:
        return ""
    parts = authorization.strip().split(" ", 1)
    if len(parts) != 2 or parts[0].lower() != "bearer":
        return ""
    return parts[1].strip()


class _MCPAuthMiddleware:
    """ASGI middleware protecting the /mcp endpoint with Bearer token or ?token=."""

    def __init__(self, app: Any, expected_token: str):
        self.app = app
        self.expected_token = expected_token

    async def __call__(self, scope: dict[str, Any], receive: Any, send: Any) -> None:
        if scope.get("type") != "http":
            await self.app(scope, receive, send)
            return

        headers = {
            k.decode("latin-1").lower(): v.decode("latin-1")
            for k, v in scope.get("headers", [])
        }
        token = _extract_bearer(headers.get("authorization"))
        if not token:
            qs = parse_qs(scope.get("query_string", b"").decode("latin-1"))
            token = (qs.get("token") or [""])[0].strip()

        if not _token_matches(token, self.expected_token):
            response = JSONResponse(
                status_code=status.HTTP_401_UNAUTHORIZED,
                content={"detail": "Unauthorized MCP request"},
                headers={"WWW-Authenticate": "Bearer"},
            )
            await response(scope, receive, send)
            return

        await self.app(scope, receive, send)


def create_app(
    *,
    db_path: str | None = None,
    sync_token: str | None = None,
    mcp_token: str | None = None,
    timezone: str | None = None,
) -> FastAPI:
    settings = load_settings(
        db_path=db_path,
        sync_token=sync_token,
        mcp_token=mcp_token,
        timezone=timezone,
    )
    db = WearBarDB(settings.db_path)
    mcp = create_mcp_server(db, tz_name=settings.timezone)
    mcp_app = mcp.http_app(path="/", transport="http", stateless_http=True)

    @asynccontextmanager
    async def lifespan(_: FastAPI):
        async with mcp_app.lifespan(mcp_app):
            yield

    app = FastAPI(
        title="WearBar Cloud Backend",
        version="0.1.0",
        lifespan=lifespan,
    )
    app.state.db = db
    app.state.mcp = mcp
    app.state.settings = settings

    def require_sync_auth(authorization: str | None = Header(default=None)) -> None:
        if not settings.sync_token:
            raise HTTPException(
                status_code=status.HTTP_503_SERVICE_UNAVAILABLE,
                detail="WEARBAR_SYNC_TOKEN is not configured on the server",
            )
        token = _extract_bearer(authorization)
        if not _token_matches(token, settings.sync_token):
            raise HTTPException(
                status_code=status.HTTP_401_UNAUTHORIZED,
                detail="Invalid sync bearer token",
                headers={"WWW-Authenticate": "Bearer"},
            )

    @app.get("/health")
    def health() -> dict[str, Any]:
        return {
            "status": "ok",
            "last_sync": db.get_last_sync(),
        }

    @app.post("/api/v1/sync", response_model=SyncResponse)
    def sync_data(
        payload: SyncPayload,
        _: None = Depends(require_sync_auth),
    ) -> SyncResponse:
        counts = db.upsert_sync_payload(payload)
        return SyncResponse(
            ok=True,
            synced_at=payload.synced_at.isoformat(),
            counts=counts,
        )

    @app.get("/api/v1/status")
    def today_status(_: None = Depends(require_sync_auth)) -> dict[str, Any]:
        return db.get_today_status(tz_name=settings.timezone)

    app.mount("/mcp", _MCPAuthMiddleware(mcp_app, settings.mcp_token))
    return app


app = create_app()
