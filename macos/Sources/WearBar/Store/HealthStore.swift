import Foundation
import SwiftUI

public enum AuthState: Equatable {
    case restoring
    case keychainUnavailable(String)
    case missingCredentials
    case authenticated
    case expired401

    var title: String {
        switch self {
        case .restoring: return "正在恢复华为会话…"
        case .keychainUnavailable: return "未能读取华为会话"
        case .missingCredentials: return "尚未授权华为运动健康"
        case .authenticated: return "已连接华为运动健康"
        case .expired401: return "华为会话已过期 (HTTP 401)"
        }
    }

    var detail: String? {
        switch self {
        case .keychainUnavailable(let message): return message
        case .missingCredentials: return "请打开网页授权，或从本机 HuaweiTrainingCampMCP 导入已有凭证。"
        case .expired401: return "请在华为网页中完成登录或验证。"
        case .restoring, .authenticated: return nil
        }
    }
}

public enum SyncState: Equatable {
    case idle
    case notConfigured
    case syncing
    case synced(Date)
    case failed(String)
}

public enum DashboardTab: String, CaseIterable, Identifiable {
    case overview = "仪表盘"
    case analytics = "数据分析"
    case activities = "运动记录"
    case calendar = "日历"

    public var id: String { rawValue }

    public var icon: String {
        switch self {
        case .overview: return "square.grid.2x2"
        case .analytics: return "chart.xyaxis.line"
        case .activities: return "figure.run"
        case .calendar: return "calendar"
        }
    }
}

@MainActor
public final class HealthStore: ObservableObject {
    @Published public private(set) var snapshot: TodaySnapshot? {
        didSet { analyticsDataset = snapshot?.analytics(in: analyticsRange) }
    }
    @Published private(set) var analyticsNotice: String?
    @Published var analyticsPreset: AnalyticsPreset = .fourWeeks
    private(set) var analyticsRange: AnalyticsRange
    private var analyticsGeneration = 0
    private var pendingAnalyticsChanges = false
    private var refreshedQueries: [AnalyticsQuery: Date] = [:]
    @Published public private(set) var analyticsDataset: AnalyticsDataset?
    @Published public private(set) var isLoading = false
    @Published public private(set) var isLoadingAnalytics = false
    @Published public private(set) var isAutoReloggingIn = false
    @Published public private(set) var authState: AuthState = .restoring
    @Published public private(set) var syncState: SyncState = .idle
    @Published public private(set) var lastSyncSummary: String?
    @Published public private(set) var lastError: String?
    @Published public private(set) var savedPageURL: String?

    @Published public var selectedDashboardTab: DashboardTab = .overview
    @Published public var selectedOverviewDate: Date = Date()
    @Published public var selectedActivityForDetail: ActivityRecord?
    @Published public private(set) var activityDetails: [String: ActivityDetail] = [:]
    @Published public private(set) var loadingDetailID: String?
    @Published public private(set) var loadingMonthKey: String?
    @Published public private(set) var fetchedMonths: Set<String> = []

    public let config: AppConfig
    private let historyStore: LocalHistoryStore
    private var archive: PersistedHealthArchive = PersistedHealthArchive()
    private var credentials: HTCAuthCredentials?
    private var cloudToken: String = ""
    private var timer: Timer?
    private var lastAutoReloginAttempt: Date?
    private var backgroundAuthRunner: BackgroundHTCAuthRunner?
    private var retryWhenActive = false

    public init(config: AppConfig, historyStore: LocalHistoryStore = LocalHistoryStore()) {
        let (start, end) = HTCClient.dateRange(days: 28)
        self.analyticsRange = AnalyticsRange(start: start, end: end)
        self.config = config
        self.historyStore = historyStore
        self.archive = historyStore.load()
        self.snapshot = archive.toTodaySnapshot()
        self.analyticsDataset = snapshot?.analytics(in: analyticsRange)
        self.activityDetails = archive.activityDetails
        self.fetchedMonths = archive.fetchedMonths
        scheduleTimer()
    }

    public func start() {
        cloudToken = KeychainStore.loadCloudToken()
        updateSyncConfigState()
        Task { await restoreHuaweiSession(retryOnActivation: true) }
    }

    public var hasCloudToken: Bool { !cloudToken.isEmpty }
    public func currentCloudToken() -> String { cloudToken }

