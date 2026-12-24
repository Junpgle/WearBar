import Foundation

/// Huawei identifies a nap by a nonempty set of sleep_state 5 fragments.
/// A summary without stages or a score is insufficient to classify a record.
struct DailySleep: Equatable, Sendable {
    let night: SleepRecord?
    let naps: [SleepRecord]

    init(records: [SleepRecord]) {
        naps = records.filter(\.isNap).sorted {
            ($0.startTime ?? .distantPast) < ($1.startTime ?? .distantPast)
        }
        night = records.filter(\.isMainSleep).max {
            ($0.totalSleepMinutes ?? -1) < ($1.totalSleepMinutes ?? -1)
        }
    }

    var napMinutes: Int? {
        let minutes = naps.compactMap(\.totalSleepMinutes)
        guard !naps.isEmpty, minutes.count == naps.count, minutes.allSatisfy({ $0 >= 0 }) else { return nil }
        return minutes.reduce(0, +)
    }
}

extension SleepRecord {
    var isNap: Bool {
        !fragments.isEmpty && fragments.allSatisfy { $0.state == 5 }
    }

    var isMainSleep: Bool {
        !isNap && (sleepScore != nil || deepSleepMinutes != nil || lightSleepMinutes != nil ||
            dreamSleepMinutes != nil || fragments.contains { (1...3).contains($0.state) })
    }

    /// Join adjacent samples for display only. Keep gaps and the raw samples intact.
    var stageIntervals: [SleepFragment] {
        var result: [SleepFragment] = []
        for fragment in fragments {
            if let last = result.last, last.state == fragment.state, last.endTime == fragment.startTime {
                result[result.count - 1] = SleepFragment(
                    startTime: last.startTime, endTime: fragment.endTime, state: last.state
                )
            } else {
                result.append(fragment)
            }
        }
        return result
    }
}
