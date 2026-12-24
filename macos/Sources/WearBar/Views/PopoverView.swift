import AppKit
import SwiftUI

struct PopoverView: View {
    @ObservedObject var store: HealthStore
    @ObservedObject var config: AppConfig
    @ObservedObject var updateStore: UpdateStore
    @Environment(\.openWindow) private var openWindow
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var sleepBarRevealed = false

    private let cardShape = RoundedRectangle(cornerRadius: 14, style: .continuous)

    var body: some View {
        WearBarGlassGroup(spacing: 10) {
            VStack(alignment: .leading, spacing: 11) {
                headerSection

                if let release = updateStore.visibleUpdate {
                    updateBanner(release)
                        .transition(.move(edge: .top).combined(with: .opacity))
                }

                if store.authState != .authenticated {
                    authBanner
                        .transition(.opacity.combined(with: .scale(scale: 0.97)))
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
                    .padding(10)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .wearBarGlassCard(cornerRadius: 14, tint: .orange.opacity(0.18))
                }

                if let snap = store.snapshot {
                    sleepCard(snap.sleepByDay[HealthFormat.dayKey(Date())])
                        .wearBarStaggeredAppear(index: 0, yOffset: 8)
                    recoveryGrid(snap)
                        .wearBarStaggeredAppear(index: 1, yOffset: 8)
                    compactMetricsStrip(snap)
                        .wearBarStaggeredAppear(index: 2, yOffset: 8)
                    if !snap.activities.isEmpty {
                        recentActivitiesCard(Array(snap.activities.prefix(2)))
                            .wearBarStaggeredAppear(index: 3, yOffset: 8)
                    }
                } else if store.authState == .authenticated {
                    VStack(spacing: 8) {
                        if store.isLoading {
                            ProgressView().controlSize(.small)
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

                Divider().opacity(0.45)
                footerSection
            }
            .animation(WearBarMotion.smooth, value: updateStore.visibleUpdate)
            .animation(WearBarMotion.smooth, value: store.authState)
        }
        .padding(14)
        .frame(width: 368)
        .background(LiquidGlassAmbientBackground())
        .onAppear {
            guard !sleepBarRevealed else { return }
            if reduceMotion {
                sleepBarRevealed = true
            } else {
                withAnimation(WearBarMotion.gauge.delay(0.08)) {
                    sleepBarRevealed = true
                }
            }
        }
    }

    // MARK: - Header

    private var headerSection: some View {
        HStack(spacing: 8) {
            ZStack {
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .fill(Color.pink.gradient)
                    .frame(width: 26, height: 26)
                Image(systemName: "heart.text.square.fill")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.white)
            }

            VStack(alignment: .leading, spacing: 1) {
                HStack(spacing: 6) {
                    Text("WearBar")
                        .font(.subheadline.weight(.bold))
                    syncBadge
                        .animation(WearBarMotion.snappy, value: store.syncState)
                }
                if let fetched = store.snapshot?.fetchedAt {
                    Text("更新于 \(HealthFormat.shortTime(fetched))")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }

            Spacer()

            Button {
                Task { await store.refreshAll(andSync: config.autoSyncEnabled) }
            } label: {
                if store.isLoading {
                    ProgressView().controlSize(.small).frame(width: 16, height: 16)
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
            Text("已同步")
                .font(.caption2.weight(.semibold))
                .foregroundStyle(.green)
                .padding(.horizontal, 6)
                .padding(.vertical, 1)
                .background(.green.opacity(0.14), in: Capsule())
        case .syncing:
            Text("同步中")
                .font(.caption2.weight(.semibold))
                .foregroundStyle(.blue)
                .padding(.horizontal, 6)
                .padding(.vertical, 1)
                .background(.blue.opacity(0.14), in: Capsule())
        case .failed:
            Text("同步失败")
                .font(.caption2.weight(.semibold))
                .foregroundStyle(.orange)
                .padding(.horizontal, 6)
                .padding(.vertical, 1)
                .background(.orange.opacity(0.14), in: Capsule())
        case .notConfigured:
            Text("CDT 未连接")
                .font(.caption2.weight(.medium))
                .foregroundStyle(.secondary)
                .padding(.horizontal, 6)
                .padding(.vertical, 1)
                .background(Color.primary.opacity(0.08), in: Capsule())
        case .idle:
            EmptyView()
        }
    }

    // MARK: - Update Banner

    private func updateBanner(_ release: AppReleaseInfo) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Image(systemName: "arrow.down.circle.fill")
                    .font(.subheadline)
                    .foregroundStyle(.blue)
                VStack(alignment: .leading, spacing: 1) {
                    Text("发现新版本 \(release.tagName)")
                        .font(.caption.weight(.semibold))
                    Text("当前 v\(updateStore.currentVersion)")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
                Spacer()
            }
            HStack(spacing: 8) {
                Button("前往下载") {
                    NSWorkspace.shared.open(release.preferredDownloadURL)
                }
                .controlSize(.small)
                .wearBarGlassButton(prominent: true)
                .buttonBorderShape(.capsule)

                Button("更新说明") {
                    NSWorkspace.shared.open(release.htmlURL)
                }
                .controlSize(.small)
                .buttonStyle(.borderless)
                .font(.caption)

                Spacer()

                Button("忽略") {
                    updateStore.skipCurrentUpdate()
                }
                .controlSize(.small)
                .buttonStyle(.borderless)
                .font(.caption)
                .foregroundStyle(.secondary)
            }
        }
        .padding(11)
        .frame(maxWidth: .infinity, alignment: .leading)
        .wearBarGlassCard(cornerRadius: 14, tint: .blue.opacity(0.14))
    }

    // MARK: - Auth Banner

    private var authBanner: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label(store.authState.title, systemImage: "key.fill")
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(.orange)
            if let detail = store.authState.detail {
                Text(detail)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            HuaweiSessionActions(store: store)
                .buttonBorderShape(.capsule)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.orange.opacity(0.12), in: cardShape)
        .overlay(cardShape.stroke(.orange.opacity(0.25), lineWidth: 0.75))
    }

    // MARK: - Sleep Card

    private func sleepCard(_ day: DailySleep?) -> some View {
        let sleep = day?.night
        return VStack(alignment: .leading, spacing: 8) {
            HStack {
                Label("昨晚睡眠", systemImage: "bed.double.fill")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.indigo)
                Spacer()
                if let eff = sleep?.sleepEfficiencyPercent {
                    Text("效率 \(eff)%")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.indigo)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 2)
                        .background(.indigo.opacity(0.13), in: Capsule())
                }
            }

            if let sleep {
                HStack(alignment: .firstTextBaseline) {
                    Text(sleep.sleepScore.map(String.init) ?? "--")
                        .font(.system(size: 30, weight: .bold, design: .rounded))
                        .monospacedDigit()
                        .contentTransition(.numericText())
                    Text("分")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Spacer()
                    VStack(alignment: .trailing, spacing: 1) {
                        Text(HealthFormat.sleepDuration(sleep.totalSleepMinutes))
                            .font(.subheadline.weight(.bold).monospacedDigit())
                        Text("\(HealthFormat.shortTime(sleep.fallAsleepTime)) – \(HealthFormat.shortTime(sleep.wakeupTime))")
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
                }
            } else {
                Text("暂无昨晚睡眠记录")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            if let day, !day.naps.isEmpty {
                NapButton(day: day)
            }
        }
        .padding(12)
        .wearBarGlassCard(cornerRadius: 16)
    }

    @ViewBuilder
    private func sleepStageBar(_ sleep: SleepRecord) -> some View {
        if let deep = sleep.deepSleepMinutes, let light = sleep.lightSleepMinutes,
           let rem = sleep.dreamSleepMinutes, deep + light + rem > 0 {
            let total = CGFloat(deep + light + rem)
            let progress: CGFloat = (reduceMotion || sleepBarRevealed) ? 1 : 0
            GeometryReader { geo in
                HStack(spacing: 0) {
                    Color.indigo.frame(width: geo.size.width * CGFloat(deep) / total * progress)
                    Color.blue.frame(width: geo.size.width * CGFloat(light) / total * progress)
                    Color.cyan.frame(width: geo.size.width * CGFloat(rem) / total * progress)
                }
                .clipShape(Capsule())
            }
            .frame(height: 8)
        }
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
                    .font(.system(size: 26, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .contentTransition(.numericText())
                Text(unit)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
            Text(subtitle)
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .wearBarGlassCard(cornerRadius: 16)
    }

    // MARK: - Compact Metrics Strip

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
                        Divider().frame(height: 24).opacity(0.6)
                    }
                    VStack(spacing: 2) {
                        Text(pair.0)
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                        Text(pair.1)
                            .font(.system(size: 14, weight: .bold, design: .rounded))
                            .monospacedDigit()
                            .contentTransition(.numericText())
                    }
                    .frame(maxWidth: .infinity)
                }
            }
            .padding(.vertical, 9)
            .wearBarGlassCard(cornerRadius: 16)
        }
    }

    // MARK: - Recent Activities

    private func recentActivitiesCard(_ items: [ActivityRecord]) -> some View {
        VStack(alignment: .leading, spacing: 7) {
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
                    HStack(spacing: 9) {
                        ZStack {
                            Circle()
                                .fill(Color.orange.opacity(0.15))
                                .frame(width: 26, height: 26)
                            Image(systemName: act.isRunning ? "figure.run" : "flame.fill")
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(.orange)
                        }
                        VStack(alignment: .leading, spacing: 1) {
                            Text("\(act.activityTypeName) · \(HealthFormat.distanceKm(act.distance))")
                                .font(.caption.weight(.semibold).monospacedDigit())
                                .foregroundStyle(.primary)
                            Text(HealthFormat.shortDate(act.startTime))
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        Text(HealthFormat.activeDuration(act.activeTimeMs))
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(.secondary)
                        Image(systemName: "chevron.right")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(.tertiary)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(12)
        .wearBarGlassCard(cornerRadius: 16)
    }

    // MARK: - Footer

    private var footerSection: some View {
        HStack(spacing: 8) {
            Button {
                store.selectedDashboardTab = .overview
                openWindowAndActivate(id: "dashboard")
            } label: {
                Label("打开健康面板", systemImage: "macwindow")
                    .font(.caption.weight(.semibold))
                    .padding(.horizontal, 4)
                    .padding(.vertical, 2)
            }
            .wearBarGlassButton(prominent: true)
            .buttonBorderShape(.capsule)

            Button {
                Task { await store.syncNow() }
            } label: {
                Image(systemName: "icloud.and.arrow.up")
                    .font(.caption.weight(.semibold))
                    .padding(.horizontal, 3)
                    .padding(.vertical, 2)
            }
            .wearBarGlassButton()
            .buttonBorderShape(.capsule)
            .disabled(store.snapshot == nil || !config.isCloudConfigured || !store.hasCloudToken)
            .help("同步到云端")

            Spacer(minLength: 6)

            Text(GreetingHelper.greeting(username: config.displayUsername))
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .truncationMode(.tail)

            Text("·")
                .font(.caption)
                .foregroundStyle(.quaternary)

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
