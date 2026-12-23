import AppKit
import SwiftUI

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        // Keep WearBar purely in the macOS menu bar without a Dock icon.
        NSApp.setActivationPolicy(.accessory)
    }
}

@main
struct WearBarApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var appDelegate
    @StateObject private var config: AppConfig
    @StateObject private var store: HealthStore

    init() {
        let appConfig = AppConfig()
        _config = StateObject(wrappedValue: appConfig)
        let healthStore = HealthStore(config: appConfig)
        _store = StateObject(wrappedValue: healthStore)
        healthStore.start()
    }

    var body: some Scene {
        MenuBarExtra {
            PopoverView(store: store, config: config)
        } label: {
            MenuBarLabelView(store: store, config: config)
        }
        .menuBarExtraStyle(.window)

        Window("WearBar", id: "dashboard") {
            DashboardWindowView(store: store, config: config)
        }
        .windowToolbarStyle(.unified)
        .defaultSize(width: 1160, height: 780)

        Window("WearBar 设置", id: "settings") {
            SettingsView(store: store, config: config)
        }
        .windowResizability(.contentSize)

        Window("华为运动健康授权", id: "auth") {
            AuthWindowView(store: store, config: config)
        }
    }
}
