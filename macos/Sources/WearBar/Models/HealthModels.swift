import CryptoKit
import Foundation

// MARK: - Auth Credentials

public struct HTCAuthCredentials: Codable, Sendable, Equatable {
    public let headers: [String: String]
    public let pageURL: String?

    public init(headers: [String: String], pageURL: String? = nil) {
        self.headers = headers
        self.pageURL = pageURL
    }

    enum CodingKeys: String, CodingKey {
        case headers
        case pageURL = "page_url"
    }

    public var isValid: Bool {
        let auth = headers["Authorization"]?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let clientID = headers["x-client-id"]?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return !auth.isEmpty && !clientID.isEmpty
    }
}

// MARK: - Sleep Models

public struct SleepFragment: Codable, Sendable, Equatable, Identifiable {
    public var id: String { "\(startTime.timeIntervalSince1970)_\(state)" }

    public let startTime: Date
    public let endTime: Date
    /// Huawei sleep_state values: 1=light, 2=REM, 3=deep, 4=awake, 5=nap.
    /// We keep raw value and map cleanly in UI.
    public let state: Int

    public init(startTime: Date, endTime: Date, state: Int) {
        self.startTime = startTime
        self.endTime = endTime
        self.state = state
    }

    enum CodingKeys: String, CodingKey {
        case startTime = "start_time"
        case endTime = "end_time"
        case state
    }
}

public struct SleepRecord: Codable, Sendable, Identifiable, Equatable {
    public var id: String {
        recordID ?? startTime.map { "\($0.timeIntervalSince1970)" } ?? UUID().uuidString
    }

    public let recordID: String?
    public let startTime: Date?
    public let endTime: Date?
    public let goBedTime: Date?
    public let fallAsleepTime: Date?
    public let wakeupTime: Date?
    public let lightSleepMinutes: Int?
    public let deepSleepMinutes: Int?
    public let dreamSleepMinutes: Int?
    public let awakeMinutes: Int?
    public let totalSleepMinutes: Int?
    public let sleepScore: Int?
    public let sleepEfficiencyPercent: Int?
    public let sleepLatencyMinutes: Int?
    public let wakeupCount: Int?
    public let fragments: [SleepFragment]

    public init(
        recordID: String? = nil,
        startTime: Date? = nil,
        endTime: Date? = nil,
        goBedTime: Date? = nil,
        fallAsleepTime: Date? = nil,
        wakeupTime: Date? = nil,
        lightSleepMinutes: Int? = nil,
        deepSleepMinutes: Int? = nil,
        dreamSleepMinutes: Int? = nil,
        awakeMinutes: Int? = nil,
        totalSleepMinutes: Int? = nil,
        sleepScore: Int? = nil,
        sleepEfficiencyPercent: Int? = nil,
        sleepLatencyMinutes: Int? = nil,
        wakeupCount: Int? = nil,
        fragments: [SleepFragment] = []
    ) {
        self.recordID = recordID
        self.startTime = startTime
        self.endTime = endTime
        self.goBedTime = goBedTime
        self.fallAsleepTime = fallAsleepTime
        self.wakeupTime = wakeupTime
        self.lightSleepMinutes = lightSleepMinutes
        self.deepSleepMinutes = deepSleepMinutes
        self.dreamSleepMinutes = dreamSleepMinutes
        self.awakeMinutes = awakeMinutes
        self.totalSleepMinutes = totalSleepMinutes
        self.sleepScore = sleepScore
        self.sleepEfficiencyPercent = sleepEfficiencyPercent
        self.sleepLatencyMinutes = sleepLatencyMinutes
        self.wakeupCount = wakeupCount
        self.fragments = fragments
    }

    /// Local calendar day ("YYYY-MM-DD") corresponding to the wakeup/end date of this sleep night.
    public var localDayKey: String? {
        guard let date = wakeupTime ?? endTime ?? startTime else { return nil }
        return HealthFormat.dayKey(date)
    }

    enum CodingKeys: String, CodingKey {
        case recordID = "record_id"
        case startTime = "start_time"
        case endTime = "end_time"
        case goBedTime = "go_bed_time"
        case fallAsleepTime = "fall_asleep_time"
        case wakeupTime = "wakeup_time"
        case lightSleepMinutes = "light_sleep_minutes"
        case deepSleepMinutes = "deep_sleep_minutes"
        case dreamSleepMinutes = "dream_sleep_minutes"
        case awakeMinutes = "awake_minutes"
        case totalSleepMinutes = "total_sleep_minutes"
        case sleepScore = "sleep_score"
        case sleepEfficiencyPercent = "sleep_efficiency_percent"
        case sleepLatencyMinutes = "sleep_latency_minutes"
        case wakeupCount = "wakeup_count"
        case fragments
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.recordID = try c.decodeIfPresent(String.self, forKey: .recordID)
        self.startTime = try c.decodeIfPresent(Date.self, forKey: .startTime)
        self.endTime = try c.decodeIfPresent(Date.self, forKey: .endTime)
        self.goBedTime = try c.decodeIfPresent(Date.self, forKey: .goBedTime)
        self.fallAsleepTime = try c.decodeIfPresent(Date.self, forKey: .fallAsleepTime)
        self.wakeupTime = try c.decodeIfPresent(Date.self, forKey: .wakeupTime)
        self.lightSleepMinutes = try c.decodeIfPresent(Int.self, forKey: .lightSleepMinutes)
        self.deepSleepMinutes = try c.decodeIfPresent(Int.self, forKey: .deepSleepMinutes)
        self.dreamSleepMinutes = try c.decodeIfPresent(Int.self, forKey: .dreamSleepMinutes)
        self.awakeMinutes = try c.decodeIfPresent(Int.self, forKey: .awakeMinutes)
        self.totalSleepMinutes = try c.decodeIfPresent(Int.self, forKey: .totalSleepMinutes)
        self.sleepScore = try c.decodeIfPresent(Int.self, forKey: .sleepScore)
        self.sleepEfficiencyPercent = try c.decodeIfPresent(Int.self, forKey: .sleepEfficiencyPercent)
        self.sleepLatencyMinutes = try c.decodeIfPresent(Int.self, forKey: .sleepLatencyMinutes)
        self.wakeupCount = try c.decodeIfPresent(Int.self, forKey: .wakeupCount)
        self.fragments = try c.decodeIfPresent([SleepFragment].self, forKey: .fragments) ?? []
    }
}

