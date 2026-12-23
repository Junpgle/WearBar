import Foundation

public enum MenuBarDisplayMode: String, CaseIterable, Identifiable {
    case compact
    case sleepScore
    case rhrAndHrv

    public var id: String { rawValue }

    public var label: String {
        switch self {
        case .compact: return "精简（图标 + 睡眠分）"
        case .sleepScore: return "睡眠评分与时长"
        case .rhrAndHrv: return "静息心率 & HRV"
        }
    }
}

public final class AppConfig: ObservableObject {
    private enum Keys {
        static let cloudBaseURL = "wearbar.cloudBaseURL"
        static let autoSyncEnabled = "wearbar.autoSyncEnabled"
        static let refreshIntervalMinutes = "wearbar.refreshIntervalMinutes"
        static let menuBarDisplayMode = "wearbar.menuBarDisplayMode"
        static let authStartURL = "wearbar.authStartURL"
        static let requireTouchIDOnOpen = "wearbar.requireTouchIDOnOpen"
    }

    private let defaults: UserDefaults

    @Published public var cloudBaseURL: String {
        didSet { defaults.set(cloudBaseURL, forKey: Keys.cloudBaseURL) }
    }

    @Published public var autoSyncEnabled: Bool {
        didSet { defaults.set(autoSyncEnabled, forKey: Keys.autoSyncEnabled) }
    }

    @Published public var refreshIntervalMinutes: Int {
        didSet { defaults.set(refreshIntervalMinutes, forKey: Keys.refreshIntervalMinutes) }
    }

    @Published public var menuBarDisplayMode: MenuBarDisplayMode {
        didSet { defaults.set(menuBarDisplayMode.rawValue, forKey: Keys.menuBarDisplayMode) }
    }

    @Published public var authStartURL: String {
        didSet { defaults.set(authStartURL, forKey: Keys.authStartURL) }
    }

    @Published public var requireTouchIDOnOpen: Bool {
        didSet { defaults.set(requireTouchIDOnOpen, forKey: Keys.requireTouchIDOnOpen) }
    }

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        self.cloudBaseURL = defaults.string(forKey: Keys.cloudBaseURL) ?? ""
        self.autoSyncEnabled = defaults.object(forKey: Keys.autoSyncEnabled) as? Bool ?? true
        let savedInterval = defaults.integer(forKey: Keys.refreshIntervalMinutes)
        self.refreshIntervalMinutes = savedInterval > 0 ? savedInterval : 30
        if let rawMode = defaults.string(forKey: Keys.menuBarDisplayMode),
           let mode = MenuBarDisplayMode(rawValue: rawMode) {
            self.menuBarDisplayMode = mode
        } else {
            self.menuBarDisplayMode = .compact
        }
        self.authStartURL = defaults.string(forKey: Keys.authStartURL)
            ?? "https://health.cloud.huawei.com/TrainingCamp#/dashboard"
        self.requireTouchIDOnOpen = defaults.bool(forKey: Keys.requireTouchIDOnOpen)
    }

    public var isCloudConfigured: Bool {
        !cloudBaseURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }
}
