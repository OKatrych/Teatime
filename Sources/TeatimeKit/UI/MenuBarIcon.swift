import AppKit

/// Template icons. The state shows in the outline, because the menu bar has no color:
/// an empty cup, a full cup with steam, or a full cup with a lid.
package enum MenuBarIcon: Hashable {
    case off, light, strong

    package init(_ session: Session?) {
        self =
            switch session?.brew {
            case nil: .off
            case .light: .light
            case .strong: .strong
            }
    }

    package var image: NSImage {
        let icon = self
        let image = NSImage(size: NSSize(width: 21, height: 18), flipped: false) { _ in
            icon.draw()
            return true
        }
        image.isTemplate = true
        return image
    }

    private func draw() {
        NSColor.black.set()
        let bowl = NSBezierPath()
        bowl.move(to: NSPoint(x: 2.75, y: 10.5))
        bowl.curve(to: NSPoint(x: 7, y: 3.25), controlPoint1: NSPoint(x: 2.75, y: 6), controlPoint2: NSPoint(x: 4, y: 3.25))
        bowl.line(to: NSPoint(x: 11, y: 3.25))
        bowl.curve(to: NSPoint(x: 15.25, y: 10.5), controlPoint1: NSPoint(x: 14, y: 3.25), controlPoint2: NSPoint(x: 15.25, y: 6))
        bowl.close()
        bowl.lineWidth = 1.4
        bowl.lineJoinStyle = .round
        bowl.stroke()
        if self != .off { bowl.fill() }

        let handle = NSBezierPath()
        handle.move(to: NSPoint(x: 15, y: 9.4))
        handle.curve(to: NSPoint(x: 13.6, y: 5.2), controlPoint1: NSPoint(x: 19.8, y: 10.2), controlPoint2: NSPoint(x: 18.8, y: 5))
        handle.lineWidth = 1.4
        handle.stroke()

        let saucer = NSBezierPath()
        saucer.move(to: NSPoint(x: 3.5, y: 0.9))
        saucer.line(to: NSPoint(x: 14.5, y: 0.9))
        saucer.lineWidth = 1.4
        saucer.lineCapStyle = .round
        saucer.stroke()

        switch self {
        case .off: break
        case .light:
            for x in [6.6, 11.4] {
                let steam = NSBezierPath()
                steam.move(to: NSPoint(x: x, y: 12.7))
                steam.curve(
                    to: NSPoint(x: x, y: 17.2), controlPoint1: NSPoint(x: x - 2, y: 14.3), controlPoint2: NSPoint(x: x + 2, y: 15.6))
                steam.lineWidth = 1.3
                steam.lineCapStyle = .round
                steam.stroke()
            }
        case .strong:
            let lid = NSBezierPath()
            lid.move(to: NSPoint(x: 2.2, y: 12.4))
            lid.curve(to: NSPoint(x: 15.8, y: 12.4), controlPoint1: NSPoint(x: 4.5, y: 16.2), controlPoint2: NSPoint(x: 13.5, y: 16.2))
            lid.close()
            lid.fill()
            NSBezierPath(ovalIn: NSRect(x: 7.7, y: 14.9, width: 2.6, height: 2.6)).fill()
        }
    }
}
