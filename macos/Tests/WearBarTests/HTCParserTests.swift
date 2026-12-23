import XCTest
@testable import WearBar

final class HTCParserTests: XCTestCase {
    func testMakeURLEncodesPlusSign() {
        let url = HTCClient.makeURL(
            "\(HTCClient.baseURL)/athleticPerformance/latest",
            queryItems: [("timeZone", "+0800")]
        )
        XCTAssertTrue(url.absoluteString.contains("timeZone=%2B0800"), "Expected %2B0800 in \(url.absoluteString)")
    }

    func testParseSleepRecordsWithFragments() {
        let raw: [String: Any] = [
            "healthRecords": [
                [
                    "id": "sleep-2026-12-23",
                    "startTime": Int64(1_766_419_200_000_000_000),
                    "endTime": Int64(1_766_448_000_000_000_000),
                    "value": [
                        ["fieldName": "go_bed_time", "longValue": Int64(1_766_419_200_000)],
                        ["fieldName": "fall_asleep_time", "longValue": Int64(1_766_419_800_000)],
                        ["fieldName": "wakeup_time", "longValue": Int64(1_766_448_000_000)],
                        ["fieldName": "light_sleep_time", "integerValue": 199],
                        ["fieldName": "deep_sleep_time", "integerValue": 165],
                        ["fieldName": "dream_time", "integerValue": 106],
                        ["fieldName": "all_sleep_time", "integerValue": 470],
                        ["fieldName": "awake_time", "integerValue": 12],
                        ["fieldName": "sleep_score", "integerValue": 91],
                        ["fieldName": "sleep_efficiency", "integerValue": 98],
                        ["fieldName": "sleep_latency", "integerValue": 10],
                        ["fieldName": "wakeup_count", "integerValue": 1]
                    ],
                    "subData": [
                        "com.huawei.continuous.sleep.fragment": [
                            "samplePoints": [
                                [
                                    "startTime": Int64(1_766_419_800_000_000_000),
                                    "endTime": Int64(1_766_421_600_000_000_000),
                                    "value": [["fieldName": "sleep_state", "integerValue": 1]]
                                ],
                                [
                                    "startTime": Int64(1_766_421_600_000_000_000),
                                    "endTime": Int64(1_766_423_400_000_000_000),
                                    "value": [["fieldName": "sleep_state", "integerValue": 2]]
                                ]
                            ]
                        ]
                    ]
                ]
            ]
        ]

        let records = HTCParser.parseSleepRecords(raw)
        XCTAssertEqual(records.count, 1)
        let r = records[0]
        XCTAssertEqual(r.totalSleepMinutes, 470)
        XCTAssertEqual(r.sleepScore, 91)
        XCTAssertEqual(r.fragments.count, 2)
        XCTAssertEqual(r.fragments[0].state, 1)
        XCTAssertEqual(r.fragments[1].state, 2)
    }

    func testParseRestingHRAndHRVWithBaseline() {
        let rhrRaw: [String: Any] = [
            "results": [
                ["fieldName": "restBpm", "statistics": ["avg": 53.5, "min": 51, "max": 56, "count": 2]]
            ],
            "groupResults": [
                [
                    "groupStatistics": [
                        ["fieldName": "restBpm", "startDay": 20261223, "statistics": ["avg": 52, "min": 52, "max": 52, "count": 1]],
                        ["fieldName": "restBpm", "startDay": 20261222, "statistics": ["avg": 55, "min": 55, "max": 55, "count": 1]]
                    ]
                ]
            ]
        ]
        let rhr = HTCParser.parseHealthMetricStats(rhrRaw, metricType: "resting_hr", defaultFieldName: "restBpm")
        XCTAssertEqual(rhr.daily.count, 2)
        XCTAssertEqual(rhr.latestDaily?.avg, 52.0)

        let hrvRaw: [String: Any] = [
            "results": [
                ["fieldName": "avgHrv", "statistics": ["avg": 100.0, "min": 80.0, "max": 120.0, "count": 1]]
            ],
            "groupResults": [
                [
                    "groupStatistics": [
                        ["fieldName": "avgHrv", "startDay": "20261223", "statistics": ["avg": 100.0, "min": 80.0, "max": 120.0, "count": 1]],
                        ["fieldName": "minHrvBaseline", "startDay": "20261223", "statistics": ["min": 85.0, "avg": 85.0]],
                        ["fieldName": "maxHrvBaseline", "startDay": "20261223", "statistics": ["max": 125.0, "avg": 125.0]]
                    ]
                ]
            ]
        ]
        let hrv = HTCParser.parseHRVStatsWithBaseline(hrvRaw)
        XCTAssertEqual(hrv.daily.count, 1)
        XCTAssertEqual(hrv.latestDaily?.avg, 100.0)
        XCTAssertEqual(hrv.latestDaily?.baselineMin, 85.0)
        XCTAssertEqual(hrv.latestDaily?.baselineMax, 125.0)
    }

