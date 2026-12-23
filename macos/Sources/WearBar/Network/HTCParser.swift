import Foundation

/// Tolerant parsers matching the verified Huawei Training Camp (HTC) field & unit contracts.
public enum HTCParser {

    // MARK: - Sleep Records (+ Sleep Fragments)

    public static func parseSleepRecords(_ raw: Any) -> [SleepRecord] {
        let items: [[String: Any]]
        if let dict = raw as? [String: Any], let arr = dict["healthRecords"] as? [[String: Any]] {
            items = arr
        } else if let arr = raw as? [[String: Any]] {
            items = arr
        } else {
            return []
        }

        var records: [SleepRecord] = []
        for item in items {
            let values = valueMap(item["value"])
            let fragments = parseSleepFragments(item["subData"])
            let record = SleepRecord(
                recordID: item["id"] as? String,
                startTime: nsToDate(item["startTime"]),
                endTime: nsToDate(item["endTime"]),
                goBedTime: msToDate(values["go_bed_time"]),
                fallAsleepTime: msToDate(values["fall_asleep_time"]),
                wakeupTime: msToDate(values["wakeup_time"]),
                lightSleepMinutes: asInt(values["light_sleep_time"]),
                deepSleepMinutes: asInt(values["deep_sleep_time"]),
                dreamSleepMinutes: asInt(values["dream_time"]),
                awakeMinutes: asInt(values["awake_time"]),
                totalSleepMinutes: asInt(values["all_sleep_time"]),
                sleepScore: asInt(values["sleep_score"]),
                sleepEfficiencyPercent: asInt(values["sleep_efficiency"]),
                sleepLatencyMinutes: asInt(values["sleep_latency"]),
                wakeupCount: asInt(values["wakeup_count"]),
                fragments: fragments
            )
            records.append(record)
        }

        return records.sorted { ($0.startTime ?? .distantPast) < ($1.startTime ?? .distantPast) }
    }

    private static func parseSleepFragments(_ rawSubData: Any?) -> [SleepFragment] {
        guard let subData = rawSubData as? [String: Any],
              let fragContainer = subData["com.huawei.continuous.sleep.fragment"] as? [String: Any],
              let points = fragContainer["samplePoints"] as? [[String: Any]] else {
            return []
        }
        let fragments = points.compactMap { pt -> SleepFragment? in
            guard let start = nsToDate(pt["startTime"]),
                  let end = nsToDate(pt["endTime"]),
                  end > start else {
                return nil
            }
            let values = valueMap(pt["value"])
            guard let state = asInt(values["sleep_state"]) else { return nil }
            return SleepFragment(startTime: start, endTime: end, state: state)
        }
        return fragments.sorted { $0.startTime < $1.startTime }
    }

    // MARK: - Resting HR / Generic Period Statistics