    public func saveCloudToken(_ token: String) throws {
        try KeychainStore.saveCloudToken(token)
        self.cloudToken = token.trimmingCharacters(in: .whitespacesAndNewlines)
        updateSyncConfigState()
    }

    public func clearCloudToken() {
        try? KeychainStore.saveCloudToken("")
        self.cloudToken = ""
        self.lastSyncSummary = nil
        updateSyncConfigState()
    }

    public func updateSyncConfigState() {
        if !config.isCloudConfigured || cloudToken.isEmpty {
            syncState = .notConfigured
        } else if case .notConfigured = syncState {
            syncState = .idle
        }
    }

    public func saveCredentials(_ creds: HTCAuthCredentials) throws {
        try KeychainStore.saveHTCCredentials(creds)
        useCredentials(creds)
    }

    private func useCredentials(_ creds: HTCAuthCredentials) {
        retryWhenActive = false
        config.huaweiSessionCleared = false
        resetAnalyticsRequests()
        self.credentials = creds
        self.savedPageURL = creds.pageURL
        self.authState = .authenticated
        self.lastError = nil
    }

    @discardableResult
    public func importLegacyCredentials() -> Bool {
        do {
            guard let legacy = try KeychainStore.importFromHuaweiTrainingCampMCP() else { return false }
            try saveCredentials(legacy)
            Task { await refreshAll(andSync: config.autoSyncEnabled) }
            return true
        } catch {
            lastError = "导入凭证失败：\(error.localizedDescription)"
            return false
        }
    }

    public func clearCredentials() throws {
        try KeychainStore.deleteHTCCredentials()
        retryWhenActive = false
        config.huaweiSessionCleared = true
        self.savedPageURL = nil
        self.credentials = nil
        self.snapshot = nil
        resetAnalyticsRequests()
        self.activityDetails = [:]
        self.selectedActivityForDetail = nil
        self.authState = .missingCredentials
        self.lastError = nil
    }

    public func rescheduleTimer() {
        scheduleTimer()
    }

