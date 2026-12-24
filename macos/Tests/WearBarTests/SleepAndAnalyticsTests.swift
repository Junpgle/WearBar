import XCTest
@testable import WearBar

final class SleepAndAnalyticsTests: XCTestCase {
    // Optional integration check. The archive stays outside the repository.
    private func history() throws -> TodaySnapshot {
        guard let path = ProcessInfo.processInfo.environment["WEARBAR_TEST_HISTORY"] else {
            throw XCTSkip("Set WEARBAR_TEST_HISTORY to an existing WearBar archive to check recorded data.")
        }
        let data = try Data(contentsOf: URL(fileURLWithPath: path))
        let archive = try LocalHistoryStore.makeDecoder().decode(PersistedHealthArchive.self, from: data)
        return try XCTUnwrap(archive.toTodaySnapshot())
    }

    func testNapDoesNotReplaceScoredSleep() throws {
        let snapshot = try history()
        let days = Dictionary(grouping: snapshot.sleepRecords, by: \.localDayKey)
        var checked = 0
        for (key, records) in days {
            guard let key, records.contains(where: { $0.sleepScore != nil }),
                  records.contains(where: { $0.fragments.first?.state == 5 }) else { continue }
            XCTAssertNotNil(snapshot.sleepRecord(forDay: key)?.sleepScore)
            let sleep = try XCTUnwrap(snapshot.sleepByDay[key])
            let naps = records.filter { !$0.fragments.isEmpty && $0.fragments.allSatisfy { $0.state == 5 } }
            XCTAssertEqual(sleep.naps.count, naps.count)
            let minutes = naps.compactMap(\.totalSleepMinutes)
            if minutes.count == naps.count {
                XCTAssertTrue(sleep.napMinutes == minutes.reduce(0, +))
            }
            XCTAssertTrue(sleep.naps.allSatisfy { $0.stageIntervals.allSatisfy { $0.state == 5 } })
            checked += 1
        }
        if checked == 0 { throw XCTSkip("No days with both overnight sleep and naps") }
    }

    func testRangeIncludesOnlyRecordedDaysAndNightScores() throws {
        let snapshot = try history()
        for days in [7, 28, 180, 365] {
            let end = snapshot.fetchedAt
            let start = try XCTUnwrap(Calendar.current.date(byAdding: .day, value: 1 - days, to: end))
            let dataset = snapshot.analytics(in: AnalyticsRange(start: start, end: end))
            let keys = HealthFormat.dayKey(start)...HealthFormat.dayKey(end)
            let expected = snapshot.restingHR?.daily.filter { keys.contains($0.day) } ?? []
            XCTAssertTrue((dataset.restingHR?.daily ?? []) == expected)
            XCTAssertTrue(dataset.sleepRecords.allSatisfy { record in
                guard let key = record.localDayKey else { return false }
                return keys.contains(key) && record.fragments.first?.state != 5
            })
        }
    }

    func testEmptyDayHasNoSleepOrInventedDuration() {
        let day = DailySleep(records: [])
        XCTAssertNil(day.night)
        XCTAssertTrue(day.naps.isEmpty)
        XCTAssertNil(day.napMinutes)
    }

    func testYearWindowsCoverEveryCalendarDayOnce() throws {
        let cal = Calendar.current
        let end = Date()
        let start = try XCTUnwrap(cal.date(byAdding: .day, value: -364, to: end))
        let range = AnalyticsRange(start: start, end: end)
        let requests = AnalyticsQuery.requests(for: range)
        let windows = requests.filter { $0.kind == .sleep }.map(\.range)
        XCTAssertEqual(windows, requests.filter { $0.kind == .hrv }.map(\.range))
        XCTAssertEqual(windows, requests.filter { $0.kind == .activities }.map(\.range))
        XCTAssertEqual(windows.first?.end, cal.startOfDay(for: end))
        XCTAssertEqual(windows.last?.start, cal.startOfDay(for: start))
        for (newer, older) in zip(windows, windows.dropFirst()) {
            XCTAssertEqual(cal.date(byAdding: .day, value: 1, to: older.end), newer.start)
        }
        for window in windows {
            XCTAssertTrue((0..<28).contains(try XCTUnwrap(cal.dateComponents([.day], from: window.start, to: window.end).day)))
        }
    }
}
