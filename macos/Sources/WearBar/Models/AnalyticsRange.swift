import Foundation

enum AnalyticsPreset: String, CaseIterable, Identifiable {
    case oneWeek = "1 周"
    case fourWeeks = "4 周"
    case halfYear = "半年"
    case oneYear = "1 年"
    case custom = "自定义"

    var id: String { rawValue }

    var dayCount: Int? {
        switch self {
        case .oneWeek: return 7
        case .fourWeeks: return 28
        case .halfYear: return 180
        case .oneYear: return 365
        case .custom: return nil
        }
    }
}

/// Both bounds are inclusive local calendar days, independent of the picker's time of day.
struct AnalyticsRange: Hashable, Sendable {
    let start: Date
    let end: Date

    init(start: Date, end: Date) {
        let calendar = Calendar.current
        self.start = calendar.startOfDay(for: min(start, end))
        self.end = calendar.startOfDay(for: max(start, end))
    }

    var windows: [AnalyticsRange] {
        let calendar = Calendar.current
        var result: [AnalyticsRange] = []
        var last = end
        while last >= start {
            guard let first = calendar.date(byAdding: .day, value: -27, to: last) else { break }
            result.append(AnalyticsRange(start: max(first, start), end: last))
            guard let next = calendar.date(byAdding: .day, value: -1, to: first) else { break }
            last = next
        }
        return result
    }

    func contains(_ other: Self) -> Bool {
        start <= other.start && end >= other.end
    }
}

extension TodaySnapshot {
    func analytics(in range: AnalyticsRange) -> AnalyticsDataset {
        let keys = HealthFormat.dayKey(range.start)...HealthFormat.dayKey(range.end)
        func select(_ stats: HealthMetricStats?) -> HealthMetricStats? {
            guard let stats else { return nil }
            let daily = stats.daily.filter { keys.contains($0.day) }
            return HealthMetricStats.summarize(metricType: stats.metricType, sorted: daily)
        }
        let nights = sleepByDay.keys.filter(keys.contains).sorted().compactMap { sleepByDay[$0]?.night }
        return AnalyticsDataset(
            startDate: range.start,
            endDate: range.end,
            sleepRecords: nights,
            restingHR: select(restingHR),
            hrv: select(hrv),
            trainingLoad: select(trainingLoadStats),
            runningAbility: select(runningAbilityStats),
            trainingIndex: select(trainingIndexStats),
            fitnessIndex: select(fitnessIndexStats),
            fatigueIndex: select(fatigueIndexStats),
            bodyWeight: select(bodyWeightStats),
            activities: activities.filter { $0.localDayKey.map(keys.contains) == true }
        )
    }
}

extension HealthMetricStats {
    static func summarize(metricType: String, sorted: [DailyMetric]) -> HealthMetricStats? {
        guard !sorted.isEmpty else { return nil }
        let avgs = sorted.compactMap(\.avg)
        let mins = sorted.compactMap(\.min)
        let maxs = sorted.compactMap(\.max)
        let counts = sorted.compactMap(\.count)
        let fieldName = sorted.first(where: { $0.fieldName != nil })?.fieldName

        let overallAvg: Double? = avgs.isEmpty ? nil : (avgs.reduce(0, +) / Double(avgs.count))
        let overallMin = mins.min()
        let overallMax = maxs.max()
        let overallCount = counts.count == sorted.count ? counts.reduce(0, +) : nil

        return HealthMetricStats(
            metricType: metricType,
            fieldName: fieldName,
            overallAvg: overallAvg,
            overallMin: overallMin,
            overallMax: overallMax,
            overallCount: overallCount,
            daily: sorted
        )
    }
}
