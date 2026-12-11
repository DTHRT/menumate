import SwiftUI
import UIKit

// MARK: - Haptic Feedback

enum Haptics {
    static func light() {
        let gen = UIImpactFeedbackGenerator(style: .light)
        gen.impactOccurred()
    }

    static func medium() {
        let gen = UIImpactFeedbackGenerator(style: .medium)
        gen.impactOccurred()
    }

    static func selection() {
        let gen = UISelectionFeedbackGenerator()
        gen.selectionChanged()
    }

    static func success() {
        let gen = UINotificationFeedbackGenerator()
        gen.notificationOccurred(.success)
    }

    static func warning() {
        let gen = UINotificationFeedbackGenerator()
        gen.notificationOccurred(.warning)
    }
}

// MARK: - Spring Press Button Style

struct BouncyButtonStyle: ButtonStyle {
    var scale: CGFloat = 0.96

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? scale : 1.0)
            .animation(.spring(response: 0.25, dampingFraction: 0.65), value: configuration.isPressed)
    }
}

// MARK: - Ambient Green Backdrop (gives Liquid Glass rich color to refract)

struct AmbientGreenBackdrop: View {
    var body: some View {
        ZStack {
            Theme.surface
            LinearGradient(
                colors: [
                    Theme.mintGlow.opacity(0.75),
                    Theme.greenSoft.opacity(0.35),
                    Color(.systemBackground)
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            RadialGradient(
                colors: [
                    Theme.greenBright.opacity(0.14),
                    .clear
                ],
                center: .topTrailing,
                startRadius: 20,
                endRadius: 340
            )
        }
        .ignoresSafeArea()
    }
}

// MARK: - iOS 26 Liquid Glass Container Wrapper

struct GlassGroup<Content: View>: View {
    var spacing: CGFloat = 10
    @ViewBuilder var content: () -> Content

    var body: some View {
        if #available(iOS 26.0, *) {
            GlassEffectContainer(spacing: spacing) {
                content()
            }
        } else {
            content()
        }
    }
}

// MARK: - iOS 26 Liquid Glass View Modifiers (with iOS 17-25 fallbacks)

extension View {
    @ViewBuilder
    func mmGlassCard(
        cornerRadius: CGFloat = 20,
        tint: Color? = nil,
        interactive: Bool = false
    ) -> some View {
        if #available(iOS 26.0, *) {
            let base: Glass = {
                var g = Glass.regular
                if let tint { g = g.tint(tint) }
                if interactive { g = g.interactive() }
                return g
            }()
            self.glassEffect(base, in: .rect(cornerRadius: cornerRadius))
        } else {
            self
                .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                        .stroke((tint ?? Theme.greenBorder).opacity(0.5), lineWidth: 1)
                )
        }
    }

    @ViewBuilder
    func mmGlassCapsule(
        tint: Color? = nil,
        interactive: Bool = false
    ) -> some View {
        if #available(iOS 26.0, *) {
            let base: Glass = {
                var g = Glass.regular
                if let tint { g = g.tint(tint) }
                if interactive { g = g.interactive() }
                return g
            }()
            self.glassEffect(base, in: .capsule)
        } else {
            self
                .background(
                    (tint ?? Theme.greenSoft).opacity(tint == nil ? 0.95 : 0.18),
                    in: Capsule()
                )
                .overlay(
                    Capsule()
                        .stroke((tint ?? Theme.greenBorder).opacity(0.6), lineWidth: 1)
                )
        }
    }

    @ViewBuilder
    func mmGlassCircle(
        tint: Color? = nil,
        interactive: Bool = false
    ) -> some View {
        if #available(iOS 26.0, *) {
            let base: Glass = {
                var g = Glass.regular
                if let tint { g = g.tint(tint) }
                if interactive { g = g.interactive() }
                return g
            }()
            self.glassEffect(base, in: .circle)
        } else {
            self
                .background(tint ?? Color(.secondarySystemBackground), in: Circle())
        }
    }

    @ViewBuilder
    func mmProminentGlassButton(tint: Color = Theme.green) -> some View {
        if #available(iOS 26.0, *) {
            self
                .buttonStyle(.glassProminent)
                .tint(tint)
        } else {
            self
                .buttonStyle(.borderedProminent)
                .tint(tint)
        }
    }

    @ViewBuilder
    func mmGlassButton() -> some View {
        if #available(iOS 26.0, *) {
            self.buttonStyle(.glass)
        } else {
            self.buttonStyle(.bordered)
        }
    }
}
