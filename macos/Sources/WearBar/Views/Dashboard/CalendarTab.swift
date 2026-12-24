import SwiftUI

struct CalendarTab: View {
    @ObservedObject var store: HealthStore

    @State private var displayedMonth: Date = Date()
    @State private var selectedDayKey: String = HealthFormat.dayKey(Date())

    private let weekdayHeaders = ["一", "二", "三", "四", "五", "六", "日"]
    private let gridColumns = Array(repeating: GridItem(.flexible(), spacing: 8), count: 7)

    private var displayedMonthKey: String {
        PersistedHealthArchive.monthKey(for: displayedMonth)
    }

    var body: some View {
        HStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 14) {
                ApplePageHeader(title: "日历", subtitle: monthTitle) {
                    HStack(spacing: 6) {
                        if store.loadingMonthKey == displayedMonthKey {
                            HStack(spacing: 4) {
                                ProgressView()
                                    .controlSize(.small)
                                Text("加载中")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            .padding(.trailing, 4)
                        }

                        Button {
                            Task { await store.ensureMonthLoaded(for: displayedMonth, force: true) }
                        } label: {
                            Image(systemName: "arrow.clockwise")
                        }
                        .wearBarGlassButton()
                        .controlSize(.small)
                        .disabled(store.loadingMonthKey != nil)
                        .help("重新加载本月历史")

                        Button { shiftMonth(-1) } label: {
                            Image(systemName: "chevron.left")
                        }
                        .wearBarGlassButton()
                        .controlSize(.small)

                        Button("今天") {
                            withAnimation(WearBarMotion.snappy) {
                                displayedMonth = Date()
                                selectedDayKey = HealthFormat.dayKey(Date())
                            }
                        }
                        .wearBarGlassButton()
                        .controlSize(.small)

                        Button { shiftMonth(1) } label: {
                            Image(systemName: "chevron.right")
                        }
                        .wearBarGlassButton()
                        .controlSize(.small)
                    }
                }

                LazyVGrid(columns: gridColumns, spacing: 8) {
                    ForEach(weekdayHeaders, id: \.self) { label in
                        Text(label)
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity)
                    }
                }

                LazyVGrid(columns: gridColumns, spacing: 8) {
                    ForEach(Array(calendarCells.enumerated()), id: \.offset) { _, date in
                        if let date {
                            dayCell(date)
                        } else {
                            Color.clear.frame(height: 82)
                        }
                    }
                }

                Spacer()
            }
            .padding(.horizontal, 24)
            .padding(.vertical, 20)
            .frame(maxWidth: .infinity)

            Divider()

