import SwiftUI

enum MascotShape {
    case plain
    case circle
    case roundedRect(CGFloat)
}

/// Renders one of the 5 MenuMate characters with real frame-by-frame pose sprites
/// (`happy`, `blink`, `walk`, `plane`, `think`, `warn`, `celebrate`) plus lively breathing & motion.
struct MascotView: View {
    let character: MascotCharacter
    var mood: MascotMood = .happy
    var size: CGFloat = 44
    var animated: Bool = true
    var shape: MascotShape = .circle

    @State private var isBreathing = false
    @State private var isBlinking = false
    @State private var walkStep = false
    @State private var bounceScale: CGFloat = 1.0

    private var activeMood: MascotMood {
        if mood == .happy && isBlinking {
            return .blink
        }
        return mood
    }

    var body: some View {
        let image = Image(character.assetName(for: activeMood))
            .resizable()
            .scaledToFit()
            .frame(width: size, height: size)

        Group {
            switch shape {
            case .plain:
                image
                    .shadow(color: Theme.greenDark.opacity(0.14), radius: 10, y: 5)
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
        .rotationEffect(
            .degrees(
                mood == .walk
                    ? (walkStep ? 7.5 : -7.5)
                    : (mood == .plane ? (isBreathing ? -3.0 : 3.0) : 0)
            ),
            anchor: .bottom
        )
        .scaleEffect(bounceScale * (animated && isBreathing && mood != .walk ? 1.03 : 1.0))
        .offset(y: mood == .walk ? (walkStep ? -4.5 : 0) : (animated && isBreathing ? -2.0 : 0.5))
        .onAppear {
            guard animated else { return }
            withAnimation(.easeInOut(duration: 1.9).repeatForever(autoreverses: true)) {
                isBreathing = true
            }
        }
        .task(id: animated) {
            guard animated else { return }
            // Real frame-by-frame natural blinking (every 2.4–4.4s, occasional cute double-blink)
            while !Task.isCancelled {
                let pause = Double.random(in: 2.4...4.4)
                try? await Task.sleep(for: .seconds(pause))
                if Task.isCancelled { break }
                if mood == .happy {
                    await performSingleBlink()
                    if Int.random(in: 0..<4) == 0 {
                        try? await Task.sleep(for: .milliseconds(120))
                        if Task.isCancelled { break }
                        await performSingleBlink()
                    }
                }
            }
        }
        .task(id: mood == .walk) {
            guard mood == .walk else {
                walkStep = false
                return
            }
            while !Task.isCancelled && mood == .walk {
                withAnimation(.easeInOut(duration: 0.13)) {
                    walkStep.toggle()
                }
                try? await Task.sleep(for: .milliseconds(130))
            }
        }
        .onChange(of: mood) { oldMood, newMood in
            if oldMood != .walk && newMood != .walk && newMood != .blink {
                triggerBounce()
            }
        }
        .onChange(of: character) { _, _ in
            triggerBounce()
        }
        .accessibilityLabel("\(character.displayName) the \(character.species.lowercased())")
    }

    @MainActor
    private func performSingleBlink() async {
        isBlinking = true
        try? await Task.sleep(for: .milliseconds(145))
        isBlinking = false
    }

    private func triggerBounce() {
        guard animated else { return }
        withAnimation(.spring(response: 0.24, dampingFraction: 0.55)) {
            bounceScale = 1.08
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.14) {
            withAnimation(.spring(response: 0.32, dampingFraction: 0.65)) {
                bounceScale = 1.0
            }
        }
    }
}
