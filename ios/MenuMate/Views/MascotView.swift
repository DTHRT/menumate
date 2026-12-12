import SwiftUI

enum MascotShape {
    case plain
    case circle
    case roundedRect(CGFloat)
}

/// Renders one of the 5 MenuMate characters with dynamic pose sprites (`happy`, `think`, `warn`, `celebrate`),
/// subtle breathing, natural periodic blinking, and playful bounce animations.
struct MascotView: View {
    let character: MascotCharacter
    var mood: MascotMood = .happy
    var size: CGFloat = 44
    var animated: Bool = true
    var shape: MascotShape = .circle

    @State private var isBreathing = false
    @State private var isBlinking = false
    @State private var bounceScale: CGFloat = 1.0

    var body: some View {
        let image = Image(character.assetName(for: mood))
            .resizable()
            .scaledToFit()
            .frame(width: size, height: size)
            .overlay {
                if isBlinking {
                    // Subtle soft eyelid-blink squash cue aligned over the upper eye zone
                    HStack(spacing: size * 0.14) {
                        Capsule()
                            .fill(Theme.textPrimary.opacity(0.55))
                            .frame(width: max(3, size * 0.11), height: max(1.5, size * 0.032))
                        Capsule()
                            .fill(Theme.textPrimary.opacity(0.55))
                            .frame(width: max(3, size * 0.11), height: max(1.5, size * 0.032))
                    }
                    .offset(y: -size * 0.13)
                    .transition(.opacity)
                }
            }

        Group {
            switch shape {
            case .plain:
                image
                    .shadow(color: Theme.greenDark.opacity(0.14), radius: 14, y: 8)
            case .circle:
                ZStack {
                    Circle()
                        .fill(Theme.greenSoft)
                    image
                        .padding(size * 0.04)
                }
                .frame(width: size, height: size)
                .clipShape(Circle())
                .overlay(
                    Circle()
                        .stroke(Theme.greenBorder, lineWidth: max(1.5, size * 0.035))
                )
                .shadow(color: Theme.greenDark.opacity(0.10), radius: size * 0.08, y: 2)
            case .roundedRect(let radius):
                ZStack {
                    RoundedRectangle(cornerRadius: radius, style: .continuous)
                        .fill(Theme.greenSoft)
                    image
                        .padding(size * 0.05)
                }
                .frame(width: size, height: size)
                .clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: radius, style: .continuous)
                        .stroke(Theme.greenBorder, lineWidth: 2)
                )
                .shadow(color: Theme.greenDark.opacity(0.14), radius: 12, y: 5)
            }
        }
        .scaleEffect(
            x: bounceScale * (animated && isBreathing ? 1.025 : 1.0) * (isBlinking ? 1.03 : 1.0),
            y: bounceScale * (animated && isBreathing ? 1.03 : 1.0) * (isBlinking ? 0.93 : 1.0),
            anchor: .bottom
        )
        .offset(y: animated && isBreathing ? -2.0 : 0.5)
        .onAppear {
            guard animated else { return }
            withAnimation(.easeInOut(duration: 2.0).repeatForever(autoreverses: true)) {
                isBreathing = true
            }
        }
        .task(id: animated) {
            guard animated else { return }
            // Natural periodic blink loop (every 3.0–5.0s, occasional cute double-blink)
            while !Task.isCancelled {
                let pause = Double.random(in: 3.0...5.0)
                try? await Task.sleep(for: .seconds(pause))
                if Task.isCancelled { break }
                await performSingleBlink()
                if Int.random(in: 0..<5) == 0 {
                    try? await Task.sleep(for: .milliseconds(130))
                    if Task.isCancelled { break }
                    await performSingleBlink()
                }
            }
        }
        .onChange(of: mood) { _, _ in
            triggerBounce()
        }
        .onChange(of: character) { _, _ in
            triggerBounce()
        }
        .accessibilityLabel("\(character.displayName) the \(character.species.lowercased())")
    }

    @MainActor
    private func performSingleBlink() async {
        withAnimation(.easeIn(duration: 0.065)) {
            isBlinking = true
        }
        try? await Task.sleep(for: .milliseconds(120))
        withAnimation(.easeOut(duration: 0.09)) {
            isBlinking = false
        }
    }

    private func triggerBounce() {
        guard animated else { return }
        withAnimation(.spring(response: 0.24, dampingFraction: 0.5)) {
            bounceScale = 1.08
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.14) {
            withAnimation(.spring(response: 0.34, dampingFraction: 0.65)) {
                bounceScale = 1.0
            }
        }
    }
}
