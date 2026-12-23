import XCTest
@testable import WearBar

final class LocalHistoryStoreTests: XCTestCase {
    private func makeTempURL() -> URL {
        FileManager.default.temporaryDirectory
            .appendingPathComponent("wearbar-history-tests-\(UUID().uuidString)")
            .appendingPathComponent("health_history.json")
    }

    func testSaveAndLoadRoundTrip() {
        let url = makeTempURL()
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        let store = LocalHistoryStore(fileURL: url)

        let base = Date(timeIntervalSince1970: 1_760_000_000)
        var archive = PersistedHealthArchive()
        archive.merge(
            sleepRecords: [
                SleepRecord(
                    recordID: "sleep-1",
                    startTime: base,
                    endTime: base.addingTimeInterval(7 * 3600),
                    wakeupTime: base.addingTimeInterval(7 * 3600),
                    totalSleepMinutes: 420,
                    sleepScore: 84,
                    fragments: [SleepFragment(startTime: base, endTime: base.addingTimeInterval(3600), state: 2)]
                )
            ],
            dailyMetrics: [
                DailyMetric(metricType: "resting_hr", day: "2026-10-01", fieldName: "restBpm", avg: 49, max: 52, min: 47, count: 1),
                DailyMetric(metricType: "hrv", day: "2026-10-01", fieldName: "avgHrv", avg: 92, count: 1, baselineMin: 75, baselineMax: 120),
                DailyMetric(metricType: "vo2_max", day: "2026-10-01", fieldName: "vo2max", avg: 36, max: 36, min: 36, count: 1),
                DailyMetric(metricType: "bmi", day: "2026-10-01", fieldName: "bmi", avg: 23.4, max: 23.4, min: 23.4, count: 1)
            ],
            activities: [
                ActivityRecord(activityID: "act-1", startTime: base, endTime: base.addingTimeInterval(1800), activityType: 56, distance: 5000)
            ],
            bodySnapshot: BodySnapshot(vo2Max: 36, vo2MaxTime: base, bodyWeightKg: 70.0, bmi: 23.4, weightTime: base),
            fetchedAt: base
        )
        archive.mergeActivityDetail(
            ActivityDetail(
                activityID: "act-1",
                heartRateSeries: [TimeSeriesPoint(time: base, value: 155)]
            )
        )
        archive.fetchedMonths.insert("2026-10")
        store.save(archive)

        let loaded = store.load()
        XCTAssertEqual(loaded.sleepRecords.count, 1)
        XCTAssertEqual(loaded.sleepRecords["sleep-1"]?.fragments.count, 1)
        XCTAssertEqual(loaded.dailyMetrics["vo2_max"]?["2026-10-01"]?.avg, 36)
        XCTAssertEqual(loaded.dailyMetrics["bmi"]?["2026-10-01"]?.avg, 23.4)
        XCTAssertEqual(loaded.activityDetails["act-1"]?.heartRateSeries.first?.value, 155)
        XCTAssertTrue(loaded.fetchedMonths.contains("2026-10"))
    }

