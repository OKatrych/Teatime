import SwiftUI

/// A glass cup. The tea level shows the time left. Strong tea is darker and has a lid on it.
package struct TeacupView: View, Animatable {
    /// 0 is empty, 1 is full.
    var level: Double
    /// 0 is light, 1 is strong.
    var strength: Double
    var isAnimated: Bool

    package static let size = CGSize(width: 170, height: 126)

    package init(level: Double, strength: Double, isAnimated: Bool = true) {
        self.level = level
        self.strength = strength
        self.isAnimated = isAnimated
    }

    package nonisolated var animatableData: AnimatablePair<Double, Double> {
        get { MainActor.assumeIsolated { AnimatablePair(level, strength) } }
        set { MainActor.assumeIsolated { (level, strength) = (newValue.first, newValue.second) } }
    }

    package var body: some View {
        ZStack {
            Canvas { context, _ in drawBack(in: context) }
            TeaMotion(level: level, strength: strength, isAnimated: isAnimated)
            Canvas { context, _ in drawFront(in: context) }
        }
        .frame(width: Self.size.width, height: Self.size.height)
    }

    // The drawing uses fixed coordinates that match `size`.
    static let centerX: CGFloat = 80
    static let rimY: CGFloat = 46
    static let baseY: CGFloat = 108

    static let bowl = Path { path in
        path.move(to: CGPoint(x: centerX - 46, y: rimY))
        path.addCurve(to: CGPoint(x: centerX - 20, y: baseY),
                      control1: CGPoint(x: centerX - 45, y: rimY + 34), control2: CGPoint(x: centerX - 36, y: baseY))
        path.addLine(to: CGPoint(x: centerX + 20, y: baseY))
        path.addCurve(to: CGPoint(x: centerX + 46, y: rimY),
                      control1: CGPoint(x: centerX + 36, y: baseY), control2: CGPoint(x: centerX + 45, y: rimY + 34))
        path.closeSubpath()
    }

    private static let handle = Path { path in
        path.move(to: CGPoint(x: centerX + 45, y: rimY + 9))
        path.addCurve(to: CGPoint(x: centerX + 35, y: rimY + 43),
                      control1: CGPoint(x: centerX + 78, y: rimY + 2), control2: CGPoint(x: centerX + 70, y: rimY + 42))
    }

    private static let saucer = Path { path in
        path.move(to: CGPoint(x: centerX - 58, y: baseY + 5))
        path.addLine(to: CGPoint(x: centerX + 58, y: baseY + 5))
        path.addQuadCurve(to: CGPoint(x: centerX + 30, y: baseY + 13), control: CGPoint(x: centerX + 50, y: baseY + 13))
        path.addLine(to: CGPoint(x: centerX - 30, y: baseY + 13))
        path.addQuadCurve(to: CGPoint(x: centerX - 58, y: baseY + 5), control: CGPoint(x: centerX - 50, y: baseY + 13))
        path.closeSubpath()
    }

    private static let lid = Path { path in
        path.move(to: CGPoint(x: centerX - 46, y: rimY - 1))
        path.addCurve(to: CGPoint(x: centerX + 46, y: rimY - 1),
                      control1: CGPoint(x: centerX - 34, y: rimY - 23), control2: CGPoint(x: centerX + 34, y: rimY - 23))
        path.closeSubpath()
        path.addEllipse(in: CGRect(x: centerX - 6, y: rimY - 27, width: 12, height: 11))
    }

    private func drawBack(in context: GraphicsContext) {
        drawGlow(in: context, warmth: min(level * 8, 1))

        context.fill(Self.saucer, with: .color(.primary.opacity(0.16)))
        // The glass is see-through, so keep the ends of the handle outside it.
        var outside = context
        outside.clip(to: Self.bowl, options: .inverse)
        outside.stroke(Self.handle, with: .color(.primary.opacity(0.24)), style: StrokeStyle(lineWidth: 6, lineCap: .round))
        context.fill(Self.bowl, with: .color(.primary.opacity(0.07)))
    }

    private func drawFront(in context: GraphicsContext) {
        // Glass edge and a highlight on the left.
        context.stroke(Self.bowl, with: .color(.primary.opacity(0.32)), style: StrokeStyle(lineWidth: 2, lineJoin: .round))
        let highlight = Path { path in
            path.move(to: CGPoint(x: Self.centerX - 36, y: Self.rimY + 12))
            path.addQuadCurve(to: CGPoint(x: Self.centerX - 24, y: Self.baseY - 14),
                              control: CGPoint(x: Self.centerX - 34, y: Self.rimY + 34))
        }
        context.stroke(highlight, with: .color(.white.opacity(0.45)), style: StrokeStyle(lineWidth: 4, lineCap: .round))

        drawLid(in: context)
    }

    private func drawGlow(in context: GraphicsContext, warmth: Double) {
        guard warmth > 0 else { return }
        let center = CGPoint(x: Self.centerX, y: Self.rimY + 26)
        let color = Tea.lightTop.mix(with: Tea.strongTop, by: strength)
        // A circle stretched sideways, so it fades out completely inside the canvas.
        var glow = context
        glow.translateBy(x: center.x, y: center.y)
        glow.scaleBy(x: 1.45, y: 1)
        glow.fill(Path(ellipseIn: CGRect(x: -54, y: -54, width: 108, height: 108)),
                  with: .radialGradient(Gradient(colors: [color.opacity(0.4 * warmth), color.opacity(0)]),
                                        center: .zero, startRadius: 8, endRadius: 54))
    }

    private func drawLid(in context: GraphicsContext) {
        guard strength > 0.01 else { return }
        var lid = context
        lid.opacity = min(strength * 1.5, 1)
        lid.translateBy(x: 0, y: -(1 - strength) * 26)
        lid.fill(Self.lid, with: .linearGradient(
            Gradient(colors: [Tea.strongTop, Tea.strongBottom]),
            startPoint: CGPoint(x: 0, y: Self.rimY - 26), endPoint: CGPoint(x: 0, y: Self.rimY)))
        lid.fill(Path(roundedRect: CGRect(x: Self.centerX - 50, y: Self.rimY - 3, width: 100, height: 5), cornerRadius: 2.5),
                 with: .color(Tea.strongBottom))
    }
}
