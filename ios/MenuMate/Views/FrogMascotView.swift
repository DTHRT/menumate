import SwiftUI

/// Cute Duolingo-inspired green foodie frog mascot ("Pip") with lively breathing/bounce animation.
struct FrogMascotView: View {
    var mood: MascotMood = .happy
    var size: CGFloat = 38
    var animated: Bool = true

    @State private var isBreathing = false
    @State private var bounceScale: CGFloat = 1.0

    var body: some View {
        Canvas { ctx, canvasSize in
            let s = min(canvasSize.width, canvasSize.height) / 64.0
            func pt(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
                CGPoint(x: x * s, y: y * s)
            }
            func rect(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat) -> CGRect {
                CGRect(x: x * s, y: y * s, width: w * s, height: h * s)
            }

            let frogGreen = Color(red: 0.345, green: 0.800, blue: 0.008)      // #58CC02 Duolingo green
            let frogShadow = Color(red: 0.243, green: 0.651, blue: 0.012)     // #3EA603 rich depth
            let frogHighlight = Color(red: 0.545, green: 0.910, blue: 0.165)  // #8BE82A soft top glow
            let bellyCream = Color(red: 0.890, green: 0.980, blue: 0.720)     // #E3FAB8 minty cream
            let outline = Color(red: 0.145, green: 0.420, blue: 0.045)        // #256B0B clean dark green outline
            let ink = Color(red: 0.090, green: 0.145, blue: 0.095)            // #172518 crisp pupil ink
            let cheekPink = Color(red: 1.0, green: 0.560, blue: 0.620)        // #FF8F9E rosy blush

            // Soft ground shadow
            ctx.fill(
                Path(ellipseIn: rect(15, 56.5, 34, 5)),
                with: .color(outline.opacity(0.14))
            )

            // Little frog feet peeking at bottom
            let leftFoot = Path(roundedRect: rect(12, 51, 13, 6), cornerRadius: 3 * s)
            let rightFoot = Path(roundedRect: rect(39, 51, 13, 6), cornerRadius: 3 * s)
            ctx.fill(leftFoot, with: .color(frogShadow))
            ctx.stroke(leftFoot, with: .color(outline), lineWidth: 1.8 * s)
            ctx.fill(rightFoot, with: .color(frogShadow))
            ctx.stroke(rightFoot, with: .color(outline), lineWidth: 1.8 * s)

            // Cute little arms (raised when celebrating!)
            if mood == .celebrate {
                var leftArm = Path()
                leftArm.addEllipse(in: rect(3, 27, 11, 8))
                ctx.fill(leftArm, with: .color(frogGreen))
                ctx.stroke(leftArm, with: .color(outline), lineWidth: 1.8 * s)

                var rightArm = Path()
                rightArm.addEllipse(in: rect(50, 27, 11, 8))
                ctx.fill(rightArm, with: .color(frogGreen))
                ctx.stroke(rightArm, with: .color(outline), lineWidth: 1.8 * s)
            } else {
                let leftArm = Path(ellipseIn: rect(5, 39, 9, 10))
                let rightArm = Path(ellipseIn: rect(50, 39, 9, 10))
                ctx.fill(leftArm, with: .color(frogGreen))
                ctx.stroke(leftArm, with: .color(outline), lineWidth: 1.8 * s)
                ctx.fill(rightArm, with: .color(frogGreen))
                ctx.stroke(rightArm, with: .color(outline), lineWidth: 1.8 * s)
            }

            // Chubby frog body/head
            let bodyRect = rect(9, 19, 46, 37)
            let bodyPath = Path(ellipseIn: bodyRect)
            ctx.fill(bodyPath, with: .color(frogGreen))

            // Lower shading crescent
            ctx.drawLayer { layer in
                layer.clip(to: bodyPath)
                layer.fill(
                    Path(ellipseIn: rect(9, 41, 46, 20)),
                    with: .color(frogShadow.opacity(0.45))
                )
                // Glossy top highlight
                layer.fill(
                    Path(ellipseIn: rect(17, 21, 30, 10)),
                    with: .color(frogHighlight.opacity(0.55))
                )
            }
            ctx.stroke(bodyPath, with: .color(outline), lineWidth: 2.0 * s)

            // Soft cream-mint belly
            let belly = Path(ellipseIn: rect(18, 39, 28, 15))
            ctx.fill(belly, with: .color(bellyCream))

            // Frog eye bumps perched on top
            let leftBump = Path(ellipseIn: rect(11, 10, 17, 17))
            let rightBump = Path(ellipseIn: rect(36, 10, 17, 17))
            ctx.fill(leftBump, with: .color(frogGreen))
            ctx.stroke(leftBump, with: .color(outline), lineWidth: 2.0 * s)
            ctx.fill(rightBump, with: .color(frogGreen))
            ctx.stroke(rightBump, with: .color(outline), lineWidth: 2.0 * s)

            // Seamless forehead bridge so eye bumps blend smoothly into head
            ctx.fill(Path(ellipseIn: rect(14, 18, 36, 12)), with: .color(frogGreen))

            // Tiny adorable white chef hat perched between the eyes
            var hatPath = Path()
            hatPath.move(to: pt(25, 17))
            hatPath.addCurve(to: pt(23, 9), control1: pt(21, 15), control2: pt(21, 10))
            hatPath.addCurve(to: pt(32, 6), control1: pt(25, 5), control2: pt(29, 5))
            hatPath.addCurve(to: pt(41, 9), control1: pt(35, 5), control2: pt(39, 5))
            hatPath.addCurve(to: pt(39, 17), control1: pt(43, 10), control2: pt(43, 15))
            hatPath.closeSubpath()
            ctx.fill(hatPath, with: .color(.white))
            ctx.stroke(hatPath, with: .color(outline), lineWidth: 1.6 * s)

            // Little green band on chef hat
            let hatBand = Path(roundedRect: rect(25, 15, 14, 3.2), cornerRadius: 1.4 * s)
            ctx.fill(hatBand, with: .color(Color(red: 0.133, green: 0.725, blue: 0.310)))
            ctx.stroke(hatBand, with: .color(outline), lineWidth: 1.2 * s)

            // Big sparkling Duolingo-style eyes
            let leftEyeWhite = Path(ellipseIn: rect(13.5, 12.5, 12, 12))
            let rightEyeWhite = Path(ellipseIn: rect(38.5, 12.5, 12, 12))
            ctx.fill(leftEyeWhite, with: .color(.white))
            ctx.fill(rightEyeWhite, with: .color(.white))

            let faceStroke = StrokeStyle(lineWidth: 2.3 * s, lineCap: .round, lineJoin: .round)

            switch mood {
            case .happy:
                // Big glossy pupils with double catchlight sparkles
                ctx.fill(Path(ellipseIn: rect(16.2, 14.8, 7.2, 7.6)), with: .color(ink))
                ctx.fill(Path(ellipseIn: rect(40.6, 14.8, 7.2, 7.6)), with: .color(ink))
                // Main sparkles
                ctx.fill(Path(ellipseIn: rect(17.5, 15.8, 2.7, 2.7)), with: .color(.white))
                ctx.fill(Path(ellipseIn: rect(41.9, 15.8, 2.7, 2.7)), with: .color(.white))
                // Mini secondary sparkles
                ctx.fill(Path(ellipseIn: rect(20.6, 19.2, 1.3, 1.3)), with: .color(.white))
                ctx.fill(Path(ellipseIn: rect(45.0, 19.2, 1.3, 1.3)), with: .color(.white))

                // Big warm frog smile + cute little tongue
                var smile = Path()
                smile.move(to: pt(22, 33))
                smile.addQuadCurve(to: pt(42, 33), control: pt(32, 42))
                ctx.stroke(smile, with: .color(outline), style: faceStroke)

                var tongue = Path()
                tongue.addEllipse(in: rect(29, 35.8, 6, 3.6))
                ctx.fill(tongue, with: .color(Color(red: 1.0, green: 0.46, blue: 0.54)))

            case .celebrate:
                // Joyful happy-arc eyes (^ ^)
                var arcs = Path()
                arcs.move(to: pt(15.5, 19.5))
                arcs.addQuadCurve(to: pt(23.5, 19.5), control: pt(19.5, 13.5))
                arcs.move(to: pt(40.5, 19.5))
                arcs.addQuadCurve(to: pt(48.5, 19.5), control: pt(44.5, 13.5))
                ctx.stroke(arcs, with: .color(ink), style: faceStroke)

                // Big open beaming grin
                var openMouth = Path()
                openMouth.move(to: pt(22, 32))
                openMouth.addQuadCurve(to: pt(42, 32), control: pt(32, 44))
                openMouth.closeSubpath()
                ctx.fill(openMouth, with: .color(Color(red: 0.96, green: 0.36, blue: 0.45)))
                ctx.stroke(openMouth, with: .color(outline), style: faceStroke)

                // Tiny yellow celebration stars
                let starColor = Color(red: 1.0, green: 0.78, blue: 0.08)
                ctx.fill(Path(ellipseIn: rect(4, 14, 4, 4)), with: .color(starColor))
                ctx.fill(Path(ellipseIn: rect(56, 12, 4.5, 4.5)), with: .color(starColor))

            case .think:
                // Glancing up-right pupils
                ctx.fill(Path(ellipseIn: rect(17.8, 13.8, 6.4, 6.6)), with: .color(ink))
                ctx.fill(Path(ellipseIn: rect(42.2, 13.8, 6.4, 6.6)), with: .color(ink))
                ctx.fill(Path(ellipseIn: rect(19.2, 14.8, 2.2, 2.2)), with: .color(.white))
                ctx.fill(Path(ellipseIn: rect(43.6, 14.8, 2.2, 2.2)), with: .color(.white))

                // Cute curious "o" mouth
                ctx.fill(Path(ellipseIn: rect(29.5, 33, 5.2, 4.6)), with: .color(outline))

                // Mint thought bubbles
                let bubble = Color(red: 0.52, green: 0.90, blue: 0.62)
                ctx.fill(Path(ellipseIn: rect(53, 10, 4.2, 4.2)), with: .color(bubble))
                ctx.fill(Path(ellipseIn: rect(56.5, 3.5, 5.5, 5.5)), with: .color(bubble))

            case .warn:
                // Attentive wide pupils
                ctx.fill(Path(ellipseIn: rect(16.8, 15.6, 5.8, 5.8)), with: .color(ink))
                ctx.fill(Path(ellipseIn: rect(41.4, 15.6, 5.8, 5.8)), with: .color(ink))
                ctx.fill(Path(ellipseIn: rect(18.0, 16.5, 2.0, 2.0)), with: .color(.white))
                ctx.fill(Path(ellipseIn: rect(42.6, 16.5, 2.0, 2.0)), with: .color(.white))

                // Concerned brows
                var brows = Path()
                brows.move(to: pt(14, 11.5))
                brows.addLine(to: pt(23, 13.5))
                brows.move(to: pt(50, 11.5))
                brows.addLine(to: pt(41, 13.5))
                ctx.stroke(brows, with: .color(outline), style: faceStroke)

                // Wavy worried mouth
                var wave = Path()
                wave.move(to: pt(24, 35))
                wave.addQuadCurve(to: pt(32, 35), control: pt(28, 32))
                wave.addQuadCurve(to: pt(40, 35), control: pt(36, 38))
                ctx.stroke(wave, with: .color(outline), style: faceStroke)

                // Blue sweat drop
                var drop = Path()
                drop.move(to: pt(55, 21))
                drop.addQuadCurve(to: pt(55, 28), control: pt(58, 26))
                drop.addQuadCurve(to: pt(55, 21), control: pt(52, 26))
                ctx.fill(drop, with: .color(Color(red: 0.35, green: 0.78, blue: 0.98)))
            }

            // Rosy cheeks
            let cheekAlpha = mood == .warn ? 0.35 : (mood == .celebrate ? 0.95 : 0.80)
            ctx.fill(Path(ellipseIn: rect(13.5, 29.5, 7.5, 4.6)), with: .color(cheekPink.opacity(cheekAlpha)))
            ctx.fill(Path(ellipseIn: rect(43.0, 29.5, 7.5, 4.6)), with: .color(cheekPink.opacity(cheekAlpha)))
        }
        .frame(width: size, height: size)
        .scaleEffect(bounceScale * (animated && isBreathing ? 1.035 : 1.0))
        .offset(y: animated && isBreathing ? -1.5 : 0.5)
        .onAppear {
            guard animated else { return }
            withAnimation(.easeInOut(duration: 1.9).repeatForever(autoreverses: true)) {
                isBreathing = true
            }
        }
        .onChange(of: mood) { _, _ in
            guard animated else { return }
            withAnimation(.spring(response: 0.25, dampingFraction: 0.45)) {
                bounceScale = 1.14
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.16) {
                withAnimation(.spring(response: 0.35, dampingFraction: 0.6)) {
                    bounceScale = 1.0
                }
            }
        }
        .accessibilityLabel("Pip the foodie frog")
    }
}
