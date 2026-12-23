import Foundation

public enum HTCError: LocalizedError {
    case unauthorized
    case httpStatus(Int, String)
    case invalidJSON
    case network(Error)

    public var errorDescription: String? {
        switch self {
        case .unauthorized:
            return "华为会话凭证已过期 (HTTP 401)，请重新授权"
        case .httpStatus(let code, let detail):
            return detail.isEmpty ? "华为接口请求失败 (HTTP \(code))" : "华为接口请求失败 (HTTP \(code)): \(detail)"
        case .invalidJSON:
            return "华为接口返回了无效的 JSON 数据"
        case .network(let err):
            return "网络错误：\(err.localizedDescription)"
        }
    }
}

/// Pure Swift client implementing the verified Huawei Training Camp (HTC) API contracts.
public final class HTCClient: Sendable {
    public static let baseURL = "https://hihealthbase-drcn.things.dbankcloud.cn/healthrunninggroup/v1"
    public static let sleepRecordDataType = "com.huawei.health.record.sleep"
    public static let sleepFragmentSubDataType = "com.huawei.continuous.sleep.fragment"
    public static let restingHRDataType = "com.huawei.instantaneous.resting_heart_rate"
    public static let vo2MaxDataType = "com.huawei.vo2max"
    public static let bodyWeightDataType = "com.huawei.instantaneous.body_weight"
    public static let runningAbilityDataType = "com.huawei.runningAbilityIndex"
    public static let trainingLoadDataType = "com.huawei.trainingLoad"
    public static let trainingIndexDataType = "com.huawei.trainingIndex"
    /// Note: Huawei's API literally spells fitness as `fintnessIndex`.
    public static let fitnessIndexDataType = "com.huawei.fintnessIndex"
    public static let fatigueIndexDataType = "com.huawei.fatigueIndex"

    public static let defaultDetailDataTypes = [
        "com.huawei.instantaneous.exercise_heart_rate",
        "com.huawei.instantaneous.speed",
        "com.huawei.instantaneous.steps.rate",
        "com.huawei.instantaneous.altitude",
        "com.huawei.recovery_heart_rate"
    ]

    private static let statsStrategy = ["MAX", "MIN", "AVG", "SUM"]

    private let credentials: HTCAuthCredentials
    private let session: URLSession

    public init(credentials: HTCAuthCredentials, session: URLSession? = nil) {
        self.credentials = credentials
        if let session {
            self.session = session
        } else {
            let config = URLSessionConfiguration.ephemeral
            config.timeoutIntervalForRequest = 30
            config.timeoutIntervalForResource = 45
            self.session = URLSession(configuration: config)
        }
    }

    // MARK: - URL Builder (fixes `+` encoding for timeZone=+0800)

    public static func makeURL(_ base: String, queryItems: [(String, String)]) -> URL {
        var components = URLComponents(string: base)!
        var allowed = CharacterSet.urlQueryAllowed
        allowed.remove(charactersIn: "+&=?#")
        let encoded = queryItems.map { key, value -> String in
            let ek = key.addingPercentEncoding(withAllowedCharacters: allowed) ?? key
            let ev = value.addingPercentEncoding(withAllowedCharacters: allowed) ?? value
            return "\(ek)=\(ev)"
        }.joined(separator: "&")
        components.percentEncodedQuery = encoded
        return components.url!
    }

    // MARK: - Sleep

    public func querySleepRecords(days: Int = 14, now: Date = Date()) async throws -> [SleepRecord] {
        let clampedDays = max(1, min(days, 366))
        let startDate = now.addingTimeInterval(-Double(clampedDays) * 86_400)
        return try await querySleepRecords(startDate: startDate, endDate: now)
    }

    public func querySleepRecords(startDate: Date, endDate: Date) async throws -> [SleepRecord] {
        let startNs = Int64(startDate.timeIntervalSince1970 * 1_000_000_000)
        let endNs = Int64(endDate.timeIntervalSince1970 * 1_000_000_000)
        let url = Self.makeURL(
            "\(Self.baseURL)/healthRecords",
            queryItems: [
                ("startTime", String(startNs)),
                ("endTime", String(endNs)),
                ("dataType", Self.sleepRecordDataType),
                ("subDataType", Self.sleepFragmentSubDataType)
            ]
        )
        let raw = try await sendGET(url: url)
        return HTCParser.parseSleepRecords(raw)
    }

    // MARK: - Resting HR & HRV

    public func queryRestingHeartRate(
        days: Int = 28,
        timezoneOffset: String = HTCClient.localTimezoneOffset(),
        now: Date = Date()
    ) async throws -> HealthMetricStats {
        let (startDate, endDate) = Self.dateRange(days: days, now: now)
        return try await queryRestingHeartRate(startDate: startDate, endDate: endDate, timezoneOffset: timezoneOffset)
    }