    func testParseVO2WeightAndHeartRateZones() {
        let vo2Raw: [String: Any] = [
            "samplePoints": [
                "com.huawei.vo2max": [
                    "startTime": Int64(1_766_419_200_000_000_000),
                    "value": [["fieldName": "vo2max", "integerValue": 35]]
                ]
            ]
        ]
        let (vo2, vo2Date) = HTCParser.parseLatestVO2Max(vo2Raw)
        XCTAssertEqual(vo2, 35)
        XCTAssertNotNil(vo2Date)

        let weightRaw: [String: Any] = [
            "samplePoints": [
                "com.huawei.instantaneous.body_weight": [
                    "startTime": Int64(1_766_419_200_000_000_000),
                    "value": [
                        ["fieldName": "body_weight", "floatValue": 78.6],
                        ["fieldName": "bmi", "floatValue": 36.4]
                    ]
                ]
            ]
        ]
        let weight = HTCParser.parseLatestBodyWeight(weightRaw)
        XCTAssertEqual(weight.weightKg, 78.6)
        XCTAssertEqual(weight.bmi, 36.4)
        XCTAssertNotNil(weight.time)

        let configJSON = """
        {"mOtherHeartRateData":{"mWarmUpThreshold":100,"mFatBurnThreshold":120,"mAerobicThreshold":140,"mAnaerobicThreshold":160,"mLacticAcidThreshold":180,"mMaxThreshold":200,"mRestHeartRate":48}}
        """
        let zonesRaw: [String: Any] = [
            "sampleConfigs": [["type": "9002", "id": "900200028", "configData": configJSON]]
        ]
        let zones = HTCParser.parseHeartRateZones(zonesRaw)
        XCTAssertEqual(zones?.warmUp, 100)
        XCTAssertEqual(zones?.maxHR, 200)
        XCTAssertEqual(zones?.restHR, 48)
        XCTAssertEqual(zones?.zoneRows.count, 5)
    }

