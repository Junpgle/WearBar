import AppKit
import SwiftUI

struct SettingsView: View {
    @ObservedObject var store: HealthStore
    @ObservedObject var config: AppConfig
    @Environment(\.openWindow) private var openWindow

    @State private var tokenInput: String = ""
    @State private var testStatus: String?
    @State private var authMessage: String?

    var body: some View {
        TabView {
            cloudTab
                .tabItem {
                    Label("云同步 & MCP", systemImage: "icloud")
                }

            authTab
                .tabItem {
                    Label("华为授权", systemImage: "key")
                }

            displayTab
                .tabItem {
                    Label("菜单栏", systemImage: "menubar.rectangle")
                }
        }
        .padding(16)
        .frame(width: 480, height: 340)
        .onAppear {
            tokenInput = store.currentCloudToken()
        }
    }

    private var cloudTab: some View {
        Form {
            Section("阿里云后端") {
                TextField("服务地址 (HTTPS)", text: $config.cloudBaseURL, prompt: Text("https://wearbar.example.com"))
                    .onChange(of: config.cloudBaseURL) { _, _ in
                        store.updateSyncConfigState()
                    }
                SecureField("Sync Bearer Token", text: $tokenInput, prompt: Text("与服务器 WEARBAR_SYNC_TOKEN 一致"))
                HStack {
                    Button("保存 Token") {
                        do {
                            try store.saveCloudToken(tokenInput)
                            testStatus = "Token 已安全保存到 macOS 钥匙串"
                        } catch {
                            testStatus = "保存失败：\(error.localizedDescription)"
                        }
                    }
                    Button("测试连通性") {
                        Task {
                            do {
                                let ok = try await CloudSyncClient.checkHealth(baseURL: config.cloudBaseURL)
                                testStatus = ok ? "连接成功 (/health 返回 200)" : "服务返回异常状态"
                            } catch {
                                testStatus = error.localizedDescription
                            }
                        }
                    }
                    Button("立即同步") {
                        Task {
                            try? store.saveCloudToken(tokenInput)
                            await store.syncNow()
                            if case .synced = store.syncState {
                                testStatus = "云端同步成功"
                            } else if case .failed(let msg) = store.syncState {
                                testStatus = "同步失败：\(msg)"
                            }
                        }
                    }
                    .disabled(store.snapshot == nil)
                }
                if let testStatus {
                    Text(testStatus)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            Section("自动同步") {
                Toggle("刷新后自动推送至阿里云", isOn: $config.autoSyncEnabled)
                Picker("刷新间隔", selection: $config.refreshIntervalMinutes) {
                    Text("15 分钟").tag(15)
                    Text("30 分钟").tag(30)
                    Text("60 分钟").tag(60)
                    Text("120 分钟").tag(120)
                }
                .onChange(of: config.refreshIntervalMinutes) { _, _ in
                    store.rescheduleTimer()
                }
            }
        }
        .formStyle(.grouped)
    }

    private var authTab: some View {
        Form {
            Section("当前状态") {
                LabeledContent("华为会话凭证") {
                    switch store.authState {
                    case .authenticated:
                        Label("已配置", systemImage: "checkmark.circle.fill")
                            .foregroundStyle(.green)
                    case .expired401:
                        Label("已过期 (401)", systemImage: "exclamationmark.triangle.fill")
                            .foregroundStyle(.orange)
                    case .missingCredentials:
                        Label("未配置", systemImage: "xmark.circle")
                            .foregroundStyle(.secondary)
                    }
                }
                Text("华为凭证仅保存在本机 macOS 钥匙串（WearBar.HTC），绝不会上传到阿里云或写入日志。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section("操作") {
                HStack {
                    Button("打开内置浏览器授权") {
                        NSApp.activate(ignoringOtherApps: true)
                        openWindow(id: "auth")
                    }
                    .buttonStyle(.borderedProminent)

                    Button("导入 HuaweiTrainingCampMCP") {
                        if store.importLegacyCredentials() {
                            authMessage = "已成功导入钥匙串凭证并开始刷新"
                        } else {
                            authMessage = "未找到可用的 HuaweiTrainingCampMCP 凭证"
                        }
                    }

                    Button("清除凭证", role: .destructive) {
                        store.clearCredentials()
                        authMessage = "已清除本地华为凭证"
                    }
                }
                if let authMessage {
                    Text(authMessage)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            Section("安全") {
                Toggle("打开健康面板时使用触控 ID（指纹）验证", isOn: $config.requireTouchIDOnOpen)
                    .disabled(!BiometricAuth.canUseBiometrics)
                Text("应用已使用本地 Apple Development 证书签名。首次弹出钥匙串授权时点击一次“始终允许”，之后重启或重新编译都不会再反复询问密码。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
    }

    private var displayTab: some View {
        Form {
            Section("菜单栏显示") {
                Picker("展示内容", selection: $config.menuBarDisplayMode) {
                    ForEach(MenuBarDisplayMode.allCases) { mode in
                        Text(mode.label).tag(mode)
                    }
                }
                .pickerStyle(.radioGroup)
            }
        }
        .formStyle(.grouped)
    }
}
