import Charts
import SwiftUI

enum WearBarMotion {
    static let snappy = Animation.spring(response: 0.32, dampingFraction: 0.82)
    static let smooth = Animation.spring(response: 0.44, dampingFraction: 0.86)
    static let cardEntrance = Animation.spring(response: 0.48, dampingFraction: 0.84)
    static let gauge = Animation.spring(response: 0.65, dampingFraction: 0.82)
    static let chartDraw = Animation.timingCurve(0.22, 1.0, 0.36, 1.0, duration: 0.72)
    static let chartRedraw = Animation.timingCurve(0.22, 1.0, 0.36, 1.0, duration: 0.52)

    static func staggerDelay(index: Int, step: Double = 0.045, maxIndex: Int = 8) -> Double {
        let clamped = max(0, min(index, maxIndex))
        return Double(clamped) * step
    }
}

enum ChartRevealDirection {
    case leadingToTrailing
    case bottomToTop
}

private struct ChartRevealClipShape: Shape {
    var progress: CGFloat
    let direction: ChartRevealDirection

    var animatableData: CGFloat {
        get { progress }
        set { progress = newValue }
    }

    func path(in rect: CGRect) -> Path {
        let clamped = max(0, min(1, progress))
        switch direction {
        case .leadingToTrailing:
            return Path(
                CGRect(
                    x: rect.minX,
                    y: rect.minY,
                    width: rect.width * clamped,
                    height: rect.height
                )
            )
        case .bottomToTop:
            let height = rect.height * clamped
            return Path(
                CGRect(
                    x: rect.minX,
                    y: rect.maxY - height,
                    width: rect.width,
                    height: height
                )
            )
        }
    }
}

private struct ChartRevealPlotWrapper<PlotArea: View>: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var reveal: CGFloat = 0
    @State private var redrawTask: Task<Void, Never>?

    let plotArea: PlotArea
    let direction: ChartRevealDirection
    let delay: Double
    let animation: Animation

    var body: some View {
        let progress = reduceMotion ? 1.0 : reveal
        plotArea
            .transaction { $0.animation = nil }
            .clipShape(ChartRevealClipShape(progress: progress, direction: direction))
            .onAppear {
                redrawTask?.cancel()
                if reduceMotion {
                    reveal = 1
                } else {
                    var transaction = Transaction()
                    transaction.disablesAnimations = true
                    withTransaction(transaction) {
                        reveal = 0
                    }
                    redrawTask = Task { @MainActor in
                        try? await Task.sleep(for: .milliseconds(16))
                        guard !Task.isCancelled else { return }
                        let effectiveAnimation = delay > 0 ? animation.delay(delay) : animation
                        withAnimation(effectiveAnimation) {
                            reveal = 1
                        }
                    }
                }
            }
            .onChange(of: reduceMotion) { _, newValue in
                if newValue {
                    redrawTask?.cancel()
                    reveal = 1
                }
            }
            .onDisappear {
                redrawTask?.cancel()
            }
    }
}

private struct WearBarChartRevealModifier<Trigger: Hashable>: ViewModifier {
    @State private var hasAppearedOnce = false

    let direction: ChartRevealDirection
    let delay: Double
    let trigger: Trigger

    func body(content: Content) -> some View {
        content
            .id(trigger)
            .animation(nil, value: trigger)
            .chartPlotStyle { plotArea in
                ChartRevealPlotWrapper(
                    plotArea: plotArea,
                    direction: direction,
                    delay: hasAppearedOnce ? 0 : delay,
                    animation: hasAppearedOnce ? WearBarMotion.chartRedraw : WearBarMotion.chartDraw
                )
            }
            .onAppear {
                hasAppearedOnce = true
            }
    }
}

private struct WearBarStaggeredAppearModifier: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var appeared = false

    let index: Int
    let yOffset: CGFloat

    func body(content: Content) -> some View {
        content
            .opacity(reduceMotion || appeared ? 1 : 0)
            .offset(y: reduceMotion || appeared ? 0 : yOffset)
            .scaleEffect(reduceMotion || appeared ? 1 : 0.985)
            .onAppear {
                guard !appeared else { return }
                if reduceMotion {
                    appeared = true
                } else {
                    withAnimation(WearBarMotion.cardEntrance.delay(WearBarMotion.staggerDelay(index: index))) {
                        appeared = true
                    }
                }
            }
    }
}

private struct WearBarHoverLiftModifier: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isHovered = false

    let scale: CGFloat
    let yOffset: CGFloat

    func body(content: Content) -> some View {
        content
            .scaleEffect(!reduceMotion && isHovered ? scale : 1)
            .offset(y: !reduceMotion && isHovered ? yOffset : 0)
            .onHover { hovering in
                if reduceMotion {
                    isHovered = hovering
                } else {
                    withAnimation(WearBarMotion.snappy) {
                        isHovered = hovering
                    }
                }
            }
    }
}

extension View {
    func wearBarStaggeredAppear(index: Int, yOffset: CGFloat = 12) -> some View {
        modifier(WearBarStaggeredAppearModifier(index: index, yOffset: yOffset))
    }

    func wearBarHoverLift(scale: CGFloat = 1.015, yOffset: CGFloat = -1) -> some View {
        modifier(WearBarHoverLiftModifier(scale: scale, yOffset: yOffset))
    }

    func wearBarChartReveal<Trigger: Hashable>(
        direction: ChartRevealDirection = .leadingToTrailing,
        delay: Double = 0.08,
        trigger: Trigger
    ) -> some View {
        modifier(WearBarChartRevealModifier(direction: direction, delay: delay, trigger: trigger))
    }

    func wearBarNumeric<Value: Equatable>(value: Value) -> some View {
        self
            .contentTransition(.numericText())
            .animation(WearBarMotion.snappy, value: value)
    }
}

struct PulsingStatusDot: View {
    let color: Color
    let isPulsing: Bool
    var size: CGFloat = 7

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var pulseActive = false

    var body: some View {
        ZStack {
            if isPulsing && !reduceMotion {
                Circle()
                    .fill(color.opacity(pulseActive ? 0 : 0.45))
                    .frame(width: size, height: size)
                    .scaleEffect(pulseActive ? 2.1 : 1.0)
            }
            Circle()
                .fill(color)
                .frame(width: size, height: size)
        }
        .frame(width: size, height: size)
        .onAppear {
            updatePulse()
        }
        .onChange(of: isPulsing) { _, _ in
            updatePulse()
        }
        .onChange(of: reduceMotion) { _, _ in
            updatePulse()
        }
    }

    private func updatePulse() {
        if isPulsing && !reduceMotion {
            pulseActive = false
            withAnimation(.easeOut(duration: 1.25).repeatForever(autoreverses: false)) {
                pulseActive = true
            }
        } else {
            withAnimation(.easeOut(duration: 0.2)) {
                pulseActive = false
            }
        }
    }
}
