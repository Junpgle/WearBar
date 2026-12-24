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

public enum GreetingHelper {
    public static func greeting(
        username: String,
        date: Date = Date(),
        calendar: Calendar = .current
    ) -> String {
        let hour = calendar.component(.hour, from: date)
        let prefix: String
        switch hour {
        case 5..<9: prefix = "早上好"
        case 9..<12: prefix = "上午好"
        case 12..<14: prefix = "中午好"
        case 14..<18: prefix = "下午好"
        case 18..<23: prefix = "晚上好"
        default: prefix = "夜深了"
        }
        let trimmed = username.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? prefix : "\(prefix)，\(trimmed)"
    }
}

public final class AppConfig: ObservableObject {
    public static let cdtBaseURL = "https://api-cdt.junpgle.dev"

    private enum Keys {
        static let autoSyncEnabled = "wearbar.autoSyncEnabled"
        static let refreshIntervalMinutes = "wearbar.refreshIntervalMinutes"
        static let menuBarDisplayMode = "wearbar.menuBarDisplayMode"
        static let authStartURL = "wearbar.authStartURL"
        static let requireTouchIDOnOpen = "wearbar.requireTouchIDOnOpen"
        static let cdtUsername = "wearbar.cdtUsername"
        static let autoReloginEnabled = "wearbar.autoReloginEnabled"
        static let huaweiSessionCleared = "wearbar.huaweiSessionCleared"
        static let autoCheckUpdatesEnabled = "wearbar.autoCheckUpdatesEnabled"
        static let skippedUpdateVersion = "wearbar.skippedUpdateVersion"
        static let lastUpdateCheckAt = "wearbar.lastUpdateCheckAt"
    }

    private let defaults: UserDefaults

    // Do not re-import an unrelated legacy session after an explicit sign-out.
    var huaweiSessionCleared: Bool {
        get { defaults.bool(forKey: Keys.huaweiSessionCleared) }
        set { defaults.set(newValue, forKey: Keys.huaweiSessionCleared) }
    }

    public var cloudBaseURL: String { Self.cdtBaseURL }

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

    @Published public var cdtUsername: String {
        didSet { defaults.set(cdtUsername, forKey: Keys.cdtUsername) }
    }

    @Published public var autoReloginEnabled: Bool {
        didSet { defaults.set(autoReloginEnabled, forKey: Keys.autoReloginEnabled) }
    }

    @Published public var autoCheckUpdatesEnabled: Bool {
        didSet { defaults.set(autoCheckUpdatesEnabled, forKey: Keys.autoCheckUpdatesEnabled) }
    }

    @Published public var skippedUpdateVersion: String {
        didSet { defaults.set(skippedUpdateVersion, forKey: Keys.skippedUpdateVersion) }
    }

    @Published public var lastUpdateCheckAt: Date? {
        didSet { defaults.set(lastUpdateCheckAt, forKey: Keys.lastUpdateCheckAt) }
    }

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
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
        self.cdtUsername = defaults.string(forKey: Keys.cdtUsername) ?? ""
        self.autoReloginEnabled = defaults.object(forKey: Keys.autoReloginEnabled) as? Bool ?? true
        self.autoCheckUpdatesEnabled = defaults.object(forKey: Keys.autoCheckUpdatesEnabled) as? Bool ?? true
        self.skippedUpdateVersion = defaults.string(forKey: Keys.skippedUpdateVersion) ?? ""
        self.lastUpdateCheckAt = defaults.object(forKey: Keys.lastUpdateCheckAt) as? Date
    }

    public var displayUsername: String {
        let cdt = cdtUsername.trimmingCharacters(in: .whitespacesAndNewlines)
        if !cdt.isEmpty { return cdt }
        let full = NSFullUserName().trimmingCharacters(in: .whitespacesAndNewlines)
        if !full.isEmpty { return full }
        return NSUserName()
    }

    public var isCloudConfigured: Bool { true }
}
