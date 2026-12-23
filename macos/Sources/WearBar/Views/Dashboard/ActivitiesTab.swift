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
            VStack(spacing: 0) {
                filterBar
                Divider()

                ScrollView {
                    VStack(spacing: 14) {
                        summaryAndChartCard(filteredActivities)
                        activityListCard(filteredActivities)
                    }
                    .padding(16)
                }
            }
            .frame(maxWidth: .infinity)

            if let selected = store.selectedActivityForDetail {
                Divider()
                ActivityDetailPane(store: store, activity: selected) {
                    store.selectedActivityForDetail = nil
                }
                .frame(width: 440)
            }
        }
    }

    private var filterBar: some View {
        HStack(spacing: 10) {
            Picker("周期", selection: $periodMode) {
                ForEach(ActivityPeriodMode.allCases) { m in
                    Text(m.rawValue).tag(m)
                }
            }
            .pickerStyle(.segmented)
            .frame(width: 220)

            if periodMode != .all {
                Button { shiftAnchor(-1) } label: {
                    Image(systemName: "chevron.left")
                }
                .buttonStyle(.borderless)
                Text(periodLabel)
                    .font(.caption.monospacedDigit())
                    .frame(minWidth: 160)
                Button { shiftAnchor(1) } label: {
                    Image(systemName: "chevron.right")
                }
                .buttonStyle(.borderless)
            } else {
                Text(periodLabel)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Spacer()

            Toggle("仅跑步", isOn: $onlyRunning)
                .toggleStyle(.switch)
                .controlSize(.small)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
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

        return DashCard(title: "数据统计", icon: "chart.bar.fill", accent: .orange, trailing: "共 \(acts.count) 次") {
            HStack(spacing: 20) {
                statBlock("总距离", HealthFormat.distanceKm(totalDist))
                statBlock("总时间", HealthFormat.activeDuration(totalMs))
                statBlock("总负荷", String(format: "%.0f", totalLoad))
                statBlock("累计爬升", String(format: "%.1f m", totalAscent))
                statBlock("平均配速", HealthFormat.pace(avgPace))
            }

            if !acts.isEmpty {
                Chart(acts) { act in
                    if let d = act.startTime ?? act.endTime, let dist = act.distance {
                        BarMark(
                            x: .value("日期", d, unit: .day),
                            y: .value("公里", dist / 1000.0)
                        )
                        .foregroundStyle(.orange)
                        .cornerRadius(4)
                    }
                }
                .chartYAxisLabel("km")
                .frame(height: 150)
            }
        }
    }

    private func statBlock(_ label: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label)
                .font(.caption2)
                .foregroundStyle(.secondary)
            Text(value)
                .font(.headline.monospacedDigit())
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func activityListCard(_ acts: [ActivityRecord]) -> some View {
        DashCard(title: "运动记录列表", icon: "list.bullet", accent: .primary, trailing: "点击查看详情与曲线") {
            if acts.isEmpty {
                Text("当前周期内无运动记录")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, minHeight: 80)
            } else {
                VStack(spacing: 0) {
                    ForEach(acts) { act in
                        let isSelected = store.selectedActivityForDetail?.activityID == act.activityID
                        Button {
                            store.selectedActivityForDetail = act
                        } label: {
                            HStack(spacing: 12) {
                                Image(systemName: act.isRunning ? "figure.run" : "flame")
                                    .foregroundStyle(.orange)
                                    .frame(width: 20)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(act.activityTypeName)
                                        .font(.subheadline.weight(.medium))
                                        .foregroundStyle(.primary)
                                    Text(HealthFormat.shortDate(act.startTime))
                                        .font(.caption2)
                                        .foregroundStyle(.secondary)
                                }
                                Spacer()
                                Text(HealthFormat.distanceKm(act.distance))
                                    .font(.subheadline.monospacedDigit())
                                    .frame(width: 78, alignment: .trailing)
                                Text(HealthFormat.activeDuration(act.activeTimeMs))
                                    .font(.caption.monospacedDigit())
                                    .frame(width: 64, alignment: .trailing)
                                Text(HealthFormat.pace(act.avgPace))
                                    .font(.caption.monospacedDigit())
                                    .frame(width: 56, alignment: .trailing)
                                Text(act.effectiveLoad.map { String(format: "负荷 %.0f", $0) } ?? "--")
                                    .font(.caption2.monospacedDigit())
                                    .foregroundStyle(.secondary)
                                    .frame(width: 58, alignment: .trailing)
                            }
                            .padding(.vertical, 8)
                            .padding(.horizontal, 8)
                            .background(isSelected ? Color.accentColor.opacity(0.14) : Color.clear, in: RoundedRectangle(cornerRadius: 8))
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)

                        if act.id != acts.last?.id {
                            Divider()
                        }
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
                            .font(.headline)
                        Text(HealthFormat.shortDate(activity.startTime))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button(action: onClose) {
                        Image(systemName: "xmark.circle.fill")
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

                DashCard(title: "高频曲线", icon: "waveform.path.ecg", accent: .blue) {
                    Picker("曲线", selection: $selectedChart) {
                        ForEach(DetailChartKind.allCases) { k in
                            Text(k.rawValue).tag(k)
                        }
                    }
                    .pickerStyle(.segmented)

                    if store.loadingDetailID == activity.activityID {
                        ProgressView("正在拉取高频采样…")
                            .frame(maxWidth: .infinity, minHeight: 160)
                    } else if let series = currentSeries, !series.isEmpty {
                        Chart(series) { pt in
                            LineMark(x: .value("时间", pt.time), y: .value(selectedChart.rawValue, pt.value))
                                .foregroundStyle(chartColor)
                                .lineStyle(StrokeStyle(lineWidth: 1.8))
                        }
                        .chartYScale(domain: .automatic(includesZero: false))
                        .frame(height: 170)
                    } else {
                        Text("此项运动无高频 \(selectedChart.rawValue) 采样")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity, minHeight: 140)
                    }
                }

                if !activity.paceMap.isEmpty {
                    let splits = activity.paceMap.sorted {
                        (Int($0.key) ?? 0) < (Int($1.key) ?? 0)
                    }
                    DashCard(title: "每公里配速", icon: "flag.checkered", accent: .orange) {
                        VStack(spacing: 6) {
                            ForEach(splits, id: \.key) { km, sec in
                                HStack {
                                    Text("第 \(km) km")
                                        .font(.caption)
                                        .frame(width: 62, alignment: .leading)
                                    GeometryReader { geo in
                                        let maxSec = splits.map(\.value).max() ?? sec
                                        let ratio = maxSec > 0 ? sec / maxSec : 0
                                        RoundedRectangle(cornerRadius: 3)
                                            .fill(.orange.opacity(0.8))
                                            .frame(width: max(8, geo.size.width * ratio))
                                    }
                                    .frame(height: 10)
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
                        VStack(spacing: 6) {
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
            .padding(16)
        }
        .background(Color(nsColor: .windowBackgroundColor))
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
                .font(.subheadline.weight(.semibold).monospacedDigit())
        }
        .padding(8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 8))
    }
}
