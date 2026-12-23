import Charts
import SwiftUI

enum AnalyticsPreset: String, CaseIterable, Identifiable {
    case oneWeek = "1 周"
    case fourWeeks = "4 周"
    case halfYear = "半年"
    case oneYear = "1 年"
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

    private var subtitleText: String {
        guard let ds = store.analyticsDataset else { return "选择时间范围查看健康与训练趋势" }
        return "\(HealthFormat.dayKey(ds.startDate)) — \(HealthFormat.dayKey(ds.endDate))"
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                ApplePageHeader(title: "数据分析", subtitle: subtitleText) {
                    rangeControls
                }

                if store.isLoadingAnalytics {
                    VStack(spacing: 10) {
                        ProgressView()
                        Text("正在查询所选时间范围的数据…")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity, minHeight: 360)
                } else if let ds = store.analyticsDataset {
                    WearBarGlassGroup(spacing: 14) {
                        LazyVGrid(columns: columns, spacing: 14) {
                            gradientLineCard(
                                title: "跑步能力（跑力指数）",
                                icon: "speedometer",
                                accent: .orange,
                                stats: ds.runningAbility,
                                unit: ""
                            )
                            gradientLineCard(
                                title: "训练负荷趋势",
                                icon: "flame.fill",
                                accent: .pink,
                                stats: ds.trainingLoad,
                                unit: ""
                            )
                            trainingIndexMultiLineCard(ds)
                            gradientLineCard(
                                title: "静息心率",
                                icon: "heart.fill",
                                accent: .red,
                                stats: ds.restingHR,
                                unit: "bpm"
                            )
                            hrvBaselineCard(ds.hrv)
                            sleepTrendCard(ds.sleepRecords)
                            paceZonesCard(ds)
                            gradientLineCard(
                                title: "体重趋势",
                                icon: "scalemass.fill",
                                accent: .mint,
                                stats: ds.bodyWeight,
                                unit: "kg"
                            )
                        }
                    }
                } else {
                    Text("请选择时间范围加载分析数据")
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, minHeight: 360)
                }
            }
            .padding(.horizontal, 24)
            .padding(.vertical, 20)
        }
    }

    private var rangeControls: some View {
        HStack(spacing: 10) {
            Picker("范围", selection: $preset) {
                ForEach(AnalyticsPreset.allCases) { p in
                    Text(p.rawValue).tag(p)
                }
            }
            .pickerStyle(.segmented)
            .frame(width: 280)
            .onChange(of: preset) { _, newValue in
                if let days = newValue.dayCount {
                    let (s, e) = HTCClient.dateRange(days: days)
                    customStart = s
                    customEnd = e
                    Task { await store.fetchAnalyticsRange(startDate: s, endDate: e) }
                }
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
                .wearBarGlassButton(prominent: true)
                .controlSize(.small)
            }
        }
    }

    private func gradientLineCard(
        title: String,
        icon: String,
        accent: Color,
        stats: HealthMetricStats?,
        unit: String
    ) -> some View {
        let points = (stats?.daily ?? []).compactMap { m -> (String, Double)? in
            guard let v = m.displayValue else { return nil }
            return (shortDayLabel(m.day), v)
        }
        let trailing = stats?.overallAvg.map {
            unit.isEmpty ? String(format: "均值 %.1f", $0) : String(format: "均值 %.1f %@", $0, unit)
        }
        return DashCard(title: title, icon: icon, accent: accent, trailing: trailing) {
            if !points.isEmpty {
                Chart(points, id: \.0) { item in
                    AreaMark(x: .value("日期", item.0), y: .value("值", item.1))
                        .interpolationMethod(.catmullRom)
                        .foregroundStyle(
                            LinearGradient(
                                colors: [accent.opacity(0.22), accent.opacity(0.0)],
                                startPoint: .top,
                                endPoint: .bottom
                            )
                        )
                    LineMark(x: .value("日期", item.0), y: .value("值", item.1))
                        .interpolationMethod(.catmullRom)
                        .foregroundStyle(accent)
                        .lineStyle(StrokeStyle(lineWidth: 2.2, lineCap: .round))
                    PointMark(x: .value("日期", item.0), y: .value("值", item.1))
                        .foregroundStyle(accent)
                        .symbolSize(20)
                }
                .chartYScale(domain: .automatic(includesZero: false))
                .chartYAxis {
                    AxisMarks {
                        AxisGridLine(stroke: StrokeStyle(lineWidth: 0.5))
                            .foregroundStyle(Color.primary.opacity(0.06))
                        AxisValueLabel().font(.caption2)
                    }
                }
                .chartXAxis {
                    AxisMarks(values: .automatic(desiredCount: 6)) {
                        AxisValueLabel().font(.caption2)
                    }
                }
                .frame(maxHeight: .infinity)
            } else {
                emptyBox
            }
        }
        .frame(height: 228)
    }

    private func trainingIndexMultiLineCard(_ ds: AnalyticsDataset) -> some View {
        struct SeriesPoint: Identifiable {
            let id = UUID()
            let dayLabel: String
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
                if let v = m.displayValue {
                    rows.append(SeriesPoint(dayLabel: shortDayLabel(m.day), series: label, value: v))
                }
            }
        }

        return DashCard(title: "训练指数 / 体能 / 疲劳", icon: "chart.line.uptrend.xyaxis", accent: .blue) {
            if !rows.isEmpty {
                Chart(rows) { pt in
                    LineMark(x: .value("日期", pt.dayLabel), y: .value("指数", pt.value))
                        .interpolationMethod(.catmullRom)
                        .foregroundStyle(by: .value("指标", pt.series))
                        .lineStyle(StrokeStyle(lineWidth: 2.2, lineCap: .round))
                }
                .chartForegroundStyleScale([
                    "训练指数": Color.blue,
                    "体能指数": Color.cyan,
                    "疲劳指数": Color.purple
                ])
                .chartYAxis {
                    AxisMarks {
                        AxisGridLine(stroke: StrokeStyle(lineWidth: 0.5))
                            .foregroundStyle(Color.primary.opacity(0.06))
                        AxisValueLabel().font(.caption2)
                    }
                }
                .chartXAxis {
                    AxisMarks(values: .automatic(desiredCount: 6)) {
                        AxisValueLabel().font(.caption2)
                    }
                }
                .frame(maxHeight: .infinity)
            } else {
                emptyBox
            }
        }
        .frame(height: 228)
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
                    let label = shortDayLabel(item.day)
                    if let lo = item.baselineMin, let hi = item.baselineMax {
                        AreaMark(
                            x: .value("日期", label),
                            yStart: .value("下限", lo),
                            yEnd: .value("上限", hi)
                        )
                        .foregroundStyle(.teal.opacity(0.14))
                    }
                    if let v = item.displayValue {
                        LineMark(x: .value("日期", label), y: .value("HRV", v))
                            .interpolationMethod(.catmullRom)
                            .foregroundStyle(.teal)
                            .lineStyle(StrokeStyle(lineWidth: 2.2, lineCap: .round))
                        PointMark(x: .value("日期", label), y: .value("HRV", v))
                            .foregroundStyle(.teal)
                            .symbolSize(18)
                    }
                }
                .chartYScale(domain: .automatic(includesZero: false))
                .chartYAxis {
                    AxisMarks {
                        AxisGridLine(stroke: StrokeStyle(lineWidth: 0.5))
                            .foregroundStyle(Color.primary.opacity(0.06))
                        AxisValueLabel().font(.caption2)
                    }
                }
                .chartXAxis {
                    AxisMarks(values: .automatic(desiredCount: 6)) {
                        AxisValueLabel().font(.caption2)
                    }
                }
                .frame(maxHeight: .infinity)
            } else {
                emptyBox
            }
        }
        .frame(height: 228)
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
                        BarMark(x: .value("日期", HealthFormat.shortMonthDay(d)), y: .value("评分", score))
                            .foregroundStyle(.indigo.gradient)
                            .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
                    }
                }
                .chartYScale(domain: 0...100)
                .chartYAxis {
                    AxisMarks {
                        AxisGridLine(stroke: StrokeStyle(lineWidth: 0.5))
                            .foregroundStyle(Color.primary.opacity(0.06))
                        AxisValueLabel().font(.caption2)
                    }
                }
                .chartXAxis {
                    AxisMarks(values: .automatic(desiredCount: 6)) {
                        AxisValueLabel().font(.caption2)
                    }
                }
                .frame(maxHeight: .infinity)
            } else {
                emptyBox
            }
        }
        .frame(height: 228)
    }

    private func paceZonesCard(_ ds: AnalyticsDataset) -> some View {
        let zones = ds.aggregatedPaceZones
        let hasData = zones.contains { $0.seconds > 0 }
        let colors: [Color] = [.red, .orange, .yellow, .green, .blue]

        return DashCard(title: "配速区间分布", icon: "chart.pie.fill", accent: .orange) {
            if hasData {
                VStack(spacing: 11) {
                    ForEach(Array(zones.enumerated()), id: \.element.key) { idx, z in
                        HStack(spacing: 8) {
                            Text(z.label)
                                .font(.caption.weight(.medium))
                                .frame(width: 72, alignment: .leading)
                            GeometryReader { geo in
                                ZStack(alignment: .leading) {
                                    Capsule().fill(Color.primary.opacity(0.08))
                                    Capsule()
                                        .fill(colors[idx % colors.count].gradient)
                                        .frame(width: max(4, geo.size.width * z.ratio))
                                }
                            }
                            .frame(height: 9)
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
                .frame(maxHeight: .infinity, alignment: .center)
            } else {
                emptyBox
            }
        }
        .frame(height: 228)
    }

    private func shortDayLabel(_ day: String) -> String {
        let parts = day.split(separator: "-")
        guard parts.count == 3 else { return day }
        return "\(parts[1])/\(parts[2])"
    }

    private var emptyBox: some View {
        Text("所选区间暂无数据")
            .font(.caption)
            .foregroundStyle(.secondary)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
    }
}