    public static func parseHealthMetricStats(
        _ raw: Any,
        metricType: String,
        defaultFieldName: String? = nil
    ) -> HealthMetricStats {
        guard let dict = raw as? [String: Any] else {
            return HealthMetricStats(metricType: metricType, fieldName: defaultFieldName)
        }

        var resolvedField = defaultFieldName
        var overallAvg: Double?
        var overallMin: Double?
        var overallMax: Double?
        var overallCount: Int?

        if let results = dict["results"] as? [[String: Any]] {
            let match = results.first { entry in
                guard let target = defaultFieldName else { return true }
                return (entry["fieldName"] as? String) == target
            } ?? results.first
            if let match {
                if let sf = match["fieldName"] as? String, !sf.isEmpty {
                    resolvedField = sf
                }
                if let stats = match["statistics"] as? [String: Any] {
                    overallAvg = asDouble(stats["avg"])
                    overallMin = asDouble(stats["min"])
                    overallMax = asDouble(stats["max"])
                    overallCount = asInt(stats["count"])
                }
            }
        }

        var pending: [(String, DailyMetric)] = []
        if let groups = dict["groupResults"] as? [[String: Any]] {
            for group in groups {
                guard let entries = group["groupStatistics"] as? [[String: Any]] else { continue }
                for entry in entries {
                    if let target = resolvedField,
                       let entryField = entry["fieldName"] as? String,
                       !entryField.isEmpty,
                       entryField != target {
                        continue
                    }
                    guard let day = formatDay(entry["startDay"]) else { continue }
                    let stats = entry["statistics"] as? [String: Any]
                    let metric = DailyMetric(
                        metricType: metricType,
                        day: day,
                        fieldName: (entry["fieldName"] as? String) ?? resolvedField,
                        avg: asDouble(stats?["avg"]),
                        max: asDouble(stats?["max"]),
                        min: asDouble(stats?["min"]),
                        count: asInt(stats?["count"])
                    )
                    pending.append((day, metric))
                }
            }
        }

        pending.sort { $0.0 < $1.0 }
        var seen = Set<String>()
        var daily: [DailyMetric] = []
        for (day, metric) in pending where !seen.contains(day) {
            seen.insert(day)
            daily.append(metric)
        }

        return HealthMetricStats(
            metricType: metricType,
            fieldName: resolvedField,
            overallAvg: overallAvg,
            overallMin: overallMin,
            overallMax: overallMax,
            overallCount: overallCount,
            daily: daily
        )
    }

    /// Parses HRV stats along with optional `minHrvBaseline` and `maxHrvBaseline` per day.
    public static func parseHRVStatsWithBaseline(_ raw: Any) -> HealthMetricStats {
        let base = parseHealthMetricStats(raw, metricType: "hrv", defaultFieldName: "avgHrv")
        guard let dict = raw as? [String: Any],
              let groups = dict["groupResults"] as? [[String: Any]] else {
            return base
        }

        var baselineMinMap: [String: Double] = [:]
        var baselineMaxMap: [String: Double] = [:]

        for group in groups {
            guard let entries = group["groupStatistics"] as? [[String: Any]] else { continue }
            for entry in entries {
                guard let fieldName = entry["fieldName"] as? String,
                      let day = formatDay(entry["startDay"]),
                      let stats = entry["statistics"] as? [String: Any] else {
                    continue
                }
                if fieldName == "minHrvBaseline", let v = asDouble(stats["min"] ?? stats["avg"]) {
                    baselineMinMap[day] = v
                } else if fieldName == "maxHrvBaseline", let v = asDouble(stats["max"] ?? stats["avg"]) {
                    baselineMaxMap[day] = v
                }
            }
        }

        let mergedDaily = base.daily.map { m in
            DailyMetric(
                metricType: m.metricType,
                day: m.day,
                fieldName: m.fieldName,
                avg: m.avg,
                max: m.max,
                min: m.min,
                count: m.count,
                baselineMin: baselineMinMap[m.day],
                baselineMax: baselineMaxMap[m.day]
            )
        }

        return HealthMetricStats(
            metricType: base.metricType,
            fieldName: base.fieldName,
            overallAvg: base.overallAvg,
            overallMin: base.overallMin,
            overallMax: base.overallMax,
            overallCount: base.overallCount,
            daily: mergedDaily
        )
    }

    // MARK: - Latest Sample Points (VO2Max / Weight) & Heart Rate Zones

    public static func parseLatestVO2Max(_ raw: Any) -> (Int?, Date?) {
        guard let dict = raw as? [String: Any],
              let samplePoints = dict["samplePoints"] as? [String: Any],
              let point = samplePoints[HTCClient.vo2MaxDataType] as? [String: Any] else {
            return (nil, nil)
        }
        let values = valueMap(point["value"])
        return (asInt(values["vo2max"]), nsToDate(point["startTime"] ?? point["endTime"]))
    }

