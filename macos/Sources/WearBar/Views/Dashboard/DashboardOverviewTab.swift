import Charts
import SwiftUI

struct DashboardOverviewTab: View {
    @ObservedObject var store: HealthStore

    private let columns = [
        GridItem(.flexible(), spacing: 14),
        GridItem(.flexible(), spacing: 14),
        GridItem(.flexible(), spacing: 14)
    ]

    var body: some View {
        ScrollView {
            if let snap = store.snapshot {
                LazyVGrid(columns: columns, spacing: 14) {
                    recentActivitiesCard(snap)
                    runningAbilityCard(snap)
                    trainingIndexCard(snap)

                    sleepOverviewCard(snap.latestSleep)
                    restingHRCard(snap.restingHR)
                    hrvCard(snap.hrv)

                    trainingLoadCard(snap.trainingLoadStats)
                    vo2AndBodyCard(snap.bodySnapshot)
                    heartRateZonesCard(snap.bodySnapshot?.heartRateZones)

                    predictionsCard(snap.athleticPerformance)
                    personalBestsCard(snap.personalBests)
                }
                .padding(18)
            } else {
                VStack(spacing: 10) {
                    ProgressView()
                    Text("正在加载仪表盘数据…")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, minHeight: 400)
            }
        }
    }

    // MARK: - Sleep Timeline Card

    private func sleepOverviewCard(_ sleep: SleepRecord?) -> some View {
        DashCard(
            title: "昨晚睡眠",
            icon: "bed.double.fill",
            accent: .indigo,
            trailing: sleep?.sleepEfficiencyPercent.map { "效率 \($0)%" }
        ) {
            if let sleep {
                HStack(alignment: .firstTextBaseline) {
                    Text(sleep.sleepScore.map(String.init) ?? "--")
                        .font(.system(size: 30, weight: .bold, design: .rounded))
                    Text("分")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Spacer()
                    VStack(alignment: .trailing, spacing: 2) {
                        Text(HealthFormat.sleepDuration(sleep.totalSleepMinutes))
                            .font(.headline.monospacedDigit())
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
                        .clipShape(RoundedRectangle(cornerRadius: 2))
                    }
                    .chartXAxis {
                        AxisMarks(values: .automatic(desiredCount: 4)) {
                            AxisValueLabel(format: .dateTime.hour().minute())
                                .font(.caption2)
                        }
                    }
                    .chartYAxis {
                        AxisMarks {
                            AxisValueLabel().font(.caption2)
                        }
                    }
                    .frame(height: 110)
                } else {
                    HStack(spacing: 10) {
                        Text("深睡 \(sleep.deepSleepMinutes.map { "\($0)m" } ?? "--")")
                        Text("浅睡 \(sleep.lightSleepMinutes.map { "\($0)m" } ?? "--")")
                        Text("REM \(sleep.dreamSleepMinutes.map { "\($0)m" } ?? "--")")
                    }
                    .font(.caption)
                    .foregroundStyle(.secondary)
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
        case 1: return .blue
        case 2: return .indigo
        case 3: return .cyan
        case 4: return .orange
        default: return .gray
        }
    }

    // MARK: - Resting HR

    private func restingHRCard(_ stats: HealthMetricStats?) -> some View {
        let recent = Array((stats?.daily ?? []).suffix(7))
        let rangeText: String? = stats?.sevenDayMinMax.map {
            String(format: "7日 %.0f–%.0f", $0.0, $0.1)
        }
        return DashCard(title: "静息心率", icon: "heart.fill", accent: .red, trailing: rangeText) {
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(stats?.latestDaily?.avg.map { "\(Int($0.rounded()))" } ?? "--")
                    .font(.system(size: 30, weight: .bold, design: .rounded))
                    .monospacedDigit()
                Text("bpm")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            if !recent.isEmpty {
                Chart(recent) { item in
                    if let v = item.displayValue, let d = item.parsedDate {
                        LineMark(x: .value("日期", d), y: .value("bpm", v))
                            .foregroundStyle(.red)
                            .lineStyle(StrokeStyle(lineWidth: 2))
                        PointMark(x: .value("日期", d), y: .value("bpm", v))
                            .foregroundStyle(.red)
                            .symbolSize(24)
                    }
                }
                .chartYScale(domain: .automatic(includesZero: false))
                .chartXAxis {
                    AxisMarks(values: .automatic(desiredCount: 4)) {
                        AxisValueLabel(format: .dateTime.month().day()).font(.caption2)
                    }
                }
                .frame(height: 110)
            } else {
                emptyHint("暂无静息心率数据")
            }
        }
    }

    // MARK: - HRV with Personal Baseline Band

    private func hrvCard(_ stats: HealthMetricStats?) -> some View {
        let recent = Array((stats?.daily ?? []).suffix(7))
        let baselineText: String? = {
            guard let lo = stats?.latestDaily?.baselineMin,
                  let hi = stats?.latestDaily?.baselineMax else {
                return stats?.sevenDayAverage.map { String(format: "7日均 %.0f", $0) }
            }
            return String(format: "基准 %.0f–%.0f", lo, hi)
        }()
        return DashCard(title: "睡眠 HRV", icon: "waveform.path.ecg", accent: .teal, trailing: baselineText) {
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(stats?.latestDaily?.avg.map { String(format: "%.0f", $0) } ?? "--")
                    .font(.system(size: 30, weight: .bold, design: .rounded))
                    .monospacedDigit()
                Text("ms")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            if !recent.isEmpty {
                Chart(recent) { item in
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
                                .symbolSize(24)
                        }
                    }
                }
                .chartYScale(domain: .automatic(includesZero: false))
                .chartXAxis {
                    AxisMarks(values: .automatic(desiredCount: 4)) {
                        AxisValueLabel(format: .dateTime.month().day()).font(.caption2)
                    }
                }
                .frame(height: 110)
            } else {
                emptyHint("暂无 HRV 数据")
            }
        }
    }