    func testParseActivitySummaryAndDetailTimeSeries() {
        let actRaw: [String: Any] = [
            "activityRecord": [
                [
                    "activityId": "run-1",
                    "startTime": Int64(1_766_400_000_000),
                    "endTime": Int64(1_766_402_100_000),
                    "activityType": 56,
                    "activeTime": Int64(2_100_000),
                    "activitySummary": [
                        "dataSummary": [
                            [
                                "dataTypeName": "com.huawei.continuous.distance.total",
                                "value": [["fieldName": "distance", "floatValue": 2000.0]]
                            ],
                            [
                                "dataTypeName": "com.huawei.continuous.heart_rate.statistics",
                                "value": [["fieldName": "averageHeartRate", "floatValue": 170.0]]
                            ]
                        ],
                        "paceSummary": [
                            "avgPace": 352.0,
                            "bestPace": 310.0,
                            "paceMap": ["1": 360.0, "2": 344.0]
                        ],
                        "performanceSummary": [
                            "vo2Max": 35.0,
                            "loadPeak": 44.0,
                            "paceZoneStatistics": ["anaerobic": 240.0, "lacticAcid": 300.0]
                        ]
                    ]
                ]
            ]
        ]
        let acts = HTCParser.parseActivityRecords(actRaw)
        XCTAssertEqual(acts.count, 1)
        XCTAssertEqual(acts[0].loadPeak, 44.0)
        XCTAssertEqual(acts[0].paceMap["1"], 360.0)
        XCTAssertEqual(acts[0].paceZones["anaerobic"], 240.0)
        XCTAssertEqual(acts[0].activityTypeName, "户外跑步")

        let detailRaw: [[String: Any]] = [
            [
                "id": "run-1",
                "details": [
                    [
                        "samplePoints": [
                            [
                                "dataTypeName": "com.huawei.instantaneous.exercise_heart_rate",
                                "startTime": Int64(1_766_400_000_000_000_000),
                                "value": [["fieldName": "bpm", "integerValue": 150]]
                            ],
                            [
                                "dataTypeName": "com.huawei.instantaneous.speed",
                                "startTime": Int64(1_766_400_010_000_000_000),
                                "value": [["fieldName": "speed", "floatValue": 3.0]]
                            ],
                            [
                                "dataTypeName": "com.huawei.instantaneous.steps.rate",
                                "startTime": Int64(1_766_400_010_000_000_000),
                                "value": [["fieldName": "step_rate", "integerValue": 176]]
                            ],
                            [
                                "dataTypeName": "com.huawei.instantaneous.altitude",
                                "startTime": Int64(1_766_400_010_000_000_000),
                                "value": [["fieldName": "altitude", "floatValue": 42.5]]
                            ]
                        ]
                    ]
                ]
            ]
        ]
        let detail = HTCParser.parseActivityDetail(detailRaw, activityID: "run-1")
        XCTAssertEqual(detail.heartRateSeries.first?.value, 150.0)
        XCTAssertEqual(detail.paceSeries.first?.value ?? 0, 1000.0 / 3.0, accuracy: 0.1)
        XCTAssertEqual(detail.cadenceSeries.first?.value, 176.0)
        XCTAssertEqual(detail.altitudeSeries.first?.value, 42.5)
    }

