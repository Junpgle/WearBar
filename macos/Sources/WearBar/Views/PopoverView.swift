import AppKit
import SwiftUI

struct PopoverView: View {
    @ObservedObject var store: HealthStore
    @ObservedObject var config: AppConfig
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        VStack(alignment: .leading, spacing: 11) {
            headerSection

            if store.authState != .authenticated {
                authBanner
            }

            if let error = store.lastError, store.authState == .authenticated {
                HStack(spacing: 6) {
                    Image(systemName: "exclamationmark.circle.fill")
                        .foregroundStyle(.orange)
                    Text(error)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                }
                .padding(8)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(.orange.opacity(0.1), in: RoundedRectangle(cornerRadius: 8))
            }

            if let snap = store.snapshot {
                sleepCard(snap.latestSleep)
                recoveryGrid(snap)
                compactMetricsStrip(snap)
                if !snap.activities.isEmpty {
                    recentActivitiesCard(Array(snap.activities.prefix(3)))
                }
            } else if store.authState == .authenticated {
                VStack(spacing: 8) {
                    if store.isLoading {
                        ProgressView()
                            .controlSize(.small)
                        Text("正在从华为运动健康拉取数据…")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    } else {
                        Text("暂无数据，请点击右上角刷新")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 24)
            }

            Divider()
            footerSection
        }
        .padding(14)
        .frame(width: 372)
    }

    // MARK: - Header

    private var headerSection: some View {
        HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text("WearBar")
                        .font(.headline)
                    syncBadge
                }
                if let fetched = store.snapshot?.fetchedAt {
                    Text("更新于 \(HealthFormat.shortTime(fetched))")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                } else {
                    Text("今日健康状态")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }
            Spacer()

            Button {
                store.selectedDashboardTab = .overview
                openWindowAndActivate(id: "dashboard")
            } label: {
                Label("完整面板", systemImage: "macwindow")
                    .font(.caption)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.small)

            Button {
                Task { await store.refreshAll(andSync: config.autoSyncEnabled) }
            } label: {
                if store.isLoading {
                    ProgressView()
                        .controlSize(.small)
                        .frame(width: 16, height: 16)
                } else {
                    Image(systemName: "arrow.clockwise")
                }
            }
            .buttonStyle(.borderless)
            .disabled(store.isLoading || store.authState != .authenticated)
            .help("立即刷新数据")

