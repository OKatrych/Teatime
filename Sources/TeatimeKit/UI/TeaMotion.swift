import SwiftUI

/// The waves and the steam. Core Animation repeats them outside the app, while a Canvas would
/// have to redraw every frame here.
struct TeaMotion: NSViewRepresentable {
    var level: Double
    var strength: Double
    var isAnimated: Bool

    func makeNSView(context: Context) -> TeaMotionView { TeaMotionView() }

    func updateNSView(_ view: TeaMotionView, context: Context) {
        func resolve(_ color: Color) -> CGColor { color.resolve(in: context.environment).cgColor }
        view.update(level: level, strength: strength,
                    top: resolve(Tea.lightTop.mix(with: Tea.strongTop, by: strength)),
                    bottom: resolve(Tea.lightBottom.mix(with: Tea.strongBottom, by: strength)),
                    steam: resolve(.primary.opacity(0.34)))
        view.isMoving = isAnimated && level > 0.001
    }
}

final class TeaMotionView: NSView {
    private let tea = CALayer()
    private let backWave = CAShapeLayer()
    private let front = CAGradientLayer()
    private let frontWave = CAShapeLayer()
    private let steam = CAGradientLayer()
    private let strands = (0..<4).map { _ in CAShapeLayer() }

    private static let wavelength = 2 * Double.pi * 13
    private static let left = TeacupView.centerX - 50
    private static let steamBottom = TeacupView.rimY - 6

    override var isFlipped: Bool { true }

    init() {
        super.init(frame: CGRect(origin: .zero, size: TeacupView.size))
        wantsLayer = true

        let bowl = CAShapeLayer()
        bowl.path = TeacupView.bowl.cgPath
        tea.mask = bowl
        tea.addSublayer(backWave)
        tea.addSublayer(front)
        backWave.path = Self.wave(phase: 0.46, height: 2)
        frontWave.path = Self.wave(phase: 2.1, height: 1.4)
        front.mask = frontWave

        // Together these look like one blurred stroke. A real blur filter would bring the drawing
        // back into this app.
        let shape = CALayer()
        for (strand, (width, opacity)) in zip(strands, [(9.2, 0.16), (6.8, 0.35), (4.4, 0.49), (2.0, 0.57)]) {
            strand.path = Self.steam(phase: 1.82)
            strand.fillColor = nil
            strand.strokeColor = .black
            strand.lineWidth = width
            strand.lineCap = .round
            strand.opacity = Float(opacity)
            shape.addSublayer(strand)
        }
        steam.mask = shape
        steam.frame = CGRect(x: 0, y: 0, width: TeacupView.size.width, height: Self.steamBottom + 5)
        steam.startPoint = CGPoint(x: 0, y: Self.steamBottom / steam.frame.height)
        steam.endPoint = CGPoint(x: 0, y: (Self.steamBottom - 30) / steam.frame.height)

        layer?.addSublayer(steam)
        layer?.addSublayer(tea)
        // The highest scale of any Mac display.
        for layer in [bowl, backWave, front, frontWave, steam] + strands { layer.contentsScale = 2 }
    }

    required init?(coder: NSCoder) { fatalError() }

    func update(level: Double, strength: Double, top: CGColor, bottom: CGColor, steam steamColor: CGColor) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }

        let fullY = TeacupView.rimY + 9
        let surface = TeacupView.baseY - (TeacupView.baseY - fullY) * max(level, 0.06)
        tea.isHidden = level <= 0.001
        backWave.position = CGPoint(x: 0, y: surface)
        backWave.fillColor = top.copy(alpha: 0.55)
        // Starts a little higher, so the crests fit.
        front.frame = CGRect(x: Self.left, y: surface - 2, width: 100, height: TeacupView.baseY - surface + 2)
        frontWave.position = CGPoint(x: -Self.left, y: 2)
        front.colors = [top, bottom]

        steam.colors = [steamColor, steamColor.copy(alpha: 0)!]
        // The lid keeps the steam in.
        steam.opacity = Float(min(level * 8, 1) * max(1 - strength, 0))
    }

    var isMoving = false {
        didSet {
            guard isMoving != oldValue else { return }
            guard isMoving else {
                for layer in [backWave, frontWave] + strands { layer.removeAllAnimations() }
                return
            }
            backWave.add(Self.slide(by: Self.wavelength, duration: 2 * .pi / 1.1), forKey: nil)
            frontWave.add(Self.slide(by: -Self.wavelength, duration: 2 * .pi / 1.5), forKey: nil)
            let sway = CAKeyframeAnimation(keyPath: "path")
            sway.values = (0...24).map { Self.steam(phase: 1.82 + Double($0) / 24 * 2 * .pi) }
            for strand in strands { strand.add(Self.endless(sway, duration: 2 * .pi / 1.3), forKey: nil) }
        }
    }

    private static func slide(by distance: Double, duration: TimeInterval) -> CAAnimation {
        let slide = CABasicAnimation(keyPath: "transform.translation.x")
        slide.toValue = distance
        return endless(slide, duration: duration)
    }

    private static func endless(_ animation: CAAnimation, duration: TimeInterval) -> CAAnimation {
        animation.duration = duration
        animation.repeatCount = .infinity
        animation.preferredFrameRateRange = CAFrameRateRange(minimum: 24, maximum: 30, preferred: 30)
        return animation
    }

    /// Around y = 0, and one wavelength wider than the cup on both sides, so it can slide.
    private static func wave(phase: Double, height: Double) -> CGPath {
        Path { path in
            path.move(to: CGPoint(x: left - wavelength, y: 70))
            for x in stride(from: left - wavelength, through: left + 104 + wavelength, by: 4) {
                path.addLine(to: CGPoint(x: x, y: sin(x / 13 + phase) * height))
            }
            path.addLine(to: CGPoint(x: left + 104 + wavelength, y: 70))
            path.closeSubpath()
        }.cgPath
    }

    /// Repeats after a full turn of the phase.
    private static func steam(phase: Double) -> CGPath {
        Path { path in
            for (index, offset) in [-20.0, 0, 20].enumerated() {
                let phase = phase + Double(index) * 1.9
                let height = 30 + sin(phase) * 4
                for step in 0...12 {
                    let progress = Double(step) / 12
                    let x = TeacupView.centerX + offset + sin(progress * 5 + phase) * 4.5 * progress
                    let point = CGPoint(x: x, y: steamBottom - height * progress)
                    if step == 0 { path.move(to: point) } else { path.addLine(to: point) }
                }
            }
        }.cgPath
    }
}
