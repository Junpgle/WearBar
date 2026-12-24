import Charts
import SwiftUI

enum ActivityPeriodMode: String, CaseIterable, Identifiable {
    case week = "周"
    case month = "月"
    case year = "年"
    case all = "全部"

    var id: String { rawValue }
}

struct ActivitiesTab: View {
    @ObservedObject var store: HealthStore

    @State private var periodMode: ActivityPeriodMode = .month
    @State private var anchorDate: Date = Date()
    @State private var onlyRunning = false

    private var filteredActivities: [ActivityRecord] {
        let base = store.snapshot?.activities ?? []
        let typed = onlyRunning ? base.filter(\.isRunning) : base
        guard let (start, end) = periodBounds else { return typed }
        return typed.filter { act in
            guard let d = act.startTime ?? act.endTime else { return false }
            return d >= start && d <= end
        }
    }

    private var periodBounds: (Date, Date)? {
        let cal = Calendar.current
        switch periodMode {
        case .week:
            guard let interval = cal.dateInterval(of: .weekOfYear, for: anchorDate) else { return nil }
            return (interval.start, interval.end)
        case .month:
            guard let interval = cal.dateInterval(of: .month, for: anchorDate) else { return nil }
            return (interval.start, interval.end)
        case .year:
            guard let interval = cal.dateInterval(of: .year, for: anchorDate) else { return nil }
            return (interval.start, interval.end)
        case .all:
            return nil
        }
    }

    private var periodLabel: String {
        guard let (s, e) = periodBounds else { return "全部已加载记录（近 90 天）" }
        let adjustedEnd = Calendar.current.date(byAdding: .second, value: -1, to: e) ?? e
        return "\(HealthFormat.dayKey(s)) – \(HealthFormat.dayKey(adjustedEnd))"
    }

