import Charts
import SwiftUI

struct DashboardOverviewTab: View {
    @ObservedObject var store: HealthStore

    private static let headerDateFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "zh_CN")
        f.dateFormat = "yyyy年M月d日 EEEE"
        return f
    }()

    private var selectedDayKey: String {
        HealthFormat.dayKey(store.selectedOverviewDate)
    }

    private var isViewingToday: Bool {
        selectedDayKey == HealthFormat.dayKey(Date())
    }

    private var overviewDateBinding: Binding<Date> {
        Binding(
            get: { store.selectedOverviewDate },
            set: { newDate in
                let now = Date()
                store.selectedOverviewDate = newDate > now ? now : newDate
            }
        )
    }

    private func shiftOverviewDay(_ delta: Int) {
        guard let next = Calendar.current.date(byAdding: .day, value: delta, to: store.selectedOverviewDate) else { return }
        let now = Date()
        store.selectedOverviewDate = next > now ? now : next
    }

    private var headerSubtitle: String {
        let base = Self.headerDateFormatter.string(from: store.selectedOverviewDate)
        if isViewingToday {
            if let fetched = store.snapshot?.fetchedAt {
                return "\(base) · 更新于 \(HealthFormat.shortTime(fetched))"
            }
            return base
        }
        return "\(base) · 历史回看"
    }

    var body: some View {
        ScrollView {
            if let snap = store.snapshot {
                VStack(alignment: .leading, spacing: 18) {
                    ApplePageHeader(title: "仪表盘", subtitle: headerSubtitle) {
                        HStack(spacing: 8) {
                            if store.loadingMonthKey != nil {
                                ProgressView()
                                    .controlSize(.small)
                            }
                            Button { shiftOverviewDay(-1) } label: {
                                Image(systemName: "chevron.left")
                            }
                            .wearBarGlassButton()
                            .controlSize(.small)

                            DatePicker("", selection: overviewDateBinding, in: ...Date(), displayedComponents: .date)
                                .labelsHidden()
                                .datePickerStyle(.compact)

                            Button { shiftOverviewDay(1) } label: {
                                Image(systemName: "chevron.right")
                            }
                            .wearBarGlassButton()
                            .controlSize(.small)
                            .disabled(isViewingToday)

                            if !isViewingToday {
                                Button("今天") {
                                    store.selectedOverviewDate = Date()
                                }
                                .wearBarGlassButton(prominent: true)
                                .controlSize(.small)
                            }
                        }
                    }

                    // Row 1: Compact Apple Health KPI Strip (4 equal cards, 114pt)
                    HStack(spacing: 14) {
                        runningAbilityKPICard(snap)
                        trainingIndexKPICard(snap)
                        vo2MaxKPICard(snap)
                        weightKPICard(snap)
                    }
                    .frame(height: 114)

                    // Row 2: Sleep & Recovery Hero Charts (3 equal cards, 240pt)
                    HStack(spacing: 14) {
                        sleepOverviewCard(snap.sleepRecord(forDay: selectedDayKey) ?? (isViewingToday ? snap.latestSleep : nil))
                        restingHRCard(snap.restingHR)
                        hrvCard(snap.hrv)
                    }
                    .frame(height: 240)

                    // Row 3: Load Trend, Recent Activities, Predictions (3 equal cards, 224pt)
                    HStack(spacing: 14) {
                        trainingLoadCard(snap.trainingLoadStats)
                        recentActivitiesCard(snap)
                        predictionsCard(snap.athleticPerformance)
                    }
                    .frame(height: 224)

                    // Row 4: Heart Rate Zones & Personal Bests (2 equal cards, 196pt)
                    HStack(spacing: 14) {
                        heartRateZonesCard(snap.bodySnapshot?.heartRateZones)
                        personalBestsCard(snap.personalBests)
                    }
                    .frame(height: 196)
                }
                .padding(.horizontal, 24)
                .padding(.vertical, 20)
            } else {
                VStack(spacing: 10) {
                    ProgressView()
                    Text("正在加载仪表盘数据…")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, minHeight: 420)
            }
        }
        .onChange(of: store.selectedOverviewDate) { _, newValue in
            Task { await store.ensureMonthLoaded(for: newValue) }
        }
    }

    // MARK: - Row 1: Compact KPI Cards

    private func runningAbilityKPICard(_ snap: TodaySnapshot) -> some View {
        let dayRA = snap.runningAbilityStats?.metric(forDay: selectedDayKey)?.displayValue
        let perf = isViewingToday ? snap.athleticPerformance : nil
        let raValue = perf?.runningAbility ?? dayRA
        let gradeText = raValue.map { AthleticPerformance(runningAbility: $0).runningAbilityGrade }
        let rankProgress = (perf?.ranking ?? 0) / 100.0
        let subtitle: String = {
            if let ranking = perf?.ranking {
                return String(format: "超过 %.1f%% 跑者", ranking)
            }
            if !isViewingToday {
                return dayRA != nil ? "当日记录" : "当日无记录"
            }
            return "暂无排名"
        }()

        return DashCard(
            title: "跑力指数",
            icon: "speedometer",
            accent: .orange,
            trailing: gradeText
        ) {
            HStack(alignment: .center) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(raValue.map { String(format: "%.1f", $0) } ?? "--")
                        .font(.system(size: 30, weight: .bold, design: .rounded))
                        .monospacedDigit()
                    Text(subtitle)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                Spacer()
                if perf?.ranking != nil {
                    MetricRingBadge(progress: rankProgress, color: .orange, lineWidth: 5, size: 36)
                }
            }
        }
    }

    private func trainingIndexKPICard(_ snap: TodaySnapshot) -> some View {
        let perf = isViewingToday ? snap.athleticPerformance : nil
        let conditionVal = perf?.condition ?? snap.trainingIndexStats?.metric(forDay: selectedDayKey)?.displayValue
        let fitnessVal = perf?.fitness ?? snap.fitnessIndexStats?.metric(forDay: selectedDayKey)?.displayValue
        let fatigueVal = perf?.fatigue ?? snap.fatigueIndexStats?.metric(forDay: selectedDayKey)?.displayValue
        let label = conditionVal.map { AthleticPerformance(condition: $0).conditionLabel }

        return DashCard(
            title: "训练指数",
            icon: "gauge.with.dots.needle.67percent",
            accent: .blue,
            trailing: label
        ) {
            VStack(alignment: .leading, spacing: 4) {
                Text(conditionVal.map { String(format: "%+.1f", $0) } ?? "--")
                    .font(.system(size: 30, weight: .bold, design: .rounded))
                    .monospacedDigit()
                if let f = fitnessVal, let fa = fatigueVal {
                    HStack(spacing: 6) {
                        softTag(String(format: "体能 %.1f", f), color: .cyan)
                        softTag(String(format: "疲劳 %.1f", fa), color: .purple)
                    }
                } else {
                    Text(isViewingToday ? "暂无体能/疲劳数据" : "当日无体能/疲劳数据")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }
        }
    }

    private func vo2MaxKPICard(_ snap: TodaySnapshot) -> some View {
        let exactMetric = snap.vo2MaxStats?.metric(forDay: selectedDayKey)
        let priorMetric = snap.vo2MaxStats?.latestMetric(onOrBefore: selectedDayKey)
        let displayVal: Int? = {
            if isViewingToday, let latest = snap.bodySnapshot?.vo2Max {
                return latest
            }
            if let v = (exactMetric ?? priorMetric)?.displayValue {
                return Int(v.rounded())
            }
            return nil
        }()
        let subtitle: String = {
            if isViewingToday, let t = snap.bodySnapshot?.vo2MaxTime {
                return "更新于 \(HealthFormat.shortMonthDay(t))"
            }
            if exactMetric != nil {
                return "当日记录"
            }
            if let p = priorMetric {
                return "记录于 \(shortDayLabel(p.day))"
            }
            return "暂无数据"
        }()

        return DashCard(title: "最大摄氧量", icon: "lungs.fill", accent: .mint) {
            VStack(alignment: .leading, spacing: 3) {
                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    Text(displayVal.map(String.init) ?? "--")
                        .font(.system(size: 30, weight: .bold, design: .rounded))
                        .monospacedDigit()
                    Text("ml/kg/min")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
                Text(subtitle)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private func weightKPICard(_ snap: TodaySnapshot) -> some View {
        let exactWeight = snap.bodyWeightStats?.metric(forDay: selectedDayKey)
        let priorWeight = snap.bodyWeightStats?.latestMetric(onOrBefore: selectedDayKey)
        let exactBMI = snap.bmiStats?.metric(forDay: selectedDayKey)
        let priorBMI = snap.bmiStats?.latestMetric(onOrBefore: selectedDayKey)

        let weightVal: Double? = (isViewingToday ? snap.bodySnapshot?.bodyWeightKg : nil) ?? (exactWeight ?? priorWeight)?.displayValue
        let bmiVal: Double? = (isViewingToday ? snap.bodySnapshot?.bmi : nil) ?? (exactBMI ?? priorBMI)?.displayValue
        let subtitle: String = {
            if isViewingToday, let t = snap.bodySnapshot?.weightTime {
                return "记录于 \(HealthFormat.shortMonthDay(t))"
            }
            if exactWeight != nil {
                return "当日记录"
            }
            if let p = priorWeight {
                return "记录于 \(shortDayLabel(p.day))"
            }
            return "暂无记录时间"
        }()

        return DashCard(
            title: "体重 & BMI",
            icon: "scalemass.fill",
            accent: .cyan,
            trailing: bmiVal.map { String(format: "BMI %.1f", $0) }
        ) {
            VStack(alignment: .leading, spacing: 3) {
                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    Text(weightVal.map { String(format: "%.1f", $0) } ?? "--")
                        .font(.system(size: 30, weight: .bold, design: .rounded))
                        .monospacedDigit()
                    Text("kg")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
                Text(subtitle)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
        }
    }

    // MARK: - Row 2: Sleep & Recovery Hero Charts

    private func sleepOverviewCard(_ sleep: SleepRecord?) -> some View {
        DashCard(
            title: isViewingToday ? "昨晚睡眠" : "当日睡眠",
            icon: "bed.double.fill",
            accent: .indigo,
            trailing: sleep?.sleepEfficiencyPercent.map { "效率 \($0)%" }
        ) {
            if let sleep {
                HStack(alignment: .firstTextBaseline) {
                    HStack(alignment: .firstTextBaseline, spacing: 3) {
                        Text(sleep.sleepScore.map(String.init) ?? "--")
                            .font(.system(size: 30, weight: .bold, design: .rounded))
                            .monospacedDigit()
                        Text("分")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    VStack(alignment: .trailing, spacing: 1) {
                        Text(HealthFormat.sleepDuration(sleep.totalSleepMinutes))
                            .font(.subheadline.weight(.semibold).monospacedDigit())
                        Text("\(HealthFormat.shortTime(sleep.fallAsleepTime)) – \(HealthFormat.shortTime(sleep.wakeupTime))")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                }

                if !sleep.fragments.isEmpty {
                    Chart(sleep.fragments) { frag in
                        RectangleMark(
                            xStart: .value("开始", frag.startTime),
                            xEnd: .value("结束", frag.endTime),
                            y: .value("阶段", sleepStageLabel(frag.state))
                        )
                        .foregroundStyle(sleepStageColor(frag.state))
                        .clipShape(RoundedRectangle(cornerRadius: 3, style: .continuous))
                    }
                    .chartXAxis {
                        AxisMarks(values: .automatic(desiredCount: 4)) {
                            AxisGridLine(stroke: StrokeStyle(lineWidth: 0.5, dash: [3, 3]))
                                .foregroundStyle(Color.primary.opacity(0.06))
                            AxisValueLabel(format: .dateTime.hour().minute())
                                .font(.caption2)
                        }
                    }
                    .chartYAxis {
                        AxisMarks {
                            AxisGridLine(stroke: StrokeStyle(lineWidth: 0.5))
                                .foregroundStyle(Color.primary.opacity(0.05))
                            AxisValueLabel().font(.caption2)
                        }
                    }
                    .frame(maxHeight: .infinity)
                } else {
                    HStack(spacing: 8) {
                        softTag("深睡 \(sleep.deepSleepMinutes.map { "\($0)m" } ?? "--")", color: .indigo)
                        softTag("浅睡 \(sleep.lightSleepMinutes.map { "\($0)m" } ?? "--")", color: .blue)
                        softTag("REM \(sleep.dreamSleepMinutes.map { "\($0)m" } ?? "--")", color: .cyan)
                    }
                }
            } else {
                emptyHint("暂无睡眠记录")
            }
        }
    }

    private func sleepStageLabel(_ state: Int) -> String {
        switch state {
        case 1: return "浅睡"
        case 2: return "深睡"
        case 3: return "REM"
        case 4: return "清醒"
        default: return "其他"
        }
    }

    private func sleepStageColor(_ state: Int) -> Color {
        switch state {
        case 1: return Color(red: 0.04, green: 0.52, blue: 1.0)
        case 2: return Color(red: 0.37, green: 0.36, blue: 0.90)
        case 3: return Color(red: 0.39, green: 0.82, blue: 1.0)
        case 4: return .orange
        default: return .gray
        }
    }

    private func restingHRCard(_ stats: HealthMetricStats?) -> some View {
        let recent = stats?.trailingDaily(endingOn: selectedDayKey, limit: 7) ?? []
        let primary = stats?.metric(forDay: selectedDayKey) ?? (isViewingToday ? stats?.latestDaily : nil)
        let vals = recent.compactMap(\.displayValue)
        let rangeText: String? = {
            guard let lo = vals.min(), let hi = vals.max() else { return nil }
            return String(format: "7日 %.0f–%.0f", lo, hi)
        }()
        return DashCard(title: "静息心率", icon: "heart.fill", accent: .red, trailing: rangeText) {
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(primary?.avg.map { "\(Int($0.rounded()))" } ?? "--")
                    .font(.system(size: 30, weight: .bold, design: .rounded))
                    .monospacedDigit()
                Text("bpm")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            if !recent.isEmpty {
                Chart(recent) { item in
                    if let v = item.displayValue {
                        let label = shortDayLabel(item.day)
                        AreaMark(x: .value("日期", label), y: .value("bpm", v))
                            .interpolationMethod(.catmullRom)
                            .foregroundStyle(
                                LinearGradient(
                                    colors: [.red.opacity(0.22), .red.opacity(0.0)],
                                    startPoint: .top,
                                    endPoint: .bottom
                                )
                            )
                        LineMark(x: .value("日期", label), y: .value("bpm", v))
                            .interpolationMethod(.catmullRom)
                            .foregroundStyle(.red)
                            .lineStyle(StrokeStyle(lineWidth: 2.2, lineCap: .round))
                        PointMark(x: .value("日期", label), y: .value("bpm", v))
                            .foregroundStyle(.red)
                            .symbolSize(26)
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
                    AxisMarks {
                        AxisValueLabel().font(.caption2)
                    }
                }
                .frame(maxHeight: .infinity)
            } else {
                emptyHint("暂无静息心率数据")
            }
        }
    }

    private func hrvCard(_ stats: HealthMetricStats?) -> some View {
        let recent = stats?.trailingDaily(endingOn: selectedDayKey, limit: 7) ?? []
        let primary = stats?.metric(forDay: selectedDayKey) ?? (isViewingToday ? stats?.latestDaily : nil)
        let recentVals = recent.compactMap(\.displayValue)
        let baselineText: String? = {
            if let lo = primary?.baselineMin, let hi = primary?.baselineMax {
                return String(format: "基准 %.0f–%.0f", lo, hi)
            }
            guard !recentVals.isEmpty else { return nil }
            let avg = recentVals.reduce(0, +) / Double(recentVals.count)
            return String(format: "7日均 %.0f", avg)
        }()
        return DashCard(title: "睡眠 HRV", icon: "waveform.path.ecg", accent: .teal, trailing: baselineText) {
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(primary?.avg.map { String(format: "%.0f", $0) } ?? "--")
                    .font(.system(size: 30, weight: .bold, design: .rounded))
                    .monospacedDigit()
                Text("ms")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            if !recent.isEmpty {
                Chart(recent) { item in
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
                            .symbolSize(26)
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
                    AxisMarks {
                        AxisValueLabel().font(.caption2)
                    }
                }
                .frame(maxHeight: .infinity)
            } else {
                emptyHint("暂无 HRV 数据")
            }
        }
    }

    // MARK: - Row 3: Load Trend, Recent Activities, Predictions

    private func trainingLoadCard(_ stats: HealthMetricStats?) -> some View {
        let recent = stats?.trailingDaily(endingOn: selectedDayKey, limit: 7) ?? []
        let primary = stats?.metric(forDay: selectedDayKey) ?? (isViewingToday ? stats?.latestDaily : nil)
        let trailingLabel = isViewingToday ? "近 7 日" : "截至 \(shortDayLabel(selectedDayKey))"
        return DashCard(title: "负荷趋势", icon: "flame.fill", accent: .pink, trailing: trailingLabel) {
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(primary?.displayValue.map { String(format: "%.0f", $0) } ?? "--")
                    .font(.system(size: 28, weight: .bold, design: .rounded))
                    .monospacedDigit()
                Text("当前负荷")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            if !recent.isEmpty {
                Chart(recent) { item in
                    if let v = item.displayValue {
                        let label = shortDayLabel(item.day)
                        AreaMark(x: .value("日期", label), y: .value("负荷", v))
                            .interpolationMethod(.catmullRom)
                            .foregroundStyle(
                                LinearGradient(
                                    colors: [.pink.opacity(0.24), .pink.opacity(0.0)],
                                    startPoint: .top,
                                    endPoint: .bottom
                                )
                            )
                        LineMark(x: .value("日期", label), y: .value("负荷", v))
                            .interpolationMethod(.catmullRom)
                            .foregroundStyle(.pink)
                            .lineStyle(StrokeStyle(lineWidth: 2.2, lineCap: .round))
                        PointMark(x: .value("日期", label), y: .value("负荷", v))
                            .foregroundStyle(.pink)
                            .symbolSize(26)
                    }
                }
                .chartYAxis {
                    AxisMarks {
                        AxisGridLine(stroke: StrokeStyle(lineWidth: 0.5))
                            .foregroundStyle(Color.primary.opacity(0.06))
                        AxisValueLabel().font(.caption2)
                    }
                }
                .chartXAxis {
                    AxisMarks {
                        AxisValueLabel().font(.caption2)
                    }
                }
                .frame(maxHeight: .infinity)
            } else {
                emptyHint("暂无训练负荷数据")
            }
        }
    }

    private func recentActivitiesCard(_ snap: TodaySnapshot) -> some View {
        let items = snap.activities(onOrBefore: selectedDayKey, limit: 3)
        return DashCard(title: isViewingToday ? "最近运动" : "截至当日运动", icon: "figure.run", accent: .orange, trailing: "查看详情") {
            if !items.isEmpty {
                VStack(spacing: 6) {
                    ForEach(items) { act in
                        DashboardActivityRow(activity: act) {
                            store.selectedActivityForDetail = act
                            store.selectedDashboardTab = .activities
                        }
                    }
                }
            } else {
                emptyHint("暂无近期运动")
            }
        }
    }

    private func predictionsCard(_ perf: AthleticPerformance?) -> some View {
        let items: [(String, String, Double)] = [
            ("5 公里", "km5", 5.0),
            ("10 公里", "km10", 10.0),
            ("半程马拉松", "halfMarathon", 21.0975),
            ("全程马拉松", "marathon", 42.195)
        ]
        return DashCard(title: "成绩预测", icon: "timer", accent: .purple) {
            if let pred = perf?.predictedTimes, !pred.isEmpty {
                VStack(spacing: 0) {
                    ForEach(Array(items.enumerated()), id: \.element.1) { idx, entry in
                        let (label, key, km) = entry
                        if let sec = pred[key] {
                            HStack {
                                Text(label)
                                    .font(.caption.weight(.medium))
                                Spacer()
                                Text(HealthFormat.raceDuration(sec))
                                    .font(.caption.weight(.bold).monospacedDigit())
                                Text(HealthFormat.pace(sec / km))
                                    .font(.caption2.monospacedDigit())
                                    .foregroundStyle(.purple)
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 2)
                                    .background(Color.purple.opacity(0.12), in: Capsule())
                                    .frame(width: 56, alignment: .center)
                            }
                            .padding(.vertical, 7)
                            if idx < items.count - 1 {
                                Divider().opacity(0.5)
                            }
                        }
                    }
                }
            } else {
                emptyHint("暂无预测成绩")
            }
        }
    }

    // MARK: - Row 4: Heart Rate Zones & Personal Bests

    private func heartRateZonesCard(_ zones: HeartRateZones?) -> some View {
        DashCard(title: "心率区间", icon: "heart.circle.fill", accent: .red, trailing: zones?.maxHR.map { "最大 \($0) bpm" }) {
            if let rows = zones?.zoneRows, !rows.isEmpty {
                VStack(spacing: 8) {
                    ForEach(rows, id: \.name) { row in
                        HStack(spacing: 10) {
                            RoundedRectangle(cornerRadius: 3, style: .continuous)
                                .fill(zoneColor(row.colorName).gradient)
                                .frame(width: 14, height: 8)
                            Text(row.name)
                                .font(.caption.weight(.medium))
                            Spacer()
                            Text("\(row.range) bpm")
                                .font(.caption.monospacedDigit())
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            } else {
                emptyHint("暂无心率区间配置")
            }
        }
    }

    private func zoneColor(_ name: String) -> Color {
        switch name {
        case "red": return .red
        case "orange": return .orange
        case "green": return .green
        case "blue": return .blue
        default: return .gray
        }
    }

    private func personalBestsCard(_ bests: [PersonalBest]) -> some View {
        DashCard(title: "个人最佳 (PB)", icon: "trophy.fill", accent: .yellow) {
            if !bests.isEmpty {
                VStack(spacing: 0) {
                    ForEach(Array(bests.prefix(4).enumerated()), id: \.element.id) { idx, pb in
                        HStack {
                            Text(pb.localizedName)
                                .font(.caption.weight(.medium))
                            Spacer()
                            Text(pb.formattedValue)
                                .font(.caption.weight(.bold).monospacedDigit())
                            if let d = pb.startTime {
                                Text(HealthFormat.shortMonthDay(d))
                                    .font(.caption2.monospacedDigit())
                                    .foregroundStyle(.secondary)
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 2)
                                    .background(Color.primary.opacity(0.06), in: Capsule())
                            }
                        }
                        .padding(.vertical, 6)
                        if idx < min(bests.count, 4) - 1 {
                            Divider().opacity(0.5)
                        }
                    }
                }
            } else {
                emptyHint("暂无个人纪录")
            }
        }
    }

    private func softTag(_ text: String, color: Color) -> some View {
        Text(text)
            .font(.caption2.weight(.medium).monospacedDigit())
            .foregroundStyle(color)
            .padding(.horizontal, 7)
            .padding(.vertical, 2)
            .wearBarGlassPill(tint: color.opacity(0.16))
    }

    private func shortDayLabel(_ day: String) -> String {
        let parts = day.split(separator: "-")
        guard parts.count == 3 else { return day }
        return "\(parts[1])/\(parts[2])"
    }

    private func emptyHint(_ text: String) -> some View {
        Text(text)
            .font(.caption)
            .foregroundStyle(.secondary)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
    }
}

private struct DashboardActivityRow: View {
    let activity: ActivityRecord
    let onTap: () -> Void
    @State private var isHovered = false

    var body: some View {
        Button(action: onTap) {
            HStack(spacing: 10) {
                ZStack {
                    Circle()
                        .fill(Color.orange.opacity(0.15))
                        .frame(width: 30, height: 30)
                    Image(systemName: activity.isRunning ? "figure.run" : "flame.fill")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(.orange)
                }
                VStack(alignment: .leading, spacing: 1) {
                    Text("\(activity.activityTypeName) · \(HealthFormat.distanceKm(activity.distance))")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.primary)
                    Text(HealthFormat.shortDate(activity.startTime))
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Text(HealthFormat.activeDuration(activity.activeTimeMs))
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
                Image(systemName: "chevron.right")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(.tertiary)
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 6)
            .background(
                isHovered ? Color.primary.opacity(0.06) : Color.clear,
                in: RoundedRectangle(cornerRadius: 10, style: .continuous)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
    }
}
