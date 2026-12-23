"""WearBar Cloud configuration loaded from environment variables."""

from __future__ import annotations

import os
from dataclasses import dataclass


@dataclass(frozen=True)
class Settings:
    sync_token: str
    mcp_token: str
    db_path: str
    timezone: str


def load_settings(
    *,
    db_path: str | None = None,
    sync_token: str | None = None,
    mcp_token: str | None = None,
    timezone: str | None = None,
) -> Settings:
    resolved_sync_token = (
        sync_token if sync_token is not None else os.environ.get("WEARBAR_SYNC_TOKEN", "")
    ).strip()
    raw_mcp_token = (
        mcp_token if mcp_token is not None else os.environ.get("WEARBAR_MCP_TOKEN", "")
    ).strip()
    resolved_mcp_token = raw_mcp_token or resolved_sync_token
    resolved_db_path = (
        db_path if db_path is not None else os.environ.get("WEARBAR_DB_PATH", "./data/wearbar.db")
    ).strip() or "./data/wearbar.db"
    resolved_tz = (
        timezone if timezone is not None else os.environ.get("WEARBAR_TZ", "Asia/Shanghai")
    ).strip() or "Asia/Shanghai"

    return Settings(
        sync_token=resolved_sync_token,
        mcp_token=resolved_mcp_token,
        db_path=resolved_db_path,
        timezone=resolved_tz,
    )