// MARK: - Daily Metrics

public struct DailyMetric: Codable, Sendable, Identifiable, Equatable {
    public var id: String { "\(metricType)_\(day)" }

    /// "resting_hr" | "hrv" | "training_load" | "running_ability" |
    /// "training_index" | "fitness_index" | "fatigue_index" | "body_weight"
    public let metricType: String
    public let day: String // "YYYY-MM-DD"
    public let fieldName: String?
    public let avg: Double?
    public let max: Double?
    public let min: Double?
    public let count: Int?
    public let baselineMin: Double?
    public let baselineMax: Double?

    public init(
        metricType: String,
        day: String,
        fieldName: String? = nil,
        avg: Double? = nil,
        max: Double? = nil,
        min: Double? = nil,
        count: Int? = nil,
        baselineMin: Double? = nil,
        baselineMax: Double? = nil
    ) {
        self.metricType = metricType
        self.day = day
        self.fieldName = fieldName
        self.avg = avg
        self.max = max
        self.min = min
        self.count = count
        self.baselineMin = baselineMin
        self.baselineMax = baselineMax
    }

    public var displayValue: Double? { avg ?? max ?? min }

    public var parsedDate: Date? {
        HealthFormat.parseDayKey(day)
    }

    enum CodingKeys: String, CodingKey {
        case metricType = "metric_type"
        case day
        case fieldName = "field_name"
        case avg, max, min, count
        case baselineMin = "baseline_min"
        case baselineMax = "baseline_max"
    }
}

public struct HealthMetricStats: Sendable, Equatable {
    public let metricType: String
    public let fieldName: String?
    public let overallAvg: Double?
    public let overallMin: Double?
    public let overallMax: Double?
    public let overallCount: Int?
    public let daily: [DailyMetric]

    public init(
        metricType: String,
        fieldName: String? = nil,
        overallAvg: Double? = nil,
        overallMin: Double? = nil,
        overallMax: Double? = nil,
        overallCount: Int? = nil,
        daily: [DailyMetric] = []
    ) {
        self.metricType = metricType
        self.fieldName = fieldName
        self.overallAvg = overallAvg
        self.overallMin = overallMin
        self.overallMax = overallMax
        self.overallCount = overallCount
        self.daily = daily
    }

    public var latestDaily: DailyMetric? {
        daily.last(where: { $0.avg != nil || $0.min != nil || $0.max != nil })
    }

    public var sevenDayAverage: Double? {
        let recent = daily.suffix(7).compactMap(\.displayValue)
        guard !recent.isEmpty else { return nil }
        return recent.reduce(0, +) / Double(recent.count)
    }

    public var sevenDayMinMax: (Double, Double)? {
        let vals = daily.suffix(7).compactMap(\.displayValue)
        guard let lo = vals.min(), let hi = vals.max() else { return nil }
        return (lo, hi)
    }

    public func metric(forDay dayKey: String) -> DailyMetric? {
        daily.first(where: { $0.day == dayKey })
    }

    public func latestMetric(onOrBefore dayKey: String) -> DailyMetric? {
        daily.last(where: { $0.day <= dayKey && $0.displayValue != nil })
    }

    public func trailingDaily(endingOn dayKey: String, limit: Int = 7) -> [DailyMetric] {
        Array(daily.filter { $0.day <= dayKey }.suffix(max(0, limit)))
    }
}

// MARK: - Body Snapshot & Heart Rate Zones

public struct HeartRateZones: Codable, Sendable, Equatable {
    public let warmUp: Int?
    public let fatBurn: Int?
    public let aerobic: Int?
    public let anaerobic: Int?
    public let extreme: Int?
    public let maxHR: Int?
    public let restHR: Int?

    public init(
        warmUp: Int? = nil,
        fatBurn: Int? = nil,
        aerobic: Int? = nil,
        anaerobic: Int? = nil,
        extreme: Int? = nil,
        maxHR: Int? = nil,
        restHR: Int? = nil
    ) {
        self.warmUp = warmUp
        self.fatBurn = fatBurn
        self.aerobic = aerobic
        self.anaerobic = anaerobic
        self.extreme = extreme
        self.maxHR = maxHR
        self.restHR = restHR
    }