    private func scheduleTimer() {
        timer?.invalidate()
        let interval = max(5, config.refreshIntervalMinutes) * 60
        timer = Timer.scheduledTimer(withTimeInterval: TimeInterval(interval), repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self, self.authState == .authenticated else { return }
                await self.refreshAll(andSync: self.config.autoSyncEnabled)
            }
        }
    }

    func retryHuaweiSession() {
        switch authState {
        case .keychainUnavailable, .missingCredentials: break
        default: return
        }
        retryWhenActive = false
        authState = .restoring
        Task { await restoreHuaweiSession() }
    }

    func applicationBecameActive() {
        // Retry a locked or unavailable Keychain once. Never re-prompt after a denial.
        if retryWhenActive { retryHuaweiSession() }
    }

    private func restoreHuaweiSession(retryOnActivation: Bool = false) async {
        guard authState == .restoring else { return }
        let allowImport = !config.huaweiSessionCleared
        do {
            // Security can wait for a user response. Keep local history usable meanwhile.
            let saved = try await Task.detached(priority: .userInitiated) {
                try KeychainStore.loadHTCCredentials()
            }.value
            guard authState == .restoring else { return }
            if let saved {
                useCredentials(saved)
            } else {
                guard allowImport else {
                    authState = .missingCredentials
                    return
                }
                let legacy = try await Task.detached(priority: .userInitiated) {
                    try KeychainStore.importFromHuaweiTrainingCampMCP()
                }.value
                // A manual login may have completed while the Keychain dialog was open.
                guard authState == .restoring else { return }
                guard let legacy else {
                    authState = .missingCredentials
                    return
                }
                try saveCredentials(legacy)
            }
            await refreshAll(andSync: config.autoSyncEnabled)
        } catch {
            guard authState == .restoring else { return }
            retryWhenActive = retryOnActivation && (error as? KeychainError)?.isTemporarilyUnavailable == true
            authState = .keychainUnavailable(error.localizedDescription)
        }
    }

    public func clearLocalHistory() {
        resetAnalyticsRequests()
        historyStore.clear()
        archive = PersistedHealthArchive()
        snapshot = nil
        activityDetails = [:]
        fetchedMonths = []
    }

    private static func synthesizeBodyDailyMetrics(body: BodySnapshot, now: Date) -> [DailyMetric] {
        var result: [DailyMetric] = []
        if let vo2 = body.vo2Max {
            let day = HealthFormat.dayKey(body.vo2MaxTime ?? now)
            result.append(
                DailyMetric(
                    metricType: "vo2_max",
                    day: day,
                    fieldName: "vo2max",
                    avg: Double(vo2),
                    max: Double(vo2),
                    min: Double(vo2),
                    count: 1
                )
            )
        }
        if let bmi = body.bmi {
            let day = HealthFormat.dayKey(body.weightTime ?? now)
            result.append(
                DailyMetric(
                    metricType: "bmi",
                    day: day,
                    fieldName: "bmi",
                    avg: bmi,
                    max: bmi,
                    min: bmi,
                    count: 1
                )
            )
        }
        return result
    }

    public func refreshAll(andSync: Bool = true, allowAutoRelogin: Bool = true) async {
        guard let creds = credentials, creds.isValid else {
            return
        }
        guard !isLoading else { return }

        isLoading = true
        defer { isLoading = false }
        lastError = nil
        var shouldRetryAfterRelogin = false

        let client = HTCClient(credentials: creds)
        let tzOffset = HTCClient.localTimezoneOffset()
        let now = Date()
        let (start28, end28) = HTCClient.dateRange(days: 28, now: now)

        do {
            async let sleepTask = client.querySleepRecords(days: 30, now: now)
            async let rhrTask = client.queryRestingHeartRate(startDate: start28, endDate: end28, timezoneOffset: tzOffset)
            async let hrvTask = client.queryHRVStats(startDate: start28, endDate: end28, timezoneOffset: tzOffset)
            async let perfTask = client.queryAthleticPerformance(timezoneOffset: tzOffset)
            async let pbTask = client.queryPersonalBests(activityType: "running")
            async let actTask = client.queryActivityRecords(lookbackDays: 90, limit: 80, now: now)
            async let vo2Task = client.queryLatestVO2Max()
            async let weightTask = client.queryLatestBodyWeight()
            async let zonesTask = client.queryHeartRateZones()
            async let loadTask = client.querySampleSetStats(
                dataType: HTCClient.trainingLoadDataType,
                metricType: "training_load",
                defaultFieldName: "trainingLoads",
                startDate: start28,
                endDate: end28,
                timezoneOffset: tzOffset
            )
            async let raTask = client.querySampleSetStats(
                dataType: HTCClient.runningAbilityDataType,
                metricType: "running_ability",
                defaultFieldName: "runningAbility",
                startDate: start28,
                endDate: end28,
                timezoneOffset: tzOffset
            )
            async let tiTask = client.querySampleSetStats(
                dataType: HTCClient.trainingIndexDataType,
                metricType: "training_index",
                defaultFieldName: "trainingIndex",
                startDate: start28,
                endDate: end28,
                timezoneOffset: tzOffset
            )
            async let fiTask = client.querySampleSetStats(
                dataType: HTCClient.fitnessIndexDataType,
                metricType: "fitness_index",
                defaultFieldName: "fitnessIndex",
                startDate: start28,
                endDate: end28,
                timezoneOffset: tzOffset
            )
            async let faTask = client.querySampleSetStats(
                dataType: HTCClient.fatigueIndexDataType,
                metricType: "fatigue_index",
                defaultFieldName: "fatigueIndex",
                startDate: start28,
                endDate: end28,
                timezoneOffset: tzOffset
            )
            async let bwTask = client.querySampleSetStats(
                dataType: HTCClient.bodyWeightDataType,
                metricType: "body_weight",
                defaultFieldName: "bodyWeight",
                startDate: start28,
                endDate: end28,
                timezoneOffset: tzOffset
            )
            async let vo2StatsTask = client.querySampleSetStats(
                dataType: HTCClient.vo2MaxDataType,
                metricType: "vo2_max",
                defaultFieldName: "vo2max",
                startDate: start28,
                endDate: end28,
                timezoneOffset: tzOffset
            )

            let sleep = try await sleepTask
            let rhr = try await rhrTask
            let hrv = try await hrvTask
            let perf = (try? await perfTask) ?? nil
            let pbs = (try? await pbTask) ?? []
            let acts = (try? await actTask) ?? []
            let vo2 = (try? await vo2Task) ?? (nil, nil)
            let weight = (try? await weightTask) ?? (nil, nil, nil)
            let zones = (try? await zonesTask) ?? nil
            let loadStats = try? await loadTask
            let raStats = try? await raTask
            let tiStats = try? await tiTask
            let fiStats = try? await fiTask
            let faStats = try? await faTask
            let bwStats = try? await bwTask
            let vo2Stats = try? await vo2StatsTask
            guard credentials == creds else { return }

            let body = BodySnapshot(
                vo2Max: vo2.0,
                vo2MaxTime: vo2.1,
                bodyWeightKg: weight.0,
                bmi: weight.1,
                weightTime: weight.2,
                heartRateZones: zones
            )

            var combinedDaily: [DailyMetric] = []
            for stats in [rhr, hrv, loadStats, raStats, tiStats, fiStats, faStats, bwStats, vo2Stats] {
                if let daily = stats?.daily {
                    combinedDaily.append(contentsOf: daily)
                }
            }
            combinedDaily.append(contentsOf: Self.synthesizeBodyDailyMetrics(body: body, now: now))

            // Reuse successful refresh requests. The activity response has a
            // separate limit, so it cannot establish full coverage.
            let recent = AnalyticsRange(start: start28, end: end28)
            let received = Set([rhr, loadStats, raStats, tiStats, fiStats, faStats, bwStats].compactMap { $0?.metricType })
            for query in AnalyticsQuery.requests(for: recent) {
                switch query.kind {
                case .metric(_, let name, _) where received.contains(name):
                    refreshedQueries[query] = now
                case .sleep, .hrv:
                    refreshedQueries[query] = now
                default: break
                }
            }

            archive.merge(
                sleepRecords: sleep,
                dailyMetrics: combinedDaily,
                activities: acts,
                athleticPerformance: perf,
                bodySnapshot: body,
                personalBests: pbs,
                fetchedAt: now
            )
            archive.fetchedMonths.insert(PersistedHealthArchive.monthKey(for: now))
            fetchedMonths = archive.fetchedMonths
            historyStore.enqueueSave(archive)
            self.snapshot = archive.toTodaySnapshot()
            self.authState = .authenticated

            if andSync && config.isCloudConfigured && !cloudToken.isEmpty {
                await syncNow()
            }
        } catch HTCError.unauthorized {
            guard credentials == creds else { return }
            let cooldownElapsed = lastAutoReloginAttempt.map { Date().timeIntervalSince($0) > 600 } ?? true
            if allowAutoRelogin,
               config.autoReloginEnabled,
               !isAutoReloggingIn,
               cooldownElapsed,
               let loginCreds = KeychainStore.loadHuaweiLogin() {
                lastAutoReloginAttempt = Date()
                isAutoReloggingIn = true
                lastError = "华为凭证已过期，正在后台自动重新登录…"
                let fallbackURL = URL(string: "https://health.cloud.huawei.com/TrainingCamp#/dashboard")!
                let startURL = URL(string: savedPageURL ?? config.authStartURL) ?? fallbackURL
                let runner = BackgroundHTCAuthRunner()
                backgroundAuthRunner = runner
                let freshCreds = await runner.attemptAutoLogin(
                    startURL: startURL,
                    credentials: loginCreds
                )
                backgroundAuthRunner = nil
                isAutoReloggingIn = false
                guard credentials == creds else { return }
                if let freshCreds, (try? saveCredentials(freshCreds)) != nil {
                    shouldRetryAfterRelogin = true
                } else {
                    self.authState = .expired401
                    self.lastError = "后台自动登录未完成（可能需要验证码或手动登录），请打开网页授权"
                }
            } else {
                self.authState = .expired401
                self.lastError = HTCError.unauthorized.errorDescription
            }
        } catch {
            self.lastError = error.localizedDescription
        }

        if shouldRetryAfterRelogin {
            isLoading = false
            await refreshAll(andSync: andSync, allowAutoRelogin: false)
        }
    }

    private func resetAnalyticsRequests() {
        analyticsGeneration += 1
        refreshedQueries.removeAll()
        pendingAnalyticsChanges = false
        analyticsNotice = nil
        isLoadingAnalytics = false
    }

    private func flushAnalyticsChanges() {
        guard pendingAnalyticsChanges else { return }
        pendingAnalyticsChanges = false
        snapshot = archive.toTodaySnapshot()
        historyStore.enqueueSave(archive)
    }

    func selectAnalyticsRange(_ range: AnalyticsRange) {
        analyticsGeneration += 1
        let changedRange = range != analyticsRange
        analyticsRange = range
        if pendingAnalyticsChanges {
            flushAnalyticsChanges()
        } else if changedRange {
            analyticsDataset = snapshot?.analytics(in: range)
        }
        if isLoadingAnalytics { isLoadingAnalytics = false }
        if analyticsNotice != nil { analyticsNotice = nil }
    }

    public func fetchAnalyticsRange(startDate: Date, endDate: Date) async {
        guard !Task.isCancelled else { return }
        let range = AnalyticsRange(start: startDate, end: endDate)
        selectAnalyticsRange(range)
        let generation = analyticsGeneration
        guard let creds = credentials, creds.isValid, authState == .authenticated else {
            analyticsNotice = "离线 · 仅显示本地记录"
            return
        }

        // Only successful requests establish coverage. A metric on a single day
        // says nothing about missing days, other metrics or failed requests.
        let cutoff = Date().addingTimeInterval(-15 * 60)
        refreshedQueries = refreshedQueries.filter { $0.value > cutoff }
        let queries = AnalyticsQuery.requests(for: range).filter { query in
            !refreshedQueries.keys.contains { $0.kind == query.kind && $0.range.contains(query.range) }
        }
        guard !queries.isEmpty else { return }
        isLoadingAnalytics = true
        let client = HTCClient(credentials: creds)
        var needsSnapshot = false
        var failed = false
        var nextUpdate = ContinuousClock.now
        await withTaskGroup(of: (AnalyticsQuery, AnalyticsQuery.Response).self) { group in
            var pending = queries.makeIterator()
            func enqueue() {
                if let query = pending.next() {
                    group.addTask { (query, await query.fetch(using: client)) }
                }
            }
            for _ in 0..<4 { enqueue() }
            for await (query, response) in group {
                guard !Task.isCancelled, generation == analyticsGeneration else {
                    group.cancelAll()
                    return
                }
                switch response {
                case .unauthorized:
                    authState = .expired401
                    failed = true
                    group.cancelAll()
                    return
                case .failed:
                    failed = true
                    enqueue()
                    continue
                case let .daily(metrics):
                    if !metrics.isEmpty {
                        archive.merge(sleepRecords: [], dailyMetrics: metrics, activities: [])
                        needsSnapshot = true
                        pendingAnalyticsChanges = true
                    }
                case let .sleep(records):
                    if !records.isEmpty {
                        archive.merge(sleepRecords: records, dailyMetrics: [], activities: [])
                        needsSnapshot = true
                        pendingAnalyticsChanges = true
                    }
                case let .activities(records):
                    if !records.isEmpty {
                        archive.merge(sleepRecords: [], dailyMetrics: [], activities: records)
                        needsSnapshot = true
                        pendingAnalyticsChanges = true
                    }
                    if records.count == 100 {
                        // A full page may be truncated. Do not cache it as complete.
                        failed = true
                        enqueue()
                        continue
                    }
                }
                refreshedQueries[query] = Date()
                enqueue()
                if needsSnapshot && ContinuousClock.now >= nextUpdate {
                    needsSnapshot = false
                    snapshot = archive.toTodaySnapshot()
                    nextUpdate = .now + .milliseconds(350)
                }
            }
        }
        guard generation == analyticsGeneration else { return }
        flushAnalyticsChanges()
        isLoadingAnalytics = false
        if failed { analyticsNotice = "更新不完整 · 仅显示已获取的记录" }
    }

    public func ensureMonthLoaded(for monthDate: Date, force: Bool = false) async {
        let cal = Calendar.current
        guard let interval = cal.dateInterval(of: .month, for: monthDate) else { return }
        let now = Date()
        let monthStart = interval.start
        guard monthStart <= now else { return }

        let monthKey = PersistedHealthArchive.monthKey(for: monthStart, calendar: cal)
        if !force && archive.fetchedMonths.contains(monthKey) {
            return
        }
        if loadingMonthKey == monthKey {
            return
        }

        let monthEnd = min(interval.end.addingTimeInterval(-1), now)
        loadingMonthKey = monthKey
        defer {
            if loadingMonthKey == monthKey {
                loadingMonthKey = nil
            }
        }

        var loadedAnySource = false
        var gotHuaweiData = false

        if let creds = credentials, creds.isValid {
            let client = HTCClient(credentials: creds)
            let tzOffset = HTCClient.localTimezoneOffset()

            async let sleepTask = client.querySleepRecords(startDate: monthStart, endDate: monthEnd)
            async let rhrTask = client.queryRestingHeartRate(startDate: monthStart, endDate: monthEnd, timezoneOffset: tzOffset)
            async let hrvTask = client.queryHRVStats(startDate: monthStart, endDate: monthEnd, timezoneOffset: tzOffset)
            async let actTask = client.queryActivityRecords(startDate: monthStart, endDate: monthEnd, limit: 100)
            async let loadTask = client.querySampleSetStats(
                dataType: HTCClient.trainingLoadDataType,
                metricType: "training_load",
                defaultFieldName: "trainingLoads",
                startDate: monthStart,
                endDate: monthEnd,
                timezoneOffset: tzOffset
            )
            async let raTask = client.querySampleSetStats(
                dataType: HTCClient.runningAbilityDataType,
                metricType: "running_ability",
                defaultFieldName: "runningAbility",
                startDate: monthStart,
                endDate: monthEnd,
                timezoneOffset: tzOffset
            )
            async let tiTask = client.querySampleSetStats(
                dataType: HTCClient.trainingIndexDataType,
                metricType: "training_index",
                defaultFieldName: "trainingIndex",
                startDate: monthStart,
                endDate: monthEnd,
                timezoneOffset: tzOffset
            )
            async let fiTask = client.querySampleSetStats(
                dataType: HTCClient.fitnessIndexDataType,
                metricType: "fitness_index",
                defaultFieldName: "fitnessIndex",
                startDate: monthStart,
                endDate: monthEnd,
                timezoneOffset: tzOffset
            )
            async let faTask = client.querySampleSetStats(
                dataType: HTCClient.fatigueIndexDataType,
                metricType: "fatigue_index",
                defaultFieldName: "fatigueIndex",
                startDate: monthStart,
                endDate: monthEnd,
                timezoneOffset: tzOffset
            )
            async let bwTask = client.querySampleSetStats(
                dataType: HTCClient.bodyWeightDataType,
                metricType: "body_weight",
                defaultFieldName: "bodyWeight",
                startDate: monthStart,
                endDate: monthEnd,
                timezoneOffset: tzOffset
            )
            async let vo2Task = client.querySampleSetStats(
                dataType: HTCClient.vo2MaxDataType,
                metricType: "vo2_max",
                defaultFieldName: "vo2max",
                startDate: monthStart,
                endDate: monthEnd,
                timezoneOffset: tzOffset
            )

            do {
                let sleep = try await sleepTask
                let rhr = try await rhrTask
                let hrv = try await hrvTask
                let acts = (try? await actTask) ?? []
                let loadStats = try? await loadTask
                let raStats = try? await raTask
                let tiStats = try? await tiTask
                let fiStats = try? await fiTask
                let faStats = try? await faTask
                let bwStats = try? await bwTask
                let vo2Stats = try? await vo2Task

                var combinedDaily: [DailyMetric] = []
                for stats in [rhr, hrv, loadStats, raStats, tiStats, fiStats, faStats, bwStats, vo2Stats] {
                    if let daily = stats?.daily {
                        combinedDaily.append(contentsOf: daily)
                    }
                }
                archive.merge(
                    sleepRecords: sleep,
                    dailyMetrics: combinedDaily,
                    activities: acts,
                    fetchedAt: Date()
                )
                loadedAnySource = true
                gotHuaweiData = !sleep.isEmpty || !combinedDaily.isEmpty || !acts.isEmpty
            } catch HTCError.unauthorized {
                if credentials == creds { authState = .expired401 }
            } catch {
                // Fall back to cloud history below if configured
            }
        }

        if (!loadedAnySource || !gotHuaweiData) && config.isCloudConfigured && !cloudToken.isEmpty {
            let startDay = HealthFormat.dayKey(monthStart)
            let endDay = HealthFormat.dayKey(monthEnd)
            if let cloudHistory = try? await CloudSyncClient.fetchHistory(
                startDay: startDay,
                endDay: endDay,
                baseURL: config.cloudBaseURL,
                token: cloudToken
            ) {
                archive.merge(
                    sleepRecords: cloudHistory.sleepRecords,
                    dailyMetrics: cloudHistory.dailyMetrics,
                    activities: cloudHistory.activities,
                    fetchedAt: Date()
                )
                loadedAnySource = true
            }
        }

        if loadedAnySource {
            archive.fetchedMonths.insert(monthKey)
            fetchedMonths = archive.fetchedMonths
            historyStore.enqueueSave(archive)
            self.snapshot = archive.toTodaySnapshot()
        }
    }

    public func loadActivityDetail(for activity: ActivityRecord) async -> ActivityDetail? {
        if let cached = activityDetails[activity.activityID] {
            return cached
        }
        guard let creds = credentials, creds.isValid else { return nil }
        loadingDetailID = activity.activityID
        defer {
            if loadingDetailID == activity.activityID {
                loadingDetailID = nil
            }
        }

        let client = HTCClient(credentials: creds)
        do {
            let detail = try await client.queryActivityDetail(activity: activity)
            activityDetails[activity.activityID] = detail
            archive.mergeActivityDetail(detail)
            historyStore.enqueueSave(archive)
            return detail
        } catch HTCError.unauthorized {
            guard credentials == creds else { return nil }
            authState = .expired401
            lastError = HTCError.unauthorized.errorDescription
            return nil
        } catch {
            lastError = error.localizedDescription
            return nil
        }
    }

    private func fingerprintDefaultsKey() -> String {
        let normalized = CloudSyncClient.normalizeBaseURL(config.cloudBaseURL)?.absoluteString ?? config.cloudBaseURL
        return "wearbar.lastSyncedFingerprint.\(normalized)"
    }

    private func syncTimeDefaultsKey() -> String {
        let normalized = CloudSyncClient.normalizeBaseURL(config.cloudBaseURL)?.absoluteString ?? config.cloudBaseURL
        return "wearbar.lastSyncTimeMs.\(normalized)"
    }

    public func syncNow(forceFull: Bool = false) async {
        guard let snapshot else {
            syncState = .failed("暂无本地数据可同步")
            return
        }
        guard config.isCloudConfigured else {
            syncState = .notConfigured
            return
        }
        guard !cloudToken.isEmpty else {
            syncState = .failed("请先登录 CDT 账号")
            return
        }

        let fpKey = fingerprintDefaultsKey()
        let timeKey = syncTimeDefaultsKey()
        let savedLastSyncTime = Int64(UserDefaults.standard.object(forKey: timeKey) as? Int64 ?? Int64(UserDefaults.standard.integer(forKey: timeKey)))
        let fingerprint = snapshot.contentFingerprint()
        if !forceFull && savedLastSyncTime > 0 && !fingerprint.isEmpty && UserDefaults.standard.string(forKey: fpKey) == fingerprint {
            syncState = .synced(Date())
            lastSyncSummary = "数据无变化，已跳过上传"
            return
        }

        syncState = .syncing
        let tzName = TimeZone.current.identifier
        let payload: SyncPayload
        if forceFull {
            payload = snapshot.toSyncPayload(
                timezone: tzName,
                deviceID: "wearbar-macos",
                lastSyncTime: 0,
                fullSync: true
            )
        } else if let cursor = try? await CloudSyncClient.fetchCursor(
            baseURL: config.cloudBaseURL,
            token: cloudToken
        ), cursor.hasSynced {
            payload = snapshot.toIncrementalPayload(
                cursor: cursor,
                timezone: tzName,
                deviceID: "wearbar-macos",
                lastSyncTime: savedLastSyncTime
            )
        } else {
            payload = snapshot.toSyncPayload(
                timezone: tzName,
                deviceID: "wearbar-macos",
                lastSyncTime: savedLastSyncTime,
                fullSync: savedLastSyncTime == 0
            )
        }

        do {
            let result = try await CloudSyncClient.pushSync(
                payload: payload,
                baseURL: config.cloudBaseURL,
                token: cloudToken
            )
            if !fingerprint.isEmpty {
                UserDefaults.standard.set(fingerprint, forKey: fpKey)
            }
            if let newTime = result.newSyncTime, newTime > 0 {
                UserDefaults.standard.set(newTime, forKey: timeKey)
            }
            let appliedTotal = (result.appliedCounts ?? result.counts).values.reduce(0, +)
            let modeLabel = (result.syncMode ?? payload.syncMode) == "incremental" ? "增量同步" : "全量同步"
            if result.skipped == true || (appliedTotal == 0 && !forceFull) {
                lastSyncSummary = "云端已是最新，无版本变更"
            } else {
                lastSyncSummary = "\(modeLabel) · \(appliedTotal) 项变更"
            }
            syncState = .synced(Date())
        } catch {
            syncState = .failed(error.localizedDescription)
        }
    }
}
