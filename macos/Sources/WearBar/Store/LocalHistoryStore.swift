import Foundation

public struct PersistedHealthArchive: Codable, Sendable, Equatable {
    public var schemaVersion: Int
    public var sleepRecords: [String: SleepRecord]
    public var dailyMetrics: [String: [String: DailyMetric]]
    public var activities: [String: ActivityRecord]
    public var activityDetails: [String: ActivityDetail]
    public var athleticPerformance: AthleticPerformance?
    public var bodySnapshot: BodySnapshot?
    public var personalBests: [PersonalBest]
    public var fetchedMonths: Set<String>
    public var lastUpdatedAt: Date?

    public init(
        schemaVersion: Int = 1,
        sleepRecords: [String: SleepRecord] = [:],
        dailyMetrics: [String: [String: DailyMetric]] = [:],
        activities: [String: ActivityRecord] = [:],
        activityDetails: [String: ActivityDetail] = [:],
        athleticPerformance: AthleticPerformance? = nil,
        bodySnapshot: BodySnapshot? = nil,
        personalBests: [PersonalBest] = [],
        fetchedMonths: Set<String> = [],
        lastUpdatedAt: Date? = nil
    ) {
        self.schemaVersion = schemaVersion
        self.sleepRecords = sleepRecords
        self.dailyMetrics = dailyMetrics
        self.activities = activities
        self.activityDetails = activityDetails
        self.athleticPerformance = athleticPerformance
        self.bodySnapshot = bodySnapshot
        self.personalBests = personalBests
        self.fetchedMonths = fetchedMonths
        self.lastUpdatedAt = lastUpdatedAt
    }

    public static func sleepKey(for record: SleepRecord) -> String? {
        if let id = record.recordID?.trimmingCharacters(in: .whitespacesAndNewlines), !id.isEmpty {
            return id
        }
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let start = record.startTime {
            return formatter.string(from: start)
        }
        if let end = record.endTime {
            return formatter.string(from: end)
        }
        return nil
    }

    public static func monthKey(for date: Date, calendar: Calendar = Calendar.current) -> String {
        let comps = calendar.dateComponents([.year, .month], from: date)
        let year = comps.year ?? 1970
        let month = comps.month ?? 1
        return String(format: "%04d-%02d", year, month)
    }

    public mutating func merge(
        sleepRecords incomingSleep: [SleepRecord],
        dailyMetrics incomingMetrics: [DailyMetric],
        activities incomingActivities: [ActivityRecord],
        athleticPerformance incomingPerf: AthleticPerformance? = nil,
        bodySnapshot incomingBody: BodySnapshot? = nil,
        personalBests incomingPBs: [PersonalBest]? = nil,
        fetchedAt: Date = Date()
    ) {
        for rec in incomingSleep {
            guard let key = Self.sleepKey(for: rec) else { continue }
            if let existing = sleepRecords[key],
               !existing.fragments.isEmpty,
               rec.fragments.isEmpty {
                sleepRecords[key] = SleepRecord(
                    recordID: rec.recordID ?? existing.recordID,
                    startTime: rec.startTime ?? existing.startTime,
                    endTime: rec.endTime ?? existing.endTime,
                    goBedTime: rec.goBedTime ?? existing.goBedTime,
                    fallAsleepTime: rec.fallAsleepTime ?? existing.fallAsleepTime,
                    wakeupTime: rec.wakeupTime ?? existing.wakeupTime,
                    lightSleepMinutes: rec.lightSleepMinutes ?? existing.lightSleepMinutes,
                    deepSleepMinutes: rec.deepSleepMinutes ?? existing.deepSleepMinutes,
                    dreamSleepMinutes: rec.dreamSleepMinutes ?? existing.dreamSleepMinutes,
                    awakeMinutes: rec.awakeMinutes ?? existing.awakeMinutes,
                    totalSleepMinutes: rec.totalSleepMinutes ?? existing.totalSleepMinutes,
                    sleepScore: rec.sleepScore ?? existing.sleepScore,
                    sleepEfficiencyPercent: rec.sleepEfficiencyPercent ?? existing.sleepEfficiencyPercent,
                    sleepLatencyMinutes: rec.sleepLatencyMinutes ?? existing.sleepLatencyMinutes,
                    wakeupCount: rec.wakeupCount ?? existing.wakeupCount,
                    fragments: existing.fragments
                )
            } else {
                sleepRecords[key] = rec
            }
        }

        for metric in incomingMetrics {
            var bucket = dailyMetrics[metric.metricType] ?? [:]
            if let existing = bucket[metric.day] {
                bucket[metric.day] = DailyMetric(
                    metricType: metric.metricType,
                    day: metric.day,
                    fieldName: metric.fieldName ?? existing.fieldName,
                    avg: metric.avg ?? existing.avg,
                    max: metric.max ?? existing.max,
                    min: metric.min ?? existing.min,
                    count: metric.count ?? existing.count,
                    baselineMin: metric.baselineMin ?? existing.baselineMin,
                    baselineMax: metric.baselineMax ?? existing.baselineMax
                )
            } else {
                bucket[metric.day] = metric
            }
            dailyMetrics[metric.metricType] = bucket
        }

        for act in incomingActivities {
            activities[act.activityID] = act
        }

        if let incomingPerf {
            athleticPerformance = incomingPerf
        }
        if let incomingBody {
            bodySnapshot = incomingBody
        }
        if let incomingPBs, !incomingPBs.isEmpty {
            personalBests = incomingPBs
        }
        lastUpdatedAt = fetchedAt
    }