    enum CodingKeys: String, CodingKey {
        case warmUp = "warm_up"
        case fatBurn = "fat_burn"
        case aerobic
        case anaerobic
        case extreme
        case maxHR = "max_hr"
        case restHR = "rest_hr"
    }

    public var zoneRows: [(name: String, range: String, colorName: String)] {
        guard let maxHR else { return [] }
        let rawBounds = [warmUp, fatBurn, aerobic, anaerobic, extreme].compactMap { $0 }
        guard rawBounds.count >= 4 else { return [] }
        var sorted = Array(Set(rawBounds.filter { $0 > 0 && $0 < maxHR })).sorted()
        guard sorted.count >= 2 else { return [] }
        while sorted.count > 5 {
            sorted.removeLast()
        }

        let labels: [(String, String)] = [
            ("热身", "gray"),
            ("燃脂", "blue"),
            ("有氧耐力", "green"),
            ("无氧耐力", "orange"),
            ("极限", "red")
        ]
        var rows: [(String, String, String)] = []
        for idx in 0..<sorted.count {
            let low = sorted[idx]
            let high = (idx + 1 < sorted.count) ? max(low, sorted[idx + 1] - 1) : maxHR
            let meta = labels[min(idx, labels.count - 1)]
            rows.append((meta.0, "\(low) ~ \(high)", meta.1))
        }
        return rows.reversed()
    }
}

public struct BodySnapshot: Codable, Sendable, Equatable {
    public let vo2Max: Int?
    public let vo2MaxTime: Date?
    public let bodyWeightKg: Double?
    public let bmi: Double?
    public let weightTime: Date?
    public let heartRateZones: HeartRateZones?

    public init(
        vo2Max: Int? = nil,
        vo2MaxTime: Date? = nil,
        bodyWeightKg: Double? = nil,
        bmi: Double? = nil,
        weightTime: Date? = nil,
        heartRateZones: HeartRateZones? = nil
    ) {
        self.vo2Max = vo2Max
        self.vo2MaxTime = vo2MaxTime
        self.bodyWeightKg = bodyWeightKg
        self.bmi = bmi
        self.weightTime = weightTime
        self.heartRateZones = heartRateZones
    }

    enum CodingKeys: String, CodingKey {
        case vo2Max = "vo2_max"
        case vo2MaxTime = "vo2_max_time"
        case bodyWeightKg = "body_weight_kg"
        case bmi
        case weightTime = "weight_time"
        case heartRateZones = "heart_rate_zones"
    }
}

// MARK: - Athletic Performance & Personal Bests

public struct AthleticPerformance: Codable, Sendable, Equatable {
    public let runningAbility: Double?
    public let condition: Double?
    public let fitness: Double?
    public let fatigue: Double?
    public let ranking: Double?
    public let predictedTimes: [String: Double]
    public let recordedAt: Date?

    public init(
        runningAbility: Double? = nil,
        condition: Double? = nil,
        fitness: Double? = nil,
        fatigue: Double? = nil,
        ranking: Double? = nil,
        predictedTimes: [String: Double] = [:],
        recordedAt: Date? = nil
    ) {
        self.runningAbility = runningAbility
        self.condition = condition
        self.fitness = fitness
        self.fatigue = fatigue
        self.ranking = ranking
        self.predictedTimes = predictedTimes
        self.recordedAt = recordedAt
    }

    public var runningAbilityGrade: String {
        guard let ra = runningAbility else { return "--" }
        switch ra {
        case ..<29: return "D级"
        case 29..<34: return "C级"
        case 34..<40: return "B级"
        case 40..<48: return "A级"
        case 48..<56: return "S级"
        case 56..<64: return "S+级"
        default: return "S++级"
        }
    }

    public var conditionLabel: String {
        guard let c = condition else { return "--" }
        switch c {
        case ..<(-5): return "很差"
        case (-5)..<(-1): return "较差"
        case (-1)..<1: return "正常"
        case 1..<3: return "较好"
        default: return "很好"
        }
    }

    enum CodingKeys: String, CodingKey {
        case runningAbility = "running_ability"
        case condition, fitness, fatigue, ranking
        case predictedTimes = "predicted_times"
        case recordedAt = "recorded_at"
    }
}

public struct PersonalBest: Codable, Sendable, Identifiable, Equatable {
    public var id: String { "\(activityType)_\(name)" }

    public let activityType: String
    public let name: String
    public let value: Double?
    public let startTime: Date?
    public let endTime: Date?

    public init(
        activityType: String = "running",
        name: String,
        value: Double? = nil,
        startTime: Date? = nil,
        endTime: Date? = nil
    ) {
        self.activityType = activityType
        self.name = name
        self.value = value
        self.startTime = startTime
        self.endTime = endTime
    }

    public var localizedName: String {
        switch name {
        case "bestRunDistance": return "跑步距离最长"
        case "bestRunPace": return "跑步最佳配速"
        case "bestRunPartTime1KM": return "1公里用时最短"
        case "bestRunPartTime3KM": return "3公里用时最短"
        case "bestRunPartTime5KM": return "5公里用时最短"
        case "bestRunPartTime10KM": return "10公里用时最短"
        case "bestRunPartTimeHM": return "半马用时最短"
        case "bestRunPartTimeFM": return "全马用时最短"
        default: return name
        }
    }

