import Charts
import SwiftUI

struct AnalyticsTab: View {
    @ObservedObject var store: HealthStore

    @State private var customStart: Date
    @State private var customEnd: Date
    @State private var range: AnalyticsRange
    @State private var queryID = 0

    init(store: HealthStore) {
        self.store = store
        let bounds: AnalyticsRange
        if let days = store.analyticsPreset.dayCount {
            let (start, end) = HTCClient.dateRange(days: days)
            bounds = AnalyticsRange(start: start, end: end)
        } else {
            bounds = store.analyticsRange
        }
        _range = State(initialValue: bounds)
        _customStart = State(initialValue: bounds.start)
        _customEnd = State(initialValue: bounds.end)
    }

    private var subtitleText: String {
        let dates = "\(HealthFormat.dayKey(range.start)) — \(HealthFormat.dayKey(range.end))"
        if store.isLoadingAnalytics { return dates + " · 正在更新 · 显示已有记录" }
        if let notice = store.analyticsNotice { return dates + " · " + notice }
        return dates
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                ApplePageHeader(title: "数据分析", subtitle: subtitleText) {
                    rangeControls
                }
                if let dataset = store.analyticsDataset,
                   dataset.startDate == range.start, dataset.endDate == range.end {
                    AnalyticsGrid(ds: dataset, updating: store.isLoadingAnalytics).equatable()
                } else {
                    Text(store.isLoadingAnalytics ? "正在读取记录…" : "所选区间暂无本地记录")
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, minHeight: 360)
                }
            }
            .padding(.horizontal, 24)
            .padding(.vertical, 20)
        }
        .task(id: queryID) {
            await store.fetchAnalyticsRange(startDate: range.start, endDate: range.end)
        }
    }

    private func selectRange(start: Date, end: Date) {
        range = AnalyticsRange(start: start, end: end)
        store.selectAnalyticsRange(range)
        queryID += 1
    }

    private var rangeControls: some View {
        HStack(spacing: 10) {
            Picker("范围", selection: $store.analyticsPreset) {
                ForEach(AnalyticsPreset.allCases) { p in
                    Text(p.rawValue).tag(p)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .frame(width: 280)
            .onChange(of: store.analyticsPreset) { _, newValue in
                if let days = newValue.dayCount {
                    let (start, end) = HTCClient.dateRange(days: days)
                    selectRange(start: start, end: end)
                    customStart = range.start
                    customEnd = range.end
                }
            }

            if store.analyticsPreset == .custom {
                HStack(spacing: 10) {
                    DatePicker("起", selection: $customStart, in: ...Date(), displayedComponents: .date)
                        .labelsHidden()
                    Text("—").foregroundStyle(.secondary)
                    DatePicker("止", selection: $customEnd, in: ...Date(), displayedComponents: .date)
                        .labelsHidden()
                    Button("查询") {
                        selectRange(start: customStart, end: customEnd)
                    }
                    .disabled(customStart > customEnd)
                    .wearBarGlassButton(prominent: true)
                    .controlSize(.small)
                }
                .transition(.opacity.combined(with: .move(edge: .trailing)))
            }
        }
        .animation(WearBarMotion.snappy, value: store.analyticsPreset)
    }
}

struct AnalyticsGrid: View, Equatable {
    let ds: AnalyticsDataset
    let updating: Bool

    private let columns = [
        GridItem(.flexible(), spacing: 14),
        GridItem(.flexible(), spacing: 14)
    ]

    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.ds == rhs.ds && lhs.updating == rhs.updating
    }

    var body: some View {
        LazyVGrid(columns: columns, spacing: 14) {
            gradientLineCard(
                title: "跑步能力（跑力指数）",
                icon: "speedometer",
                accent: .orange,
                stats: ds.runningAbility,
                unit: "",
                delay: 0.06
            )
            .wearBarStaggeredAppear(index: 0)
            gradientLineCard(
                title: "训练负荷趋势",
                icon: "flame.fill",
                accent: .pink,
                stats: ds.trainingLoad,
                unit: "",
                delay: 0.10
            )
            .wearBarStaggeredAppear(index: 1)
            trainingIndexMultiLineCard(ds)
                .wearBarStaggeredAppear(index: 2)
            gradientLineCard(
                title: "静息心率",
                icon: "heart.fill",
                accent: .red,
                stats: ds.restingHR,
                unit: "bpm",
                delay: 0.18
            )
            .wearBarStaggeredAppear(index: 3)
            hrvBaselineCard(ds.hrv)
                .wearBarStaggeredAppear(index: 4)
            sleepTrendCard(ds.sleepRecords)
                .wearBarStaggeredAppear(index: 5)
            paceZonesCard(ds)
                .wearBarStaggeredAppear(index: 6)
            gradientLineCard(
                title: "体重趋势",
                icon: "scalemass.fill",
                accent: .mint,
                stats: ds.bodyWeight,
                unit: "kg",
                delay: 0.34
            )
            .wearBarStaggeredAppear(index: 7)
        }
    }

    private struct Point {
        let date: Date
        let value: Double
        let segment: String
    }

    private struct Band {
        let date: Date
        let low: Double
        let high: Double
        let segment: String
    }

    // Use real dates and separate disjoint runs. Missing days must not turn
    // into zeros or a continuous line across an unobserved time span.
    private func points(_ stats: HealthMetricStats?) -> [Point] {
        dated(stats) { metric, date, segment in
            metric.avg.map { Point(date: date, value: $0, segment: segment) }
        }
    }

    private func dated<T>(_ stats: HealthMetricStats?, make: (DailyMetric, Date, String) -> T?) -> [T] {
        let format = Date.ISO8601FormatStyle(timeZone: .current).year().month().day()
        let calendar = Calendar.current
        var previous: Date?
        var segment = ""
        var result: [T] = []
        for metric in stats?.daily ?? [] {
            guard let date = try? format.parse(metric.day) else { continue }
            if previous.flatMap({ calendar.date(byAdding: .day, value: 1, to: $0) }) != date {
                segment = "\(metric.metricType)-\(metric.day)"
            }
            guard let midpoint = calendar.date(byAdding: .hour, value: 12, to: date) else { continue }
            if let point = make(metric, midpoint, segment) {
                result.append(point)
                previous = date
            }
        }
        return result
    }

    private var domain: ClosedRange<Date> {
        ds.startDate...ds.endDate
    }

    private func chartTrigger(count: Int) -> String {
        "\(ds.startDate.timeIntervalSince1970)-\(ds.endDate.timeIntervalSince1970)-\(count)"
    }

    private func gradientLineCard(
        title: String,
        icon: String,
        accent: Color,
        stats: HealthMetricStats?,
        unit: String,
        delay: Double
    ) -> some View {
        let rows = points(stats)
        let trailing = stats?.overallAvg.map {
            unit.isEmpty ? String(format: "均值 %.1f", $0) : String(format: "均值 %.1f %@", $0, unit)
        }
        return DashCard(title: title, icon: icon, accent: accent, trailing: trailing) {
            if !rows.isEmpty {
                Chart {
                    AreaPlot(rows, x: .value("日期", \.date), y: .value("值", \.value),
                             series: .value("区间", \.segment), stacking: .unstacked)
                        .foregroundStyle(LinearGradient(colors: [accent.opacity(0.22), accent.opacity(0)],
                                                        startPoint: .top, endPoint: .bottom))
                    trend(rows, color: accent)
                }
                .chartYScale(domain: .automatic(includesZero: false))
                .trendAxes(domain)
                .wearBarChartReveal(direction: .leadingToTrailing, delay: delay, trigger: chartTrigger(count: rows.count))
            } else {
                emptyBox
            }
        }
        .frame(height: 228)
    }

    @ChartContentBuilder
    private func trend(_ rows: [Point], color: Color) -> some ChartContent {
        LinePlot(rows, x: .value("日期", \.date), y: .value("值", \.value),
                 series: .value("区间", \.segment))
            .foregroundStyle(color)
            .lineStyle(StrokeStyle(lineWidth: 2, lineCap: .round))
        PointPlot(rows, x: .value("日期", \.date), y: .value("值", \.value))
            .foregroundStyle(color)
            .symbolSize(rows.count > 60 ? 5 : 18)
    }

    private func trainingIndexMultiLineCard(_ ds: AnalyticsDataset) -> some View {
        let training = points(ds.trainingIndex)
        let fitness = points(ds.fitnessIndex)
        let fatigue = points(ds.fatigueIndex)
        return DashCard(title: "训练指数 / 体能 / 疲劳", icon: "chart.line.uptrend.xyaxis", accent: .blue) {
            if !training.isEmpty || !fitness.isEmpty || !fatigue.isEmpty {
                Chart {
                    trend(training, color: .blue)
                    trend(fitness, color: .cyan)
                    trend(fatigue, color: .purple)
                }
                .trendAxes(domain)
                .wearBarChartReveal(
                    direction: .leadingToTrailing,
                    delay: 0.14,
                    trigger: chartTrigger(count: training.count + fitness.count + fatigue.count)
                )
                HStack(spacing: 12) {
                    Label("训练指数", systemImage: "circle.fill").foregroundStyle(.blue)
                    Label("体能指数", systemImage: "circle.fill").foregroundStyle(.cyan)
                    Label("疲劳指数", systemImage: "circle.fill").foregroundStyle(.purple)
                }
                .font(.caption2)
            } else {
                emptyBox
            }
        }
        .frame(height: 228)
    }

    private func hrvBaselineCard(_ stats: HealthMetricStats?) -> some View {
        let rows = points(stats)
        let band: [Band] = dated(stats) { metric, date, segment in
            guard let low = metric.baselineMin, let high = metric.baselineMax else { return nil }
            return Band(date: date, low: low, high: high, segment: segment)
        }
        return DashCard(
            title: "睡眠 HRV（含基准范围）",
            icon: "waveform.path.ecg",
            accent: .teal,
            trailing: stats?.overallAvg.map { String(format: "均值 %.0f ms", $0) }
        ) {
            if !rows.isEmpty || !band.isEmpty {
                Chart {
                    AreaPlot(band, x: .value("日期", \.date), yStart: .value("下限", \.low),
                             yEnd: .value("上限", \.high), series: .value("区间", \.segment))
                        .foregroundStyle(.teal.opacity(0.14))
                    trend(rows, color: .teal)
                }
                .chartYScale(domain: .automatic(includesZero: false))
                .trendAxes(domain)
                .wearBarChartReveal(
                    direction: .leadingToTrailing,
                    delay: 0.22,
                    trigger: chartTrigger(count: rows.count + band.count)
                )
            } else {
                emptyBox
            }
        }
        .frame(height: 228)
    }

    private func sleepTrendCard(_ records: [SleepRecord]) -> some View {
        let scores = records.compactMap { record -> Point? in
            guard let date = record.wakeupTime ?? record.endTime, let score = record.sleepScore else { return nil }
            return Point(date: Calendar.current.startOfDay(for: date), value: Double(score), segment: "sleep")
        }
        let average = scores.isEmpty ? nil : scores.map(\.value).reduce(0, +) / Double(scores.count)
        return DashCard(
            title: "夜间睡眠得分",
            icon: "bed.double.fill",
            accent: .indigo,
            trailing: average.map { String(format: "均分 %.0f", $0) }
        ) {
            if !scores.isEmpty {
                Chart(scores, id: \.date) { score in
                    BarMark(x: .value("日期", score.date, unit: .day), y: .value("评分", score.value))
                        .foregroundStyle(.indigo.gradient)
                }
                .chartYScale(domain: 0...100)
                .trendAxes(domain)
                .wearBarChartReveal(
                    direction: .bottomToTop,
                    delay: 0.26,
                    trigger: chartTrigger(count: scores.count)
                )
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
                            AnimatedPaceBar(
                                ratio: z.ratio,
                                color: colors[idx % colors.count]
                            )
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

    private var emptyBox: some View {
        Text(updating ? "正在更新记录…" : "所选区间暂无数据")
            .font(.caption)
            .foregroundStyle(.secondary)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
    }
}

private extension View {
    func trendAxes(_ domain: ClosedRange<Date>) -> some View {
        let calendar = Calendar.current
        let first = domain.lowerBound
        let last = domain.upperBound
        let end = calendar.dateInterval(of: .day, for: last)?.end ?? last
        let span = calendar.dateComponents([.day], from: first, to: last).day ?? 0
        let divisions = min(4, span)
        let ticks = (0...divisions).compactMap { index -> Date? in
            let day = index * span / max(1, divisions)
            return calendar.date(byAdding: DateComponents(day: day, hour: 12), to: first)
        }
        return chartXScale(domain: first...end)
            .chartXAxis {
                AxisMarks(values: ticks) { tick in
                    let anchor: UnitPoint = divisions == 0 ? .top :
                        (tick.index == 0 ? .topLeading : (tick.index == divisions ? .topTrailing : .top))
                    AxisValueLabel(format: .dateTime.month(.twoDigits).day(.twoDigits), centered: false, anchor: anchor)
                        .font(.caption2)
                }
            }
            .chartYAxis {
                AxisMarks {
                    AxisGridLine(stroke: StrokeStyle(lineWidth: 0.5))
                        .foregroundStyle(Color.primary.opacity(0.06))
                    AxisValueLabel().font(.caption2)
                }
            }
            .frame(maxHeight: .infinity)
    }
}

private struct AnimatedPaceBar: View {
    let ratio: Double
    let color: Color
    var minWidth: CGFloat = 4
    var showTrack: Bool = true

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var animatedRatio: Double = 0

    var body: some View {
        let clamped = max(0, min(1, ratio))
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                if showTrack {
                    Capsule().fill(Color.primary.opacity(0.08))
                }
                Capsule()
                    .fill(color.gradient)
                    .frame(width: max(minWidth, geo.size.width * animatedRatio))
            }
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
