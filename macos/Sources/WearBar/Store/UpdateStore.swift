import Foundation
import SwiftUI

@MainActor
public final class UpdateStore: ObservableObject {
    public enum UpdateCheckState: Equatable {
        case idle
        case checking
        case upToDate(checkedAt: Date)
        case updateAvailable(AppReleaseInfo)
        case failed(String)
    }

    public nonisolated static let defaultCheckInterval: TimeInterval = 6 * 3600

    @Published public private(set) var state: UpdateCheckState = .idle

    public let currentVersion: String
    public let currentBuild: String?

    private let config: AppConfig
    private let checkInterval: TimeInterval
    private let fetcher: AppUpdateClient.DataFetcher?
    private let nowProvider: () -> Date
    private var timer: Timer?
    private var initialCheckTask: Task<Void, Never>?

    public init(
        config: AppConfig,
        currentVersion: String = AppUpdateClient.currentAppVersion(),
        currentBuild: String? = AppUpdateClient.currentAppBuild(),
        checkInterval: TimeInterval = defaultCheckInterval,
        fetcher: AppUpdateClient.DataFetcher? = nil,
        nowProvider: @escaping () -> Date = Date.init
    ) {
        self.config = config
        self.currentVersion = currentVersion
        self.currentBuild = currentBuild
        self.checkInterval = checkInterval
        self.fetcher = fetcher
        self.nowProvider = nowProvider
    }

    public var availableRelease: AppReleaseInfo? {
        if case .updateAvailable(let info) = state {
            return info
        }
        return nil
    }

    public var visibleUpdate: AppReleaseInfo? {
        guard let release = availableRelease,
              release.version != config.skippedUpdateVersion else {
            return nil
        }
        return release
    }

    public var isChecking: Bool {
        if case .checking = state {
            return true
        }
        return false
    }

    public func start() {
        rescheduleTimer()
        initialCheckTask?.cancel()
        guard config.autoCheckUpdatesEnabled else { return }

        initialCheckTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(5))
            guard !Task.isCancelled else { return }
            await self?.checkForUpdatesIfDue()
        }
    }

    public func setAutoCheckEnabled(_ enabled: Bool) {
        config.autoCheckUpdatesEnabled = enabled
        rescheduleTimer()
        if !enabled {
            initialCheckTask?.cancel()
            initialCheckTask = nil
        }
    }

    public func rescheduleTimer() {
        timer?.invalidate()
        timer = nil
        guard config.autoCheckUpdatesEnabled else { return }

        timer = Timer.scheduledTimer(withTimeInterval: checkInterval, repeats: true) { [weak self] _ in
            Task { @MainActor in
                await self?.checkForUpdatesIfDue()
            }
        }
    }

    public func checkForUpdatesIfDue() async {
        guard config.autoCheckUpdatesEnabled else { return }
        if let lastCheck = config.lastUpdateCheckAt,
           nowProvider().timeIntervalSince(lastCheck) < checkInterval {
            return
        }
        await checkForUpdates(manual: false)
    }

    public func checkForUpdates(manual: Bool) async {
        guard !isChecking else { return }

        let previousState = state
        state = .checking

        do {
            let release = try await AppUpdateClient.fetchLatestRelease(
                currentVersion: currentVersion,
                fetcher: fetcher
            )
            let now = nowProvider()
            config.lastUpdateCheckAt = now

            guard let release,
                  let latestVersion = AppVersion(release.version),
                  let localVersion = AppVersion(currentVersion),
                  latestVersion > localVersion else {
                state = .upToDate(checkedAt: now)
                return
            }

            if manual && config.skippedUpdateVersion == release.version {
                config.skippedUpdateVersion = ""
            }
            state = .updateAvailable(release)
        } catch {
            if !manual, case .updateAvailable = previousState {
                state = previousState
            } else {
                state = .failed(error.localizedDescription)
            }
        }
    }

    public func skipCurrentUpdate() {
        guard let release = availableRelease else { return }
        config.skippedUpdateVersion = release.version
    }

    public func clearSkippedUpdate() {
        config.skippedUpdateVersion = ""
    }
}
