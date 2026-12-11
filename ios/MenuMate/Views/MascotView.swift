import SwiftUI

enum MascotShape {
    case plain
    case circle
    case roundedRect(CGFloat)
}

/// Renders one of the 5 MenuMate characters with dynamic pose sprites (`happy`, `think`, `warn`, `celebrate`)
/// and subtle Duolingo-style breathing & bounce animations.
struct MascotView: View {
    let character: MascotCharacter
    var mood: MascotMood = .happy
    var size: CGFloat = 44
    var animated: Bool = true
    var shape: MascotShape = .circle

    @State private var isBreathing = false
    @State private var bounceScale: CGFloat = 1.0

    var body: some View {
        let image = Image(character.assetName(for: mood))
            .resizable()
            .scaledToFit()
            .frame(width: size, height: size)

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
        .scaleEffect(bounceScale * (animated && isBreathing ? 1.03 : 1.0))
        .offset(y: animated && isBreathing ? -2.0 : 0.5)
        .onAppear {
            guard animated else { return }
            withAnimation(.easeInOut(duration: 2.0).repeatForever(autoreverses: true)) {
                isBreathing = true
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