    public var formattedValue: String {
        guard let value else { return "--" }
        let lower = name.lowercased()
        if lower.contains("distance") {
            return HealthFormat.distanceKm(value)
        }
        if lower.contains("pace") {
            return HealthFormat.pace(value)
        }
        if lower.contains("time") {
            return HealthFormat.raceDuration(value)
        }
        return String(format: "%.1f", value)
    }

    enum CodingKeys: String, CodingKey {
        case activityType = "activity_type"
        case name, value
        case startTime = "start_time"
        case endTime = "end_time"
    }
}

// MARK: - Activity Records & High-Frequency Detail

public struct TimeSeriesPoint: Codable, Sendable, Equatable, Identifiable {
    public var id: Double { time.timeIntervalSince1970 }
    public let time: Date
    public let value: Double

    public init(time: Date, value: Double) {
        self.time = time
        self.value = value
    }
}

public struct ActivityDetail: Codable, Sendable, Equatable {
    public let activityID: String
    public let heartRateSeries: [TimeSeriesPoint]
    public let paceSeries: [TimeSeriesPoint]
    public let cadenceSeries: [TimeSeriesPoint]
    public let altitudeSeries: [TimeSeriesPoint]

    public init(
        activityID: String,
        heartRateSeries: [TimeSeriesPoint] = [],
        paceSeries: [TimeSeriesPoint] = [],
        cadenceSeries: [TimeSeriesPoint] = [],
        altitudeSeries: [TimeSeriesPoint] = []
    ) {
        self.activityID = activityID
        self.heartRateSeries = heartRateSeries
        self.paceSeries = paceSeries
        self.cadenceSeries = cadenceSeries
        self.altitudeSeries = altitudeSeries
    }

    public var isEmpty: Bool {
        heartRateSeries.isEmpty && paceSeries.isEmpty && cadenceSeries.isEmpty && altitudeSeries.isEmpty
    }
}

public struct ActivityRecord: Codable, Sendable, Identifiable, Equatable {
    public var id: String { activityID }

    public let activityID: String
    public let startTime: Date?
    public let endTime: Date?
    public let activityType: Int?
    public let activeTimeMs: Int64?
    public let distance: Double?
    public let calories: Double?
    public let ascent: Double?
    public let descent: Double?
    public let steps: Int?
    public let avgHeartRate: Double?
    public let maxHeartRate: Double?
    public let minHeartRate: Double?
    public let avgPace: Double?
    public let bestPace: Double?
    public let vo2Max: Double?
    public let recoveryTime: Int?
    public let trainingLoad: Double?
    public let loadPeak: Double?
    public let paceMap: [String: Double]
    public let paceZones: [String: Double]

    public init(
        activityID: String,
        startTime: Date? = nil,
        endTime: Date? = nil,
        activityType: Int? = nil,
        activeTimeMs: Int64? = nil,
        distance: Double? = nil,
        calories: Double? = nil,
        ascent: Double? = nil,
        descent: Double? = nil,
        steps: Int? = nil,
        avgHeartRate: Double? = nil,
        maxHeartRate: Double? = nil,
        minHeartRate: Double? = nil,
        avgPace: Double? = nil,
        bestPace: Double? = nil,
        vo2Max: Double? = nil,
        recoveryTime: Int? = nil,
        trainingLoad: Double? = nil,
        loadPeak: Double? = nil,
        paceMap: [String: Double] = [:],
        paceZones: [String: Double] = [:]
    ) {
        self.activityID = activityID
        self.startTime = startTime
        self.endTime = endTime
        self.activityType = activityType
        self.activeTimeMs = activeTimeMs
        self.distance = distance
        self.calories = calories
        self.ascent = ascent
        self.descent = descent
        self.steps = steps
        self.avgHeartRate = avgHeartRate
        self.maxHeartRate = maxHeartRate
        self.minHeartRate = minHeartRate
        self.avgPace = avgPace
        self.bestPace = bestPace
        self.vo2Max = vo2Max
        self.recoveryTime = recoveryTime
        self.trainingLoad = trainingLoad
        self.loadPeak = loadPeak
        self.paceMap = paceMap
        self.paceZones = paceZones
    }

    public var activityTypeName: String {
        guard let t = activityType else { return "运动" }
        switch t {
        case 56: return "户外跑步"
        case 57: return "室内跑步"
        case 130: return "越野跑"
        case 161: return "操场跑步"
        case 257: return "户外步行"
        case 258: return "室内骑行"
        case 259: return "户外骑行"
        case 262: return "泳池游泳"
        default: return "运动 #\(t)"
        }
    }

    public var isRunning: Bool {
        guard let t = activityType else { return false }
        return [56, 57, 130, 161].contains(t)
    }

    public var effectiveLoad: Double? {
        loadPeak ?? trainingLoad
    }

    public var localDayKey: String? {
        guard let date = startTime ?? endTime else { return nil }
        return HealthFormat.dayKey(date)
    }