    public static func parseLatestBodyWeight(_ raw: Any) -> (weightKg: Double?, bmi: Double?, time: Date?) {
        guard let dict = raw as? [String: Any],
              let samplePoints = dict["samplePoints"] as? [String: Any],
              let point = samplePoints[HTCClient.bodyWeightDataType] as? [String: Any] else {
            return (nil, nil, nil)
        }
        let values = valueMap(point["value"])
        return (
            weightKg: asDouble(values["body_weight"]),
            bmi: asDouble(values["bmi"]),
            time: nsToDate(point["startTime"] ?? point["endTime"])
        )
    }

    public static func parseHeartRateZones(_ raw: Any) -> HeartRateZones? {
        guard let dict = raw as? [String: Any],
              let configs = dict["sampleConfigs"] as? [[String: Any]],
              let first = configs.first,
              let configString = first["configData"] as? String,
              let configData = configString.data(using: .utf8),
              let parsed = (try? JSONSerialization.jsonObject(with: configData)) as? [String: Any] else {
            return nil
        }

        let section = (parsed["mOtherHeartRateData"] as? [String: Any])
            ?? (parsed["mStandingPostureHeartRateData"] as? [String: Any])
            ?? parsed

        let warmUp = asInt(section["mWarmUpThreshold"])
        let fatBurn = asInt(section["mFatBurnThreshold"])
        let aerobic = asInt(section["mAerobicBaseThreshold"] ?? section["mAerobicThreshold"])
        let anaerobic = asInt(section["mAnaerobicBaseThreshold"] ?? section["mAnaerobicThreshold"])
        let maxHR = asInt(section["mMaxThreshold"])
        let extremeCandidates = [
            asInt(section["mAnaerobicAdvanceThreshold"]),
            asInt(section["mLacticAcidThreshold"]),
            asInt(section["mAnaerobicThreshold"])
        ].compactMap { $0 }.filter { v in
            guard let an = anaerobic else { return true }
            return v > an
        }
        let extreme = extremeCandidates.min()

        return HeartRateZones(
            warmUp: warmUp,
            fatBurn: fatBurn,
            aerobic: aerobic,
            anaerobic: anaerobic,
            extreme: extreme,
            maxHR: maxHR,
            restHR: asInt(section["mRestHeartRate"])
        )
    }

    // MARK: - Athletic Performance & Personal Bests

    public static func parseAthleticPerformance(_ raw: Any) -> AthleticPerformance? {
        guard let dict = raw as? [String: Any] else { return nil }
        var predicted: [String: Double] = [:]
        if let rawPred = dict["predictedTimes"] as? [String: Any] {
            for (k, v) in rawPred {
                if let d = asDouble(v) {
                    predicted[k] = d
                }
            }
        }
        return AthleticPerformance(
            runningAbility: asDouble(dict["runningAbility"]),
            condition: asDouble(dict["condition"]),
            fitness: asDouble(dict["fitness"]),
            fatigue: asDouble(dict["fatigue"]),
            ranking: asDouble(dict["ranking"]),
            predictedTimes: predicted,
            recordedAt: Date()
        )
    }

    public static func parsePersonalBests(_ raw: Any, activityType: String) -> [PersonalBest] {
        guard let dict = raw as? [String: Any],
              let reports = dict["sportReports"] as? [[String: Any]] else {
            return []
        }
        guard let report = reports.first(where: { ($0["activityType"] as? String) == activityType }),
              let entries = report["personalBest"] as? [[String: Any]] else {
            return []
        }

        return entries.compactMap { entry in
            guard let name = entry["name"] as? String, !name.isEmpty else { return nil }
            return PersonalBest(
                activityType: activityType,
                name: name,
                value: asDouble(entry["value"]),
                startTime: msToDate(entry["startTime"]),
                endTime: msToDate(entry["endTime"])
            )
        }
    }

    // MARK: - Activity Records & High-Frequency Detail

