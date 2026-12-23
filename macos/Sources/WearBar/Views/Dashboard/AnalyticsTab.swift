import Charts
import SwiftUI

enum AnalyticsPreset: String, CaseIterable, Identifiable {
    case oneWeek = "最近 1 周"
    case fourWeeks = "最近 4 周"
    case halfYear = "最近半年"
    case oneYear = "最近 1 年"
    case custom = "自定义"

    var id: String { rawValue }

    var dayCount: Int? {
        switch self {
        case .oneWeek: return 7
        case .fourWeeks: return 28
        case .halfYear: return 180
        case .oneYear: return 365
        case .custom: return nil
        }
    }
}

struct AnalyticsTab: View {
    @ObservedObject var store: HealthStore

    @State private var preset: AnalyticsPreset = .fourWeeks
    @State private var customStart: Date = Calendar.current.date(byAdding: .day, value: -27, to: Date()) ?? Date()
    @State private var customEnd: Date = Date()

    private let columns = [
        GridItem(.flexible(), spacing: 14),
        GridItem(.flexible(), spacing: 14)
    ]

    var body: some View {
        VStack(spacing: 0) {
            rangeToolbar
            Divider()

            ScrollView {
                if store.isLoadingAnalytics {
                    VStack(spacing: 10) {
                        ProgressView()
                        Text("正在查询所选时间范围的数据…")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity, minHeight: 360)
                } else if let ds = store.analyticsDataset {
                    LazyVGrid(columns: columns, spacing: 14) {
                        lineMetricCard(
                            title: "跑步能力（跑力指数）",
                            icon: "speedometer",
                            accent: .orange,
                            stats: ds.runningAbility,
                            unit: ""
                        )
                        barOrLineLoadCard(ds.trainingLoad)
                        trainingIndexMultiLineCard(ds)
                        lineMetricCard(
                            title: "静息心率",
                            icon: "heart.fill",
                            accent: .red,
                            stats: ds.restingHR,
                            unit: "bpm"
                        )
                        hrvBaselineCard(ds.hrv)
                        sleepTrendCard(ds.sleepRecords)
                        paceZonesCard(ds)
                        lineMetricCard(
                            title: "体重趋势",
                            icon: "scalemass.fill",
                            accent: .mint,
                            stats: ds.bodyWeight,
                            unit: "kg"
                        )
                    }
                    .padding(18)
                } else {
                    Text("点击上方时间范围加载分析数据")
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, minHeight: 360)
                }
            }
        }
    }

    private var rangeToolbar: some View {
        HStack(spacing: 10) {
            ForEach(AnalyticsPreset.allCases) { p in
                Button {
                    preset = p
                    if let days = p.dayCount {
                        let (s, e) = HTCClient.dateRange(days: days)
                        customStart = s
                        customEnd = e
                        Task { await store.fetchAnalyticsRange(startDate: s, endDate: e) }
                    }
                } label: {
                    Text(p.rawValue)
                        .font(.caption.weight(preset == p ? .semibold : .regular))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(
                            preset == p ? Color.accentColor.opacity(0.18) : Color.secondary.opacity(0.1),
                            in: Capsule()
                        )
                        .foregroundStyle(preset == p ? Color.accentColor : Color.primary)
                }
                .buttonStyle(.plain)
            }

            if preset == .custom {
                DatePicker("起", selection: $customStart, displayedComponents: .date)
                    .labelsHidden()
                Text("—").foregroundStyle(.secondary)
                DatePicker("止", selection: $customEnd, displayedComponents: .date)
                    .labelsHidden()
                Button("查询") {
                    Task { await store.fetchAnalyticsRange(startDate: customStart, endDate: customEnd) }
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
            }

            Spacer()

            if let ds = store.analyticsDataset {
                Text("\(HealthFormat.dayKey(ds.startDate)) — \(HealthFormat.dayKey(ds.endDate))")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 10)
    }

    private func lineMetricCard(
        title: String,
        icon: String,
        accent: Color,
        stats: HealthMetricStats?,
        unit: String
    ) -> some View {
        let points = (stats?.daily ?? []).compactMap { m -> (Date, Double)? in
            guard let d = m.parsedDate, let v = m.displayValue else { return nil }
            return (d, v)
        }
        let trailing = stats?.overallAvg.map { String(format: "均值 %.1f %@", $0, unit) }
        return DashCard(title: title, icon: icon, accent: accent, trailing: trailing) {
            if !points.isEmpty {
                Chart(points, id: \.0) { item in
                    LineMark(x: .value("日期", item.0), y: .value("值", item.1))
                        .foregroundStyle(accent)
                        .lineStyle(StrokeStyle(lineWidth: 2))
                    PointMark(x: .value("日期", item.0), y: .value("值", item.1))
                        .foregroundStyle(accent)
                        .symbolSize(18)
                }
                .chartYScale(domain: .automatic(includesZero: false))
                .frame(height: 150)
            } else {
                emptyBox
            }
        }
    }

    private func barOrLineLoadCard(_ stats: HealthMetricStats?) -> some View {
        let points = (stats?.daily ?? []).compactMap { m -> (Date, Double)? in
            guard let d = m.parsedDate, let v = m.displayValue else { return nil }
            return (d, v)
        }
        return DashCard(
            title: "训练负荷趋势",
            icon: "flame.fill",
            accent: .pink,
            trailing: stats?.latestDaily?.displayValue.map { String(format: "最新 %.0f", $0) }
        ) {
            if !points.isEmpty {
                Chart(points, id: \.0) { item in
                    AreaMark(x: .value("日期", item.0), y: .value("负荷", item.1))
                        .foregroundStyle(.pink.opacity(0.14))
                    LineMark(x: .value("日期", item.0), y: .value("负荷", item.1))
                        .foregroundStyle(.pink)
                        .lineStyle(StrokeStyle(lineWidth: 2))
                }
                .frame(height: 150)
            } else {
                emptyBox
            }
        }
    }

    private func trainingIndexMultiLineCard(_ ds: AnalyticsDataset) -> some View {
        struct SeriesPoint: Identifiable {
            let id = UUID()
            let date: Date
            let series: String
            let value: Double
        }

        var rows: [SeriesPoint] = []
        for (label, stats) in [
            ("训练指数", ds.trainingIndex),
            ("体能指数", ds.fitnessIndex),
            ("疲劳指数", ds.fatigueIndex)
        ] {
            for m in stats?.daily ?? [] {
                if let d = m.parsedDate, let v = m.displayValue {
                    rows.append(SeriesPoint(date: d, series: label, value: v))
                }
            }
        }

        return DashCard(title: "训练指数 / 体能 / 疲劳", icon: "chart.line.uptrend.xyaxis", accent: .blue) {
            if !rows.isEmpty {
                Chart(rows) { pt in
                    LineMark(x: .value("日期", pt.date), y: .value("指数", pt.value))
                        .foregroundStyle(by: .value("指标", pt.series))
                        .lineStyle(StrokeStyle(lineWidth: 2))
                }
                .chartForegroundStyleScale([
                    "训练指数": Color.blue,
                    "体能指数": Color.cyan,
                    "疲劳指数": Color.purple
                ])
                .frame(height: 150)
            } else {
                emptyBox
            }
        }
    }

    private func hrvBaselineCard(_ stats: HealthMetricStats?) -> some View {
        let items = stats?.daily ?? []
        return DashCard(
            title: "睡眠 HRV（含基准范围）",
            icon: "waveform.path.ecg",
            accent: .teal,
            trailing: stats?.overallAvg.map { String(format: "均值 %.0f ms", $0) }
        ) {
            if !items.isEmpty {
                Chart(items) { item in
                    if let d = item.parsedDate {
                        if let lo = item.baselineMin, let hi = item.baselineMax {
                            AreaMark(
                                x: .value("日期", d),
                                yStart: .value("下限", lo),
                                yEnd: .value("上限", hi)
                            )
                            .foregroundStyle(.teal.opacity(0.16))
                        }
                        if let v = item.displayValue {
                            LineMark(x: .value("日期", d), y: .value("HRV", v))
                                .foregroundStyle(.teal)
                                .lineStyle(StrokeStyle(lineWidth: 2))
                            PointMark(x: .value("日期", d), y: .value("HRV", v))
                                .foregroundStyle(.teal)
                                .symbolSize(16)
                        }
                    }
                }
                .chartYScale(domain: .automatic(includesZero: false))
                .frame(height: 150)
            } else {
                emptyBox
            }
        }
    }

    private func sleepTrendCard(_ records: [SleepRecord]) -> some View {
        let avgScore: Double? = {
            let scores = records.compactMap(\.sleepScore)
            guard !scores.isEmpty else { return nil }
            return Double(scores.reduce(0, +)) / Double(scores.count)
        }()
        return DashCard(
            title: "睡眠得分与时长",
            icon: "bed.double.fill",
            accent: .indigo,
            trailing: avgScore.map { String(format: "均分 %.0f", $0) }
        ) {
            if !records.isEmpty {
                Chart(records) { r in
                    if let d = r.endTime ?? r.startTime, let score = r.sleepScore {
                        BarMark(x: .value("日期", d), y: .value("评分", score))
                            .foregroundStyle(.indigo.opacity(0.75))
                            .cornerRadius(3)
                    }
                }
                .chartYScale(domain: 0...100)
                .frame(height: 150)
            } else {
                emptyBox
            }
        }
    }

    private func paceZonesCard(_ ds: AnalyticsDataset) -> some View {
        let zones = ds.aggregatedPaceZones
        let hasData = zones.contains { $0.seconds > 0 }
        let colors: [Color] = [.red, .orange, .yellow, .green, .blue]

        return DashCard(title: "配速区间分布", icon: "chart.pie.fill", accent: .orange) {
            if hasData {
                VStack(spacing: 8) {
                    ForEach(Array(zones.enumerated()), id: \.element.key) { idx, z in
                        HStack(spacing: 8) {
                            Text(z.label)
                                .font(.caption)
                                .frame(width: 72, alignment: .leading)
                            GeometryReader { geo in
                                ZStack(alignment: .leading) {
                                    RoundedRectangle(cornerRadius: 4)
                                        .fill(Color.secondary.opacity(0.14))
                                    RoundedRectangle(cornerRadius: 4)
                                        .fill(colors[idx % colors.count])
                                        .frame(width: max(2, geo.size.width * z.ratio))
                                }
                            }
                            .frame(height: 10)
                            Text(String(format: "%.1f%%", z.ratio * 100))
                                .font(.caption2.monospacedDigit())
                                .frame(width: 42, alignment: .trailing)
                            Text(HealthFormat.raceDuration(z.seconds))
                                .font(.caption2.monospacedDigit())
                                .foregroundStyle(.secondary)
                                .frame(width: 56, alignment: .trailing)
                        }
                    }
                }
                .frame(height: 150)
            } else {
                emptyBox
            }
        }
    }

    private var emptyBox: some View {
        Text("所选区间暂无数据")
            .font(.caption)
            .foregroundStyle(.secondary)
            .frame(maxWidth: .infinity, minHeight: 150, alignment: .center)
    }
}
