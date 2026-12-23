import Foundation
import SwiftUI

public enum AuthState: Equatable {
    case missingCredentials
    case authenticated
    case expired401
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
    @Published public private(set) var snapshot: TodaySnapshot?
    @Published public private(set) var analyticsDataset: AnalyticsDataset?
    @Published public private(set) var isLoading = false
    @Published public private(set) var isLoadingAnalytics = false
    @Published public private(set) var isAutoReloggingIn = false
    @Published public private(set) var authState: AuthState = .missingCredentials
    @Published public private(set) var syncState: SyncState = .idle
    @Published public private(set) var lastSyncSummary: String?
    @Published public private(set) var lastError: String?
    @Published public private(set) var savedPageURL: String?

    @Published public var selectedDashboardTab: DashboardTab = .overview
    @Published public var selectedActivityForDetail: ActivityRecord?
    @Published public private(set) var activityDetails: [String: ActivityDetail] = [:]
    @Published public private(set) var loadingDetailID: String?

    public let config: AppConfig
    private var credentials: HTCAuthCredentials?
    private var cloudToken: String = ""
    private var timer: Timer?
    private var lastAutoReloginAttempt: Date?
    private var backgroundAuthRunner: BackgroundHTCAuthRunner?

    public init(config: AppConfig) {
        self.config = config
        self.cloudToken = KeychainStore.loadCloudToken()
        updateSyncConfigState()
        loadInitialCredentials()
        scheduleTimer()
    }

    public func start() {
        Task {
            if authState == .authenticated {
                await refreshAll(andSync: config.autoSyncEnabled)
            }
        }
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
        self.credentials = creds
        self.savedPageURL = creds.pageURL
        self.authState = .authenticated
        self.lastError = nil
    }

    @discardableResult
    public func importLegacyCredentials() -> Bool {
        guard let legacy = KeychainStore.importFromHuaweiTrainingCampMCP() else {
            return false
        }
        do {
            try saveCredentials(legacy)
            Task { await refreshAll(andSync: config.autoSyncEnabled) }
            return true
        } catch {
            lastError = "导入凭证失败：\(error.localizedDescription)"
            return false
        }
    }

