"""Tests for WearBar Cloud Sync API, SQLite persistence, and Remote MCP."""

from __future__ import annotations

import asyncio
from datetime import datetime, timedelta, timezone
from pathlib import Path

from fastapi.testclient import TestClient

from wearbar_cloud.app import create_app


def _sample_payload() -> dict:
    now = datetime.now(timezone.utc)
    today_str = now.date().isoformat()
    yesterday_str = (now.date() - timedelta(days=1)).isoformat()
    sleep_start = (now - timedelta(hours=9)).isoformat()
    sleep_end = (now - timedelta(hours=1)).isoformat()
    run_start = (now - timedelta(hours=20)).isoformat()
    run_end = (now - timedelta(hours=19, minutes=25)).isoformat()

    return {
        "synced_at": now.isoformat(),
        "source_device": "TestMac",
        "timezone": "Asia/Shanghai",
        "sleep_records": [
            {
                "record_id": "sleep-1",
                "start_time": sleep_start,
                "end_time": sleep_end,
                "light_sleep_minutes": 200,
                "deep_sleep_minutes": 140,
                "dream_sleep_minutes": 110,
                "awake_minutes": 15,
                "total_sleep_minutes": 450,
                "sleep_score": 88,
                "sleep_efficiency_percent": 97,
                "sleep_latency_minutes": 8,
                "wakeup_count": 1,
            }
        ],
        "daily_metrics": [
            {
                "metric_type": "resting_hr",
                "day": yesterday_str,
                "field_name": "restBpm",
                "avg": 54.0,
                "min": 52.0,
                "max": 56.0,
                "count": 1,
            },
            {
                "metric_type": "resting_hr",
                "day": today_str,
                "field_name": "restBpm",
                "avg": 52.0,
                "min": 50.0,
                "max": 55.0,
                "count": 1,
            },
            {
                "metric_type": "hrv",
                "day": today_str,
                "field_name": "avgHrv",
                "avg": 100.0,
                "min": 80.0,
                "max": 120.0,
                "count": 1,
                "baseline_min": 88.0,
                "baseline_max": 125.0,
            },
            {
                "metric_type": "training_load",
                "day": today_str,
                "field_name": "trainingLoads",
                "avg": 107.0,
                "max": 107.0,
                "min": 107.0,
                "count": 1,
            },
            {
                "metric_type": "training_index",
                "day": today_str,
                "field_name": "trainingIndex",
                "avg": 3.4,
            },
        ],
        "athletic_performance": {
            "running_ability": 35.1,
            "condition": 3.4,
            "fitness": 8.8,
            "fatigue": 5.5,
            "ranking": 58.8,
            "predicted_times": {"km5": 1742.0, "km10": 3584.0},
            "recorded_at": now.isoformat(),
        },
        "body_snapshot": {
            "vo2_max": 35,
            "vo2_max_time": now.isoformat(),
            "body_weight_kg": 78.6,
            "bmi": 36.4,
            "weight_time": now.isoformat(),
            "heart_rate_zones": {
                "warm_up": 100,
                "fat_burn": 120,
                "aerobic": 140,
                "anaerobic": 160,
                "extreme": 180,
                "max_hr": 200,
                "rest_hr": 48,
            },
        },
        "personal_bests": [
            {
                "activity_type": "running",
                "name": "bestRunPartTime3KM",
                "value": 1384.0,
                "start_time": run_start,
                "end_time": run_end,
            }
        ],
        "activities": [
            {
                "activity_id": "act-101",
                "start_time": run_start,
                "end_time": run_end,
                "activity_type": 56,
                "active_time_ms": 2_100_000,
                "distance": 6000.0,
                "calories": 420.0,
                "ascent": 35.0,
                "descent": 32.0,
                "steps": 6120,
                "avg_heart_rate": 152.0,
                "max_heart_rate": 171.0,
                "min_heart_rate": 110.0,
                "avg_pace": 350.0,
                "best_pace": 310.0,
                "vo2_max": 35.0,
                "recovery_time": 18,
                "training_load": 76.0,
                "load_peak": 44.0,
                "pace_map": {"1": 355.0, "2": 345.0},
                "pace_zones": {"anaerobic": 300.0, "lacticAcid": 420.0},
            }
        ],
    }


