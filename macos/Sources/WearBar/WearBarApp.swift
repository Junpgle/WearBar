import AppKit
import SwiftUI

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    let config = AppConfig()
    lazy var store = HealthStore(config: config)
    lazy var updateStore = UpdateStore(config: config)

    func applicationDidFinishLaunching(_ notification: Notification) {
        // Keep WearBar purely in the macOS menu bar without a Dock icon.
        NSApp.setActivationPolicy(.accessory)
        // The updated app may need to present a Keychain permission dialog.
        store.start()
        updateStore.start()
    }

    func applicationDidBecomeActive(_ notification: Notification) {
        store.applicationBecameActive()
    }
}

@main
struct WearBarApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var appDelegate
    private var config: AppConfig { appDelegate.config }
    private var store: HealthStore { appDelegate.store }
    private var updateStore: UpdateStore { appDelegate.updateStore }

    var body: some Scene {
        MenuBarExtra {
            PopoverView(store: store, config: config, updateStore: updateStore)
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
            SettingsView(store: store, config: config, updateStore: updateStore)
        }
        .windowResizability(.contentSize)

        Window("华为运动健康授权", id: "auth") {
            AuthWindowView(store: store, config: config)
        }
    }
}