    enum CodingKeys: String, CodingKey {
        case activityID = "activity_id"
        case startTime = "start_time"
        case endTime = "end_time"
        case activityType = "activity_type"
        case activeTimeMs = "active_time_ms"
        case distance, calories, ascent, descent, steps
        case avgHeartRate = "avg_heart_rate"
        case maxHeartRate = "max_heart_rate"
        case minHeartRate = "min_heart_rate"
        case avgPace = "avg_pace"
        case bestPace = "best_pace"
        case vo2Max = "vo2_max"
        case recoveryTime = "recovery_time"
        case trainingLoad = "training_load"
        case loadPeak = "load_peak"
        case paceMap = "pace_map"
        case paceZones = "pace_zones"
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.activityID = try c.decode(String.self, forKey: .activityID)
        self.startTime = try c.decodeIfPresent(Date.self, forKey: .startTime)
        self.endTime = try c.decodeIfPresent(Date.self, forKey: .endTime)
        self.activityType = try c.decodeIfPresent(Int.self, forKey: .activityType)
        self.activeTimeMs = try c.decodeIfPresent(Int64.self, forKey: .activeTimeMs)
        self.distance = try c.decodeIfPresent(Double.self, forKey: .distance)
        self.calories = try c.decodeIfPresent(Double.self, forKey: .calories)
        self.ascent = try c.decodeIfPresent(Double.self, forKey: .ascent)
        self.descent = try c.decodeIfPresent(Double.self, forKey: .descent)
        self.steps = try c.decodeIfPresent(Int.self, forKey: .steps)
        self.avgHeartRate = try c.decodeIfPresent(Double.self, forKey: .avgHeartRate)
        self.maxHeartRate = try c.decodeIfPresent(Double.self, forKey: .maxHeartRate)
        self.minHeartRate = try c.decodeIfPresent(Double.self, forKey: .minHeartRate)
        self.avgPace = try c.decodeIfPresent(Double.self, forKey: .avgPace)
        self.bestPace = try c.decodeIfPresent(Double.self, forKey: .bestPace)
        self.vo2Max = try c.decodeIfPresent(Double.self, forKey: .vo2Max)
        self.recoveryTime = try c.decodeIfPresent(Int.self, forKey: .recoveryTime)
        self.trainingLoad = try c.decodeIfPresent(Double.self, forKey: .trainingLoad)
        self.loadPeak = try c.decodeIfPresent(Double.self, forKey: .loadPeak)
        self.paceMap = try c.decodeIfPresent([String: Double].self, forKey: .paceMap) ?? [:]
        self.paceZones = try c.decodeIfPresent([String: Double].self, forKey: .paceZones) ?? [:]
    }
}

// MARK: - Sync Models

public struct SyncCursor: Codable, Sendable, Equatable {
    public let hasSynced: Bool
    public let lastSyncedAt: String?
    public let latestSleepTime: String?
    public let latestActivityTime: String?
    public let latestMetricDays: [String: String]

    public init(
        hasSynced: Bool,
        lastSyncedAt: String? = nil,
        latestSleepTime: String? = nil,
        latestActivityTime: String? = nil,
        latestMetricDays: [String: String] = [:]
    ) {
        self.hasSynced = hasSynced
        self.lastSyncedAt = lastSyncedAt
        self.latestSleepTime = latestSleepTime
        self.latestActivityTime = latestActivityTime
        self.latestMetricDays = latestMetricDays
    }

    enum CodingKeys: String, CodingKey {
        case hasSynced = "has_synced"
        case lastSyncedAt = "last_synced_at"
        case latestSleepTime = "latest_sleep_time"
        case latestActivityTime = "latest_activity_time"
        case latestMetricDays = "latest_metric_days"
    }
}

public struct SyncPayload: Codable, Sendable {
    public let syncedAt: Date
    public let syncMode: String
    public let deviceID: String
    public let lastSyncTime: Int64
    public let fullSync: Bool
    public let sourceDevice: String
    public let timezone: String
    public let sleepRecords: [SleepRecord]
    public let dailyMetrics: [DailyMetric]
    public let athleticPerformance: AthleticPerformance?
    public let bodySnapshot: BodySnapshot?
    public let personalBests: [PersonalBest]
    public let activities: [ActivityRecord]

    public init(
        syncedAt: Date,
        syncMode: String = "full",
        deviceID: String = "wearbar-macos",
        lastSyncTime: Int64 = 0,
        fullSync: Bool = false,
        sourceDevice: String = "macOS-WearBar",
        timezone: String = "Asia/Shanghai",
        sleepRecords: [SleepRecord],
        dailyMetrics: [DailyMetric],
        athleticPerformance: AthleticPerformance?,
        bodySnapshot: BodySnapshot? = nil,
        personalBests: [PersonalBest],
        activities: [ActivityRecord]
    ) {
        self.syncedAt = syncedAt
        self.syncMode = syncMode
        self.deviceID = deviceID
        self.lastSyncTime = lastSyncTime
        self.fullSync = fullSync
        self.sourceDevice = sourceDevice
        self.timezone = timezone
        self.sleepRecords = sleepRecords
        self.dailyMetrics = dailyMetrics
        self.athleticPerformance = athleticPerformance
        self.bodySnapshot = bodySnapshot
        self.personalBests = personalBests
        self.activities = activities
    }

    public var isEmpty: Bool {
        sleepRecords.isEmpty
            && dailyMetrics.isEmpty
            && athleticPerformance == nil
            && bodySnapshot == nil
            && personalBests.isEmpty
            && activities.isEmpty
    }

