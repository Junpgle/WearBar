import Charts
import SwiftUI

struct SleepOverviewCard: View {
    let day: DailySleep?
    let isToday: Bool

    var body: some View {
        let sleep = day?.night
        DashCard(
            title: isToday ? "昨晚睡眠" : "夜间睡眠",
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
                            .wearBarNumeric(value: sleep.sleepScore)
                        Text("分")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    VStack(alignment: .trailing, spacing: 1) {
                        Text(HealthFormat.sleepDuration(sleep.totalSleepMinutes))
                            .font(.subheadline.weight(.semibold).monospacedDigit())
                            .wearBarNumeric(value: sleep.totalSleepMinutes)
                        Text("\(HealthFormat.shortTime(sleep.fallAsleepTime)) – \(HealthFormat.shortTime(sleep.wakeupTime))")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                }

                if !sleep.fragments.isEmpty {
                    SleepTimeline(sleep: sleep)
                } else {
                    HStack(spacing: 8) {
                        if let deep = sleep.deepSleepMinutes { Text("深睡 \(deep)m").foregroundStyle(.indigo) }
                        if let light = sleep.lightSleepMinutes { Text("浅睡 \(light)m").foregroundStyle(.blue) }
                        if let rem = sleep.dreamSleepMinutes { Text("REM \(rem)m").foregroundStyle(.cyan) }
                    }
                    .font(.caption)
                }
            } else {
                Text("暂无夜间睡眠记录")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            if let day, !day.naps.isEmpty {
                NapButton(day: day)
            }
        }
    }
}

struct NapButton: View {
    let day: DailySleep
    @State private var showingDetails = false

    var body: some View {
        Button {
            showingDetails = true
        } label: {
            HStack(spacing: 6) {
                Label("零星小睡", systemImage: "moon.zzz.fill")
                Spacer()
                if day.naps.count > 1 { Text("\(day.naps.count) 次") }
                Text(day.napMinutes.map { "\($0) 分钟" } ?? "时长未记录")
                    .monospacedDigit()
                Image(systemName: "chevron.right").font(.caption2.bold())
            }
            .font(.caption.weight(.semibold))
            .foregroundStyle(.teal)
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(.teal.opacity(0.1), in: Capsule())
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .wearBarHoverLift(scale: 1.02, yOffset: 0)
        .help("查看各次小睡的时间和时长")
        .popover(isPresented: $showingDetails) {
            NapDetails(day: day)
        }
    }
}

struct NapDetails: View {
    let day: DailySleep

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Label("零星小睡", systemImage: "moon.zzz.fill").foregroundStyle(.teal)
                Spacer()
                if let minutes = day.napMinutes { Text("共 \(minutes) 分钟") }
            }
            .font(.headline)
            if day.naps.count <= 3 {
                intervals
            } else {
                ScrollView { intervals }.frame(height: 340)
            }
            Text("设备仅记录了小睡时段，未提供睡眠分期。")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .padding(16)
        .frame(width: 330)
    }

    private var intervals: some View {
        VStack(alignment: .leading, spacing: 12) {
            ForEach(day.naps) { nap in
                Divider()
                HStack {
                    Text("\(HealthFormat.shortTime(nap.fallAsleepTime)) – \(HealthFormat.shortTime(nap.wakeupTime))")
                    Spacer()
                    if let minutes = nap.totalSleepMinutes { Text("\(minutes) 分钟") }
                }
                .font(.subheadline.weight(.medium).monospacedDigit())
                SleepTimeline(sleep: nap).frame(height: 60)
            }
        }
    }
}

private struct SleepTimeline: View {
    let sleep: SleepRecord

    var body: some View {
        let height: CGFloat = sleep.isNap ? 18 : 11
        Chart(sleep.stageIntervals) { frag in
            RectangleMark(
                xStart: .value("开始", frag.startTime),
                xEnd: .value("结束", frag.endTime),
                y: .value("阶段", sleepStageLabel(frag.state)),
                height: .fixed(height)
            )
            .foregroundStyle(sleepStageColor(frag.state))
            .clipShape(RoundedRectangle(cornerRadius: 3, style: .continuous))
        }
        .chartXAxis {
            AxisMarks(values: .automatic(desiredCount: 4)) { tick in
                AxisGridLine(stroke: StrokeStyle(lineWidth: 0.5, dash: [3, 3]))
                    .foregroundStyle(Color.primary.opacity(0.06))
                AxisValueLabel(format: .dateTime.hour().minute(), centered: false,
                               anchor: tick.index == 0 ? .topLeading : .topTrailing)
                    .font(.caption2)
            }
        }
        .chartYAxis {
            AxisMarks(preset: .extended, position: .leading) {
                AxisGridLine(stroke: StrokeStyle(lineWidth: 0.5))
                    .foregroundStyle(Color.primary.opacity(0.05))
                AxisValueLabel().font(.caption2)
            }
        }
        .frame(maxHeight: .infinity)
        .wearBarChartReveal(direction: .leadingToTrailing, delay: 0.10, trigger: sleep.recordID)
    }

    private func sleepStageLabel(_ state: Int) -> String {
        switch state {
        case 1: return "浅睡"
        case 2: return "REM"
        case 3: return "深睡"
        case 4: return "清醒"
        case 5: return "小睡"
        default: return "未知"
        }
    }

    private func sleepStageColor(_ state: Int) -> Color {
        switch state {
        case 1: return Color(red: 0.04, green: 0.52, blue: 1.0)
        case 3: return Color(red: 0.37, green: 0.36, blue: 0.90)
        case 2: return Color(red: 0.39, green: 0.82, blue: 1.0)
        case 4: return .orange
        case 5: return .teal
        default: return .gray
        }
    }
}