    func testNonDestructiveMergePreservesHistoryFragmentsAndBaselines() {
        let day1 = Date(timeIntervalSince1970: 1_760_000_000)
        let day2 = day1.addingTimeInterval(86_400)
        var archive = PersistedHealthArchive()

        archive.merge(
            sleepRecords: [
                SleepRecord(
                    recordID: "sleep-day1",
                    startTime: day1,
                    endTime: day1.addingTimeInterval(7 * 3600),
                    wakeupTime: day1.addingTimeInterval(7 * 3600),
                    sleepScore: 81,
                    fragments: [SleepFragment(startTime: day1, endTime: day1.addingTimeInterval(1800), state: 2)]
                )
            ],
            dailyMetrics: [
                DailyMetric(metricType: "hrv", day: "2026-10-01", fieldName: "avgHrv", avg: 88, count: 1, baselineMin: 70, baselineMax: 110)
            ],
            activities: [
                ActivityRecord(activityID: "act-day1", startTime: day1, endTime: day1.addingTimeInterval(1800), distance: 3000)
            ],
            fetchedAt: day1
        )

        // Merge cloud-like update: day 1 sleep without fragments, day 1 HRV without baseline, plus new day 2 records
        archive.merge(
            sleepRecords: [
                SleepRecord(
                    recordID: "sleep-day1",
                    startTime: day1,
                    endTime: day1.addingTimeInterval(7 * 3600),
                    wakeupTime: day1.addingTimeInterval(7 * 3600),
                    sleepScore: 82,
                    fragments: []
                ),
                SleepRecord(
                    recordID: "sleep-day2",
                    startTime: day2,
                    endTime: day2.addingTimeInterval(7 * 3600),
                    wakeupTime: day2.addingTimeInterval(7 * 3600),
                    sleepScore: 90,
                    fragments: []
                )
            ],
            dailyMetrics: [
                DailyMetric(metricType: "hrv", day: "2026-10-01", fieldName: "avgHrv", avg: 89, count: 1, baselineMin: nil, baselineMax: nil),
                DailyMetric(metricType: "hrv", day: "2026-10-02", fieldName: "avgHrv", avg: 95, count: 1, baselineMin: 72, baselineMax: 112)
            ],
            activities: [
                ActivityRecord(activityID: "act-day2", startTime: day2, endTime: day2.addingTimeInterval(1800), distance: 6000)
            ],
            fetchedAt: day2
        )

        XCTAssertEqual(archive.sleepRecords.count, 2)
        XCTAssertEqual(archive.sleepRecords["sleep-day1"]?.sleepScore, 82)
        XCTAssertEqual(archive.sleepRecords["sleep-day1"]?.fragments.count, 1)
        XCTAssertEqual(archive.dailyMetrics["hrv"]?["2026-10-01"]?.avg, 89)
        XCTAssertEqual(archive.dailyMetrics["hrv"]?["2026-10-01"]?.baselineMin, 70)
        XCTAssertEqual(archive.dailyMetrics["hrv"]?["2026-10-01"]?.baselineMax, 110)
        XCTAssertEqual(archive.dailyMetrics["hrv"]?["2026-10-02"]?.avg, 95)
        XCTAssertEqual(archive.activities.count, 2)
    }

    func testTodaySnapshotHelpersAndPayloadIncludeVO2AndBMI() {
        let now = Date()
        let cal = Calendar(identifier: .gregorian)
        let d1 = HealthFormat.dayKey(cal.date(byAdding: .day, value: -2, to: now)!)
        let d2 = HealthFormat.dayKey(cal.date(byAdding: .day, value: -1, to: now)!)
        let d3 = HealthFormat.dayKey(now)

        let rhr = HealthMetricStats(
            metricType: "resting_hr",
            daily: [
                DailyMetric(metricType: "resting_hr", day: d1, avg: 50),
                DailyMetric(metricType: "resting_hr", day: d2, avg: 49),
                DailyMetric(metricType: "resting_hr", day: d3, avg: 48)
            ]
        )
        let vo2 = HealthMetricStats(
            metricType: "vo2_max",
            daily: [DailyMetric(metricType: "vo2_max", day: d1, avg: 35)]
        )
        let bmi = HealthMetricStats(
            metricType: "bmi",
            daily: [DailyMetric(metricType: "bmi", day: d2, avg: 24.1)]
        )
        let sleep = SleepRecord(recordID: "s-d2", startTime: cal.date(byAdding: .day, value: -1, to: now), wakeupTime: cal.date(byAdding: .day, value: -1, to: now), sleepScore: 88)
        let act1 = ActivityRecord(activityID: "a-d1", startTime: cal.date(byAdding: .day, value: -2, to: now), distance: 4000)
        let act3 = ActivityRecord(activityID: "a-d3", startTime: now, distance: 8000)

        let snap = TodaySnapshot(
            sleepRecords: [sleep],
            restingHR: rhr,
            hrv: nil,
            athleticPerformance: nil,
            vo2MaxStats: vo2,
            bmiStats: bmi,
            personalBests: [],
            activities: [act3, act1],
            fetchedAt: now
        )

        XCTAssertEqual(rhr.trailingDaily(endingOn: d2, limit: 7).map(\.day), [d1, d2])
        XCTAssertEqual(rhr.latestMetric(onOrBefore: d2)?.avg, 49)
        XCTAssertEqual(snap.sleepRecord(forDay: d2)?.recordID, "s-d2")
        XCTAssertNil(snap.sleepRecord(forDay: d3))
        XCTAssertEqual(snap.activities(onOrBefore: d2, limit: 3).map(\.activityID), ["a-d1"])

        let payload = snap.toSyncPayload()
        let metricTypes = Set(payload.dailyMetrics.map(\.metricType))
        XCTAssertTrue(metricTypes.contains("vo2_max"))
        XCTAssertTrue(metricTypes.contains("bmi"))
    }
}