    enum CodingKeys: String, CodingKey {
        case syncedAt = "synced_at"
        case syncMode = "sync_mode"
        case deviceID = "device_id"
        case lastSyncTime = "last_sync_time"
        case fullSync = "full_sync"
        case sourceDevice = "source_device"
        case timezone
        case sleepRecords = "sleep_records"
        case dailyMetrics = "daily_metrics"
        case athleticPerformance = "athletic_performance"
        case bodySnapshot = "body_snapshot"
        case personalBests = "personal_bests"
        case activities
    }
}

public struct SyncResult: Codable, Sendable {
    public let ok: Bool
    public let syncedAt: String
    public let syncMode: String?
    public let skipped: Bool?
    public let newSyncTime: Int64?
    public let counts: [String: Int]
    public let appliedCounts: [String: Int]?

    enum CodingKeys: String, CodingKey {
        case ok
        case syncedAt = "synced_at"
        case syncMode = "sync_mode"
        case skipped
        case newSyncTime = "new_sync_time"
        case counts
        case appliedCounts = "applied_counts"
    }
}

public struct CloudHistoryResponse: Codable, Sendable {
    public let startDay: String
    public let endDay: String
    public let sleepRecords: [SleepRecord]
    public let dailyMetrics: [DailyMetric]
    public let activities: [ActivityRecord]

    public init(
        startDay: String,
        endDay: String,
        sleepRecords: [SleepRecord] = [],
        dailyMetrics: [DailyMetric] = [],
        activities: [ActivityRecord] = []
    ) {
        self.startDay = startDay
        self.endDay = endDay
        self.sleepRecords = sleepRecords
        self.dailyMetrics = dailyMetrics
        self.activities = activities
    }

    enum CodingKeys: String, CodingKey {
        case startDay = "start_day"
        case endDay = "end_day"
        case sleepRecords = "sleep_records"
        case dailyMetrics = "daily_metrics"
        case activities
    }
}

// MARK: - Snapshots & Analytics Dataset

public struct TodaySnapshot: Sendable, Equatable {
    public let sleepRecords: [SleepRecord]
    let sleepByDay: [String: DailySleep]
    public let restingHR: HealthMetricStats?
    public let hrv: HealthMetricStats?
    public let athleticPerformance: AthleticPerformance?
    public let bodySnapshot: BodySnapshot?
    public let trainingLoadStats: HealthMetricStats?
    public let runningAbilityStats: HealthMetricStats?
    public let trainingIndexStats: HealthMetricStats?
    public let fitnessIndexStats: HealthMetricStats?
    public let fatigueIndexStats: HealthMetricStats?
    public let bodyWeightStats: HealthMetricStats?
    public let vo2MaxStats: HealthMetricStats?
    public let bmiStats: HealthMetricStats?
    public let personalBests: [PersonalBest]
    public let activities: [ActivityRecord]
    public let fetchedAt: Date

    public init(
        sleepRecords: [SleepRecord],
        restingHR: HealthMetricStats?,
        hrv: HealthMetricStats?,
        athleticPerformance: AthleticPerformance?,
        bodySnapshot: BodySnapshot? = nil,
        trainingLoadStats: HealthMetricStats? = nil,
        runningAbilityStats: HealthMetricStats? = nil,
        trainingIndexStats: HealthMetricStats? = nil,
        fitnessIndexStats: HealthMetricStats? = nil,
        fatigueIndexStats: HealthMetricStats? = nil,
        bodyWeightStats: HealthMetricStats? = nil,
        vo2MaxStats: HealthMetricStats? = nil,
        bmiStats: HealthMetricStats? = nil,
        personalBests: [PersonalBest],
        activities: [ActivityRecord],
        fetchedAt: Date
    ) {
        self.sleepRecords = sleepRecords
        var grouped: [String: [SleepRecord]] = [:]
        for record in sleepRecords {
            if let key = record.localDayKey { grouped[key, default: []].append(record) }
        }
        self.sleepByDay = grouped.mapValues(DailySleep.init(records:))
        self.restingHR = restingHR
        self.hrv = hrv
        self.athleticPerformance = athleticPerformance
        self.bodySnapshot = bodySnapshot
        self.trainingLoadStats = trainingLoadStats
        self.runningAbilityStats = runningAbilityStats
        self.trainingIndexStats = trainingIndexStats
        self.fitnessIndexStats = fitnessIndexStats
        self.fatigueIndexStats = fatigueIndexStats
        self.bodyWeightStats = bodyWeightStats
        self.vo2MaxStats = vo2MaxStats
        self.bmiStats = bmiStats
        self.personalBests = personalBests
        self.activities = activities
        self.fetchedAt = fetchedAt
    }

    public var latestSleep: SleepRecord? { sleepRecords.last(where: \.isMainSleep) }
    public var latestRHR: DailyMetric? { restingHR?.latestDaily }
    public var latestHRV: DailyMetric? { hrv?.latestDaily }
    public var latestTrainingLoad: DailyMetric? { trainingLoadStats?.latestDaily }

    public func sleepRecord(forDay dayKey: String) -> SleepRecord? {
        sleepByDay[dayKey]?.night
    }

    public func activities(onOrBefore dayKey: String, limit: Int) -> [ActivityRecord] {
        Array(
            activities
                .filter { ($0.localDayKey ?? "9999-99-99") <= dayKey }
                .sorted { ($0.startTime ?? .distantPast) > ($1.startTime ?? .distantPast) }
                .prefix(max(0, limit))
        )
    }