    public static func parseActivityRecords(_ raw: Any) -> [ActivityRecord] {
        let items: [[String: Any]]
        if let dict = raw as? [String: Any] {
            if let list = dict["activityRecord"] as? [[String: Any]] {
                items = list
            } else if let list = dict["activityRecords"] as? [[String: Any]] {
                items = list
            } else if let list = dict["records"] as? [[String: Any]] {
                items = list
            } else {
                items = []
            }
        } else if let list = raw as? [[String: Any]] {
            items = list
        } else {
            items = []
        }

        return items.compactMap { parseSingleActivity($0) }
    }

    private static func parseSingleActivity(_ raw: [String: Any]) -> ActivityRecord? {
        guard let activityID = (raw["activityId"] as? String) ?? (raw["id"] as? String),
              !activityID.isEmpty else {
            return nil
        }

        let activitySummary = raw["activitySummary"] as? [String: Any] ?? [:]
        let summaryMap = parseDataSummary(activitySummary["dataSummary"] ?? raw["dataSummary"])
        let perf = (activitySummary["performanceSummary"] as? [String: Any])
            ?? (raw["performanceSummary"] as? [String: Any])
            ?? [:]
        let paceSummary = activitySummary["paceSummary"] as? [String: Any] ?? [:]

        let hr = summaryMap["com.huawei.continuous.heart_rate.statistics"] ?? [:]
        let avgHR = findDouble(hr, ["averageHeartRate", "avgHeartRate", "average", "avg", "mean"])
        let maxHR = findDouble(hr, ["maxHeartRate", "max"])
        let minHR = findDouble(hr, ["minHeartRate", "min"])

        let dist = summaryMap["com.huawei.continuous.distance.total"] ?? [:]
        let distance = findDouble(dist, ["distance", "totalDistance", "value", "sum"])

        let speed = summaryMap["com.huawei.continuous.speed.statistics"] ?? [:]
        let avgSpeed = findDouble(speed, ["averageSpeed", "avgSpeed", "average", "avg"])
        let maxSpeed = findDouble(speed, ["maxSpeed", "max"])

        let cal = summaryMap["com.huawei.continuous.calories.burnt.total"] ?? [:]
        let calories = findDouble(cal, ["calories_total", "caloriesTotal", "totalCalories"])

        let alt = summaryMap["com.huawei.continuous.altitude.statistics"] ?? [:]
        let ascent = findDouble(alt, ["ascent_total", "ascentTotal"])
        let descent = findDouble(alt, ["descent_total", "descentTotal"])

        let stepsStat = summaryMap["com.huawei.continuous.steps.total"] ?? [:]
        let steps = findInt(stepsStat, ["steps", "stepCount", "totalSteps"])

        let authAvgPace = asDouble(paceSummary["avgPace"])
        let authBestPace = asDouble(paceSummary["bestPace"])
        let avgPace: Double? = (authAvgPace != nil && authAvgPace! > 0)
            ? authAvgPace
            : (avgSpeed != nil && avgSpeed! > 0 ? 1000.0 / avgSpeed! : nil)
        let bestPace: Double? = (authBestPace != nil && authBestPace! > 0)
            ? authBestPace
            : (maxSpeed != nil && maxSpeed! > 0 ? 1000.0 / maxSpeed! : nil)

        var paceMap: [String: Double] = [:]
        if let rawPaceMap = paceSummary["paceMap"] as? [String: Any] {
            for (k, v) in rawPaceMap {
                if let d = asDouble(v), d > 0 { paceMap[k] = d }
            }
        }

        var paceZones: [String: Double] = [:]
        if let rawZones = perf["paceZoneStatistics"] as? [String: Any] {
            for (k, v) in rawZones {
                if let d = asDouble(v), d >= 0 { paceZones[k] = d }
            }
        }

        let vo2Max = findDouble(perf, ["vo2Max", "vo2max", "VO2Max"])
        let recoveryTime = findInt(perf, ["recoveryTime", "recovery_time"])
        let trainingLoad = findDouble(perf, ["aerobicTrainingStress", "trainingLoad", "training_load"])
        let loadPeak = asDouble(perf["loadPeak"])

        return ActivityRecord(
            activityID: activityID,
            startTime: msToDate(raw["startTime"]),
            endTime: msToDate(raw["endTime"]),
            activityType: asInt(raw["activityType"] ?? raw["type"]),
            activeTimeMs: asInt64(raw["activeTime"]),
            distance: distance,
            calories: calories,
            ascent: ascent,
            descent: descent,
            steps: steps,
            avgHeartRate: avgHR,
            maxHeartRate: maxHR,
            minHeartRate: minHR,
            avgPace: avgPace,
            bestPace: bestPace,
            vo2Max: vo2Max,
            recoveryTime: recoveryTime,
            trainingLoad: trainingLoad,
            loadPeak: loadPeak,
            paceMap: paceMap,
            paceZones: paceZones
        )
    }