    /// Resting HR uses `sampleSet/periodStatistics:calculate` with INTEGER YYYYMMDD and NO fieldNames.
    public func queryRestingHeartRate(
        startDate: Date,
        endDate: Date,
        timezoneOffset: String = HTCClient.localTimezoneOffset()
    ) async throws -> HealthMetricStats {
        try await querySampleSetStats(
            dataType: Self.restingHRDataType,
            metricType: "resting_hr",
            defaultFieldName: "restBpm",
            startDate: startDate,
            endDate: endDate,
            timezoneOffset: timezoneOffset
        )
    }

    public func queryHRVStats(
        days: Int = 28,
        timezoneOffset: String = HTCClient.localTimezoneOffset(),
        now: Date = Date()
    ) async throws -> HealthMetricStats {
        let (startDate, endDate) = Self.dateRange(days: days, now: now)
        return try await queryHRVStats(startDate: startDate, endDate: endDate, timezoneOffset: timezoneOffset)
    }

    /// HRV uses `healthRecords/periodStatistics:calculate` with STRING "YYYYMMDD" and baseline fields.
    public func queryHRVStats(
        startDate: Date,
        endDate: Date,
        timezoneOffset: String = HTCClient.localTimezoneOffset()
    ) async throws -> HealthMetricStats {
        let (startStr, endStr) = Self.formatDayRange(startDate: startDate, endDate: endDate)
        let req: [String: Any] = [
            "dataType": Self.sleepRecordDataType,
            "fieldNames": ["avgHrv", "minHrvBaseline", "maxHrvBaseline"],
            "startDay": startStr,
            "endDay": endStr,
            "strategy": Self.statsStrategy,
            "groupOption": "day",
            "timeZone": timezoneOffset
        ]
        let payload: [String: Any] = ["reqs": [req], "groupReqs": [req]]
        let raw = try await sendPOST(
            url: URL(string: "\(Self.baseURL)/healthRecords/periodStatistics:calculate")!,
            body: payload
        )
        return HTCParser.parseHRVStatsWithBaseline(raw)
    }

    // MARK: - Generic SampleSet Period Statistics

    public func querySampleSetStats(
        dataType: String,
        metricType: String,
        defaultFieldName: String?,
        startDate: Date,
        endDate: Date,
        timezoneOffset: String = HTCClient.localTimezoneOffset()
    ) async throws -> HealthMetricStats {
        let (startStr, endStr) = Self.formatDayRange(startDate: startDate, endDate: endDate)
        let startInt = Int(startStr) ?? 0
        let endInt = Int(endStr) ?? 0

        let req: [String: Any] = [
            "dataType": dataType,
            "startDay": startInt,
            "endDay": endInt,
            "strategy": Self.statsStrategy,
            "groupOption": "day",
            "timeZone": timezoneOffset
        ]
        let payload: [String: Any] = ["reqs": [req], "groupReqs": [req]]
        let raw = try await sendPOST(
            url: URL(string: "\(Self.baseURL)/sampleSet/periodStatistics:calculate")!,
            body: payload
        )
        return HTCParser.parseHealthMetricStats(
            raw,
            metricType: metricType,
            defaultFieldName: defaultFieldName
        )
    }

    // MARK: - Latest Point-in-Time Endpoints

    public func queryAthleticPerformance(
        timezoneOffset: String = HTCClient.localTimezoneOffset()
    ) async throws -> AthleticPerformance? {
        let url = Self.makeURL(
            "\(Self.baseURL)/athleticPerformance/latest",
            queryItems: [("timeZone", timezoneOffset)]
        )
        let raw = try await sendGET(url: url)
        return HTCParser.parseAthleticPerformance(raw)
    }

    public func queryLatestVO2Max() async throws -> (Int?, Date?) {
        let url = Self.makeURL(
            "\(Self.baseURL)/sampleSets/latestSamplePoint",
            queryItems: [("dataType", Self.vo2MaxDataType)]
        )
        let raw = try await sendGET(url: url)
        return HTCParser.parseLatestVO2Max(raw)
    }

    public func queryLatestBodyWeight() async throws -> (weightKg: Double?, bmi: Double?, time: Date?) {
        let url = Self.makeURL(
            "\(Self.baseURL)/sampleSets/latestSamplePoint",
            queryItems: [("dataType", Self.bodyWeightDataType)]
        )
        let raw = try await sendGET(url: url)
        return HTCParser.parseLatestBodyWeight(raw)
    }

    public func queryHeartRateZones() async throws -> HeartRateZones? {
        let url = Self.makeURL(
            "\(Self.baseURL)/sampleConfigs",
            queryItems: [("type", "9002"), ("id", "900200028")]
        )
        let raw = try await sendGET(url: url)
        return HTCParser.parseHeartRateZones(raw)
    }

    public func queryPersonalBests(activityType: String = "running") async throws -> [PersonalBest] {
        let url = Self.makeURL(
            "\(Self.baseURL)/sportReports",
            queryItems: [("activityType", activityType)]
        )
        let raw = try await sendGET(url: url)
        return HTCParser.parsePersonalBests(raw, activityType: activityType)
    }