    private var allDailyMetrics: [DailyMetric] {
        var combinedMetrics: [DailyMetric] = []
        for stats in [
            restingHR,
            hrv,
            trainingLoadStats,
            runningAbilityStats,
            trainingIndexStats,
            fitnessIndexStats,
            fatigueIndexStats,
            bodyWeightStats,
            vo2MaxStats,
            bmiStats
        ] {
            if let daily = stats?.daily {
                combinedMetrics.append(contentsOf: daily)
            }
        }
        return combinedMetrics
    }

    public func toSyncPayload(
        timezone: String = "Asia/Shanghai",
        deviceID: String = "wearbar-macos",
        lastSyncTime: Int64 = 0,
        fullSync: Bool = true
    ) -> SyncPayload {
        SyncPayload(
            syncedAt: fetchedAt,
            syncMode: fullSync ? "full" : "incremental",
            deviceID: deviceID,
            lastSyncTime: lastSyncTime,
            fullSync: fullSync,
            sourceDevice: Host.current().localizedName ?? "macOS-WearBar",
            timezone: timezone,
            sleepRecords: sleepRecords,
            dailyMetrics: allDailyMetrics,
            athleticPerformance: athleticPerformance,
            bodySnapshot: bodySnapshot,
            personalBests: personalBests,
            activities: activities
        )
    }

    /// Computes a deterministic SHA-256 fingerprint of health content (excluding `fetchedAt`
    /// and `athleticPerformance.recordedAt`) to skip redundant cloud syncs when nothing changed.
    public func contentFingerprint() -> String {
        let normalizedPerf = athleticPerformance.map {
            AthleticPerformance(
                runningAbility: $0.runningAbility,
                condition: $0.condition,
                fitness: $0.fitness,
                fatigue: $0.fatigue,
                ranking: $0.ranking,
                predictedTimes: $0.predictedTimes,
                recordedAt: nil
            )
        }
        let payload = SyncPayload(
            syncedAt: Date(timeIntervalSince1970: 0),
            syncMode: "fingerprint",
            sourceDevice: "",
            timezone: "",
            sleepRecords: sleepRecords.map {
                SleepRecord(
                    recordID: $0.recordID,
                    startTime: $0.startTime,
                    endTime: $0.endTime,
                    goBedTime: $0.goBedTime,
                    fallAsleepTime: $0.fallAsleepTime,
                    wakeupTime: $0.wakeupTime,
                    lightSleepMinutes: $0.lightSleepMinutes,
                    deepSleepMinutes: $0.deepSleepMinutes,
                    dreamSleepMinutes: $0.dreamSleepMinutes,
                    awakeMinutes: $0.awakeMinutes,
                    totalSleepMinutes: $0.totalSleepMinutes,
                    sleepScore: $0.sleepScore,
                    sleepEfficiencyPercent: $0.sleepEfficiencyPercent,
                    sleepLatencyMinutes: $0.sleepLatencyMinutes,
                    wakeupCount: $0.wakeupCount,
                    fragments: []
                )
            },
            dailyMetrics: allDailyMetrics.sorted {
                if $0.metricType != $1.metricType { return $0.metricType < $1.metricType }
                return $0.day < $1.day
            },
            athleticPerformance: normalizedPerf,
            bodySnapshot: bodySnapshot,
            personalBests: personalBests.sorted { $0.id < $1.id },
            activities: activities.sorted { $0.activityID < $1.activityID }
        )
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        guard let data = try? encoder.encode(payload) else {
            return ""
        }
        let digest = SHA256.hash(data: data)
        return digest.map { String(format: "%02x", $0) }.joined()
    }

    /// Builds an incremental delta payload using the server watermark cursor with safe overlap
    /// windows (48h for sleep/activities, 3 days for daily metrics) so revised records still sync.
    public func toIncrementalPayload(
        cursor: SyncCursor,
        timezone: String = "Asia/Shanghai",
        deviceID: String = "wearbar-macos",
        lastSyncTime: Int64 = 0
    ) -> SyncPayload {
        guard cursor.hasSynced else {
            return toSyncPayload(timezone: timezone, deviceID: deviceID, lastSyncTime: lastSyncTime, fullSync: true)
        }

        let sleepCutoff: Date? = Self.parseISO(cursor.latestSleepTime)?.addingTimeInterval(-48 * 3600)
        let filteredSleep = sleepRecords.filter { rec in
            guard let cutoff = sleepCutoff else { return true }
            guard let ts = rec.endTime ?? rec.startTime else { return true }
            return ts >= cutoff
        }

        let activityCutoff: Date? = Self.parseISO(cursor.latestActivityTime)?.addingTimeInterval(-48 * 3600)
        let filteredActivities = activities.filter { act in
            guard let cutoff = activityCutoff else { return true }
            guard let ts = act.endTime ?? act.startTime else { return true }
            return ts >= cutoff
        }

        let filteredMetrics = allDailyMetrics.filter { m in
            guard let maxDayStr = cursor.latestMetricDays[m.metricType],
                  let maxDate = HealthFormat.parseDayKey(maxDayStr),
                  let cutoffDate = Calendar(identifier: .gregorian).date(byAdding: .day, value: -3, to: maxDate) else {
                return true
            }
            let cutoffKey = HealthFormat.dayKey(cutoffDate)
            return m.day >= cutoffKey
        }

        return SyncPayload(
            syncedAt: fetchedAt,
            syncMode: "incremental",
            deviceID: deviceID,
            lastSyncTime: lastSyncTime,
            fullSync: false,
            sourceDevice: Host.current().localizedName ?? "macOS-WearBar",
            timezone: timezone,
            sleepRecords: filteredSleep,
            dailyMetrics: filteredMetrics,
            athleticPerformance: athleticPerformance,
            bodySnapshot: bodySnapshot,
            personalBests: personalBests,
            activities: filteredActivities
        )
    }

