import AppKit
import SwiftUI

struct DashboardWindowView: View {
    @ObservedObject var store: HealthStore
    @ObservedObject var config: AppConfig
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        VStack(spacing: 0) {
            topBar
            Divider()

            Group {
                if store.authState != .authenticated {
                    unauthenticatedPlaceholder
                } else {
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
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color(nsColor: .windowBackgroundColor))
        }
        .frame(minWidth: 960, minHeight: 660)
    }

    private var topBar: some View {
        HStack(spacing: 16) {
            HStack(spacing: 8) {
                Image(systemName: "heart.text.square.fill")
                    .font(.title3)
                    .foregroundStyle(.orange)
                Text("WearBar")
                    .font(.headline)
            }

            Spacer()

            HStack(spacing: 4) {
                ForEach(DashboardTab.allCases) { tab in
                    Button {
                        store.selectedDashboardTab = tab
                    } label: {
                        Label(tab.rawValue, systemImage: tab.icon)
                            .font(.subheadline.weight(store.selectedDashboardTab == tab ? .semibold : .regular))
                            .padding(.horizontal, 12)
                            .padding(.vertical, 6)
                            .background(
                                store.selectedDashboardTab == tab
                                    ? Color.accentColor.opacity(0.16)
                                    : Color.clear,
                                in: RoundedRectangle(cornerRadius: 8)
                            )
                            .foregroundStyle(store.selectedDashboardTab == tab ? Color.accentColor : Color.secondary)
                    }
                    .buttonStyle(.plain)
                }
            }

            Spacer()

            HStack(spacing: 10) {
                syncPill

                Button {
                    Task { await store.refreshAll(andSync: config.autoSyncEnabled) }
                } label: {
                    if store.isLoading {
                        ProgressView().controlSize(.small)
                    } else {
                        Image(systemName: "arrow.clockwise")
                    }
                }
                .buttonStyle(.borderless)
                .disabled(store.isLoading || store.authState != .authenticated)
                .help("刷新全部数据")

                Button {
                    NSApp.activate(ignoringOtherApps: true)
                    openWindow(id: "settings")
                } label: {
                    Image(systemName: "gearshape")
                }
                .buttonStyle(.borderless)
                .help("设置")
            }
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 10)
        .background(Color(nsColor: .controlBackgroundColor))
    }

    @ViewBuilder
    private var syncPill: some View {
        switch store.syncState {
        case .synced(let date):
            Label("已同步 \(HealthFormat.shortTime(date))", systemImage: "icloud.fill")
                .font(.caption)
                .foregroundStyle(.green)
        case .syncing:
            Label("同步中…", systemImage: "arrow.triangle.2.circlepath.icloud")
                .font(.caption)
                .foregroundStyle(.blue)
        case .failed:
            Label("同步失败", systemImage: "exclamationmark.icloud")
                .font(.caption)
                .foregroundStyle(.orange)
        case .notConfigured:
            Text("仅本地")
                .font(.caption)
                .foregroundStyle(.secondary)
                .padding(.horizontal, 7)
                .padding(.vertical, 2)
                .background(.secondary.opacity(0.14), in: Capsule())
        case .idle:
            EmptyView()
        }
    }

    private var unauthenticatedPlaceholder: some View {
        VStack(spacing: 14) {
            Image(systemName: "key.icloud")
                .font(.system(size: 42))
                .foregroundStyle(.orange)
            Text(store.authState == .expired401 ? "华为登录凭证已过期 (HTTP 401)" : "尚未授权华为运动健康")
                .font(.title3.weight(.semibold))
            Text("请打开内置浏览器手动登录华为运动健康训练营，或直接导入本机已有的 HuaweiTrainingCampMCP 凭证。")
                .font(.subheadline)
                .foregroundStyle(.secondary)
            HStack(spacing: 12) {
                Button("打开网页授权") {
                    NSApp.activate(ignoringOtherApps: true)
                    openWindow(id: "auth")
                }
                .buttonStyle(.borderedProminent)
                Button("导入已有凭证") {
                    _ = store.importLegacyCredentials()
                }
                .buttonStyle(.bordered)
            }
        }
        .padding(40)
    }
}

// MARK: - Shared Card Container

struct DashCard<Content: View>: View {
    let title: String
    let icon: String
    let accent: Color
    var trailing: String?
    @ViewBuilder let content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label(title, systemImage: icon)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(accent)
                Spacer()
                if let trailing {
                    Text(trailing)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            content()
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 12))
        .overlay(
            RoundedRectangle(cornerRadius: 12)
                .stroke(Color.primary.opacity(0.06), lineWidth: 1)
        )
    }
}
