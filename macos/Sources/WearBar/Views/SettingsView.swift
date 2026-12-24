import AppKit
import SwiftUI

struct SettingsView: View {
    @ObservedObject var store: HealthStore
    @ObservedObject var config: AppConfig
    @Environment(\.openWindow) private var openWindow

    @State private var emailInput: String = ""
    @State private var passwordInput: String = ""
    @State private var huaweiUsernameInput: String = ""
    @State private var huaweiPasswordInput: String = ""
    @State private var savedHuaweiUsername: String?
    @State private var isLoggingIn = false
    @State private var showTurnstileSheet = false
    @State private var testStatus: String?
    @State private var authMessage: String?
    @State private var launchAtLoginEnabled = false
    @State private var launchAtLoginMessage: String?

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
            if let saved = KeychainStore.loadHuaweiLogin() {
                savedHuaweiUsername = saved.username
                huaweiUsernameInput = saved.username
            } else {
                savedHuaweiUsername = nil
            }
        }
        .sheet(isPresented: $showTurnstileSheet) {
            CDTTurnstileSheet(baseURL: config.cloudBaseURL) { token in
                loginCDT(turnstileToken: token)
            }
        }
    }

    private var cloudTab: some View {
        Form {
            Section("CDT 账号登录") {
                LabeledContent("登录状态") {
                    if store.hasCloudToken {
                        Label("已登录", systemImage: "checkmark.circle.fill")
                            .foregroundStyle(.green)
                    } else {
                        Label("未登录", systemImage: "xmark.circle")
                            .foregroundStyle(.secondary)
                    }
                }
                TextField("邮箱", text: $emailInput, prompt: Text("name@example.com"))
                SecureField("密码（仅用于获取 JWT，不保存）", text: $passwordInput)
                HStack {
                    Button(isLoggingIn ? "登录中…" : "登录并获取凭证") {
                        testStatus = nil
                        showTurnstileSheet = true
                    }
                    .disabled(isLoggingIn || emailInput.isEmpty || passwordInput.isEmpty)

                    if store.hasCloudToken {
                        Button("退出登录", role: .destructive) {
                            store.clearCloudToken()
                            config.cdtUsername = ""
                            testStatus = "已退出 CDT 账号"
                        }
                    }
                }
                Text("直接复用 CDT-server 的账号体系、OAuth 2.1 与 /mcp 端点；同步后 ChatGPT 调用 query_health 即可读取健康数据。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section("同步操作") {
                HStack {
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
                            await store.syncNow(forceFull: false)
                            if case .synced = store.syncState {
                                testStatus = store.lastSyncSummary ?? "已同步到 CDT-server"
                            } else if case .failed(let msg) = store.syncState {
                                testStatus = "同步失败：\(msg)"
                            }
                        }
                    }
                    .disabled(store.snapshot == nil || !store.hasCloudToken)
                    Button("全量同步") {
                        Task {
                            await store.syncNow(forceFull: true)
                            if case .synced = store.syncState {
                                testStatus = store.lastSyncSummary ?? "已完成全量同步"
                            } else if case .failed(let msg) = store.syncState {
                                testStatus = "同步失败：\(msg)"
                            }
                        }
                    }
                    .disabled(store.snapshot == nil || !store.hasCloudToken)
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
                    passwordInput = ""
                    try? store.saveCloudToken(result.token)
                    let displayName = (result.username?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false)
                        ? result.username!.trimmingCharacters(in: .whitespacesAndNewlines)
                        : email.trimmingCharacters(in: .whitespacesAndNewlines)
                    config.cdtUsername = displayName
                    isLoggingIn = false
                    testStatus = "登录成功（\(displayName)），凭证已保存至钥匙串"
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
                    case .restoring:
                        Text(store.authState.title)
                    case .keychainUnavailable:
                        Button("重试读取钥匙串") { store.retryHuaweiSession() }
                    case .authenticated:
                        Label("已配置", systemImage: "checkmark.circle.fill")
                            .foregroundStyle(.green)
                    case .expired401:
                        Label("已过期 (401)", systemImage: "exclamationmark.triangle.fill")
                            .foregroundStyle(.orange)
                    case .missingCredentials:
                        Label("未配置", systemImage: "xmark.circle")
                            .foregroundStyle(.secondary)
                        Button("重试读取钥匙串") { store.retryHuaweiSession() }
                    }
                }
                if case .keychainUnavailable(let reason) = store.authState {
                    Text(reason)
                        .font(.caption)
                        .foregroundStyle(.orange)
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
                        do {
                            try store.clearCredentials()
                            authMessage = "已清除本地华为凭证"
                        } catch {
                            authMessage = "清除失败：\(error.localizedDescription)"
                        }
                    }
                }
                .disabled(store.authState == .restoring)
                if let authMessage {
                    Text(authMessage)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            Section("华为账号自动填充（本机钥匙串）") {
                LabeledContent("保存状态") {
                    if let savedHuaweiUsername {
                        Label("已保存（\(savedHuaweiUsername)）", systemImage: "checkmark.circle.fill")
                            .foregroundStyle(.green)
                    } else {
                        Label("未保存", systemImage: "xmark.circle")
                            .foregroundStyle(.secondary)
                    }
                }
                TextField("华为账号（手机号 / 邮箱）", text: $huaweiUsernameInput)
                SecureField("华为密码", text: $huaweiPasswordInput)
                HStack {
                    Button("保存至钥匙串") {
                        let creds = HuaweiLoginCredentials(
                            username: huaweiUsernameInput,
                            password: huaweiPasswordInput
                        )
                        do {
                            try KeychainStore.saveHuaweiLogin(creds)
                            let trimmed = huaweiUsernameInput.trimmingCharacters(in: .whitespacesAndNewlines)
                            savedHuaweiUsername = trimmed
                            huaweiUsernameInput = trimmed
                            huaweiPasswordInput = ""
                            authMessage = "已保存华为账号至本机钥匙串，打开网页授权时会自动填充"
                        } catch {
                            authMessage = "保存华为账号失败：\(error.localizedDescription)"
                        }
                    }
                    .disabled(huaweiUsernameInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || huaweiPasswordInput.isEmpty)

                    if savedHuaweiUsername != nil {
                        Button("清除已保存账号", role: .destructive) {
                            KeychainStore.deleteHuaweiLogin()
                            savedHuaweiUsername = nil
                            huaweiUsernameInput = ""
                            huaweiPasswordInput = ""
                            authMessage = "已清除本机钥匙串保存的华为账号"
                        }
                    }
                }
                Toggle("无人值守自动填充并登录（凭证过期时后台自动续期）", isOn: $config.autoReloginEnabled)
                Text("仅保存在本机 macOS 钥匙串（WearBar.HuaweiLogin），仅限 *.huawei.com 登录页自动或一键填充，绝不上传。若触发验证码或二次验证将自动停止并提示手动处理。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section("安全") {
                Toggle("打开健康面板时使用触控 ID（指纹）验证", isOn: $config.requireTouchIDOnOpen)
                    .disabled(!BiometricAuth.canUseBiometrics)
                Text("更新后，macOS 可能再次询问钥匙串访问权限。确认应用来源后允许读取，即可使用仍然有效的华为会话。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
    }

    private var displayTab: some View {
        Form {
            Section("启动") {
                Toggle("开机自动启动", isOn: $launchAtLoginEnabled)
                    .onChange(of: launchAtLoginEnabled) { _, newValue in
                        guard newValue != LaunchAtLoginManager.isEnabled else { return }
                        do {
                            try LaunchAtLoginManager.setEnabled(newValue)
                            launchAtLoginMessage = newValue ? "已开启开机自动启动" : "已关闭开机自动启动"
                        } catch {
                            launchAtLoginEnabled = LaunchAtLoginManager.isEnabled
                            launchAtLoginMessage = "设置失败：\(error.localizedDescription)"
                        }
                    }

                if LaunchAtLoginManager.requiresApproval {
                    HStack {
                        Text("请在系统设置 → 通用 → 登录项与扩展中允许 WearBar 开机启动")
                            .font(.caption)
                            .foregroundStyle(.orange)
                        Spacer()
                        Button("打开登录项设置") {
                            LaunchAtLoginManager.openLoginItemsSettings()
                        }
                    }
                } else if let launchAtLoginMessage {
                    Text(launchAtLoginMessage)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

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
        .onAppear {
            launchAtLoginEnabled = LaunchAtLoginManager.isEnabled
        }
    }
}