    public static func parseActivityDetail(_ raw: Any, activityID: String) -> ActivityDetail {
        let records: [[String: Any]]
        if let list = raw as? [[String: Any]] {
            records = list
        } else if let dict = raw as? [String: Any] {
            if let list = dict["activityRecord"] as? [[String: Any]] {
                records = list
            } else {
                records = [dict]
            }
        } else {
            return ActivityDetail(activityID: activityID)
        }

        let target = records.first {
            (($0["id"] as? String) ?? ($0["activityId"] as? String)) == activityID
        } ?? records.first

        guard let target, let collectors = target["details"] as? [[String: Any]] else {
            return ActivityDetail(activityID: activityID)
        }

        var hr: [TimeSeriesPoint] = []
        var pace: [TimeSeriesPoint] = []
        var cadence: [TimeSeriesPoint] = []
        var altitude: [TimeSeriesPoint] = []

        for collector in collectors {
            guard let points = collector["samplePoints"] as? [[String: Any]] else { continue }
            for pt in points {
                guard let dtName = pt["dataTypeName"] as? String,
                      let ts = nsToDate(pt["startTime"]) else { continue }
                let vals = valueMap(pt["value"])

                switch dtName {
                case "com.huawei.instantaneous.exercise_heart_rate":
                    if let bpm = asDouble(vals["bpm"] ?? vals.values.first), bpm > 0 {
                        hr.append(TimeSeriesPoint(time: ts, value: bpm))
                    }
                case "com.huawei.instantaneous.speed":
                    if let spd = asDouble(vals["speed"] ?? vals.values.first), spd > 0.3 {
                        let secPerKm = 1000.0 / spd
                        if secPerKm < 1800 {
                            pace.append(TimeSeriesPoint(time: ts, value: secPerKm))
                        }
                    }
                case "com.huawei.instantaneous.steps.rate":
                    if let spm = asDouble(vals["step_rate"] ?? vals.values.first), spm > 0 {
                        cadence.append(TimeSeriesPoint(time: ts, value: spm))
                    }
                case "com.huawei.instantaneous.altitude":
                    if let alt = asDouble(vals["altitude"] ?? vals.values.first) {
                        altitude.append(TimeSeriesPoint(time: ts, value: alt))
                    }
                default:
                    break
                }
            }
        }

        return ActivityDetail(
            activityID: activityID,
            heartRateSeries: downsample(hr.sorted { $0.time < $1.time }, maxPoints: 240),
            paceSeries: downsample(pace.sorted { $0.time < $1.time }, maxPoints: 240),
            cadenceSeries: downsample(cadence.sorted { $0.time < $1.time }, maxPoints: 240),
            altitudeSeries: downsample(altitude.sorted { $0.time < $1.time }, maxPoints: 240)
        )
    }

    private static func downsample(_ points: [TimeSeriesPoint], maxPoints: Int) -> [TimeSeriesPoint] {
        guard points.count > maxPoints, maxPoints > 2 else { return points }
        let strideStep = Double(points.count - 1) / Double(maxPoints - 1)
        return (0..<maxPoints).map { idx in
            let pos = min(points.count - 1, Int((Double(idx) * strideStep).rounded()))
            return points[pos]
        }
    }

