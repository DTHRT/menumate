import SwiftUI

/// Native SwiftUI vector rendering of Mandu the dumpling mascot (matches `lib/mascot.tsx`).
struct ManduView: View {
    var mood: ManduMood = .happy
    var size: CGFloat = 36

    var body: some View {
        Canvas { ctx, canvasSize in
            let s = min(canvasSize.width, canvasSize.height) / 64.0
            func pt(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
                CGPoint(x: x * s, y: y * s)
            }

            // Dumpling body
            var bodyPath = Path()
            bodyPath.move(to: pt(6, 42))
            bodyPath.addCurve(to: pt(32, 14), control1: pt(6, 27), control2: pt(18, 14))
            bodyPath.addCurve(to: pt(58, 42), control1: pt(46, 14), control2: pt(58, 27))
            bodyPath.addCurve(to: pt(32, 52), control1: pt(58, 49), control2: pt(52, 52))
            bodyPath.addCurve(to: pt(6, 42), control1: pt(12, 52), control2: pt(6, 49))
            bodyPath.closeSubpath()

            ctx.fill(bodyPath, with: .color(Color(red: 1.0, green: 0.957, blue: 0.871)))
            ctx.stroke(bodyPath, with: .color(Color(red: 0.910, green: 0.725, blue: 0.416)), lineWidth: 2.5 * s)

            // Pleats
            var pleats = Path()
            pleats.move(to: pt(18, 20))
            pleats.addCurve(to: pt(21, 30), control1: pt(20, 24), control2: pt(21, 27))
            pleats.move(to: pt(26, 15))
            pleats.addCurve(to: pt(26, 27), control1: pt(27, 19), control2: pt(27, 23))
            pleats.move(to: pt(38, 15))
            pleats.addCurve(to: pt(38, 27), control1: pt(37, 19), control2: pt(37, 23))
            pleats.move(to: pt(46, 20))
            pleats.addCurve(to: pt(43, 30), control1: pt(44, 24), control2: pt(43, 27))

            ctx.stroke(
                pleats,
                with: .color(Color(red: 0.910, green: 0.725, blue: 0.416)),
                style: StrokeStyle(lineWidth: 2.0 * s, lineCap: .round)
            )

            // Cheeks
            let cheekColor = Color(red: 1.0, green: 0.706, blue: 0.635).opacity(mood == .warn ? 0.3 : 0.8)
            ctx.fill(Path(ellipseIn: CGRect(x: 13 * s, y: 38.4 * s, width: 8 * s, height: 5.2 * s)), with: .color(cheekColor))
            ctx.fill(Path(ellipseIn: CGRect(x: 43 * s, y: 38.4 * s, width: 8 * s, height: 5.2 * s)), with: .color(cheekColor))

            let ink = Color(red: 0.231, green: 0.165, blue: 0.102)
            let faceStroke = StrokeStyle(lineWidth: 2.5 * s, lineCap: .round, lineJoin: .round)

            switch mood {
            case .happy:
                var eyes = Path()
                eyes.move(to: pt(20, 36))
                eyes.addQuadCurve(to: pt(26, 36), control: pt(23, 32))
                eyes.move(to: pt(38, 36))
                eyes.addQuadCurve(to: pt(44, 36), control: pt(41, 32))
                ctx.stroke(eyes, with: .color(ink), style: faceStroke)

                var mouth = Path()
                mouth.move(to: pt(26, 42))
                mouth.addQuadCurve(to: pt(38, 42), control: pt(32, 48))
                mouth.closeSubpath()
                ctx.fill(mouth, with: .color(Color(red: 0.761, green: 0.255, blue: 0.047)))
                ctx.stroke(mouth, with: .color(ink), style: faceStroke)

            case .think:
                ctx.fill(Path(ellipseIn: CGRect(x: 21.4 * s, y: 31.4 * s, width: 5.2 * s, height: 5.2 * s)), with: .color(ink))
                ctx.fill(Path(ellipseIn: CGRect(x: 39.4 * s, y: 31.4 * s, width: 5.2 * s, height: 5.2 * s)), with: .color(ink))
                ctx.fill(Path(ellipseIn: CGRect(x: 24.1 * s, y: 32.1 * s, width: 1.8 * s, height: 1.8 * s)), with: .color(.white))
                ctx.fill(Path(ellipseIn: CGRect(x: 42.1 * s, y: 32.1 * s, width: 1.8 * s, height: 1.8 * s)), with: .color(.white))
                ctx.fill(Path(ellipseIn: CGRect(x: 30.6 * s, y: 41 * s, width: 4.8 * s, height: 4 * s)), with: .color(ink))

                let bubble = Color(red: 0.992, green: 0.729, blue: 0.455)
                ctx.fill(Path(ellipseIn: CGRect(x: 54 * s, y: 12 * s, width: 4 * s, height: 4 * s)), with: .color(bubble))
                ctx.fill(Path(ellipseIn: CGRect(x: 57.4 * s, y: 4.4 * s, width: 5.2 * s, height: 5.2 * s)), with: .color(bubble))

            case .warn:
                var brows = Path()
                brows.move(to: pt(19, 30))
                brows.addLine(to: pt(25, 32))
                brows.move(to: pt(45, 30))
                brows.addLine(to: pt(39, 32))
                ctx.stroke(brows, with: .color(ink), style: faceStroke)

                ctx.fill(Path(ellipseIn: CGRect(x: 20.8 * s, y: 33.8 * s, width: 4.4 * s, height: 4.4 * s)), with: .color(ink))
                ctx.fill(Path(ellipseIn: CGRect(x: 38.8 * s, y: 33.8 * s, width: 4.4 * s, height: 4.4 * s)), with: .color(ink))

                var wave = Path()
                wave.move(to: pt(25, 45))
                wave.addQuadCurve(to: pt(32, 45), control: pt(28.5, 42))
                wave.addQuadCurve(to: pt(39, 45), control: pt(35.5, 48))
                ctx.stroke(wave, with: .color(ink), style: faceStroke)

                var drop = Path()
                drop.move(to: pt(51, 22))
                drop.addQuadCurve(to: pt(51, 29), control: pt(54, 27))
                drop.addQuadCurve(to: pt(51, 22), control: pt(48, 27))
                ctx.fill(drop, with: .color(Color(red: 0.490, green: 0.827, blue: 0.988)))
                ctx.stroke(drop, with: .color(Color(red: 0.220, green: 0.741, blue: 0.973)), lineWidth: 1 * s)
            }
        }
        .frame(width: size, height: size)
        .accessibilityLabel("Mandu the dumpling")
    }
}
