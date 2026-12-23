import SwiftUI

/// Wraps sibling floating glass controls in a `GlassEffectContainer` on macOS 26+.
struct WearBarGlassGroup<Content: View>: View {
    let spacing: CGFloat
    @ViewBuilder let content: () -> Content

    init(spacing: CGFloat = 12, @ViewBuilder content: @escaping () -> Content) {
        self.spacing = spacing
        self.content = content
    }

    var body: some View {
        if #available(macOS 26.0, *) {
            GlassEffectContainer(spacing: spacing) {
                content()
            }
        } else {
            content()
        }
    }
}

/// Soft adaptive ambient mist behind cards and floating Liquid Glass chrome.
struct LiquidGlassAmbientBackground: View {
    var body: some View {
        ZStack {
            Color(nsColor: .windowBackgroundColor)

            RadialGradient(
                colors: [Color.indigo.opacity(0.10), .clear],
                center: .topLeading,
                startRadius: 60,
                endRadius: 620
            )
            RadialGradient(
                colors: [Color.teal.opacity(0.08), .clear],
                center: .topTrailing,
                startRadius: 40,
                endRadius: 580
            )
            RadialGradient(
                colors: [Color.orange.opacity(0.06), .clear],
                center: .bottom,
                startRadius: 60,
                endRadius: 580
            )
        }
    }
}

extension View {
    /// Applies macOS 26+/27 HIG-compliant card surfaces tuned for 120fps scrolling:
    /// - Non-interactive scrolling content cards use lightweight semi-translucent
    ///   elevated surfaces (no per-card real-time blur or heavy shadow passes).
    /// - Standalone interactive overlays use genuine `Glass.regular.interactive()`.
    @ViewBuilder
    func wearBarGlassCard(
        cornerRadius: CGFloat = 24,
        tint: Color? = nil,
        interactive: Bool = false
    ) -> some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        if #available(macOS 26.0, *), interactive {
            let glass = Self.configuredGlass(tint: tint, interactive: true)
            self.glassEffect(glass, in: shape)
        } else {
            self
                .background(
                    (tint ?? Color(nsColor: .controlBackgroundColor).opacity(0.76)),
                    in: shape
                )
                .overlay(shape.stroke(Color.primary.opacity(0.08), lineWidth: 0.75))
        }
    }

    /// Applies lightweight tinted Capsule badges inside scrolling cards, and live
    /// Liquid Glass only when `interactive == true`.
    @ViewBuilder
    func wearBarGlassPill(
        tint: Color? = nil,
        interactive: Bool = false
    ) -> some View {
        if #available(macOS 26.0, *), interactive {
            let glass = Self.configuredGlass(tint: tint, interactive: true)
            self.glassEffect(glass, in: Capsule())
        } else {
            self
                .background((tint ?? Color.primary.opacity(0.08)), in: Capsule())
                .overlay(Capsule().stroke(Color.primary.opacity(0.06), lineWidth: 0.5))
        }
    }

    /// Applies native `.buttonStyle(.glass)` / `.glassProminent` on macOS 26+ with fallback.
    @ViewBuilder
    func wearBarGlassButton(prominent: Bool = false) -> some View {
        if #available(macOS 26.0, *) {
            if prominent {
                self.buttonStyle(.glassProminent)
            } else {
                self.buttonStyle(.glass)
            }
        } else {
            if prominent {
                self.buttonStyle(.borderedProminent)
            } else {
                self.buttonStyle(.bordered)
            }
        }
    }

    @available(macOS 26.0, *)
    private static func configuredGlass(tint: Color?, interactive: Bool) -> Glass {
        var glass = Glass.regular
        if let tint {
            glass = glass.tint(tint)
        }
        if interactive {
            glass = glass.interactive()
        }
        return glass
    }
}
