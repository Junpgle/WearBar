"""SQLite storage repository for WearBar Cloud (with idempotent migrations)."""

from __future__ import annotations

import json
import sqlite3
from datetime import datetime, timedelta, timezone
from pathlib import Path
from typing import Any, Optional
from zoneinfo import ZoneInfo

from .schemas import SyncPayload


def _iso(dt: Optional[datetime]) -> Optional[str]:
    if dt is None:
        return None
    if dt.tzinfo is None:
        return dt.replace(tzinfo=timezone.utc).isoformat()
    return dt.astimezone(timezone.utc).isoformat()


def _zone(tz_name: str) -> ZoneInfo:
    try:
        return ZoneInfo(tz_name)
    except Exception:
        return ZoneInfo("Asia/Shanghai")


def _ensure_column(conn: sqlite3.Connection, table: str, column: str, col_def: str) -> None:
    existing = {row["name"] for row in conn.execute(f"PRAGMA table_info({table})").fetchall()}
    if column not in existing:
        conn.execute(f"ALTER TABLE {table} ADD COLUMN {column} {col_def}")


class WearBarDB:
    """Thread-safe lightweight SQLite repository (WAL mode)."""

    def __init__(self, db_path: str):
        self.db_path = db_path
        path = Path(db_path)
        if path.parent and str(path.parent) != ".":
            path.parent.mkdir(parents=True, exist_ok=True)
        self._init_schema()

    def _connect(self) -> sqlite3.Connection:
        conn = sqlite3.connect(self.db_path, timeout=30.0, check_same_thread=False)
        conn.row_factory = sqlite3.Row
        conn.execute("PRAGMA journal_mode=WAL;")
        conn.execute("PRAGMA foreign_keys=ON;")
        return conn

    def _init_schema(self) -> None:
        with self._connect() as conn:
            conn.executescript(
                """
                CREATE TABLE IF NOT EXISTS sleep_records (
                    record_key TEXT PRIMARY KEY,
                    record_id TEXT,
                    start_time TEXT,
                    end_time TEXT,
                    go_bed_time TEXT,
                    fall_asleep_time TEXT,
                    wakeup_time TEXT,
                    light_sleep_minutes INTEGER,
                    deep_sleep_minutes INTEGER,
                    dream_sleep_minutes INTEGER,
                    awake_minutes INTEGER,
                    total_sleep_minutes INTEGER,
                    sleep_score INTEGER,
                    sleep_efficiency_percent INTEGER,
                    sleep_latency_minutes INTEGER,
                    wakeup_count INTEGER,
                    updated_at TEXT NOT NULL
                );

                CREATE TABLE IF NOT EXISTS daily_metrics (
                    metric_type TEXT NOT NULL,
                    day TEXT NOT NULL,
                    field_name TEXT,
                    avg REAL,
                    max REAL,
                    min REAL,
                    count INTEGER,
                    baseline_min REAL,
                    baseline_max REAL,
                    updated_at TEXT NOT NULL,
                    PRIMARY KEY (metric_type, day)
                );

                CREATE TABLE IF NOT EXISTS athletic_performance (
                    id INTEGER PRIMARY KEY CHECK (id = 1),
                    running_ability REAL,
                    condition REAL,
                    fitness REAL,
                    fatigue REAL,
                    ranking REAL,
                    predicted_times_json TEXT NOT NULL,
                    recorded_at TEXT,
                    updated_at TEXT NOT NULL
                );

                CREATE TABLE IF NOT EXISTS body_snapshot (
                    id INTEGER PRIMARY KEY CHECK (id = 1),
                    vo2_max INTEGER,
                    vo2_max_time TEXT,
                    body_weight_kg REAL,
                    bmi REAL,
                    weight_time TEXT,
                    heart_rate_zones_json TEXT,
                    updated_at TEXT NOT NULL
                );

                CREATE TABLE IF NOT EXISTS personal_bests (
                    activity_type TEXT NOT NULL,
                    name TEXT NOT NULL,
                    value REAL,
                    start_time TEXT,
                    end_time TEXT,
                    updated_at TEXT NOT NULL,
                    PRIMARY KEY (activity_type, name)
                );

                CREATE TABLE IF NOT EXISTS activities (
                    activity_id TEXT PRIMARY KEY,
                    start_time TEXT,
                    end_time TEXT,
                    activity_type INTEGER,
                    active_time_ms INTEGER,
                    distance REAL,
                    calories REAL,
                    ascent REAL,
                    descent REAL,
                    steps INTEGER,
                    avg_heart_rate REAL,
                    max_heart_rate REAL,
                    min_heart_rate REAL,
                    avg_pace REAL,
                    best_pace REAL,
                    vo2_max REAL,
                    recovery_time INTEGER,
                    training_load REAL,
                    load_peak REAL,
                    pace_map_json TEXT,
                    pace_zones_json TEXT,
                    updated_at TEXT NOT NULL
                );

                CREATE TABLE IF NOT EXISTS sync_runs (
                    id INTEGER PRIMARY KEY AUTOINCREMENT,
                    synced_at TEXT NOT NULL,
                    source_device TEXT NOT NULL,
                    timezone TEXT NOT NULL,
                    counts_json TEXT NOT NULL
                );
                """
            )
            # Safe migrations for pre-existing databases
            _ensure_column(conn, "daily_metrics", "baseline_min", "REAL")
            _ensure_column(conn, "daily_metrics", "baseline_max", "REAL")
            _ensure_column(conn, "activities", "load_peak", "REAL")
            _ensure_column(conn, "activities", "pace_map_json", "TEXT")
            _ensure_column(conn, "activities", "pace_zones_json", "TEXT")

    def upsert_sync_payload(self, payload: SyncPayload) -> dict[str, int]:
        synced_at = _iso(payload.synced_at) or datetime.now(timezone.utc).isoformat()
        counts = {
            "sleep_records": 0,
            "daily_metrics": 0,
            "athletic_performance": 0,
            "body_snapshot": 0,
            "personal_bests": 0,
            "activities": 0,
        }

        with self._connect() as conn:
            for item in payload.sleep_records:
                key = item.record_id or _iso(item.start_time) or _iso(item.end_time)
                if not key:
                    continue
                conn.execute(
                    """
                    INSERT INTO sleep_records (
                        record_key, record_id, start_time, end_time,
                        go_bed_time, fall_asleep_time, wakeup_time,
                        light_sleep_minutes, deep_sleep_minutes, dream_sleep_minutes,
                        awake_minutes, total_sleep_minutes, sleep_score,
                        sleep_efficiency_percent, sleep_latency_minutes, wakeup_count,
                        updated_at
                    ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
                    ON CONFLICT(record_key) DO UPDATE SET
                        record_id=excluded.record_id,
                        start_time=excluded.start_time,
                        end_time=excluded.end_time,
                        go_bed_time=excluded.go_bed_time,
                        fall_asleep_time=excluded.fall_asleep_time,
                        wakeup_time=excluded.wakeup_time,
                        light_sleep_minutes=excluded.light_sleep_minutes,
                        deep_sleep_minutes=excluded.deep_sleep_minutes,
                        dream_sleep_minutes=excluded.dream_sleep_minutes,
                        awake_minutes=excluded.awake_minutes,
                        total_sleep_minutes=excluded.total_sleep_minutes,
                        sleep_score=excluded.sleep_score,
                        sleep_efficiency_percent=excluded.sleep_efficiency_percent,
                        sleep_latency_minutes=excluded.sleep_latency_minutes,
                        wakeup_count=excluded.wakeup_count,
                        updated_at=excluded.updated_at
                    """,
                    (
                        key,
                        item.record_id,
                        _iso(item.start_time),
                        _iso(item.end_time),
                        _iso(item.go_bed_time),
                        _iso(item.fall_asleep_time),
                        _iso(item.wakeup_time),
                        item.light_sleep_minutes,
                        item.deep_sleep_minutes,
                        item.dream_sleep_minutes,
                        item.awake_minutes,
                        item.total_sleep_minutes,
                        item.sleep_score,
                        item.sleep_efficiency_percent,
                        item.sleep_latency_minutes,
                        item.wakeup_count,
                        synced_at,
                    ),
                )
                counts["sleep_records"] += 1

            for metric in payload.daily_metrics:
                conn.execute(
                    """
                    INSERT INTO daily_metrics (
                        metric_type, day, field_name, avg, max, min, count,
                        baseline_min, baseline_max, updated_at
                    ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
                    ON CONFLICT(metric_type, day) DO UPDATE SET
                        field_name=excluded.field_name,
                        avg=excluded.avg,
                        max=excluded.max,
                        min=excluded.min,
                        count=excluded.count,
                        baseline_min=COALESCE(excluded.baseline_min, daily_metrics.baseline_min),
                        baseline_max=COALESCE(excluded.baseline_max, daily_metrics.baseline_max),
                        updated_at=excluded.updated_at
                    """,
                    (
                        metric.metric_type,
                        metric.day,
                        metric.field_name,
                        metric.avg,
                        metric.max,
                        metric.min,
                        metric.count,
                        metric.baseline_min,
                        metric.baseline_max,
                        synced_at,
                    ),
                )
                counts["daily_metrics"] += 1

            if payload.athletic_performance is not None:
                perf = payload.athletic_performance
                conn.execute(
                    """
                    INSERT INTO athletic_performance (
                        id, running_ability, condition, fitness, fatigue, ranking,
                        predicted_times_json, recorded_at, updated_at
                    ) VALUES (1, ?, ?, ?, ?, ?, ?, ?, ?)
                    ON CONFLICT(id) DO UPDATE SET
                        running_ability=excluded.running_ability,
                        condition=excluded.condition,
                        fitness=excluded.fitness,
                        fatigue=excluded.fatigue,
                        ranking=excluded.ranking,
                        predicted_times_json=excluded.predicted_times_json,
                        recorded_at=excluded.recorded_at,
                        updated_at=excluded.updated_at
                    """,
                    (
                        perf.running_ability,
                        perf.condition,
                        perf.fitness,
                        perf.fatigue,
                        perf.ranking,
                        json.dumps(perf.predicted_times, ensure_ascii=False),
                        _iso(perf.recorded_at) or synced_at,
                        synced_at,
                    ),
                )
                counts["athletic_performance"] = 1

            if payload.body_snapshot is not None:
                bs = payload.body_snapshot
                zones_json = (
                    json.dumps(bs.heart_rate_zones.model_dump(), ensure_ascii=False)
                    if bs.heart_rate_zones is not None
                    else None
                )
                conn.execute(
                    """
                    INSERT INTO body_snapshot (
                        id, vo2_max, vo2_max_time, body_weight_kg, bmi, weight_time,
                        heart_rate_zones_json, updated_at
                    ) VALUES (1, ?, ?, ?, ?, ?, ?, ?)
                    ON CONFLICT(id) DO UPDATE SET
                        vo2_max=COALESCE(excluded.vo2_max, body_snapshot.vo2_max),
                        vo2_max_time=COALESCE(excluded.vo2_max_time, body_snapshot.vo2_max_time),
                        body_weight_kg=COALESCE(excluded.body_weight_kg, body_snapshot.body_weight_kg),
                        bmi=COALESCE(excluded.bmi, body_snapshot.bmi),
                        weight_time=COALESCE(excluded.weight_time, body_snapshot.weight_time),
                        heart_rate_zones_json=COALESCE(excluded.heart_rate_zones_json, body_snapshot.heart_rate_zones_json),
                        updated_at=excluded.updated_at
                    """,
                    (
                        bs.vo2_max,
                        _iso(bs.vo2_max_time),
                        bs.body_weight_kg,
                        bs.bmi,
                        _iso(bs.weight_time),
                        zones_json,
                        synced_at,
                    ),
                )
                counts["body_snapshot"] = 1

            for pb in payload.personal_bests:
                conn.execute(
                    """
                    INSERT INTO personal_bests (
                        activity_type, name, value, start_time, end_time, updated_at
                    ) VALUES (?, ?, ?, ?, ?, ?)
                    ON CONFLICT(activity_type, name) DO UPDATE SET
                        value=excluded.value,
                        start_time=excluded.start_time,
                        end_time=excluded.end_time,
                        updated_at=excluded.updated_at
                    """,
                    (
                        pb.activity_type,
                        pb.name,
                        pb.value,
                        _iso(pb.start_time),
                        _iso(pb.end_time),
                        synced_at,
                    ),
                )
                counts["personal_bests"] += 1

            for act in payload.activities:
                conn.execute(
                    """
                    INSERT INTO activities (
                        activity_id, start_time, end_time, activity_type, active_time_ms,
                        distance, calories, ascent, descent, steps,
                        avg_heart_rate, max_heart_rate, min_heart_rate,
                        avg_pace, best_pace, vo2_max, recovery_time, training_load,
                        load_peak, pace_map_json, pace_zones_json, updated_at
                    ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
                    ON CONFLICT(activity_id) DO UPDATE SET
                        start_time=excluded.start_time,
                        end_time=excluded.end_time,
                        activity_type=excluded.activity_type,
                        active_time_ms=excluded.active_time_ms,
                        distance=excluded.distance,
                        calories=excluded.calories,
                        ascent=excluded.ascent,
                        descent=excluded.descent,
                        steps=excluded.steps,
                        avg_heart_rate=excluded.avg_heart_rate,
                        max_heart_rate=excluded.max_heart_rate,
                        min_heart_rate=excluded.min_heart_rate,
                        avg_pace=excluded.avg_pace,
                        best_pace=excluded.best_pace,
                        vo2_max=excluded.vo2_max,
                        recovery_time=excluded.recovery_time,
                        training_load=excluded.training_load,
                        load_peak=excluded.load_peak,
                        pace_map_json=excluded.pace_map_json,
                        pace_zones_json=excluded.pace_zones_json,
                        updated_at=excluded.updated_at
                    """,
                    (
                        act.activity_id,
                        _iso(act.start_time),
                        _iso(act.end_time),
                        act.activity_type,
                        act.active_time_ms,
                        act.distance,
                        act.calories,
                        act.ascent,
                        act.descent,
                        act.steps,
                        act.avg_heart_rate,
                        act.max_heart_rate,
                        act.min_heart_rate,
                        act.avg_pace,
                        act.best_pace,
                        act.vo2_max,
                        act.recovery_time,
                        act.training_load,
                        act.load_peak,
                        json.dumps(act.pace_map, ensure_ascii=False),
                        json.dumps(act.pace_zones, ensure_ascii=False),
                        synced_at,
                    ),
                )
                counts["activities"] += 1

            conn.execute(
                """
                INSERT INTO sync_runs (synced_at, source_device, timezone, counts_json)
                VALUES (?, ?, ?, ?)
                """,
                (synced_at, payload.source_device, payload.timezone, json.dumps(counts)),
            )

        return counts

    def get_last_sync(self) -> Optional[dict[str, Any]]:
        with self._connect() as conn:
            row = conn.execute(
                "SELECT synced_at, source_device, timezone, counts_json FROM sync_runs ORDER BY id DESC LIMIT 1"
            ).fetchone()
        if row is None:
            return None
        return {
            "synced_at": row["synced_at"],
            "source_device": row["source_device"],
            "timezone": row["timezone"],
            "counts": json.loads(row["counts_json"]),
        }

    def get_sleep_records(self, days: int = 14) -> list[dict[str, Any]]:
        days = max(1, min(days, 365))
        cutoff = (datetime.now(timezone.utc) - timedelta(days=days)).isoformat()
        with self._connect() as conn:
            rows = conn.execute(
                """
                SELECT record_id, start_time, end_time, go_bed_time, fall_asleep_time,
                       wakeup_time, light_sleep_minutes, deep_sleep_minutes,
                       dream_sleep_minutes, awake_minutes, total_sleep_minutes,
                       sleep_score, sleep_efficiency_percent, sleep_latency_minutes,
                       wakeup_count
                FROM sleep_records
                WHERE COALESCE(end_time, start_time, updated_at) >= ?
                ORDER BY COALESCE(start_time, end_time) ASC
                """,
                (cutoff,),
            ).fetchall()
        return [dict(row) for row in rows]

    def get_daily_metrics(
        self, metric_type: str, days: int = 28, tz_name: str = "Asia/Shanghai"
    ) -> dict[str, Any]:
        days = max(1, min(days, 365))
        tz = _zone(tz_name)
        end_date = datetime.now(tz).date()
        start_date = end_date - timedelta(days=days - 1)
        start_day = start_date.isoformat()
        end_day = end_date.isoformat()

        with self._connect() as conn:
            rows = conn.execute(
                """
                SELECT day, field_name, avg, max, min, count, baseline_min, baseline_max
                FROM daily_metrics
                WHERE metric_type = ? AND day >= ? AND day <= ?
                ORDER BY day ASC
                """,
                (metric_type, start_day, end_day),
            ).fetchall()

        daily: list[dict[str, Any]] = []
        avgs: list[float] = []
        mins: list[float] = []
        maxs: list[float] = []
        total_count = 0
        field_name: Optional[str] = None

        for row in rows:
            if field_name is None and row["field_name"]:
                field_name = row["field_name"]
            if row["avg"] is not None:
                avgs.append(float(row["avg"]))
            if row["min"] is not None:
                mins.append(float(row["min"]))
            if row["max"] is not None:
                maxs.append(float(row["max"]))
            if row["count"] is not None:
                total_count += int(row["count"])
            entry: dict[str, Any] = {
                "day": row["day"],
                "stats": {
                    "avg": row["avg"],
                    "max": row["max"],
                    "min": row["min"],
                    "count": row["count"],
                },
            }
            if row["baseline_min"] is not None or row["baseline_max"] is not None:
                entry["baseline"] = {
                    "min": row["baseline_min"],
                    "max": row["baseline_max"],
                }
            daily.append(entry)

        default_fields = {
            "resting_hr": "restBpm",
            "hrv": "avgHrv",
            "training_load": "trainingLoads",
            "running_ability": "runningAbility",
            "training_index": "trainingIndex",
            "fitness_index": "fitnessIndex",
            "fatigue_index": "fatigueIndex",
            "body_weight": "bodyWeight",
        }
        return {
            "metric_type": metric_type,
            "field_name": field_name or default_fields.get(metric_type, metric_type),
            "days": days,
            "start_day": start_day,
            "end_day": end_day,
            "overall": {
                "avg": round(sum(avgs) / len(avgs), 2) if avgs else None,
                "max": max(maxs) if maxs else None,
                "min": min(mins) if mins else None,
                "count": total_count or len(daily),
            },
            "daily": daily,
        }

    def get_athletic_performance(self) -> Optional[dict[str, Any]]:
        with self._connect() as conn:
            row = conn.execute(
                """
                SELECT running_ability, condition, fitness, fatigue, ranking,
                       predicted_times_json, recorded_at, updated_at
                FROM athletic_performance WHERE id = 1
                """
            ).fetchone()
        if row is None:
            return None
        return {
            "running_ability": row["running_ability"],
            "condition": row["condition"],
            "fitness": row["fitness"],
            "fatigue": row["fatigue"],
            "ranking": row["ranking"],
            "predicted_times": json.loads(row["predicted_times_json"]),
            "recorded_at": row["recorded_at"],
            "updated_at": row["updated_at"],
        }

    def get_body_snapshot(self) -> Optional[dict[str, Any]]:
        with self._connect() as conn:
            row = conn.execute(
                """
                SELECT vo2_max, vo2_max_time, body_weight_kg, bmi, weight_time,
                       heart_rate_zones_json, updated_at
                FROM body_snapshot WHERE id = 1
                """
            ).fetchone()
        if row is None:
            return None
        return {
            "vo2_max": row["vo2_max"],
            "vo2_max_time": row["vo2_max_time"],
            "body_weight_kg": row["body_weight_kg"],
            "bmi": row["bmi"],
            "weight_time": row["weight_time"],
            "heart_rate_zones": (
                json.loads(row["heart_rate_zones_json"])
                if row["heart_rate_zones_json"]
                else None
            ),
            "updated_at": row["updated_at"],
        }

    def get_training_load_and_index(
        self, days: int = 28, tz_name: str = "Asia/Shanghai"
    ) -> dict[str, Any]:
        return {
            "days": max(1, min(days, 365)),
            "training_load": self.get_daily_metrics("training_load", days=days, tz_name=tz_name),
            "running_ability": self.get_daily_metrics("running_ability", days=days, tz_name=tz_name),
            "training_index": self.get_daily_metrics("training_index", days=days, tz_name=tz_name),
            "fitness_index": self.get_daily_metrics("fitness_index", days=days, tz_name=tz_name),
            "fatigue_index": self.get_daily_metrics("fatigue_index", days=days, tz_name=tz_name),
        }

    def get_personal_bests(self, activity_type: str = "running") -> dict[str, Any]:
        with self._connect() as conn:
            rows = conn.execute(
                """
                SELECT name, value, start_time, end_time
                FROM personal_bests
                WHERE activity_type = ?
                ORDER BY name ASC
                """,
                (activity_type,),
            ).fetchall()
        return {
            "activity_type": activity_type,
            "personal_bests": [dict(row) for row in rows],
        }

    def get_recent_activities(
        self, limit: int = 10, lookback_days: int = 30
    ) -> list[dict[str, Any]]:
        limit = max(1, min(limit, 100))
        lookback_days = max(1, min(lookback_days, 730))
        cutoff = (datetime.now(timezone.utc) - timedelta(days=lookback_days)).isoformat()
        with self._connect() as conn:
            rows = conn.execute(
                """
                SELECT activity_id, start_time, end_time, activity_type, active_time_ms,
                       distance, calories, ascent, descent, steps,
                       avg_heart_rate, max_heart_rate, min_heart_rate,
                       avg_pace, best_pace, vo2_max, recovery_time, training_load,
                       load_peak, pace_map_json, pace_zones_json
                FROM activities
                WHERE COALESCE(end_time, start_time, updated_at) >= ?
                ORDER BY COALESCE(end_time, start_time) DESC
                LIMIT ?
                """,
                (cutoff, limit),
            ).fetchall()
        results = []
        for row in rows:
            item = dict(row)
            pm = item.pop("pace_map_json", None)
            pz = item.pop("pace_zones_json", None)
            item["pace_map"] = json.loads(pm) if pm else {}
            item["pace_zones"] = json.loads(pz) if pz else {}
            results.append(item)
        return results

    def get_training_period_summary(self, lookback_days: int = 7) -> dict[str, Any]:
        lookback_days = max(1, min(lookback_days, 365))
        activities = self.get_recent_activities(limit=100, lookback_days=lookback_days)
        total_distance = sum(a["distance"] for a in activities if a["distance"] is not None)
        total_calories = sum(a["calories"] for a in activities if a["calories"] is not None)
        total_steps = sum(a["steps"] for a in activities if a["steps"] is not None)
        total_ascent = sum(a["ascent"] for a in activities if a["ascent"] is not None)
        total_descent = sum(a["descent"] for a in activities if a["descent"] is not None)
        total_load = sum(
            (a["load_peak"] if a["load_peak"] is not None else a["training_load"])
            for a in activities
            if (a["load_peak"] is not None or a["training_load"] is not None)
        )
        total_active_ms = sum(
            a["active_time_ms"] for a in activities if a["active_time_ms"] is not None
        )
        hr_values = [a["avg_heart_rate"] for a in activities if a["avg_heart_rate"] is not None]
        max_hrs = [a["max_heart_rate"] for a in activities if a["max_heart_rate"] is not None]

        by_type: dict[str, int] = {}
        for act in activities:
            key = str(act["activity_type"]) if act["activity_type"] is not None else "unknown"
            by_type[key] = by_type.get(key, 0) + 1

        avg_pace_sec_per_km: Optional[float] = None
        if total_distance > 0 and total_active_ms > 0:
            avg_pace_sec_per_km = round((total_active_ms / 1000.0) / (total_distance / 1000.0), 2)

        return {
            "lookback_days": lookback_days,
            "activity_count": len(activities),
            "total_distance_meters": round(total_distance, 2),
            "total_active_time_ms": total_active_ms,
            "total_active_minutes": round(total_active_ms / 60_000.0, 1),
            "total_training_load": round(total_load, 1),
            "avg_pace_sec_per_km": avg_pace_sec_per_km,
            "total_calories": round(total_calories, 1),
            "total_steps": total_steps,
            "total_ascent_meters": round(total_ascent, 1),
            "total_descent_meters": round(total_descent, 1),
            "average_heart_rate": round(sum(hr_values) / len(hr_values), 1) if hr_values else None,
            "max_heart_rate": max(max_hrs) if max_hrs else None,
            "by_activity_type": by_type,
        }

    def get_today_status(self, tz_name: str = "Asia/Shanghai") -> dict[str, Any]:
        tz = _zone(tz_name)
        now_local = datetime.now(tz)
        sleep_list = self.get_sleep_records(days=14)
        latest_sleep = sleep_list[-1] if sleep_list else None

        rhr = self.get_daily_metrics("resting_hr", days=7, tz_name=tz_name)
        hrv = self.get_daily_metrics("hrv", days=7, tz_name=tz_name)
        tload = self.get_daily_metrics("training_load", days=7, tz_name=tz_name)
        latest_rhr = rhr["daily"][-1] if rhr["daily"] else None
        latest_hrv = hrv["daily"][-1] if hrv["daily"] else None
        latest_load = tload["daily"][-1] if tload["daily"] else None

        return {
            "date": now_local.date().isoformat(),
            "timezone": tz_name,
            "last_sync": self.get_last_sync(),
            "latest_sleep": latest_sleep,
            "resting_heart_rate": {
                "latest": latest_rhr,
                "seven_day_avg": rhr["overall"]["avg"],
            },
            "hrv": {
                "latest": latest_hrv,
                "seven_day_avg": hrv["overall"]["avg"],
            },
            "training_load_latest": latest_load,
            "athletic_performance": self.get_athletic_performance(),
            "body_snapshot": self.get_body_snapshot(),
            "recent_7d_training": self.get_training_period_summary(lookback_days=7),
        }
