import AppKit

/// A glass cup. The tea level shows the time left. Strong tea is darker and has a lid on it.
///
/// It is made of layers, because Core Animation repeats the waves and the steam outside the app.
/// Drawing them here would take a redraw for every frame.
package final class TeacupView: NSView {
    package static let size = CGSize(width: 170, height: 126)

    private(set) var isMoving = false
    private let isAnimated: Bool
    private var level = 0.0
    private var isStrong = false

    private let scene = CALayer()
    private let glow = CAGradientLayer()
    private let steam = CAGradientLayer()
    private let strands = (0..<4).map { _ in CAShapeLayer() }
    private let saucer = CAShapeLayer()
    private let handle = CAShapeLayer()
    private let glass = CAShapeLayer()
    private let tea = CALayer()
    private let backWave = CAShapeLayer()
    private let front = CAGradientLayer()
    private let frontWave = CAShapeLayer()
    private let edge = CAShapeLayer()
    private let highlight = CAShapeLayer()
    private let lid = CALayer()

    package init(isAnimated: Bool) {
        self.isAnimated = isAnimated
        super.init(frame: CGRect(origin: .zero, size: Self.size))
        setAccessibilityElement(false)
        wantsLayer = true
        setUpLayers()
        show(level: 0, isStrong: false)
    }

    required init?(coder: NSCoder) { fatalError() }

    package override var isFlipped: Bool { true }
    package override var intrinsicContentSize: NSSize { Self.size }

    /// Moves and scales the drawing inside the view.
    func place(_ transform: CGAffineTransform) {
        CATransaction.begin()
        CATransaction.setDisableActions(!isAnimated || window == nil)
        CATransaction.setAnimationDuration(0.5)
        CATransaction.setAnimationTimingFunction(CAMediaTimingFunction(controlPoints: 0.3, 1.15, 0.5, 1))
        scene.setAffineTransform(transform)
        CATransaction.commit()
    }

    /// 0 is empty, 1 is full.
    package func show(level: Double, isStrong: Bool) {
        let isOtherBrew = isStrong != self.isStrong
        // A running session also lowers the level a little every second. Nobody would see that move.
        let isJump = abs(level - self.level) > 0.02
        self.level = level
        self.isStrong = isStrong
        // Outside the transaction, which would never complete with an endless animation in it.
        if isAnimated, level > 0 { startMoving() }

        CATransaction.begin()
        CATransaction.setCompletionBlock { [weak self] in
            MainActor.assumeIsolated { self?.stopMovingIfEmpty() }
        }
        CATransaction.setDisableActions(!isAnimated || window == nil || !(isOtherBrew || isJump))
        CATransaction.setAnimationDuration(isOtherBrew ? 0.45 : 0.9)
        // The lid goes a little too far and settles.
        CATransaction.setAnimationTimingFunction(
            isOtherBrew ? CAMediaTimingFunction(controlPoints: 0.34, 1.4, 0.64, 1) : CAMediaTimingFunction(name: .easeInEaseOut))

        let (top, bottom) = isStrong ? Self.strongTea : Self.lightTea
        let warmth = Float(min(level * 8, 1))
        glow.colors = [top.copy(alpha: 0.4)!, top.copy(alpha: 0)!]
        glow.opacity = warmth
        // The lid keeps the steam in.
        steam.opacity = isStrong ? 0 : warmth

        // An empty cup has its waves below the bottom.
        let surface = level > 0 ? Self.baseY - (Self.baseY - Self.rimY - 9) * max(level, 0.06) : Self.baseY + 3
        backWave.position = CGPoint(x: 0, y: surface)
        backWave.fillColor = top.copy(alpha: 0.55)
        // Starts a little higher, so the crests fit.
        front.frame = CGRect(x: Self.left, y: surface - 2, width: 100, height: max(Self.baseY - surface, 0) + 2)
        front.colors = [top, bottom]

        lid.position = CGPoint(x: 0, y: isStrong ? 0 : -26)
        lid.opacity = isStrong ? 1 : 0
        CATransaction.commit()
    }

    // MARK: Motion

    private func startMoving() {
        guard !isMoving else { return }
        isMoving = true
        backWave.add(Self.slide(by: Self.wavelength, duration: 2 * .pi / 1.1), forKey: "motion")
        frontWave.add(Self.slide(by: -Self.wavelength, duration: 2 * .pi / 1.5), forKey: "motion")
        let sway = CAKeyframeAnimation(keyPath: "path")
        sway.values = (0...24).map { Self.steam(phase: 1.82 + Double($0) / 24 * 2 * .pi) }
        for strand in strands { strand.add(Self.endless(sway, duration: 2 * .pi / 1.3), forKey: "motion") }
    }

    private func stopMovingIfEmpty() {
        guard isMoving, level == 0 else { return }
        isMoving = false
        for layer in [backWave, frontWave] + strands { layer.removeAnimation(forKey: "motion") }
    }

    private static func slide(by distance: Double, duration: TimeInterval) -> CAAnimation {
        let slide = CABasicAnimation(keyPath: "transform.translation.x")
        slide.toValue = distance
        return endless(slide, duration: duration)
    }

    private static func endless(_ animation: CAAnimation, duration: TimeInterval) -> CAAnimation {
        animation.duration = duration
        animation.repeatCount = .infinity
        // At the full rate of the display, the window server would work three times as hard.
        animation.preferredFrameRateRange = CAFrameRateRange(minimum: 24, maximum: 30, preferred: 30)
        return animation
    }

    // MARK: Drawing

    package override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        updateInk()
    }

    private func updateInk() {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        effectiveAppearance.performAsCurrentDrawingAppearance {
            saucer.fillColor = NSColor.ink(0.16).cgColor
            handle.fillColor = NSColor.ink(0.24).cgColor
            glass.fillColor = NSColor.ink(0.07).cgColor
            edge.strokeColor = NSColor.ink(0.32).cgColor
            steam.colors = [NSColor.ink(0.34).cgColor, NSColor.ink(0).cgColor]
        }
        CATransaction.commit()
    }

    private func setUpLayers() {
        let glowCenter = CGPoint(x: Self.centerX, y: Self.rimY + 26)
        glow.type = .radial
        glow.frame = CGRect(x: glowCenter.x - 78, y: glowCenter.y - 54, width: 156, height: 108)
        glow.startPoint = CGPoint(x: 0.5, y: 0.5)
        glow.endPoint = CGPoint(x: 1, y: 1)
        glow.locations = [0.15, 1]

        // Together these look like one blurred stroke.
        let strandMask = CALayer()
        for (strand, (width, opacity)) in zip(strands, [(9.2, 0.16), (6.8, 0.35), (4.4, 0.49), (2.0, 0.57)]) {
            strand.path = Self.steam(phase: 1.82)
            strand.fillColor = nil
            strand.strokeColor = .black
            strand.lineWidth = width
            strand.lineCap = .round
            strand.opacity = Float(opacity)
            strandMask.addSublayer(strand)
        }
        steam.mask = strandMask
        steam.frame = CGRect(x: 0, y: 0, width: Self.size.width, height: Self.steamBottom + 5)
        steam.startPoint = CGPoint(x: 0, y: Self.steamBottom / steam.frame.height)
        steam.endPoint = CGPoint(x: 0, y: (Self.steamBottom - 30) / steam.frame.height)

        saucer.path = Self.saucer
        // The glass is see-through, so keep the ends of the handle outside it.
        handle.path = Self.handle.copy(strokingWithWidth: 6, lineCap: .round, lineJoin: .round, miterLimit: 10)
            .subtracting(Self.bowl)
        glass.path = Self.bowl

        let bowl = CAShapeLayer()
        bowl.path = Self.bowl
        tea.mask = bowl
        tea.sublayers = [backWave, front]
        backWave.path = Self.wave(phase: 0.46, height: 2)
        frontWave.path = Self.wave(phase: 2.1, height: 1.4)
        frontWave.position = CGPoint(x: -Self.left, y: 2)
        front.mask = frontWave

        edge.path = Self.bowl
        edge.fillColor = nil
        edge.lineWidth = 2
        edge.lineJoin = .round
        highlight.path = Self.highlight
        highlight.fillColor = nil
        highlight.strokeColor = CGColor(gray: 1, alpha: 0.45)
        highlight.lineWidth = 4
        highlight.lineCap = .round

        let dome = CAGradientLayer()
        dome.frame = CGRect(x: Self.centerX - 50, y: Self.rimY - 27, width: 100, height: 27)
        dome.colors = [Self.strongTea.top, Self.strongTea.bottom]
        let domeShape = CAShapeLayer()
        domeShape.path = Self.dome
        domeShape.position = CGPoint(x: -dome.frame.minX, y: -dome.frame.minY)
        dome.mask = domeShape
        let rim = CALayer()
        rim.frame = CGRect(x: Self.centerX - 50, y: Self.rimY - 3, width: 100, height: 5)
        rim.cornerRadius = 2.5
        rim.backgroundColor = Self.strongTea.bottom
        lid.sublayers = [dome, rim]

        let layers = [glow, steam, saucer, handle, glass, tea, edge, highlight, lid]
        scene.anchorPoint = .zero
        scene.bounds = bounds
        scene.sublayers = layers
        layer?.addSublayer(scene)
        // The highest scale of any Mac display.
        for layer in layers + strands + [bowl, backWave, front, frontWave, dome, domeShape, rim] { layer.contentsScale = 2 }
        updateInk()
    }

    // The drawing uses fixed coordinates that match `size`.
    private static let centerX = 80.0
    private static let rimY = 46.0
    private static let baseY = 108.0
    private static let left = centerX - 50
    private static let steamBottom = rimY - 6
    private static let wavelength = 2 * Double.pi * 13

    private static let lightTea = (top: CGColor(srgbRed: 0.98, green: 0.74, blue: 0.30, alpha: 1),
                                   bottom: CGColor(srgbRed: 0.88, green: 0.50, blue: 0.12, alpha: 1))
    private static let strongTea = (top: CGColor(srgbRed: 0.74, green: 0.30, blue: 0.14, alpha: 1),
                                    bottom: CGColor(srgbRed: 0.40, green: 0.12, blue: 0.07, alpha: 1))

    private static func path(_ draw: (CGMutablePath) -> Void) -> CGPath {
        let path = CGMutablePath()
        draw(path)
        return path
    }

    private static let bowl = path { path in
        path.move(to: CGPoint(x: centerX - 46, y: rimY))
        path.addCurve(to: CGPoint(x: centerX - 20, y: baseY),
                      control1: CGPoint(x: centerX - 45, y: rimY + 34), control2: CGPoint(x: centerX - 36, y: baseY))
        path.addLine(to: CGPoint(x: centerX + 20, y: baseY))
        path.addCurve(to: CGPoint(x: centerX + 46, y: rimY),
                      control1: CGPoint(x: centerX + 36, y: baseY), control2: CGPoint(x: centerX + 45, y: rimY + 34))
        path.closeSubpath()
    }

    private static let handle = path { path in
        path.move(to: CGPoint(x: centerX + 45, y: rimY + 9))
        path.addCurve(to: CGPoint(x: centerX + 35, y: rimY + 43),
                      control1: CGPoint(x: centerX + 78, y: rimY + 2), control2: CGPoint(x: centerX + 70, y: rimY + 42))
    }

    private static let saucer = path { path in
        path.move(to: CGPoint(x: centerX - 58, y: baseY + 5))
        path.addLine(to: CGPoint(x: centerX + 58, y: baseY + 5))
        path.addQuadCurve(to: CGPoint(x: centerX + 30, y: baseY + 13), control: CGPoint(x: centerX + 50, y: baseY + 13))
        path.addLine(to: CGPoint(x: centerX - 30, y: baseY + 13))
        path.addQuadCurve(to: CGPoint(x: centerX - 58, y: baseY + 5), control: CGPoint(x: centerX - 50, y: baseY + 13))
        path.closeSubpath()
    }

    private static let highlight = path { path in
        path.move(to: CGPoint(x: centerX - 36, y: rimY + 12))
        path.addQuadCurve(to: CGPoint(x: centerX - 24, y: baseY - 14), control: CGPoint(x: centerX - 34, y: rimY + 34))
    }

    private static let dome = path { path in
        path.move(to: CGPoint(x: centerX - 46, y: rimY - 1))
        path.addCurve(to: CGPoint(x: centerX + 46, y: rimY - 1),
                      control1: CGPoint(x: centerX - 34, y: rimY - 23), control2: CGPoint(x: centerX + 34, y: rimY - 23))
        path.closeSubpath()
        path.addEllipse(in: CGRect(x: centerX - 6, y: rimY - 27, width: 12, height: 11))
    }

    /// Around y = 0, and one wavelength wider than the cup on both sides, so it can slide.
    private static func wave(phase: Double, height: Double) -> CGPath {
        path { path in
            path.move(to: CGPoint(x: left - wavelength, y: 70))
            for x in stride(from: left - wavelength, through: left + 104 + wavelength, by: 4) {
                path.addLine(to: CGPoint(x: x, y: sin(x / 13 + phase) * height))
            }
            path.addLine(to: CGPoint(x: left + 104 + wavelength, y: 70))
            path.closeSubpath()
        }
    }

    /// Repeats after a full turn of the phase.
    private static func steam(phase: Double) -> CGPath {
        path { path in
            for (index, offset) in [-20.0, 0, 20].enumerated() {
                let phase = phase + Double(index) * 1.9
                let height = 30 + sin(phase) * 4
                for step in 0...12 {
                    let progress = Double(step) / 12
                    let x = centerX + offset + sin(progress * 5 + phase) * 4.5 * progress
                    let point = CGPoint(x: x, y: steamBottom - height * progress)
                    if step == 0 { path.move(to: point) } else { path.addLine(to: point) }
                }
            }
        }
    }
}