    var body: some View {
        HStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    ApplePageHeader(title: "运动记录", subtitle: periodLabel) {
                        filterControls
                    }
                    summaryAndChartCard(filteredActivities)
                    activityListCard(filteredActivities)
                }
                .padding(.horizontal, 24)
                .padding(.vertical, 20)
            }
            .frame(maxWidth: .infinity)

            if let selected = store.selectedActivityForDetail {
                Divider()
                    .transition(.opacity)
                ActivityDetailPane(store: store, activity: selected) {
                    withAnimation(WearBarMotion.smooth) {
                        store.selectedActivityForDetail = nil
                    }
                }
                .frame(width: 400)
                .transition(.move(edge: .trailing).combined(with: .opacity))
            }
        }
        .animation(WearBarMotion.smooth, value: store.selectedActivityForDetail?.activityID)
    }

    private var filterControls: some View {
        HStack(spacing: 10) {
            Picker("周期", selection: $periodMode) {
                ForEach(ActivityPeriodMode.allCases) { m in
                    Text(m.rawValue).tag(m)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .frame(width: 210)

            if periodMode != .all {
                HStack(spacing: 4) {
                    Button { shiftAnchor(-1) } label: {
                        Image(systemName: "chevron.left")
                    }
                    .wearBarGlassButton()
                    .controlSize(.small)
                    Button { shiftAnchor(1) } label: {
                        Image(systemName: "chevron.right")
                    }
                    .wearBarGlassButton()
                    .controlSize(.small)
                }
            }

            Toggle("仅跑步", isOn: $onlyRunning)
                .toggleStyle(.switch)
                .controlSize(.small)
        }
    }

    private func shiftAnchor(_ delta: Int) {
        let cal = Calendar.current
        switch periodMode {
        case .week:
            anchorDate = cal.date(byAdding: .weekOfYear, value: delta, to: anchorDate) ?? anchorDate
        case .month:
            anchorDate = cal.date(byAdding: .month, value: delta, to: anchorDate) ?? anchorDate
        case .year:
            anchorDate = cal.date(byAdding: .year, value: delta, to: anchorDate) ?? anchorDate
        case .all:
            break
        }
    }

    private func summaryAndChartCard(_ acts: [ActivityRecord]) -> some View {
        let totalDist = acts.compactMap(\.distance).reduce(0, +)
        let totalMs = acts.compactMap(\.activeTimeMs).reduce(0, +)
        let totalLoad = acts.compactMap(\.effectiveLoad).reduce(0, +)
        let totalAscent = acts.compactMap(\.ascent).reduce(0, +)
        let avgPace: Double? = totalDist > 0 && totalMs > 0 ? (Double(totalMs) / 1000.0) / (totalDist / 1000.0) : nil

        return DashCard(title: "周期统计", icon: "chart.bar.fill", accent: .orange, trailing: "共 \(acts.count) 次") {
            HStack(spacing: 16) {
                statBlock("总距离", HealthFormat.distanceKm(totalDist))
                statBlock("总时间", HealthFormat.activeDuration(totalMs))
                statBlock("总负荷", String(format: "%.0f", totalLoad))
                statBlock("累计爬升", String(format: "%.1f m", totalAscent))
                statBlock("平均配速", HealthFormat.pace(avgPace))
            }
            .animation(WearBarMotion.snappy, value: acts.count)

            if !acts.isEmpty {
                let chronological = acts.sorted { ($0.startTime ?? $0.endTime ?? .distantPast) < ($1.startTime ?? $1.endTime ?? .distantPast) }
                Chart(chronological) { act in
                    if let d = act.startTime ?? act.endTime, let dist = act.distance {
                        BarMark(
                            x: .value("日期", HealthFormat.shortMonthDay(d)),
                            y: .value("公里", dist / 1000.0),
                            width: .fixed(28)
                        )
                        .foregroundStyle(.orange.gradient)
                        .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                    }
                }
                .chartYAxis {
                    AxisMarks {
                        AxisGridLine(stroke: StrokeStyle(lineWidth: 0.5))
                            .foregroundStyle(Color.primary.opacity(0.06))
                        AxisValueLabel().font(.caption2)
                    }
                }
                .frame(height: 150)
                .wearBarChartReveal(
                    direction: .bottomToTop,
                    delay: 0.08,
                    trigger: chronological.map(\.activityID)
                )
            }
        }
    }

    private func statBlock(_ label: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label)
                .font(.caption2)
                .foregroundStyle(.secondary)
            Text(value)
                .font(.system(size: 18, weight: .bold, design: .rounded))
                .monospacedDigit()
                .contentTransition(.numericText())
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func activityListCard(_ acts: [ActivityRecord]) -> some View {
        let isCompact = store.selectedActivityForDetail != nil
        return DashCard(title: "运动记录列表", icon: "list.bullet", accent: .orange, trailing: "点击查看曲线") {
            if acts.isEmpty {
                Text("当前周期内无运动记录")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, minHeight: 80)
            } else {
                VStack(spacing: 4) {
                    ForEach(acts) { act in
                        let isSelected = store.selectedActivityForDetail?.activityID == act.activityID
                        Button {
                            withAnimation(WearBarMotion.smooth) {
                                store.selectedActivityForDetail = act
                            }
                        } label: {
                            HStack(spacing: 12) {
                                ZStack {
                                    Circle()
                                        .fill(Color.orange.opacity(0.15))
                                        .frame(width: 30, height: 30)
                                    Image(systemName: act.isRunning ? "figure.run" : "flame.fill")
                                        .font(.system(size: 13, weight: .semibold))
                                        .foregroundStyle(.orange)
                                }
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(act.activityTypeName)
                                        .font(.subheadline.weight(.semibold))
                                        .foregroundStyle(.primary)
                                        .lineLimit(1)
                                    Text(HealthFormat.shortDate(act.startTime))
                                        .font(.caption2)
                                        .foregroundStyle(.secondary)
                                        .lineLimit(1)
                                }
                                .layoutPriority(1)
                                .fixedSize(horizontal: true, vertical: false)

                                Spacer(minLength: 8)

                                if isCompact {
                                    VStack(alignment: .trailing, spacing: 3) {
                                        Text("\(HealthFormat.distanceKm(act.distance)) · \(HealthFormat.activeDuration(act.activeTimeMs))")
                                            .font(.subheadline.weight(.semibold).monospacedDigit())
                                            .foregroundStyle(.primary)
                                            .lineLimit(1)
                                        HStack(spacing: 6) {
                                            Text(HealthFormat.pace(act.avgPace))
                                                .font(.caption2.monospacedDigit())
                                                .foregroundStyle(.secondary)
                                            if let load = act.effectiveLoad {
                                                Text(String(format: "负荷 %.0f", load))
                                                    .font(.caption2.monospacedDigit())
                                                    .foregroundStyle(.orange)
                                                    .padding(.horizontal, 6)
                                                    .padding(.vertical, 1)
                                                    .background(Color.orange.opacity(0.12), in: Capsule())
                                            }
                                        }
                                        .lineLimit(1)
                                    }
                                    .fixedSize(horizontal: true, vertical: false)
                                } else {
                                    Text(HealthFormat.distanceKm(act.distance))
                                        .font(.subheadline.weight(.semibold).monospacedDigit())
                                        .lineLimit(1)
                                        .fixedSize(horizontal: true, vertical: false)
                                        .frame(minWidth: 74, alignment: .trailing)
                                    Text(HealthFormat.activeDuration(act.activeTimeMs))
                                        .font(.caption.monospacedDigit())
                                        .lineLimit(1)
                                        .fixedSize(horizontal: true, vertical: false)
                                        .frame(minWidth: 60, alignment: .trailing)
                                    Text(HealthFormat.pace(act.avgPace))
                                        .font(.caption.monospacedDigit())
                                        .lineLimit(1)
                                        .fixedSize(horizontal: true, vertical: false)
                                        .frame(minWidth: 52, alignment: .trailing)
                                    Text(act.effectiveLoad.map { String(format: "负荷 %.0f", $0) } ?? "--")
                                        .font(.caption2.monospacedDigit())
                                        .foregroundStyle(.orange)
                                        .padding(.horizontal, 7)
                                        .padding(.vertical, 2)
                                        .background(Color.orange.opacity(0.12), in: Capsule())
                                        .lineLimit(1)
                                        .fixedSize(horizontal: true, vertical: false)
                                }
                            }
                            .padding(.vertical, 9)
                            .padding(.horizontal, 10)
                            .background(
                                isSelected ? Color.accentColor.opacity(0.14) : Color.clear,
                                in: RoundedRectangle(cornerRadius: 10, style: .continuous)
                            )
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
    }
}

// MARK: - Single Activity Detail Pane

struct ActivityDetailPane: View {
    @ObservedObject var store: HealthStore
    let activity: ActivityRecord
    let onClose: () -> Void

    @State private var detail: ActivityDetail?
    @State private var selectedChart: DetailChartKind = .heartRate

    enum DetailChartKind: String, CaseIterable, Identifiable {
        case heartRate = "心率"
        case pace = "配速"
        case cadence = "步频"
        case altitude = "海拔"

        var id: String { rawValue }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(activity.activityTypeName)
                            .font(.title3.weight(.bold))
                        Text(HealthFormat.shortDate(activity.startTime))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button(action: onClose) {
                        Image(systemName: "xmark.circle.fill")
                            .font(.title3)
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.borderless)
                }

                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible()), GridItem(.flexible())], spacing: 10) {
                    miniStat("距离", HealthFormat.distanceKm(activity.distance))
                    miniStat("时长", HealthFormat.activeDuration(activity.activeTimeMs))
                    miniStat("平均配速", HealthFormat.pace(activity.avgPace))
                    miniStat("平均心率", activity.avgHeartRate.map { "\(Int($0.rounded())) bpm" } ?? "--")
                    miniStat("最高心率", activity.maxHeartRate.map { "\(Int($0.rounded())) bpm" } ?? "--")
                    miniStat("卡路里", activity.calories.map { "\(Int($0.rounded())) kcal" } ?? "--")
                    miniStat("训练负荷", activity.effectiveLoad.map { String(format: "%.0f", $0) } ?? "--")
                    miniStat("累计爬升", activity.ascent.map { String(format: "%.1f m", $0) } ?? "--")
                    miniStat("VO2max", activity.vo2Max.map { String(format: "%.0f", $0) } ?? "--")
                }

                DashCard(title: "高频曲线", icon: "waveform.path.ecg", accent: chartColor) {
                    Picker("曲线", selection: $selectedChart) {
                        ForEach(DetailChartKind.allCases) { k in
                            Text(k.rawValue).tag(k)
                        }
                    }
                    .pickerStyle(.segmented)

                    if store.loadingDetailID == activity.activityID {
                        ProgressView("正在拉取高频采样…")
                            .frame(maxWidth: .infinity, minHeight: 170)
                    } else if let series = currentSeries, !series.isEmpty {
                        Chart(series) { pt in
                            AreaMark(x: .value("时间", pt.time), y: .value(selectedChart.rawValue, pt.value))
                                .interpolationMethod(.catmullRom)
                                .foregroundStyle(
                                    LinearGradient(
                                        colors: [chartColor.opacity(0.22), chartColor.opacity(0.0)],
                                        startPoint: .top,
                                        endPoint: .bottom
                                    )
                                )
                            LineMark(x: .value("时间", pt.time), y: .value(selectedChart.rawValue, pt.value))
                                .interpolationMethod(.catmullRom)
                                .foregroundStyle(chartColor)
                                .lineStyle(StrokeStyle(lineWidth: 2, lineCap: .round))
                        }
                        .chartYScale(domain: .automatic(includesZero: false))
                        .frame(height: 175)
                        .wearBarChartReveal(
                            direction: .leadingToTrailing,
                            delay: 0.06,
                            trigger: "\(activity.activityID)-\(selectedChart.rawValue)-\(series.count)"
                        )
                    } else {
                        Text("此项运动无高频 \(selectedChart.rawValue) 采样")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity, minHeight: 140)
                    }
                }

                if !activity.paceMap.isEmpty {
                    let splits = activity.paceMap.sorted { (Int($0.key) ?? 0) < (Int($1.key) ?? 0) }
                    let maxSec = splits.map(\.value).max() ?? 0
                    DashCard(title: "每公里配速", icon: "flag.checkered", accent: .orange) {
                        VStack(spacing: 7) {
                            ForEach(splits, id: \.key) { km, sec in
                                HStack {
                                    Text("第 \(km) km")
                                        .font(.caption.weight(.medium))
                                        .frame(width: 60, alignment: .leading)
                                    SplitPaceBar(ratio: maxSec > 0 ? sec / maxSec : 0)
                                        .frame(height: 9)
                                    Text(HealthFormat.pace(sec))
                                        .font(.caption.monospacedDigit())
                                        .frame(width: 50, alignment: .trailing)
                                }
                            }
                        }
                    }
                }

                if !activity.paceZones.isEmpty {
                    let zones = HealthFormat.orderedPaceZones(from: activity.paceZones)
                    DashCard(title: "配速区间占比", icon: "chart.bar.xaxis", accent: .teal) {
                        VStack(spacing: 7) {
                            ForEach(zones, id: \.key) { z in
                                HStack {
                                    Text(z.label)
                                        .font(.caption)
                                        .frame(width: 72, alignment: .leading)
                                    ProgressView(value: z.ratio)
                                        .tint(.teal)
                                    Text(String(format: "%.0f%%", z.ratio * 100))
                                        .font(.caption2.monospacedDigit())
                                        .frame(width: 34, alignment: .trailing)
                                }
                            }
                        }
                    }
                }
            }
            .padding(18)
        }
        .background(Color.clear)
        .task(id: activity.activityID) {
            detail = await store.loadActivityDetail(for: activity)
        }
    }

    private var currentSeries: [TimeSeriesPoint]? {
        guard let detail else { return nil }
        switch selectedChart {
        case .heartRate: return detail.heartRateSeries
        case .pace: return detail.paceSeries
        case .cadence: return detail.cadenceSeries
        case .altitude: return detail.altitudeSeries
        }
    }

    private var chartColor: Color {
        switch selectedChart {
        case .heartRate: return .red
        case .pace: return .orange
        case .cadence: return .green
        case .altitude: return .blue
        }
    }

    private func miniStat(_ label: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label)
                .font(.caption2)
                .foregroundStyle(.secondary)
            Text(value)
                .font(.system(size: 14, weight: .bold, design: .rounded))
                .monospacedDigit()
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .wearBarGlassCard(cornerRadius: 14)
    }
}

private struct SplitPaceBar: View {
    let ratio: Double

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var animatedRatio: Double = 0

    var body: some View {
        let clamped = max(0, min(1, ratio))
        GeometryReader { geo in
            Capsule()
                .fill(Color.orange.gradient)
                .frame(width: max(10, geo.size.width * animatedRatio))
        }
        .onAppear {
            updateRatio(clamped)
        }
        .onChange(of: clamped) { _, newValue in
            updateRatio(newValue)
        }
    }

    private func updateRatio(_ target: Double) {
        if reduceMotion {
            animatedRatio = target
        } else {
            withAnimation(WearBarMotion.gauge) {
                animatedRatio = target
            }
        }
    }
}
