"""Pydantic schemas matching the WearBar Swift client and Huawei data contracts."""

from __future__ import annotations

from datetime import datetime
from typing import Literal, Optional

from pydantic import BaseModel, Field

MetricType = Literal[
    "resting_hr",
    "hrv",
    "training_load",
    "running_ability",
    "training_index",
    "fitness_index",
    "fatigue_index",
    "body_weight",
]


class SleepRecordIn(BaseModel):
    record_id: Optional[str] = None
    start_time: Optional[datetime] = None
    end_time: Optional[datetime] = None
    go_bed_time: Optional[datetime] = None
    fall_asleep_time: Optional[datetime] = None
    wakeup_time: Optional[datetime] = None
    light_sleep_minutes: Optional[int] = None
    deep_sleep_minutes: Optional[int] = None
    dream_sleep_minutes: Optional[int] = None
    awake_minutes: Optional[int] = None
    total_sleep_minutes: Optional[int] = None
    sleep_score: Optional[int] = None
    sleep_efficiency_percent: Optional[int] = None
    sleep_latency_minutes: Optional[int] = None
    wakeup_count: Optional[int] = None


class DailyMetricIn(BaseModel):
    metric_type: MetricType
    day: str = Field(..., pattern=r"^\d{4}-\d{2}-\d{2}$")
    field_name: Optional[str] = None
    avg: Optional[float] = None
    max: Optional[float] = None
    min: Optional[float] = None
    count: Optional[int] = None
    baseline_min: Optional[float] = None
    baseline_max: Optional[float] = None


class HeartRateZonesIn(BaseModel):
    warm_up: Optional[int] = None
    fat_burn: Optional[int] = None
    aerobic: Optional[int] = None
    anaerobic: Optional[int] = None
    extreme: Optional[int] = None
    max_hr: Optional[int] = None
    rest_hr: Optional[int] = None


class BodySnapshotIn(BaseModel):
    vo2_max: Optional[int] = None
    vo2_max_time: Optional[datetime] = None
    body_weight_kg: Optional[float] = None
    bmi: Optional[float] = None
    weight_time: Optional[datetime] = None
    heart_rate_zones: Optional[HeartRateZonesIn] = None


class AthleticPerformanceIn(BaseModel):
    running_ability: Optional[float] = None
    condition: Optional[float] = None
    fitness: Optional[float] = None
    fatigue: Optional[float] = None
    ranking: Optional[float] = None
    predicted_times: dict[str, float] = Field(default_factory=dict)
    recorded_at: Optional[datetime] = None


class PersonalBestIn(BaseModel):
    activity_type: str = "running"
    name: str
    value: Optional[float] = None
    start_time: Optional[datetime] = None
    end_time: Optional[datetime] = None


class ActivityRecordIn(BaseModel):
    activity_id: str
    start_time: Optional[datetime] = None
    end_time: Optional[datetime] = None
    activity_type: Optional[int] = None
    active_time_ms: Optional[int] = None
    distance: Optional[float] = None
    calories: Optional[float] = None
    ascent: Optional[float] = None
    descent: Optional[float] = None
    steps: Optional[int] = None
    avg_heart_rate: Optional[float] = None
    max_heart_rate: Optional[float] = None
    min_heart_rate: Optional[float] = None
    avg_pace: Optional[float] = None
    best_pace: Optional[float] = None
    vo2_max: Optional[float] = None
    recovery_time: Optional[int] = None
    training_load: Optional[float] = None
    load_peak: Optional[float] = None
    pace_map: dict[str, float] = Field(default_factory=dict)
    pace_zones: dict[str, float] = Field(default_factory=dict)


class SyncPayload(BaseModel):
    synced_at: datetime
    source_device: str = "macOS-WearBar"
    timezone: str = "Asia/Shanghai"
    sleep_records: list[SleepRecordIn] = Field(default_factory=list)
    daily_metrics: list[DailyMetricIn] = Field(default_factory=list)
    athletic_performance: Optional[AthleticPerformanceIn] = None
    body_snapshot: Optional[BodySnapshotIn] = None
    personal_bests: list[PersonalBestIn] = Field(default_factory=list)
    activities: list[ActivityRecordIn] = Field(default_factory=list)


class SyncResponse(BaseModel):
    ok: bool = True
    synced_at: str
    counts: dict[str, int]
