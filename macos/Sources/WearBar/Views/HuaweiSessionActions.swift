import AppKit
import SwiftUI

struct HuaweiSessionActions: View {
    @ObservedObject var store: HealthStore
    var compact = false
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        HStack(spacing: 8) {
            switch store.authState {
            case .restoring, .authenticated:
                EmptyView()
            case .keychainUnavailable:
                Button("重试读取钥匙串") { store.retryHuaweiSession() }
                    .wearBarGlassButton(prominent: true)
                webAuthorization
                    .wearBarGlassButton()
            case .missingCredentials, .expired401:
                webAuthorization
                    .wearBarGlassButton(prominent: true)
                if !compact && store.authState == .missingCredentials {
                    Button("导入已有凭证") { _ = store.importLegacyCredentials() }
                        .wearBarGlassButton()
                }
            }
        }
    }

    private var webAuthorization: some View {
        Button("打开网页授权") {
            NSApp.activate(ignoringOtherApps: true)
            openWindow(id: "auth")
        }
    }
}
