import AppKit
import SwiftUI

struct SettingsView: View {
    @ObservedObject var store: HealthStore
    @ObservedObject var config: AppConfig
    @Environment(\.openWindow) private var openWindow

    @State private var emailInput: String = ""
    @State private var passwordInput: String = ""
    @State private var tokenInput: String = ""
    @State private var isLoggingIn = false
    @State private var showTurnstileSheet = false
    @State private var testStatus: String?
    @State private var authMessage: String?

    var body: some View {
        TabView {
            cloudTab
                .tabItem {
                    Label("CDT 云同步", systemImage: "icloud")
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
        .frame(width: 500, height: 420)
        .onAppear {
            tokenInput = store.currentCloudToken()
        }
        .sheet(isPresented: $showTurnstileSheet) {
            CDTTurnstileSheet(baseURL: config.cloudBaseURL) { token in
                loginCDT(turnstileToken: token)
            }
        }
    }

    private var cloudTab: some View {
        Form {
            Section("CDT-server 地址") {
                TextField("服务地址 (HTTPS)", text: $config.cloudBaseURL, prompt: Text("https://your-cdt-domain.com"))
                    .onChange(of: config.cloudBaseURL) { _, _ in
                        store.updateSyncConfigState()
                    }
                Text("直接复用 CDT-server 的账号体系、OAuth 2.1 与 /mcp 端点；同步后 ChatGPT 调用 query_health 即可读取健康数据。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section("方式一：CDT 账号登录") {
                TextField("邮箱", text: $emailInput, prompt: Text("name@example.com"))
                SecureField("密码（仅用于获取 JWT，不保存）", text: $passwordInput)
                Button(isLoggingIn ? "登录中…" : "登录并获取凭证") {
                    testStatus = nil
                    showTurnstileSheet = true
                }
                .disabled(isLoggingIn || !config.isCloudConfigured || emailInput.isEmpty || passwordInput.isEmpty)
            }

            Section("方式二：手动填写 Token（JWT 或读写 cdt_mcp_…）") {
                SecureField("Bearer Token", text: $tokenInput, prompt: Text("JWT 或带 health 权限的读写 cdt_mcp_ Token"))
                HStack {
                    Button("保存 Token") {
                        do {
                            try store.saveCloudToken(tokenInput)
                            testStatus = "凭证已安全保存到 macOS 钥匙串"
                        } catch {
                            testStatus = "保存失败：\(error.localizedDescription)"
                        }
                    }
                    Button("测试连通性") {
                        Task {
                            do {
                                let ok = try await CloudSyncClient.checkHealth(baseURL: config.cloudBaseURL)
                                testStatus = ok ? "CDT-server 连接成功" : "服务返回异常状态"
                            } catch {
                                testStatus = error.localizedDescription
                            }
                        }
                    }
                    Button("增量同步") {
                        Task {
                            try? store.saveCloudToken(tokenInput)
                            await store.syncNow(forceFull: false)
                            if case .synced = store.syncState {
                                testStatus = store.lastSyncSummary ?? "已同步到 CDT-server"
                            } else if case .failed(let msg) = store.syncState {
                                testStatus = "同步失败：\(msg)"
                            }
                        }
                    }
                    .disabled(store.snapshot == nil)
                    Button("全量同步") {
                        Task {
                            try? store.saveCloudToken(tokenInput)
                            await store.syncNow(forceFull: true)
                            if case .synced = store.syncState {
                                testStatus = store.lastSyncSummary ?? "已完成全量同步"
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
                } else if let summary = store.lastSyncSummary {
                    Text(summary)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            Section("自动同步") {
                Toggle("刷新后自动同步至 CDT-server", isOn: $config.autoSyncEnabled)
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

    private func loginCDT(turnstileToken: String? = nil) {
        isLoggingIn = true
        testStatus = nil
        let baseURL = config.cloudBaseURL
        let email = emailInput
        let password = passwordInput
        Task {
            do {
                let result = try await CloudSyncClient.loginToCDT(
                    baseURL: baseURL,
                    email: email,
                    password: password,
                    turnstileToken: turnstileToken
                )
                await MainActor.run {
                    tokenInput = result.token
                    passwordInput = ""
                    try? store.saveCloudToken(result.token)
                    isLoggingIn = false
                    testStatus = "登录成功（\(result.username ?? email)），凭证已保存至钥匙串"
                }
            } catch {
                await MainActor.run {
                    isLoggingIn = false
                    testStatus = error.localizedDescription
                }
            }
        }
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
                Text("华为凭证仅保存在本机 macOS 钥匙串（WearBar.HTC），绝不会上传到云端或写入日志。")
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
