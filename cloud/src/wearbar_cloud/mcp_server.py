"""Read-only Remote MCP server exposing WearBar synced Huawei health data."""

from __future__ import annotations

from typing import Any, Optional

from fastmcp import FastMCP

from .db import WearBarDB


def create_mcp_server(db: WearBarDB, tz_name: str = "Asia/Shanghai") -> FastMCP:
    """Create a FastMCP instance bound to the given WearBarDB repository."""
    mcp = FastMCP(
        name="WearBar Health Cloud MCP",
        instructions=(
            "Read-only access to the user's Huawei Health / Training Camp data "
            "synced from the WearBar macOS menu bar app. Start with get_today_status "
            "for a concise overview of sleep, resting heart rate, HRV (with baseline), "
            "VO2max, body weight, running ability, training load, and recent 7-day training."
        ),
    )

    @mcp.tool
    def get_today_status() -> dict[str, Any]:
        """Get today's health overview: latest sleep, resting HR, HRV + baseline, VO2max, weight/BMI, running ability, training load, 7d training summary, and last sync time."""
        return db.get_today_status(tz_name=tz_name)

    @mcp.tool
    def get_sleep_records(days: int = 14) -> list[dict[str, Any]]:
        """Get nightly sleep records for the last N days (minutes for stages, score, efficiency %, latency, wakeup count)."""
        return db.get_sleep_records(days=days)

    @mcp.tool
    def get_resting_heart_rate(days: int = 28) -> dict[str, Any]:
        """Get daily and overall resting heart rate (restBpm, bpm) statistics for the last N days."""
        return db.get_daily_metrics("resting_hr", days=days, tz_name=tz_name)

    @mcp.tool
    def get_hrv_stats(days: int = 28) -> dict[str, Any]:
        """Get daily and overall nightly HRV (avgHrv, with personal baseline range when available) for the last N days."""
        return db.get_daily_metrics("hrv", days=days, tz_name=tz_name)

    @mcp.tool
    def get_body_metrics() -> Optional[dict[str, Any]]:
        """Get latest VO2max, body weight (kg), BMI, and configured heart rate zones (bpm)."""
        return db.get_body_snapshot()

    @mcp.tool
    def get_training_load_and_index(days: int = 28) -> dict[str, Any]:
        """Get daily training load, running ability, training index, fitness index, and fatigue index trends."""
        return db.get_training_load_and_index(days=days, tz_name=tz_name)

    @mcp.tool
    def get_athletic_performance() -> Optional[dict[str, Any]]:
        """Get the latest running ability index, condition, fitness, fatigue, ranking, and predicted race times (seconds)."""
        return db.get_athletic_performance()

    @mcp.tool
    def get_personal_bests(activity_type: str = "running") -> dict[str, Any]:
        """Get personal best records for the specified activity type (default: running)."""
        return db.get_personal_bests(activity_type=activity_type)

    @mcp.tool
    def get_recent_activities(limit: int = 10, lookback_days: int = 30) -> list[dict[str, Any]]:
        """Get recent workouts/activities with distance (m), active_time_ms, calories, heart rate, pace, VO2max, load_peak, pace_map, and pace_zones."""
        return db.get_recent_activities(limit=limit, lookback_days=lookback_days)

    @mcp.tool
    def get_training_period_summary(lookback_days: int = 7) -> dict[str, Any]:
        """Get aggregated workout volume, total training load, and heart rate summary over the last N days."""
        return db.get_training_period_summary(lookback_days=lookback_days)

    return mcp