    public mutating func mergeActivityDetail(_ detail: ActivityDetail) {
        activityDetails[detail.activityID] = detail
    }

    public func metricStats(for metricType: String) -> HealthMetricStats? {
        guard let bucket = dailyMetrics[metricType], !bucket.isEmpty else {
            return nil
        }
        let sorted = bucket.values.sorted { $0.day < $1.day }
        let avgs = sorted.compactMap(\.avg)
        let mins = sorted.compactMap(\.min)
        let maxs = sorted.compactMap(\.max)
        let counts = sorted.compactMap(\.count)
        let fieldName = sorted.first(where: { $0.fieldName != nil })?.fieldName

        let overallAvg: Double? = avgs.isEmpty ? nil : (avgs.reduce(0, +) / Double(avgs.count))
        let overallMin: Double? = mins.min() ?? sorted.compactMap(\.displayValue).min()
        let overallMax: Double? = maxs.max() ?? sorted.compactMap(\.displayValue).max()
        let overallCount: Int? = counts.isEmpty ? sorted.count : counts.reduce(0, +)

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

    public func toTodaySnapshot() -> TodaySnapshot? {
        let hasAnyData = !sleepRecords.isEmpty
            || !dailyMetrics.isEmpty
            || !activities.isEmpty
            || athleticPerformance != nil
            || bodySnapshot != nil
        guard hasAnyData else { return nil }

        let sortedSleep = sleepRecords.values.sorted {
            ($0.startTime ?? $0.endTime ?? .distantPast) < ($1.startTime ?? $1.endTime ?? .distantPast)
        }
        let sortedActivities = activities.values.sorted {
            ($0.startTime ?? $0.endTime ?? .distantPast) > ($1.startTime ?? $1.endTime ?? .distantPast)
        }

        return TodaySnapshot(
            sleepRecords: sortedSleep,
            restingHR: metricStats(for: "resting_hr"),
            hrv: metricStats(for: "hrv"),
            athleticPerformance: athleticPerformance,
            bodySnapshot: bodySnapshot,
            trainingLoadStats: metricStats(for: "training_load"),
            runningAbilityStats: metricStats(for: "running_ability"),
            trainingIndexStats: metricStats(for: "training_index"),
            fitnessIndexStats: metricStats(for: "fitness_index"),
            fatigueIndexStats: metricStats(for: "fatigue_index"),
            bodyWeightStats: metricStats(for: "body_weight"),
            vo2MaxStats: metricStats(for: "vo2_max"),
            bmiStats: metricStats(for: "bmi"),
            personalBests: personalBests,
            activities: sortedActivities,
            fetchedAt: lastUpdatedAt ?? Date()
        )
    }
}

public final class LocalHistoryStore {
    public let fileURL: URL
    private let fileManager: FileManager

    public init(fileURL: URL? = nil, fileManager: FileManager = .default) {
        self.fileManager = fileManager
        if let fileURL {
            self.fileURL = fileURL
        } else {
            let appSupport = fileManager.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
                ?? fileManager.temporaryDirectory
            self.fileURL = appSupport
                .appendingPathComponent("WearBar", isDirectory: true)
                .appendingPathComponent("health_history.json")
        }
    }

    public func load() -> PersistedHealthArchive {
        guard fileManager.fileExists(atPath: fileURL.path),
              let data = try? Data(contentsOf: fileURL) else {
            return PersistedHealthArchive()
        }
        let decoder = Self.makeDecoder()
        return (try? decoder.decode(PersistedHealthArchive.self, from: data)) ?? PersistedHealthArchive()
    }

    public func save(_ archive: PersistedHealthArchive) {
        let dir = fileURL.deletingLastPathComponent()
        do {
            try fileManager.createDirectory(at: dir, withIntermediateDirectories: true)
            let encoder = JSONEncoder()
            encoder.dateEncodingStrategy = .iso8601
            let data = try encoder.encode(archive)
            try data.write(to: fileURL, options: .atomic)
        } catch {
            // Best-effort local persistence; ignore write failures silently so UI stays responsive.
        }
    }

    public func clear() {
        try? fileManager.removeItem(at: fileURL)
    }

    public static func makeDecoder() -> JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .custom { decoder in
            let container = try decoder.singleValueContainer()
            let str = try container.decode(String.self)
            let withFrac = ISO8601DateFormatter()
            withFrac.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
            if let d = withFrac.date(from: str) {
                return d
            }
            let plain = ISO8601DateFormatter()
            plain.formatOptions = [.withInternetDateTime]
            if let d = plain.date(from: str) {
                return d
            }
            throw DecodingError.dataCorruptedError(
                in: container,
                debugDescription: "Invalid ISO-8601 date string: \(str)"
            )
        }
        return decoder
    }
}
