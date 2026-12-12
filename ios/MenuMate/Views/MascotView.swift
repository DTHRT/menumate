import SwiftUI

enum MascotShape {
    case plain
    case circle
    case roundedRect(CGFloat)
}

/// Renders one of the 5 MenuMate characters with rich multi-frame character animations:
/// - Standing idle: breathing + natural frame-by-frame blinking (`blink`) + occasional curious wave (`idle2`)
/// - Walking (`walk`): 4-beat alternating left/right paw stride with vertical weight transfer & squash-and-stretch
/// - Flying (`plane`): spinning propeller (`plane` <-> `plane2`) + gentle banking
/// - Inspecting a menu photo (`inspect`): curious head tilt + eyes scanning menu lines (`inspect` <-> `inspect2`)
struct MascotView: View {
    let character: MascotCharacter
    var mood: MascotMood = .happy
    var size: CGFloat = 44
    var animated: Bool = true
    var shape: MascotShape = .circle

    @State private var isBreathing = false
    @State private var isBlinking = false
    @State private var isIdleWaving = false
    @State private var walkBeat: Int = 0
    @State private var propSpin = false
    @State private var inspectStep: Int = 0
    @State private var bounceScale: CGFloat = 1.0

    private var activeMood: MascotMood {
        switch mood {
        case .happy:
            if isBlinking { return .blink }
            if isIdleWaving { return .idle2 }
            return .happy
        case .walk:
            switch walkBeat % 4 {
            case 0: return .walk
            case 2: return .walk2
            default: return .happy
            }
        case .plane:
            return propSpin ? .plane2 : .plane
        case .inspect:
            return (inspectStep % 2 == 0) ? .inspect : .inspect2
        default:
            return mood
        }
    }

    private var walkMirrorX: CGFloat {
        // Mirror the alternating stride beat so left & right paws visibly alternate on every step
        (mood == .walk && (walkBeat % 4) == 2) ? -1.0 : 1.0
    }

    private var dynamicScaleX: CGFloat {
        let base = bounceScale * (animated && isBreathing && mood != .walk && mood != .inspect ? 1.025 : 1.0)
        if mood == .walk {
            let planted = (walkBeat % 2 == 0)
            return base * (planted ? 1.05 : 0.95)
        }
        return base
    }

    private var dynamicScaleY: CGFloat {
        let base = bounceScale * (animated && isBreathing && mood != .walk && mood != .inspect ? 1.03 : 1.0)
        if mood == .walk {
            let planted = (walkBeat % 2 == 0)
            return base * (planted ? 0.94 : 1.06)
        }
        return base
    }

    private var dynamicRotation: Double {
        switch mood {
        case .walk:
            switch walkBeat % 4 {
            case 0: return -8.0
            case 2: return 8.0
            default: return 0.0
            }
        case .plane:
            return propSpin ? -2.5 : 2.5
        case .inspect:
            switch inspectStep % 4 {
            case 0: return -5.0
            case 1: return 4.0
            case 2: return -3.0
            default: return 6.0
            }
        default:
            return 0
        }
    }

    private var dynamicOffsetY: CGFloat {
        switch mood {
        case .walk:
            return (walkBeat % 2 == 1) ? -6.5 : 0.0
        case .inspect:
            return (inspectStep % 2 == 1) ? 2.5 : -1.5
        default:
            return (animated && isBreathing) ? -2.0 : 0.5
        }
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
        .scaleEffect(x: walkMirrorX, y: 1.0)
        .animation(nil, value: walkMirrorX)
        .scaleEffect(x: dynamicScaleX, y: dynamicScaleY, anchor: .bottom)
        .rotationEffect(.degrees(dynamicRotation), anchor: .bottom)
        .offset(y: dynamicOffsetY)
        .onAppear {
            guard animated else { return }
            withAnimation(.easeInOut(duration: 2.0).repeatForever(autoreverses: true)) {
                isBreathing = true
            }
        }
        // Standing idle: natural blinking + periodic curious ear-twitch / wave
        .task(id: animated) {
            guard animated else { return }
            var cycle = 0
            while !Task.isCancelled {
                let pause = Double.random(in: 2.2...3.8)
                try? await Task.sleep(for: .seconds(pause))
                if Task.isCancelled { break }
                if mood == .happy {
                    await performSingleBlink()
                    if Int.random(in: 0..<3) == 0 {
                        try? await Task.sleep(for: .milliseconds(120))
                        if Task.isCancelled { break }
                        await performSingleBlink()
                    }
                    cycle += 1
                    if cycle % 3 == 0 && mood == .happy {
                        try? await Task.sleep(for: .milliseconds(350))
                        if Task.isCancelled { break }
                        isIdleWaving = true
                        try? await Task.sleep(for: .milliseconds(1050))
                        isIdleWaving = false
                    }
                }
            }
        }
        // 4-beat alternating stride walk cycle
        .task(id: mood == .walk) {
            guard mood == .walk else {
                walkBeat = 0
                return
            }
            while !Task.isCancelled && mood == .walk {
                withAnimation(.easeInOut(duration: 0.14)) {
                    walkBeat = (walkBeat + 1) % 4
                }
                try? await Task.sleep(for: .milliseconds(150))
            }
        }
        // Spinning propeller loop while flying
        .task(id: mood == .plane) {
            guard mood == .plane else {
                propSpin = false
                return
            }
            while !Task.isCancelled && mood == .plane {
                propSpin.toggle()
                try? await Task.sleep(for: .milliseconds(90))
            }
        }
        // Reading / line-scanning head-tilt loop while inspecting a photo
        .task(id: mood == .inspect) {
            guard mood == .inspect else {
                inspectStep = 0
                return
            }
            while !Task.isCancelled && mood == .inspect {
                withAnimation(.easeInOut(duration: 0.45)) {
                    inspectStep = (inspectStep + 1) % 4
                }
                try? await Task.sleep(for: .milliseconds(620))
            }
        }
        .onChange(of: mood) { oldMood, newMood in
            if oldMood != .walk && newMood != .walk && newMood != .blink && newMood != .inspect {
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
        try? await Task.sleep(for: .milliseconds(155))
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