            dayInspector
                .frame(width: 330)
        }
        .onAppear {
            Task { await store.ensureMonthLoaded(for: displayedMonth) }
        }
        .onChange(of: displayedMonth) { _, newMonth in
            Task { await store.ensureMonthLoaded(for: newMonth) }
        }
    }

    private var monthTitle: String {
        let f = DateFormatter()
        f.dateFormat = "yyyy年 M月"
        return f.string(from: displayedMonth)
    }

    private func shiftMonth(_ delta: Int) {
        if let next = Calendar.current.date(byAdding: .month, value: delta, to: displayedMonth) {
            withAnimation(WearBarMotion.snappy) {
                displayedMonth = next
            }
        }
    }

    private var calendarCells: [Date?] {
        var cal = Calendar(identifier: .gregorian)
        cal.firstWeekday = 2
        guard let monthInterval = cal.dateInterval(of: .month, for: displayedMonth),
              let daysRange = cal.range(of: .day, in: .month, for: displayedMonth) else {
            return []
        }
        let firstDay = monthInterval.start
        let weekday = cal.component(.weekday, from: firstDay)
        let leadingEmpty = (weekday + 5) % 7

        var cells: [Date?] = Array(repeating: nil, count: leadingEmpty)
        for dayOffset in 0..<daysRange.count {
            cells.append(cal.date(byAdding: .day, value: dayOffset, to: firstDay))
        }
        return cells
    }

    private func dayCell(_ date: Date) -> some View {
        let key = HealthFormat.dayKey(date)
        let isSelected = key == selectedDayKey
        let isToday = key == HealthFormat.dayKey(Date())
        let dayNum = Calendar.current.component(.day, from: date)

        let acts = activities(forDay: key)
        let sleep = sleepRecord(forDay: key)
        let rhr = store.snapshot?.restingHR?.metric(forDay: key)
        let distKm = acts.compactMap(\.distance).reduce(0, +) / 1000.0

        let cellShape = RoundedRectangle(cornerRadius: 14, style: .continuous)
        return Button {
            withAnimation(WearBarMotion.snappy) {
                selectedDayKey = key
            }
        } label: {
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text("\(dayNum)")
                        .font(.caption.weight(isToday ? .bold : .semibold))
                        .foregroundStyle(isToday ? .white : .primary)
                        .padding(.horizontal, isToday ? 6 : 0)
                        .padding(.vertical, isToday ? 2 : 0)
                        .background(isToday ? Color.orange.gradient : Color.clear.gradient, in: Capsule())
                    Spacer()
                }
                if distKm > 0 {
                    Text(String(format: "%.1f km", distKm))
                        .font(.caption2.weight(.medium).monospacedDigit())
                        .padding(.horizontal, 5)
                        .padding(.vertical, 1)
                        .background(Color.orange.opacity(0.16), in: Capsule())
                        .foregroundStyle(.orange)
                }
                if let score = sleep?.sleepScore {
                    Text("眠 \(score)")
                        .font(.caption2.weight(.medium).monospacedDigit())
                        .padding(.horizontal, 5)
                        .padding(.vertical, 1)
                        .background(Color.indigo.opacity(0.16), in: Capsule())
                        .foregroundStyle(.indigo)
                }
                if let bpm = rhr?.avg {
                    Text("♥ \(Int(bpm.rounded()))")
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(.red)
                }
                Spacer(minLength: 0)
            }
            .padding(8)
            .frame(maxWidth: .infinity, minHeight: 82, alignment: .topLeading)
            .wearBarGlassCard(
                cornerRadius: 14,
                tint: isSelected ? Color.accentColor.opacity(0.20) : nil,
                interactive: false
            )
            .overlay(
                cellShape.stroke(Color.accentColor.opacity(isSelected ? 0.55 : 0), lineWidth: 1.2)
                    .allowsHitTesting(false)
            )
        }
        .buttonStyle(.plain)
        .wearBarHoverLift(scale: 1.02, yOffset: -1)
    }

    private var dayInspector: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                HStack(alignment: .center) {
                    Text(selectedDayKey)
                        .font(.title2.weight(.bold).monospacedDigit())
                        .contentTransition(.numericText())
                    Spacer()
                    Button("在仪表盘查看此日") {
                        store.selectedOverviewDate = HealthFormat.parseDayKey(selectedDayKey) ?? Date()
                        store.selectedDashboardTab = .overview
                    }
                    .wearBarGlassButton()
                    .controlSize(.small)
                }

                if let sleep = sleepRecord(forDay: selectedDayKey) {
                    DashCard(title: "睡眠", icon: "bed.double.fill", accent: .indigo, trailing: sleep.sleepScore.map { "\($0) 分" }) {
                        Text("夜间睡眠 \(HealthFormat.sleepDuration(sleep.totalSleepMinutes)) · 效率 \(sleep.sleepEfficiencyPercent.map { "\($0)%" } ?? "--")")
                            .font(.caption)
                        HStack(spacing: 10) {
                            Text("深 \(sleep.deepSleepMinutes.map { "\($0)m" } ?? "--")")
                            Text("浅 \(sleep.lightSleepMinutes.map { "\($0)m" } ?? "--")")
                            Text("REM \(sleep.dreamSleepMinutes.map { "\($0)m" } ?? "--")")
                        }
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                    }
                }

                if let day = store.snapshot?.sleepByDay[selectedDayKey], !day.naps.isEmpty {
                    NapButton(day: day)
                }

                HStack(spacing: 10) {
                    let rhr = store.snapshot?.restingHR?.metric(forDay: selectedDayKey)?.avg
                    let hrv = store.snapshot?.hrv?.metric(forDay: selectedDayKey)?.avg
                    let load = store.snapshot?.trainingLoadStats?.metric(forDay: selectedDayKey)?.displayValue
                    inspectorTile("静息心率", rhr.map { "\(Int($0.rounded())) bpm" } ?? "--", .red)
                    inspectorTile("HRV", hrv.map { "\(Int($0.rounded())) ms" } ?? "--", .teal)
                    inspectorTile("负荷", load.map { String(format: "%.0f", $0) } ?? "--", .pink)
                }

                let dayVO2 = store.snapshot?.vo2MaxStats?.metric(forDay: selectedDayKey)?.displayValue
                let dayWeight = store.snapshot?.bodyWeightStats?.metric(forDay: selectedDayKey)?.displayValue
                let dayBMI = store.snapshot?.bmiStats?.metric(forDay: selectedDayKey)?.displayValue
                if dayVO2 != nil || dayWeight != nil || dayBMI != nil {
                    HStack(spacing: 10) {
                        if let vo2 = dayVO2 {
                            inspectorTile("VO2Max", "\(Int(vo2.rounded()))", .mint)
                        }
                        if dayWeight != nil || dayBMI != nil {
                            let wtText = dayWeight.map { String(format: "%.1f kg", $0) } ?? "--"
                            let bmiText = dayBMI.map { String(format: " / %.1f", $0) } ?? ""
                            inspectorTile("体重 / BMI", "\(wtText)\(bmiText)", .cyan)
                        }
                    }
                }

                let acts = activities(forDay: selectedDayKey)
                DashCard(title: "当日运动", icon: "figure.run", accent: .orange, trailing: "\(acts.count) 项") {
                    if acts.isEmpty {
                        Text("当日无运动记录")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    } else {
                        VStack(spacing: 8) {
                            ForEach(acts) { act in
                                Button {
                                    store.selectedActivityForDetail = act
                                    store.selectedDashboardTab = .activities
                                } label: {
                                    HStack {
                                        VStack(alignment: .leading, spacing: 2) {
                                            Text(act.activityTypeName)
                                                .font(.subheadline.weight(.semibold))
                                                .foregroundStyle(.primary)
                                            Text("\(HealthFormat.distanceKm(act.distance)) · \(HealthFormat.activeDuration(act.activeTimeMs))")
                                                .font(.caption2.monospacedDigit())
                                                .foregroundStyle(.secondary)
                                        }
                                        Spacer()
                                        Image(systemName: "chevron.right")
                                            .font(.caption2)
                                            .foregroundStyle(.tertiary)
                                    }
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                }
            }
            .padding(18)
            .animation(WearBarMotion.snappy, value: selectedDayKey)
        }
    }

    private func inspectorTile(_ title: String, _ value: String, _ color: Color) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title)
                .font(.caption2.weight(.semibold))
                .foregroundStyle(color)
            Text(value)
                .font(.system(size: 14, weight: .bold, design: .rounded))
                .monospacedDigit()
                .contentTransition(.numericText())
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .wearBarGlassCard(cornerRadius: 14)
    }

    private func activities(forDay key: String) -> [ActivityRecord] {
        (store.snapshot?.activities ?? []).filter { $0.localDayKey == key }
    }

    private func sleepRecord(forDay key: String) -> SleepRecord? {
        store.snapshot?.sleepRecord(forDay: key)
    }
}
