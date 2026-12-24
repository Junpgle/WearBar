import AppKit
import SwiftUI

struct DashboardWindowView: View {
    @ObservedObject var store: HealthStore
    @ObservedObject var config: AppConfig
    @Environment(\.openWindow) private var openWindow
    @State private var isUnlocked = false
    @State private var isAuthenticating = false

    private var needsUnlock: Bool {
        config.requireTouchIDOnOpen && !isUnlocked
    }

    var body: some View {
        ZStack {
            NavigationSplitView {
            List(selection: sidebarSelection) {
                Section("健康") {
                    ForEach(DashboardTab.allCases) { tab in
                        HStack(spacing: 10) {
                            SidebarIconBadge(icon: tab.icon, color: tab.tintColor)
                            Text(tab.rawValue)
                                .font(.body)
                        }
                        .tag(tab)
                        .padding(.vertical, 2)
                    }
                }
            }
            .listStyle(.sidebar)
            .navigationSplitViewColumnWidth(min: 188, ideal: 204, max: 230)
            .safeAreaInset(edge: .bottom) {
                sidebarFooter
            }
        } detail: {
            Group {
                if store.authState != .authenticated && store.snapshot == nil {
                    unauthenticatedPlaceholder
                } else {
                    VStack(spacing: 0) {
                        if store.authState != .authenticated {
                            offlineCacheBanner
                                .transition(.move(edge: .top).combined(with: .opacity))
                        }
                        Group {
                            switch store.selectedDashboardTab {
                            case .overview:
                                DashboardOverviewTab(store: store)
                            case .analytics:
                                AnalyticsTab(store: store)
                            case .activities:
                                ActivitiesTab(store: store)
                            case .calendar:
                                CalendarTab(store: store)
                            }
                        }
                        .id(store.selectedDashboardTab)
                        .transition(.opacity.combined(with: .offset(y: 6)))
                    }
                    .animation(WearBarMotion.smooth, value: store.authState)
                    .animation(WearBarMotion.snappy, value: store.selectedDashboardTab)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(LiquidGlassAmbientBackground().ignoresSafeArea())
            .navigationTitle("")
            .toolbarBackgroundVisibility(.hidden, for: .windowToolbar)
            .toolbar {
                ToolbarItemGroup(placement: .primaryAction) {
                    syncToolbarButton

                    Button {
                        Task { await store.refreshAll(andSync: config.autoSyncEnabled) }
                    } label: {
                        if store.isLoading {
                            ProgressView()
                                .controlSize(.small)
                        } else {
                            Image(systemName: "arrow.clockwise")
                        }
                    }
                    .disabled(store.isLoading || store.authState != .authenticated)
                    .help("刷新全部数据")

                    Button {
                        NSApp.activate(ignoringOtherApps: true)
                        openWindow(id: "settings")
                    } label: {
                        Image(systemName: "gearshape")
                    }
                    .help("设置")
                }
            }
        }
            .blur(radius: needsUnlock ? 16 : 0)
            .animation(WearBarMotion.smooth, value: needsUnlock)
            .disabled(needsUnlock)

            if needsUnlock {
                touchIDLockOverlay
                    .transition(.opacity.combined(with: .scale(scale: 0.94)))
            }
        }
        .animation(WearBarMotion.smooth, value: needsUnlock)
        .frame(minWidth: 980, minHeight: 680)
        .onAppear {
            if config.requireTouchIDOnOpen && !isUnlocked {
                triggerTouchID()
            }
        }
    }

    private var touchIDLockOverlay: some View {
        VStack(spacing: 14) {
            Image(systemName: "touchid")
                .font(.system(size: 48))
                .foregroundStyle(.pink)
            Text("WearBar 健康面板已锁定")
                .font(.title3.weight(.semibold))
            Text("使用触控 ID（指纹）或系统密码以查看健康数据")
                .font(.subheadline)
                .foregroundStyle(.secondary)
            Button {
                triggerTouchID()
            } label: {
                Label("使用触控 ID 解锁", systemImage: "touchid")
            }
            .wearBarGlassButton(prominent: true)
            .disabled(isAuthenticating)
        }
        .padding(32)
        .wearBarGlassCard(cornerRadius: 28, interactive: true)
    }

    private func triggerTouchID() {
        guard !isAuthenticating else { return }
        isAuthenticating = true
        Task {
            let ok = await BiometricAuth.authenticate(reason: "解锁 WearBar 健康面板")
            await MainActor.run {
                isAuthenticating = false
                if ok { isUnlocked = true }
            }
        }
    }

    private var sidebarSelection: Binding<DashboardTab?> {
        Binding(
            get: { store.selectedDashboardTab },
            set: { newValue in
                if let newValue {
                    store.selectedDashboardTab = newValue
                }
            }
        )
    }

    private var sidebarFooter: some View {
        VStack(alignment: .leading, spacing: 4) {
            Divider()
            HStack(spacing: 6) {
                PulsingStatusDot(color: syncDotColor, isPulsing: store.syncState == .syncing)
                Text(syncSummaryText)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            if let fetched = store.snapshot?.fetchedAt {
                Text("上次刷新 \(HealthFormat.shortTime(fetched))")
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
            }
        }
        .padding(.horizontal, 14)
        .padding(.bottom, 10)
        .padding(.top, 6)
    }

    private var syncDotColor: Color {
        switch store.syncState {
        case .synced: return .green
        case .syncing: return .blue
        case .failed: return .orange
        case .notConfigured, .idle: return .secondary
        }
    }

    private var syncSummaryText: String {
        switch store.syncState {
        case .synced(let date): return "已同步 \(HealthFormat.shortTime(date))"
        case .syncing: return "正在同步云端…"
        case .failed: return "云端同步失败"
        case .notConfigured: return "未连接 CDT 云同步"
        case .idle: return "准备就绪"
        }
    }

    @ViewBuilder
    private var syncToolbarButton: some View {
        switch store.syncState {
        case .synced:
            Button {
                Task { await store.syncNow() }
            } label: {
                Label("已同步", systemImage: "icloud.fill")
            }
            .help("点击立即重新同步")
        case .syncing:
            Button {} label: {
                ProgressView().controlSize(.small)
            }
            .disabled(true)
        case .failed:
            Button {
                Task { await store.syncNow() }
            } label: {
                Label("重试同步", systemImage: "exclamationmark.icloud")
            }
            .help("云同步失败，点击重试")
        case .notConfigured, .idle:
            Button {
                NSApp.activate(ignoringOtherApps: true)
                openWindow(id: "settings")
            } label: {
                Label("配置云同步", systemImage: "icloud")
            }
            .help("前往设置配置阿里云同步")
        }
    }

    private var offlineCacheBanner: some View {
        HStack(spacing: 10) {
            Image(systemName: "clock.arrow.circlepath")
                .foregroundStyle(.orange)
            VStack(alignment: .leading, spacing: 2) {
                Text("\(store.authState.title) · 显示本地历史")
                    .font(.caption.weight(.medium))
                if case .keychainUnavailable(let message) = store.authState {
                    Text(message).font(.caption).foregroundStyle(.secondary)
                }
            }
            Spacer()
            HuaweiSessionActions(store: store, compact: true)
                .controlSize(.small)
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 8)
        .background(Color.orange.opacity(0.10))
    }

    private var unauthenticatedPlaceholder: some View {
        VStack(spacing: 14) {
            Image(systemName: "key.icloud")
                .font(.system(size: 46))
                .foregroundStyle(.pink)
            Text(store.authState.title)
                .font(.title3.weight(.semibold))
            if let detail = store.authState.detail {
                Text(detail)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: 420)
            }
            HuaweiSessionActions(store: store)
        }
        .padding(40)
    }
}

// MARK: - DashboardTab Visual Extensions

extension DashboardTab {
    var tintColor: Color {
        switch self {
        case .overview: return .pink
        case .analytics: return .indigo
        case .activities: return .orange
        case .calendar: return .teal
        }
    }
}

// MARK: - Shared Apple HIG Components

struct SidebarIconBadge: View {
    let icon: String
    let color: Color

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .fill(color.gradient)
                .frame(width: 22, height: 22)
            Image(systemName: icon)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(.white)
        }
    }
}