def test_sync_and_status_flow(tmp_path: Path) -> None:
    db_file = tmp_path / "wearbar.db"
    app = create_app(
        db_path=str(db_file),
        sync_token="sync-secret",
        mcp_token="mcp-secret",
        timezone="Asia/Shanghai",
    )

    with TestClient(app) as client:
        res = client.get("/health")
        assert res.status_code == 200
        assert res.json()["status"] == "ok"

        assert client.post("/api/v1/sync", json=_sample_payload()).status_code == 401
        assert (
            client.post(
                "/api/v1/sync",
                json=_sample_payload(),
                headers={"Authorization": "Bearer wrong-token"},
            ).status_code
            == 401
        )

        payload = _sample_payload()
        res1 = client.post(
            "/api/v1/sync",
            json=payload,
            headers={"Authorization": "Bearer sync-secret"},
        )
        assert res1.status_code == 200
        assert res1.json()["counts"] == {
            "sleep_records": 1,
            "daily_metrics": 5,
            "athletic_performance": 1,
            "body_snapshot": 1,
            "personal_bests": 1,
            "activities": 1,
        }

        # Idempotent re-sync
        assert (
            client.post(
                "/api/v1/sync",
                json=payload,
                headers={"Authorization": "Bearer sync-secret"},
            ).status_code
            == 200
        )

        status_res = client.get(
            "/api/v1/status",
            headers={"Authorization": "Bearer sync-secret"},
        )
        assert status_res.status_code == 200
        body = status_res.json()
        assert body["latest_sleep"]["sleep_score"] == 88
        assert body["resting_heart_rate"]["latest"]["stats"]["avg"] == 52.0
        assert body["hrv"]["latest"]["baseline"] == {"min": 88.0, "max": 125.0}
        assert body["training_load_latest"]["stats"]["avg"] == 107.0
        assert body["body_snapshot"]["vo2_max"] == 35
        assert body["body_snapshot"]["body_weight_kg"] == 78.6
        assert body["body_snapshot"]["heart_rate_zones"]["max_hr"] == 200
        assert body["recent_7d_training"]["total_training_load"] == 44.0


def test_mcp_auth_and_tools(tmp_path: Path) -> None:
    db_file = tmp_path / "wearbar_mcp.db"
    app = create_app(
        db_path=str(db_file),
        sync_token="sync-secret",
        mcp_token="mcp-secret",
        timezone="Asia/Shanghai",
    )

    with TestClient(app) as client:
        assert (
            client.post(
                "/api/v1/sync",
                json=_sample_payload(),
                headers={"Authorization": "Bearer sync-secret"},
            ).status_code
            == 200
        )

        assert (
            client.post("/mcp/", json={"jsonrpc": "2.0", "id": 1, "method": "tools/list"}).status_code
            == 401
        )
        assert (
            client.post(
                "/mcp/",
                json={"jsonrpc": "2.0", "id": 1, "method": "tools/list"},
                headers={"Authorization": "Bearer sync-secret"},
            ).status_code
            == 401
        )

        mcp_ok = client.post(
            "/mcp/",
            json={
                "jsonrpc": "2.0",
                "id": 1,
                "method": "initialize",
                "params": {
                    "protocolVersion": "2025-03-26",
                    "capabilities": {},
                    "clientInfo": {"name": "pytest", "version": "1.0"},
                },
            },
            headers={
                "Authorization": "Bearer mcp-secret",
                "Accept": "application/json, text/event-stream",
            },
        )
        assert mcp_ok.status_code == 200
        assert "WearBar Health Cloud MCP" in mcp_ok.text

    async def verify_tools() -> None:
        mcp = app.state.mcp
        tools = await mcp.list_tools()
        names = {t.name for t in tools}
        assert {
            "get_today_status",
            "get_sleep_records",
            "get_resting_heart_rate",
            "get_hrv_stats",
            "get_body_metrics",
            "get_training_load_and_index",
            "get_athletic_performance",
            "get_personal_bests",
            "get_recent_activities",
            "get_training_period_summary",
        } <= names

        body_metrics = await mcp.call_tool("get_body_metrics", {})
        assert "78.6" in str(body_metrics)
        assert "35" in str(body_metrics)

        load_index = await mcp.call_tool("get_training_load_and_index", {"days": 7})
        assert "107.0" in str(load_index)
        assert "3.4" in str(load_index)

        acts = await mcp.call_tool("get_recent_activities", {"limit": 5, "lookback_days": 30})
        assert "lacticAcid" in str(acts)
        assert "355.0" in str(acts)

    asyncio.run(verify_tools())