    // MARK: - Running Ability & Training Index

    private func runningAbilityCard(_ snap: TodaySnapshot) -> some View {
        let perf = snap.athleticPerformance
        return DashCard(
            title: "跑力指数",
            icon: "speedometer",
            accent: .orange,
            trailing: perf.map(\.runningAbilityGrade)
        ) {
            if let ra = perf?.runningAbility {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(String(format: "%.1f", ra))
                        .font(.system(size: 34, weight: .bold, design: .rounded))
                        .monospacedDigit()
                    if let rank = perf?.ranking {
                        Text(String(format: "超过 %.1f%% 跑者", rank))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                if let pts = snap.runningAbilityStats?.daily.suffix(10), !pts.isEmpty {
                    Chart(Array(pts)) { item in
                        if let v = item.displayValue, let d = item.parsedDate {
                            LineMark(x: .value("日期", d), y: .value("跑力", v))
                                .foregroundStyle(.orange)
                            PointMark(x: .value("日期", d), y: .value("跑力", v))
                                .foregroundStyle(.orange)
                                .symbolSize(18)
                        }
                    }
                    .chartYScale(domain: .automatic(includesZero: false))
                    .chartXAxis(.hidden)
                    .frame(height: 70)
                }
            } else {
                emptyHint("暂无跑力指数数据")
            }
        }
    }

    private func trainingIndexCard(_ snap: TodaySnapshot) -> some View {
        let perf = snap.athleticPerformance
        return DashCard(
            title: "训练指数",
            icon: "gauge.with.dots.needle.67percent",
            accent: .blue,
            trailing: perf?.conditionLabel
        ) {
            if let perf {
                HStack(alignment: .firstTextBaseline, spacing: 12) {
                    Text(perf.condition.map { String(format: "%+.1f", $0) } ?? "--")
                        .font(.system(size: 34, weight: .bold, design: .rounded))
                        .monospacedDigit()
                    Spacer()
                    VStack(alignment: .trailing, spacing: 3) {
                        Text("体能指数 \(perf.fitness.map { String(format: "%.1f", $0) } ?? "--")")
                            .font(.caption.monospacedDigit())
                        Text("疲劳指数 \(perf.fatigue.map { String(format: "%.1f", $0) } ?? "--")")
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(.secondary)
                    }
                }
            } else {
                emptyHint("暂无训练指数数据")
            }
        }
    }

    // MARK: - Training Load

    private func trainingLoadCard(_ stats: HealthMetricStats?) -> some View {
        let recent = Array((stats?.daily ?? []).suffix(7))
        return DashCard(title: "负荷趋势", icon: "flame.fill", accent: .pink, trailing: "近 7 日") {
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(stats?.latestDaily?.displayValue.map { String(format: "%.0f", $0) } ?? "--")
                    .font(.system(size: 30, weight: .bold, design: .rounded))
                    .monospacedDigit()
                Text("当前负荷")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            if !recent.isEmpty {
                Chart(recent) { item in
                    if let v = item.displayValue, let d = item.parsedDate {
                        LineMark(x: .value("日期", d), y: .value("负荷", v))
                            .foregroundStyle(.pink)
                            .lineStyle(StrokeStyle(lineWidth: 2))
                        AreaMark(x: .value("日期", d), y: .value("负荷", v))
                            .foregroundStyle(.pink.opacity(0.12))
                    }
                }
                .chartXAxis {
                    AxisMarks(values: .automatic(desiredCount: 4)) {
                        AxisValueLabel(format: .dateTime.month().day()).font(.caption2)
                    }
                }
                .frame(height: 100)
            } else {
                emptyHint("暂无训练负荷数据")
            }
        }
    }

    // MARK: - VO2Max & Body Weight

    private func vo2AndBodyCard(_ body: BodySnapshot?) -> some View {
        DashCard(title: "最大摄氧量 & 体重", icon: "lungs.fill", accent: .mint) {
            HStack(spacing: 16) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("VO2max")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Text(body?.vo2Max.map(String.init) ?? "--")
                        .font(.system(size: 28, weight: .bold, design: .rounded))
                        .monospacedDigit()
                    Text("ml/kg/min")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
                Divider().frame(height: 54)
                VStack(alignment: .leading, spacing: 4) {
                    Text("体重 / BMI")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Text(body?.bodyWeightKg.map { String(format: "%.1f kg", $0) } ?? "--")
                        .font(.title3.weight(.bold).monospacedDigit())
                    Text(body?.bmi.map { String(format: "BMI %.1f", $0) } ?? "--")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
                Spacer()
            }
        }
    }

    // MARK: - Heart Rate Zones

    private func heartRateZonesCard(_ zones: HeartRateZones?) -> some View {
        DashCard(title: "心率区间", icon: "heart.circle", accent: .red, trailing: zones?.maxHR.map { "最大 \($0) bpm" }) {
            if let rows = zones?.zoneRows, !rows.isEmpty {
                VStack(spacing: 6) {
                    ForEach(rows, id: \.name) { row in
                        HStack {
                            Circle()
                                .fill(zoneColor(row.colorName))
                                .frame(width: 8, height: 8)
                            Text(row.name)
                                .font(.caption)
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

    // MARK: - Predictions

    private func predictionsCard(_ perf: AthleticPerformance?) -> some View {
        let items: [(String, String, Double)] = [
            ("5 公里", "km5", 5.0),
            ("10 公里", "km10", 10.0),
            ("半程马拉松", "halfMarathon", 21.0975),
            ("全程马拉松", "marathon", 42.195)
        ]
        return DashCard(title: "成绩预测", icon: "timer", accent: .purple) {
            if let pred = perf?.predictedTimes, !pred.isEmpty {
                VStack(spacing: 6) {
                    ForEach(items, id: \.1) { label, key, km in
                        if let sec = pred[key] {
                            HStack {
                                Text(label).font(.caption)
                                Spacer()
                                Text(HealthFormat.raceDuration(sec))
                                    .font(.caption.weight(.semibold).monospacedDigit())
                                Text(HealthFormat.pace(sec / km))
                                    .font(.caption2.monospacedDigit())
                                    .foregroundStyle(.secondary)
                                    .frame(width: 52, alignment: .trailing)
                            }
                        }
                    }
                }
            } else {
                emptyHint("暂无预测成绩")
            }
        }
    }

    // MARK: - Personal Bests

    private func personalBestsCard(_ bests: [PersonalBest]) -> some View {
        DashCard(title: "个人最佳 (PB)", icon: "trophy.fill", accent: .yellow) {
            if !bests.isEmpty {
                VStack(spacing: 6) {
                    ForEach(bests.prefix(5)) { pb in
                        HStack {
                            Text(pb.localizedName)
                                .font(.caption)
                            Spacer()
                            Text(pb.formattedValue)
                                .font(.caption.weight(.semibold).monospacedDigit())
                            if let d = pb.startTime {
                                Text(HealthFormat.shortMonthDay(d))
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                                    .frame(width: 44, alignment: .trailing)
                            }
                        }
                    }
                }
            } else {
                emptyHint("暂无个人纪录")
            }
        }
    }

    // MARK: - Recent Activities

    private func recentActivitiesCard(_ snap: TodaySnapshot) -> some View {
        let items = Array(snap.activities.prefix(4))
        return DashCard(title: "最近运动", icon: "figure.run", accent: .orange) {
            if !items.isEmpty {
                VStack(spacing: 7) {
                    ForEach(items) { act in
                        Button {
                            store.selectedActivityForDetail = act
                            store.selectedDashboardTab = .activities
                        } label: {
                            HStack {
                                VStack(alignment: .leading, spacing: 1) {
                                    Text("\(act.activityTypeName) · \(HealthFormat.distanceKm(act.distance))")
                                        .font(.caption.weight(.medium))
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
                                    .font(.caption2)
                                    .foregroundStyle(.tertiary)
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
            } else {
                emptyHint("暂无近期运动")
            }
        }
    }

    private func emptyHint(_ text: String) -> some View {
        Text(text)
            .font(.caption)
            .foregroundStyle(.secondary)
            .frame(maxWidth: .infinity, minHeight: 54, alignment: .center)
    }
}