    // MARK: - Activity Records & Detail

    public func queryActivityRecords(
        lookbackDays: Int = 30,
        limit: Int = 50,
        now: Date = Date()
    ) async throws -> [ActivityRecord] {
        let clampedDays = max(1, min(lookbackDays, 730))
        let startDate = now.addingTimeInterval(-Double(clampedDays) * 86_400)
        return try await queryActivityRecords(startDate: startDate, endDate: now, limit: limit)
    }

    public func queryActivityRecords(
        startDate: Date,
        endDate: Date,
        limit: Int = 100
    ) async throws -> [ActivityRecord] {
        let startMs = Int64(startDate.timeIntervalSince1970 * 1_000)
        let endMs = Int64(endDate.timeIntervalSince1970 * 1_000)
        let payload: [String: Any] = [
            "startTime": String(startMs),
            "endTime": String(endMs),
            "limit": max(1, min(limit, 100)),
            "order": "endTimeDesc"
        ]
        let raw = try await sendPOST(
            url: URL(string: "\(Self.baseURL)/activityRecord:query")!,
            body: payload
        )
        return HTCParser.parseActivityRecords(raw)
    }

    public func queryActivityDetail(activity: ActivityRecord) async throws -> ActivityDetail {
        guard let start = activity.startTime, let end = activity.endTime else {
            return ActivityDetail(activityID: activity.activityID)
        }
        let startMs = Int64(start.timeIntervalSince1970 * 1_000)
        let endMs = Int64(end.timeIntervalSince1970 * 1_000)
        let typeStr = String(activity.activityType ?? 56)

        let payload: [String: Any] = [
            "startTime": String(startMs),
            "endTime": String(endMs),
            "activityType": typeStr,
            "detailDataType": Self.defaultDetailDataTypes,
            "highFreqDetailsPreferred": true
        ]
        let raw = try await sendPOST(
            url: URL(string: "\(Self.baseURL)/activityRecord:query")!,
            body: payload
        )
        return HTCParser.parseActivityDetail(raw, activityID: activity.activityID)
    }

    // MARK: - Date Helpers

    public static func localTimezoneOffset(for timeZone: TimeZone = .current) -> String {
        let seconds = timeZone.secondsFromGMT()
        let sign = seconds >= 0 ? "+" : "-"
        let absSeconds = abs(seconds)
        return String(format: "%@%02d%02d", sign, absSeconds / 3600, (absSeconds % 3600) / 60)
    }

    public static func dateRange(days: Int, now: Date = Date(), timeZone: TimeZone = .current) -> (Date, Date) {
        let clamped = max(1, min(days, 366))
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let start = calendar.date(byAdding: .day, value: -(clamped - 1), to: now) ?? now
        return (start, now)
    }

    public static func formatDayRange(
        startDate: Date,
        endDate: Date,
        timeZone: TimeZone = .current
    ) -> (String, String) {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let formatter = DateFormatter()
        formatter.calendar = calendar
        formatter.timeZone = timeZone
        formatter.dateFormat = "yyyyMMdd"
        return (formatter.string(from: startDate), formatter.string(from: endDate))
    }

    public static func dayBounds(
        days: Int,
        now: Date = Date(),
        timeZone: TimeZone = .current
    ) -> (String, String) {
        let (start, end) = dateRange(days: days, now: now, timeZone: timeZone)
        return formatDayRange(startDate: start, endDate: end, timeZone: timeZone)
    }

    // MARK: - HTTP Transport

    private func makeRequest(url: URL, method: String) -> URLRequest {
        var req = URLRequest(url: url)
        req.httpMethod = method
        for (key, value) in credentials.headers {
            req.setValue(value, forHTTPHeaderField: key)
        }
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        return req
    }

    private func sendGET(url: URL) async throws -> Any {
        let request = makeRequest(url: url, method: "GET")
        return try await execute(request)
    }

    private func sendPOST(url: URL, body: [String: Any]) async throws -> Any {
        var request = makeRequest(url: url, method: "POST")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONSerialization.data(withJSONObject: body, options: [])
        return try await execute(request)
    }

    private func execute(_ request: URLRequest) async throws -> Any {
        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await session.data(for: request)
        } catch {
            throw HTCError.network(error)
        }

        guard let http = response as? HTTPURLResponse else {
            throw HTCError.invalidJSON
        }
        if http.statusCode == 401 {
            throw HTCError.unauthorized
        }
        guard (200..<400).contains(http.statusCode) else {
            let snippet = String(data: data.prefix(200), encoding: .utf8) ?? ""
            throw HTCError.httpStatus(http.statusCode, snippet)
        }

        do {
            return try JSONSerialization.jsonObject(with: data, options: [])
        } catch {
            throw HTCError.invalidJSON
        }
    }
}
