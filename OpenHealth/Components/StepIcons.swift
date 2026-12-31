import SwiftUI

/// The step icons from `open-health-design/icons/`, drawn in code because their dashed
/// strokes don't survive the SVG import. Each one is drawn on the SVG's 64 × 64 grid and scaled.
enum StepIcon: CaseIterable {
    case empty, privacy, describe, making, ready

    fileprivate static let colors: [Color] = [
        Theme.Colors.stepsRing, Theme.Colors.heartChart, Theme.Colors.sleepChart, Theme.Colors.teal,
    ]
    fileprivate static let gray = Theme.Colors.secondaryText
}

/// A step icon in its white 56 pt tile.
struct StepIconTile: View {
    let icon: StepIcon
    var size: CGFloat = Theme.Metrics.iconTile
    var shadowOpacity: Double = 0.06

    var body: some View {
        StepIconView(icon: icon)
            .frame(width: size, height: size)
            .background(.white, in: RoundedRectangle(cornerRadius: Theme.Metrics.iconTileRadius, style: .continuous))
            .shadow(color: .black.opacity(shadowOpacity), radius: 3, y: 2)
            .accessibilityHidden(true)
    }
}

struct StepIconView: View {
    let icon: StepIcon

    var body: some View {
        Canvas { context, size in
            context.scaleBy(x: size.width / 64, y: size.height / 64)
            draw(icon, in: &context)
        }
    }

    private func draw(_ icon: StepIcon, in context: inout GraphicsContext) {
        switch icon {
        case .empty:
            dashed(Self.roundedSquare, dash: [24.08, 109.04], offsets: [128.52, 95.24, 61.96, 28.68], in: &context)
            stroke(Self.plus, color: StepIcon.gray, width: 4, in: &context)
        case .privacy:
            dashed(Self.shield, dash: [21.94, 102.61], offsets: [119.95, 88.81, 57.68, 26.54], in: &context)
            stroke(Self.path { $0.move(to: p(26.5, 32)); $0.addLine(to: p(30.5, 36)); $0.addLine(to: p(38, 28)) },
                   color: StepIcon.gray, width: 4, in: &context)
        case .making:
            dashed(Self.sparkle, dash: [20.41, 117.23], offsets: [130.64, 96.23, 61.82, 27.41], in: &context)
        case .ready:
            // SVG: circle r19, rotated −135°, dash offsets −4, −33.85, −63.7, −93.55 on a 119.38 cycle.
            let cycle: CGFloat = 21.85 + 97.53
            let offsets: [CGFloat] = [4, 33.85, 63.7, 93.55].map { cycle - $0 }
            var ring = Path()
            ring.addArc(center: p(32, 32), radius: 19, startAngle: .zero, endAngle: .degrees(360), clockwise: false)
            let rotation = CGAffineTransform(translationX: 32, y: 32).rotated(by: -.pi * 3 / 4).translatedBy(x: -32, y: -32)
            dashed(ring.applying(rotation), dash: [21.85, 97.53], offsets: offsets, in: &context)
            stroke(Self.path { $0.move(to: p(26, 32.5)); $0.addLine(to: p(30, 36.5)); $0.addLine(to: p(38, 28)) },
                   color: StepIcon.gray, width: 4, in: &context)
        case .describe:
            let colors = StepIcon.colors
            stroke(Self.path {
                $0.move(to: p(12, 27)); $0.addLine(to: p(12, 25))
                $0.addArc(tangent1End: p(12, 14), tangent2End: p(23, 14), radius: 11)
                $0.addLine(to: p(27, 14))
            }, color: colors[3], width: 6, in: &context)
            stroke(Self.path {
                $0.move(to: p(37, 14)); $0.addLine(to: p(41, 14))
                $0.addArc(tangent1End: p(52, 14), tangent2End: p(52, 25), radius: 11)
                $0.addLine(to: p(52, 27))
            }, color: colors[0], width: 6, in: &context)
            stroke(Self.path {
                $0.move(to: p(52, 36))
                $0.addQuadCurve(to: p(43, 44), control: p(52, 44))
                $0.addLine(to: p(38, 44))
            }, color: colors[1], width: 6, in: &context)
            stroke(Self.path {
                $0.move(to: p(12, 36))
                $0.addQuadCurve(to: p(20, 44), control: p(12, 44))
                $0.addLine(to: p(20, 52)); $0.addLine(to: p(28, 45.5))
            }, color: colors[2], width: 6, in: &context)
            for x in [24.5, 32, 39.5] {
                context.fill(Path(ellipseIn: CGRect(x: x - 2.5, y: 26.5, width: 5, height: 5)), with: .color(StepIcon.gray))
            }
        }
    }

    // MARK: Shapes (64 × 64 grid, same start points as the SVGs so dash offsets line up)

    private static let roundedSquare = path {
        $0.move(to: p(32, 13)); $0.addLine(to: p(40, 13))
        $0.addArc(tangent1End: p(51, 13), tangent2End: p(51, 24), radius: 11)
        $0.addLine(to: p(51, 40))
        $0.addArc(tangent1End: p(51, 51), tangent2End: p(40, 51), radius: 11)
        $0.addLine(to: p(24, 51))
        $0.addArc(tangent1End: p(13, 51), tangent2End: p(13, 40), radius: 11)
        $0.addLine(to: p(13, 24))
        $0.addArc(tangent1End: p(13, 13), tangent2End: p(24, 13), radius: 11)
        $0.closeSubpath()
    }

    private static let plus = path {
        $0.move(to: p(32, 26.5)); $0.addLine(to: p(32, 37.5))
        $0.move(to: p(26.5, 32)); $0.addLine(to: p(37.5, 32))
    }

    private static let shield = path {
        $0.move(to: p(32, 12)); $0.addLine(to: p(50, 18.5)); $0.addLine(to: p(50, 31))
        $0.addCurve(to: p(32, 53), control1: p(50, 42), control2: p(43, 49.5))
        $0.addCurve(to: p(14, 31), control1: p(21, 49.5), control2: p(14, 42))
        $0.addLine(to: p(14, 18.5))
        $0.closeSubpath()
    }

    private static let sparkle = path {
        $0.move(to: p(32, 9))
        $0.addQuadCurve(to: p(55, 32), control: p(36.55, 27.45))
        $0.addQuadCurve(to: p(32, 55), control: p(36.55, 36.55))
        $0.addQuadCurve(to: p(9, 32), control: p(27.45, 36.55))
        $0.addQuadCurve(to: p(32, 9), control: p(27.45, 27.45))
        $0.closeSubpath()
    }

    // MARK: Helpers

    private static func path(_ build: (inout Path) -> Void) -> Path {
        var path = Path()
        build(&path)
        return path
    }

    private func dashed(_ path: Path, dash: [CGFloat], offsets: [CGFloat], in context: inout GraphicsContext) {
        for (color, offset) in zip(StepIcon.colors, offsets) {
            context.stroke(path, with: .color(color), style: StrokeStyle(
                lineWidth: 6, lineCap: .round, lineJoin: .round, dash: dash, dashPhase: offset
            ))
        }
    }

    private func stroke(_ path: Path, color: Color, width: CGFloat, in context: inout GraphicsContext) {
        context.stroke(path, with: .color(color), style: StrokeStyle(lineWidth: width, lineCap: .round, lineJoin: .round))
    }
}

private func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x, y: y) }

#Preview("Step icons") {
    HStack(spacing: 12) {
        ForEach(StepIcon.allCases, id: \.self) { StepIconTile(icon: $0) }
    }
    .padding()
    .background(Theme.Colors.background)
}