    public func clearCredentials() {
        KeychainStore.deleteHTCCredentials()
        self.credentials = nil
        self.snapshot = nil
        self.analyticsDataset = nil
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

    private func loadInitialCredentials() {
        if let saved = KeychainStore.loadHTCCredentials() {
            self.credentials = saved
            self.savedPageURL = saved.pageURL
            self.authState = .authenticated
            return
        }
        if let legacy = KeychainStore.importFromHuaweiTrainingCampMCP() {
            self.credentials = legacy
            self.savedPageURL = legacy.pageURL
            self.authState = .authenticated
            try? KeychainStore.saveHTCCredentials(legacy)
            return
        }
        self.authState = .missingCredentials
    }

    public func refreshAll(andSync: Bool = true, allowAutoRelogin: Bool = true) async {
        guard let creds = credentials, creds.isValid else {
            authState = .missingCredentials
            return
        }
        guard !isLoading else { return }

        isLoading = true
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

            let body = BodySnapshot(
                vo2Max: vo2.0,
                vo2MaxTime: vo2.1,
                bodyWeightKg: weight.0,
                bmi: weight.1,
                weightTime: weight.2,
                heartRateZones: zones
            )

            let snap = TodaySnapshot(
                sleepRecords: sleep,
                restingHR: rhr,
                hrv: hrv,
                athleticPerformance: perf,
                bodySnapshot: body,
                trainingLoadStats: loadStats,
                runningAbilityStats: raStats,
                trainingIndexStats: tiStats,
                fitnessIndexStats: fiStats,
                fatigueIndexStats: faStats,
                bodyWeightStats: bwStats,
                personalBests: pbs,
                activities: acts,
                fetchedAt: now
            )
            self.snapshot = snap
            self.authState = .authenticated

            if self.analyticsDataset == nil {
                self.analyticsDataset = AnalyticsDataset(
                    startDate: start28,
                    endDate: end28,
                    sleepRecords: sleep,
                    restingHR: rhr,
                    hrv: hrv,
                    trainingLoad: loadStats,
                    runningAbility: raStats,
                    trainingIndex: tiStats,
                    fitnessIndex: fiStats,
                    fatigueIndex: faStats,
                    bodyWeight: bwStats,
                    activities: acts.filter { ($0.startTime ?? .distantPast) >= start28 }
                )
            }

            if andSync && config.isCloudConfigured && !cloudToken.isEmpty {
                await syncNow()
            }
        } catch HTCError.unauthorized {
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

        isLoading = false
        if shouldRetryAfterRelogin {
            await refreshAll(andSync: andSync, allowAutoRelogin: false)
        }
    }

    public func fetchAnalyticsRange(startDate: Date, endDate: Date) async {
        guard let creds = credentials, creds.isValid else {
            authState = .missingCredentials
            return
        }
        isLoadingAnalytics = true
        defer { isLoadingAnalytics = false }

        let client = HTCClient(credentials: creds)
        let tzOffset = HTCClient.localTimezoneOffset()

        async let sleepTask = client.querySleepRecords(startDate: startDate, endDate: endDate)
        async let rhrTask = client.queryRestingHeartRate(startDate: startDate, endDate: endDate, timezoneOffset: tzOffset)
        async let hrvTask = client.queryHRVStats(startDate: startDate, endDate: endDate, timezoneOffset: tzOffset)
        async let actTask = client.queryActivityRecords(startDate: startDate, endDate: endDate, limit: 100)
        async let loadTask = client.querySampleSetStats(
            dataType: HTCClient.trainingLoadDataType,
            metricType: "training_load",
            defaultFieldName: "trainingLoads",
            startDate: startDate,
            endDate: endDate,
            timezoneOffset: tzOffset
        )
        async let raTask = client.querySampleSetStats(
            dataType: HTCClient.runningAbilityDataType,
            metricType: "running_ability",
            defaultFieldName: "runningAbility",
            startDate: startDate,
            endDate: endDate,
            timezoneOffset: tzOffset
        )
        async let tiTask = client.querySampleSetStats(
            dataType: HTCClient.trainingIndexDataType,
            metricType: "training_index",
            defaultFieldName: "trainingIndex",
            startDate: startDate,
            endDate: endDate,
            timezoneOffset: tzOffset
        )
        async let fiTask = client.querySampleSetStats(
            dataType: HTCClient.fitnessIndexDataType,
            metricType: "fitness_index",
            defaultFieldName: "fitnessIndex",
            startDate: startDate,
            endDate: endDate,
            timezoneOffset: tzOffset
        )
        async let faTask = client.querySampleSetStats(
            dataType: HTCClient.fatigueIndexDataType,
            metricType: "fatigue_index",
            defaultFieldName: "fatigueIndex",
            startDate: startDate,
            endDate: endDate,
            timezoneOffset: tzOffset
        )
        async let bwTask = client.querySampleSetStats(
            dataType: HTCClient.bodyWeightDataType,
            metricType: "body_weight",
            defaultFieldName: "bodyWeight",
            startDate: startDate,
            endDate: endDate,
            timezoneOffset: tzOffset
        )

        let dataset = AnalyticsDataset(
            startDate: startDate,
            endDate: endDate,
            sleepRecords: (try? await sleepTask) ?? [],
            restingHR: try? await rhrTask,
            hrv: try? await hrvTask,
            trainingLoad: try? await loadTask,
            runningAbility: try? await raTask,
            trainingIndex: try? await tiTask,
            fitnessIndex: try? await fiTask,
            fatigueIndex: try? await faTask,
            bodyWeight: try? await bwTask,
            activities: (try? await actTask) ?? []
        )
        self.analyticsDataset = dataset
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
            return detail
        } catch HTCError.unauthorized {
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