    func testFingerprintAndIncrementalPayload() {
        let now = Date(timeIntervalSince1970: 1_766_448_000) // 2025-12-23
        let tenDaysAgo = now.addingTimeInterval(-10 * 86_400)
        let oneDayAgo = now.addingTimeInterval(-1 * 86_400)

        let snapA = TodaySnapshot(
            sleepRecords: [
                SleepRecord(recordID: "old-sleep", startTime: tenDaysAgo, endTime: tenDaysAgo, sleepScore: 80),
                SleepRecord(recordID: "new-sleep", startTime: oneDayAgo, endTime: oneDayAgo, sleepScore: 90)
            ],
            restingHR: HealthMetricStats(
                metricType: "resting_hr",
                daily: [
                    DailyMetric(metricType: "resting_hr", day: "2025-12-10", fieldName: "restBpm", avg: 55),
                    DailyMetric(metricType: "resting_hr", day: "2025-12-22", fieldName: "restBpm", avg: 48)
                ]
            ),
            hrv: nil,
            athleticPerformance: AthleticPerformance(runningAbility: 35.1, recordedAt: now),
            personalBests: [],
            activities: [
                ActivityRecord(activityID: "old-act", startTime: tenDaysAgo, endTime: tenDaysAgo, distance: 3000),
                ActivityRecord(activityID: "new-act", startTime: oneDayAgo, endTime: oneDayAgo, distance: 2000)
            ],
            fetchedAt: now
        )

        let snapSameLater = TodaySnapshot(
            sleepRecords: snapA.sleepRecords,
            restingHR: snapA.restingHR,
            hrv: snapA.hrv,
            athleticPerformance: AthleticPerformance(runningAbility: 35.1, recordedAt: now.addingTimeInterval(3600)),
            personalBests: [],
            activities: snapA.activities,
            fetchedAt: now.addingTimeInterval(3600)
        )
        XCTAssertEqual(snapA.contentFingerprint(), snapSameLater.contentFingerprint())

        let snapChanged = TodaySnapshot(
            sleepRecords: snapA.sleepRecords,
            restingHR: HealthMetricStats(
                metricType: "resting_hr",
                daily: [
                    DailyMetric(metricType: "resting_hr", day: "2025-12-10", fieldName: "restBpm", avg: 55),
                    DailyMetric(metricType: "resting_hr", day: "2025-12-22", fieldName: "restBpm", avg: 47)
                ]
            ),
            hrv: nil,
            athleticPerformance: snapA.athleticPerformance,
            personalBests: [],
            activities: snapA.activities,
            fetchedAt: now
        )
        XCTAssertNotEqual(snapA.contentFingerprint(), snapChanged.contentFingerprint())

        let iso = ISO8601DateFormatter()
        let cursor = SyncCursor(
            hasSynced: true,
            lastSyncedAt: iso.string(from: oneDayAgo),
            latestSleepTime: iso.string(from: oneDayAgo),
            latestActivityTime: iso.string(from: oneDayAgo),
            latestMetricDays: ["resting_hr": "2025-12-22"]
        )
        let delta = snapA.toIncrementalPayload(cursor: cursor)
        XCTAssertEqual(delta.syncMode, "incremental")
        XCTAssertEqual(delta.sleepRecords.map(\.recordID), ["new-sleep"])
        XCTAssertEqual(delta.activities.map(\.activityID), ["new-act"])
        XCTAssertEqual(delta.dailyMetrics.map(\.day), ["2025-12-22"])
    }

    func testHuaweiLoginCredentialsValidationAndCodable() throws {
        XCTAssertFalse(HuaweiLoginCredentials(username: "", password: "secret").isValid)
        XCTAssertFalse(HuaweiLoginCredentials(username: "   ", password: "secret").isValid)
        XCTAssertFalse(HuaweiLoginCredentials(username: "user@example.com", password: "").isValid)

        let original = HuaweiLoginCredentials(username: "18800000000", password: "test-password")
        XCTAssertTrue(original.isValid)

        let encoded = try JSONEncoder().encode(original)
        let decoded = try JSONDecoder().decode(HuaweiLoginCredentials.self, from: encoded)
        XCTAssertEqual(decoded, original)
    }

    func testGreetingHelperTimeBuckets() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        func dateAt(hour: Int) -> Date {
            calendar.date(from: DateComponents(year: 2026, month: 12, day: 23, hour: hour, minute: 0))!
        }

        XCTAssertEqual(GreetingHelper.greeting(username: "Jun", date: dateAt(hour: 7), calendar: calendar), "早上好，Jun")
        XCTAssertEqual(GreetingHelper.greeting(username: "Jun", date: dateAt(hour: 10), calendar: calendar), "上午好，Jun")
        XCTAssertEqual(GreetingHelper.greeting(username: "Jun", date: dateAt(hour: 12), calendar: calendar), "中午好，Jun")
        XCTAssertEqual(GreetingHelper.greeting(username: "Jun", date: dateAt(hour: 15), calendar: calendar), "下午好，Jun")
        XCTAssertEqual(GreetingHelper.greeting(username: "Jun", date: dateAt(hour: 21), calendar: calendar), "晚上好，Jun")
        XCTAssertEqual(GreetingHelper.greeting(username: "Jun", date: dateAt(hour: 23), calendar: calendar), "夜深了，Jun")
        XCTAssertEqual(GreetingHelper.greeting(username: "Jun", date: dateAt(hour: 2), calendar: calendar), "夜深了，Jun")
        XCTAssertEqual(GreetingHelper.greeting(username: "   ", date: dateAt(hour: 9), calendar: calendar), "上午好")
    }
}