            Button {
                openWindowAndActivate(id: "settings")
            } label: {
                Image(systemName: "gearshape")
            }
            .buttonStyle(.borderless)
            .help("打开设置")
        }
    }

    @ViewBuilder
    private var syncBadge: some View {
        switch store.syncState {
        case .synced:
            Label("已同步", systemImage: "icloud.fill")
                .font(.caption2)
                .foregroundStyle(.green)
        case .syncing:
            Label("同步中", systemImage: "arrow.triangle.2.circlepath.icloud")
                .font(.caption2)
                .foregroundStyle(.blue)
        case .failed:
            Label("同步失败", systemImage: "exclamationmark.icloud")
                .font(.caption2)
                .foregroundStyle(.orange)
        case .notConfigured:
            Text("仅本地")
                .font(.caption2)
                .foregroundStyle(.secondary)
                .padding(.horizontal, 5)
                .padding(.vertical, 1)
                .background(.secondary.opacity(0.15), in: Capsule())
        case .idle:
            EmptyView()
        }
    }

    // MARK: - Auth Banner

    private var authBanner: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: "key.fill")
                    .foregroundStyle(.orange)
                Text(store.authState == .expired401 ? "凭证已过期 (401)" : "尚未授权华为运动健康")
                    .font(.subheadline.weight(.medium))
            }
            Text("可一键导入本机 HuaweiTrainingCampMCP 的钥匙串凭证，或打开内置浏览器重新登录。")
                .font(.caption)
                .foregroundStyle(.secondary)
            HStack(spacing: 8) {
                Button("打开网页授权") {
                    openWindowAndActivate(id: "auth")
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)

                Button("导入已有凭证") {
                    _ = store.importLegacyCredentials()
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.orange.opacity(0.12), in: RoundedRectangle(cornerRadius: 10))
    }

    // MARK: - Sleep Card

    private func sleepCard(_ sleep: SleepRecord?) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Label("昨晚睡眠", systemImage: "bed.double.fill")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.indigo)
                Spacer()
                if let eff = sleep?.sleepEfficiencyPercent {
                    Text("效率 \(eff)%")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }

            if let sleep {
                HStack(alignment: .firstTextBaseline, spacing: 12) {
                    Text(sleep.sleepScore.map(String.init) ?? "--")
                        .font(.system(size: 32, weight: .bold, design: .rounded))
                    Text("分")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .padding(.leading, -8)
                    Spacer()
                    VStack(alignment: .trailing, spacing: 2) {
                        Text(HealthFormat.sleepDuration(sleep.totalSleepMinutes))
                            .font(.headline.monospacedDigit())
                        Text("\(HealthFormat.shortTime(sleep.fallAsleepTime)) - \(HealthFormat.shortTime(sleep.wakeupTime))")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                }

                sleepStageBar(sleep)

                HStack(spacing: 12) {
                    stageLegend(color: .indigo, title: "深睡", minutes: sleep.deepSleepMinutes)
                    stageLegend(color: .blue, title: "浅睡", minutes: sleep.lightSleepMinutes)
                    stageLegend(color: .cyan, title: "REM", minutes: sleep.dreamSleepMinutes)
                    Spacer()
                    if let wakeups = sleep.wakeupCount {
                        Text("清醒 \(wakeups) 次")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                }
            } else {
                Text("暂无近期睡眠记录")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(10)
        .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 10))
    }

    private func sleepStageBar(_ sleep: SleepRecord) -> some View {
        let deep = Double(max(0, sleep.deepSleepMinutes ?? 0))
        let light = Double(max(0, sleep.lightSleepMinutes ?? 0))
        let rem = Double(max(0, sleep.dreamSleepMinutes ?? 0))
        let total = max(1, deep + light + rem)

        return GeometryReader { geo in
            HStack(spacing: 2) {
                RoundedRectangle(cornerRadius: 3)
                    .fill(.indigo)
                    .frame(width: geo.size.width * (deep / total))
                RoundedRectangle(cornerRadius: 3)
                    .fill(.blue)
                    .frame(width: geo.size.width * (light / total))
                RoundedRectangle(cornerRadius: 3)
                    .fill(.cyan)
                    .frame(maxWidth: .infinity)
            }
        }
        .frame(height: 8)
    }

    private func stageLegend(color: Color, title: String, minutes: Int?) -> some View {
        HStack(spacing: 4) {
            Circle().fill(color).frame(width: 6, height: 6)
            Text("\(title) \(minutes.map { "\($0)m" } ?? "--")")
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
    }

    // MARK: - Recovery Grid

    private func recoveryGrid(_ snap: TodaySnapshot) -> some View {
        HStack(spacing: 10) {
            metricTile(
                icon: "heart.fill",
                color: .red,
                title: "静息心率",
                value: snap.latestRHR?.avg.map { "\(Int($0.rounded()))" } ?? "--",
                unit: "bpm",
                subtitle: snap.restingHR?.sevenDayAverage.map { String(format: "7日均 %.1f", $0) } ?? "无7日均值"
            )
            metricTile(
                icon: "waveform.path.ecg",
                color: .teal,
                title: "夜间 HRV",
                value: snap.latestHRV?.avg.map { String(format: "%.0f", $0) } ?? "--",
                unit: "ms",
                subtitle: hrvSubtitle(snap)
            )
        }
    }

    private func hrvSubtitle(_ snap: TodaySnapshot) -> String {
        if let lo = snap.latestHRV?.baselineMin, let hi = snap.latestHRV?.baselineMax {
            return String(format: "基准 %.0f–%.0f", lo, hi)
        }
        return snap.hrv?.sevenDayAverage.map { String(format: "7日均 %.1f", $0) } ?? "无7日均值"
    }

    private func metricTile(
        icon: String,
        color: Color,
        title: String,
        value: String,
        unit: String,
        subtitle: String
    ) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Label(title, systemImage: icon)
                .font(.caption2.weight(.semibold))
                .foregroundStyle(color)
            HStack(alignment: .firstTextBaseline, spacing: 3) {
                Text(value)
                    .font(.system(size: 24, weight: .bold, design: .rounded))
                    .monospacedDigit()
                Text(unit)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
            Text(subtitle)
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 10))
    }

    // MARK: - Compact Metrics Strip (VO2Max / 跑力 / 指数 / 负荷 / 体重)

    @ViewBuilder
    private func compactMetricsStrip(_ snap: TodaySnapshot) -> some View {
        let items: [(String, String)] = [
            snap.athleticPerformance?.runningAbility.map { ("跑力", String(format: "%.1f", $0)) },
            snap.athleticPerformance?.condition.map { ("状态", String(format: "%+.1f", $0)) },
            snap.bodySnapshot?.vo2Max.map { ("VO2", "\($0)") },
            snap.latestTrainingLoad?.displayValue.map { ("负荷", String(format: "%.0f", $0)) },
            snap.bodySnapshot?.bodyWeightKg.map { ("体重", String(format: "%.1f", $0)) }
        ].compactMap { $0 }

        if !items.isEmpty {
            HStack(spacing: 0) {
                ForEach(Array(items.enumerated()), id: \.offset) { idx, pair in
                    if idx > 0 {
                        Divider().frame(height: 24)
                    }
                    VStack(spacing: 2) {
                        Text(pair.0)
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                        Text(pair.1)
                            .font(.subheadline.weight(.semibold).monospacedDigit())
                    }
                    .frame(maxWidth: .infinity)
                }
            }
            .padding(.vertical, 8)
            .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 10))
        }
    }

    // MARK: - Recent Activities (Clickable)

    private func recentActivitiesCard(_ items: [ActivityRecord]) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Label("最近运动", systemImage: "figure.run")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.orange)
                Spacer()
                Button("查看全部") {
                    store.selectedDashboardTab = .activities
                    openWindowAndActivate(id: "dashboard")
                }
                .buttonStyle(.borderless)
                .font(.caption2)
            }

            ForEach(items) { act in
                Button {
                    store.selectedActivityForDetail = act
                    store.selectedDashboardTab = .activities
                    openWindowAndActivate(id: "dashboard")
                } label: {
                    HStack(spacing: 8) {
                        VStack(alignment: .leading, spacing: 1) {
                            Text("\(act.activityTypeName) · \(HealthFormat.distanceKm(act.distance))")
                                .font(.subheadline.weight(.medium).monospacedDigit())
                                .foregroundStyle(.primary)
                            Text(HealthFormat.shortDate(act.startTime))
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        VStack(alignment: .trailing, spacing: 1) {
                            Text(HealthFormat.activeDuration(act.activeTimeMs))
                                .font(.caption.monospacedDigit())
                                .foregroundStyle(.primary)
                            Text("配速 \(HealthFormat.pace(act.avgPace)) · ♥\(act.avgHeartRate.map { "\(Int($0.rounded()))" } ?? "--")")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                        Image(systemName: "chevron.right")
                            .font(.caption2)
                            .foregroundStyle(.tertiary)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)

                if act.id != items.last?.id {
                    Divider()
                }
            }
        }
        .padding(10)
        .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 10))
    }

    // MARK: - Footer

    private var footerSection: some View {
        HStack {
            Button {
                Task { await store.syncNow() }
            } label: {
                Label("同步到云端", systemImage: "icloud.and.arrow.up")
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            .disabled(store.snapshot == nil || !config.isCloudConfigured || !store.hasCloudToken)

            Spacer()

            Button("退出") {
                NSApp.terminate(nil)
            }
            .buttonStyle(.borderless)
            .font(.caption)
            .foregroundStyle(.secondary)
        }
    }

    private func openWindowAndActivate(id: String) {
        NSApp.activate(ignoringOtherApps: true)
        openWindow(id: id)
    }
}
