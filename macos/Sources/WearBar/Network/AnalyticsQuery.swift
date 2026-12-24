import Foundation

struct AnalyticsQuery: Hashable, Sendable {
    enum Kind: Hashable, Sendable {
        case metric(dataType: String, name: String, field: String)
        case sleep, hrv, activities

        static let trends: [Self] = [
            .metric(dataType: HTCClient.runningAbilityDataType, name: "running_ability", field: "runningAbility"),
            .metric(dataType: HTCClient.trainingLoadDataType, name: "training_load", field: "trainingLoads"),
            .metric(dataType: HTCClient.restingHRDataType, name: "resting_hr", field: "restBpm"),
            .metric(dataType: HTCClient.trainingIndexDataType, name: "training_index", field: "trainingIndex"),
            .metric(dataType: HTCClient.fitnessIndexDataType, name: "fitness_index", field: "fitnessIndex"),
            .metric(dataType: HTCClient.fatigueIndexDataType, name: "fatigue_index", field: "fatigueIndex"),
            .metric(dataType: HTCClient.bodyWeightDataType, name: "body_weight", field: "bodyWeight")
        ]
    }

    let kind: Kind
    let range: AnalyticsRange

    static func requests(for range: AnalyticsRange) -> [Self] {
        // Fetch the visible trend cards first. Don't request a year's minute-level
        // sleep fragments at once or apply the activity API's 100-row cap to a year.
        Kind.trends.map { Self(kind: $0, range: range) } + range.windows.flatMap { window in
            [Kind.sleep, .hrv, .activities].map { Self(kind: $0, range: window) }
        }
    }

    enum Response: Sendable {
        case daily([DailyMetric])
        case sleep([SleepRecord])
        case activities([ActivityRecord])
        case unauthorized
        case failed
    }

    func fetch(using client: HTCClient) async -> Response {
        do {
            try Task.checkCancellation()
            let calendar = Calendar.current
            guard let dayEnd = calendar.dateInterval(of: .day, for: range.end)?.end else { return .failed }
            let end = min(dayEnd.addingTimeInterval(-0.001), Date())
            switch kind {
            case let .metric(dataType, name, field):
                let stats = try await client.querySampleSetStats(
                    dataType: dataType, metricType: name, defaultFieldName: field,
                    startDate: range.start, endDate: range.end
                )
                return .daily(stats.daily)
            case .hrv:
                let stats = try await client.queryHRVStats(startDate: range.start, endDate: range.end)
                return .daily(stats.daily)
            case .sleep:
                // Include the preceding evening for the first wake-up day.
                guard let start = calendar.date(byAdding: .day, value: -1, to: range.start) else { return .failed }
                let sleep = try await client.querySleepRecords(startDate: start, endDate: end)
                return .sleep(sleep.filter {
                    guard let wake = $0.wakeupTime ?? $0.endTime else { return false }
                    return wake >= range.start && wake < dayEnd
                })
            case .activities:
                return .activities(try await client.queryActivityRecords(startDate: range.start, endDate: end))
            }
        } catch HTCError.unauthorized {
            return .unauthorized
        } catch {
            return .failed
        }
    }
}