struct ApplePageHeader<Accessory: View>: View {
    let title: String
    let subtitle: String
    @ViewBuilder var accessory: () -> Accessory

    init(title: String, subtitle: String, @ViewBuilder accessory: @escaping () -> Accessory) {
        self.title = title
        self.subtitle = subtitle
        self.accessory = accessory
    }

    var body: some View {
        HStack(alignment: .bottom, spacing: 16) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.largeTitle.weight(.bold))
                Text(subtitle)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            accessory()
        }
    }
}

extension ApplePageHeader where Accessory == EmptyView {
    init(title: String, subtitle: String) {
        self.init(title: title, subtitle: subtitle) { EmptyView() }
    }
}

struct MetricRingBadge: View {
    let progress: Double
    let color: Color
    var lineWidth: CGFloat = 5
    var size: CGFloat = 34

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var animatedProgress: Double = 0

    var body: some View {
        let clamped = max(0, min(1, progress))
        ZStack {
            Circle()
                .stroke(color.opacity(0.18), lineWidth: lineWidth)
            Circle()
                .trim(from: 0, to: animatedProgress)
                .stroke(color.gradient, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                .rotationEffect(.degrees(-90))
        }
        .frame(width: size, height: size)
        .onAppear {
            updateProgress(clamped)
        }
        .onChange(of: clamped) { _, newValue in
            updateProgress(newValue)
        }
    }

    private func updateProgress(_ target: Double) {
        if reduceMotion {
            animatedProgress = target
        } else {
            withAnimation(WearBarMotion.gauge) {
                animatedProgress = target
            }
        }
    }
}

struct DashCard<Content: View>: View {
    let title: String
    let icon: String
    let accent: Color
    var trailing: String?
    @ViewBuilder let content: () -> Content

    @State private var isHovered = false

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 24, style: .continuous)
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 6) {
                Image(systemName: icon)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(accent)
                Text(title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.primary)
                Spacer()
                if let trailing {
                    Text(trailing)
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(accent)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .wearBarGlassPill(tint: accent.opacity(0.18))
                }
            }
            content()
            Spacer(minLength: 0)
        }
        .padding(16)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .wearBarGlassCard(cornerRadius: 24)
        .overlay(
            shape.stroke(accent.opacity(isHovered ? 0.28 : 0), lineWidth: 1)
                .allowsHitTesting(false)
        )
        .animation(WearBarMotion.snappy, value: isHovered)
        .onHover { isHovered = $0 }
    }
}