    // MARK: - Low-level Conversion Helpers

    private static func valueMap(_ raw: Any?) -> [String: Any] {
        guard let list = raw as? [[String: Any]] else { return [:] }
        var map: [String: Any] = [:]
        let valueKeys = ["longValue", "integerValue", "floatValue", "doubleValue", "stringValue"]
        for entry in list {
            guard let name = entry["fieldName"] as? String else { continue }
            for key in valueKeys {
                if let val = entry[key], !(val is NSNull) {
                    map[name] = val
                    break
                }
            }
        }
        return map
    }

    private static func parseDataSummary(_ raw: Any?) -> [String: [String: Any]] {
        var result: [String: [String: Any]] = [:]
        if let dict = raw as? [String: [String: Any]] {
            for (name, item) in dict {
                result[name] = valueMap(item["value"])
            }
        } else if let list = raw as? [[String: Any]] {
            for item in list {
                if let name = item["dataTypeName"] as? String, !name.isEmpty {
                    result[name] = valueMap(item["value"])
                }
            }
        }
        return result
    }

    private static func findDouble(_ dict: [String: Any], _ keys: [String]) -> Double? {
        for key in keys {
            if let v = asDouble(dict[key]) { return v }
        }
        return nil
    }

    private static func findInt(_ dict: [String: Any], _ keys: [String]) -> Int? {
        for key in keys {
            if let v = asInt(dict[key]) { return v }
        }
        return nil
    }

    private static func isBool(_ value: Any?) -> Bool {
        guard let num = value as? NSNumber else { return false }
        return CFGetTypeID(num) == CFBooleanGetTypeID()
    }

    public static func asInt(_ value: Any?) -> Int? {
        guard let value, !isBool(value) else { return nil }
        if let i = value as? Int { return i }
        if let i64 = value as? Int64 { return Int(exactly: i64) }
        if let d = value as? Double {
            guard d.isFinite, d.rounded() == d else { return nil }
            return Int(exactly: d)
        }
        if let s = value as? String { return Int(s) }
        return nil
    }

    public static func asInt64(_ value: Any?) -> Int64? {
        guard let value, !isBool(value) else { return nil }
        if let i64 = value as? Int64 { return i64 }
        if let i = value as? Int { return Int64(i) }
        if let d = value as? Double {
            guard d.isFinite, d.rounded() == d else { return nil }
            return Int64(exactly: d)
        }
        if let s = value as? String { return Int64(s) }
        return nil
    }

    public static func asDouble(_ value: Any?) -> Double? {
        guard let value, !isBool(value) else { return nil }
        let result: Double?
        if let d = value as? Double { result = d }
        else if let i = value as? Int { result = Double(i) }
        else if let i64 = value as? Int64 { result = Double(i64) }
        else if let s = value as? String { result = Double(s) }
        else { result = nil }
        guard let r = result, r.isFinite else { return nil }
        return r
    }

    public static func msToDate(_ value: Any?) -> Date? {
        guard let ms = asInt64(value), ms > 0 else { return nil }
        return Date(timeIntervalSince1970: Double(ms) / 1_000.0)
    }

    public static func nsToDate(_ value: Any?) -> Date? {
        guard let ns = asInt64(value), ns > 0 else { return nil }
        let seconds = ns / 1_000_000_000
        let remainder = ns % 1_000_000_000
        return Date(timeIntervalSince1970: Double(seconds) + Double(remainder) / 1_000_000_000.0)
    }

    public static func formatDay(_ value: Any?) -> String? {
        guard let value, !isBool(value) else { return nil }
        let text: String
        if let i = value as? Int { text = String(i) }
        else if let s = value as? String { text = s }
        else { return nil }
        guard text.count == 8, text.allSatisfy({ $0.isASCII && $0.isNumber }) else {
            return nil
        }
        let y = text.prefix(4)
        let m = text.dropFirst(4).prefix(2)
        let d = text.suffix(2)
        return "\(y)-\(m)-\(d)"
    }
}