    private static func parseISO(_ raw: String?) -> Date? {
        guard let raw, !raw.isEmpty else { return nil }
        let withFrac = ISO8601DateFormatter()
        withFrac.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let d = withFrac.date(from: raw) { return d }
        let plain = ISO8601DateFormatter()
        plain.formatOptions = [.withInternetDateTime]
        return plain.date(from: raw)
    }
}

public struct AnalyticsDataset: Sendable, Equatable {
    public let startDate: Date
    public let endDate: Date
    public let sleepRecords: [SleepRecord]
    public let restingHR: HealthMetricStats?
    public let hrv: HealthMetricStats?
    public let trainingLoad: HealthMetricStats?
    public let runningAbility: HealthMetricStats?
    public let trainingIndex: HealthMetricStats?
    public let fitnessIndex: HealthMetricStats?
    public let fatigueIndex: HealthMetricStats?
    public let bodyWeight: HealthMetricStats?
    public let activities: [ActivityRecord]

    public var aggregatedPaceZones: [(key: String, label: String, seconds: Double, ratio: Double)] {
        var totals: [String: Double] = [:]
        for act in activities {
            for (k, v) in act.paceZones where v > 0 {
                totals[k, default: 0] += v
            }
        }
        return HealthFormat.orderedPaceZones(from: totals)
    }
}

// MARK: - Formatting Helpers

public enum HealthFormat {
    private static let dayFormatter: DateFormatter = {
        let f = DateFormatter()
        f.calendar = Calendar(identifier: .gregorian)
        f.timeZone = .current
        f.dateFormat = "yyyy-MM-dd"
        return f
    }()

    private static let shortTimeFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "HH:mm"
        f.timeZone = .current
        return f
    }()

    private static let shortDateFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "MM-dd HH:mm"
        f.timeZone = .current
        return f
    }()

    private static let shortMonthDayFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "MM/dd"
        f.timeZone = .current
        return f
    }()

    public static func dayKey(_ date: Date) -> String {
        dayFormatter.string(from: date)
    }

    public static func parseDayKey(_ key: String) -> Date? {
        dayFormatter.date(from: key)
    }

    public static func sleepDuration(_ minutes: Int?) -> String {
        guard let minutes, minutes >= 0 else { return "--" }
        let h = minutes / 60
        let m = minutes % 60
        return h > 0 ? "\(h)h \(m)m" : "\(m)m"
    }

    public static func pace(_ secPerKm: Double?) -> String {
        guard let secPerKm, secPerKm.isFinite, secPerKm > 0 else { return "--" }
        let total = Int(secPerKm.rounded())
        return String(format: "%d'%02d\"", total / 60, total % 60)
    }

    public static func distanceKm(_ meters: Double?) -> String {
        guard let meters, meters.isFinite, meters >= 0 else { return "--" }
        return String(format: "%.2f km", meters / 1000.0)
    }

    public static func activeDuration(_ ms: Int64?) -> String {
        guard let ms, ms > 0 else { return "--" }
        let totalSec = Int(ms / 1000)
        let h = totalSec / 3600
        let m = (totalSec % 3600) / 60
        let s = totalSec % 60
        if h > 0 {
            return String(format: "%d:%02d:%02d", h, m, s)
        }
        return String(format: "%d:%02d", m, s)
    }

    public static func raceDuration(_ seconds: Double?) -> String {
        guard let seconds, seconds.isFinite, seconds > 0 else { return "--" }
        let total = Int(seconds.rounded())
        let h = total / 3600
        let m = (total % 3600) / 60
        let s = total % 60
        if h > 0 {
            return String(format: "%02d:%02d:%02d", h, m, s)
        }
        return String(format: "%02d:%02d", m, s)
    }

    public static func shortTime(_ date: Date?) -> String {
        guard let date else { return "--" }
        return shortTimeFormatter.string(from: date)
    }

    public static func shortDate(_ date: Date?) -> String {
        guard let date else { return "--" }
        return shortDateFormatter.string(from: date)
    }

    public static func shortMonthDay(_ date: Date?) -> String {
        guard let date else { return "--" }
        return shortMonthDayFormatter.string(from: date)
    }

    public static func orderedPaceZones(from dict: [String: Double]) -> [(key: String, label: String, seconds: Double, ratio: Double)] {
        let defs: [(String, String)] = [
            ("maxOxygen", "高强度间歇"),
            ("anaerobic", "无氧配速"),
            ("lacticAcid", "乳酸阈配速"),
            ("marathon", "马拉松配速"),
            ("romp", "轻松跑")
        ]
        let total = max(1, dict.values.reduce(0, +))
        return defs.map { key, label in
            let sec = dict[key] ?? 0
            return (key: key, label: label, seconds: sec, ratio: sec / total)
        }
    }
}
