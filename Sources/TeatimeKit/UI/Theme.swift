import AppKit

extension Brew {
    var name: String { self == .light ? "Light" : "Strong" }
    var summary: String { self == .light ? "While the lid is open" : "Even with the lid closed" }

    /// Dark enough for white text.
    var accent: NSColor {
        self == .light ? NSColor(srgbRed: 0.72, green: 0.38, blue: 0.05, alpha: 1) : NSColor(srgbRed: 0.58, green: 0.20, blue: 0.12, alpha: 1)
    }
}

extension NSColor {
    /// A faint label color. It only fits the current appearance, so ask for it again on every draw.
    static func ink(_ opacity: Double) -> NSColor { .labelColor.withAlphaComponent(0.85 * opacity) }
}

extension NSFont {
    static func body(_ weight: Weight = .regular) -> NSFont { .systemFont(ofSize: 13, weight: weight) }
    static func callout(_ weight: Weight = .regular) -> NSFont { .systemFont(ofSize: 12, weight: weight) }
    static func caption(_ weight: Weight = .regular) -> NSFont { .systemFont(ofSize: 10, weight: weight) }
}

extension NSControl {
    /// What VoiceOver finds: the cell, in controls that have one.
    var spoken: any NSAccessibilityProtocol { cell ?? self }
}

/// Text on one line, or wrapped if it has a width.
func label(_ text: String = "", _ font: NSFont = .body(), _ color: NSColor = .labelColor, width: CGFloat? = nil) -> NSTextField {
    let label = width == nil ? NSTextField(labelWithString: text) : NSTextField(wrappingLabelWithString: text)
    label.isSelectable = false
    label.font = font
    label.textColor = color
    if let width { label.preferredMaxLayoutWidth = width }
    return label
}

func symbol(_ name: String, _ font: NSFont, _ color: NSColor = .labelColor) -> NSImageView {
    let view = NSImageView(image: NSImage(systemSymbolName: name, accessibilityDescription: nil)!)
    view.symbolConfiguration = NSImage.SymbolConfiguration(pointSize: font.pointSize, weight: .regular)
    view.contentTintColor = color
    view.spoken.setAccessibilityElement(false)
    return view
}

func stack(_ orientation: NSUserInterfaceLayoutOrientation, spacing: CGFloat, _ views: [NSView]) -> NSStackView {
    let stack = NSStackView(views: views)
    stack.orientation = orientation
    stack.spacing = spacing
    return stack
}

/// A column on a faint rounded background.
final class Card: NSStackView {
    init(spacing: CGFloat, insets: NSEdgeInsets, _ views: [NSView]) {
        super.init(frame: .zero)
        orientation = .vertical
        alignment = .leading
        self.spacing = spacing
        edgeInsets = insets
        for view in views { addArrangedSubview(view) }
    }

    required init?(coder: NSCoder) { fatalError() }

    override func draw(_ dirtyRect: NSRect) {
        NSColor.ink(0.06).setFill()
        NSBezierPath(roundedRect: bounds, xRadius: 14, yRadius: 14).fill()
    }
}

/// Handles the mouse with plain events. NSButton's own way is a loop that reads the event queue,
/// and that would end the tests.
class PanelButton: NSButton {
    enum Look { case icon, plain, chip, primary, tile }

    /// Fills a selected chip or tile, and the main button if it has one.
    var tint: NSColor? { didSet { restyle() } }
    var isSelected = false { didSet { restyle() } }

    private let look: Look
    private let onClick: () -> Void
    private var isHovered = false { didSet { needsDisplay = true } }
    private var isPressed = false { didSet { alphaValue = isPressed ? 0.7 : 1 } }

    init(_ look: Look, _ title: String = "", symbol: String? = nil, tint: NSColor? = nil, isSelected: Bool = false,
         onClick: @escaping () -> Void) {
        self.look = look
        self.onClick = onClick
        self.tint = tint
        self.isSelected = isSelected
        super.init(frame: .zero)
        self.title = title
        isBordered = false
        target = self
        action = #selector(clicked)
        if let symbol {
            image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)
            imagePosition = .imageOnly
            spoken.setAccessibilityLabel(title)
            toolTip = title
        }
        let height: CGFloat? = switch look {
        case .icon, .chip: 28
        case .primary: 38
        case .tile: 56
        case .plain: nil
        }
        if let height { heightAnchor.constraint(equalToConstant: height).isActive = true }
        if look == .icon { widthAnchor.constraint(equalToConstant: 28).isActive = true }
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self))
        restyle()
    }

    required init?(coder: NSCoder) { fatalError() }

    func restyle() {
        font = switch look {
        case .icon: .systemFont(ofSize: 14, weight: .medium)
        case .plain: .callout()
        case .chip: .callout(isSelected ? .semibold : .regular)
        case .primary, .tile: .body(.semibold)
        }
        contentTintColor = switch look {
        case .icon, .plain: .secondaryLabelColor
        case .chip: isSelected ? .white : .labelColor
        case .primary: tint == nil ? .labelColor : .white
        case .tile: .labelColor
        }
        spoken.setAccessibilitySelected(isSelected)
        needsDisplay = true
    }

    private var outline: NSBezierPath {
        let radius = look == .tile ? 14 : bounds.height / 2
        return NSBezierPath(roundedRect: bounds, xRadius: radius, yRadius: radius)
    }

    override func draw(_ dirtyRect: NSRect) {
        let fill: NSColor? = switch look {
        case .icon: isHovered ? .ink(0.1) : nil
        case .plain: nil
        case .chip: isSelected ? tint : .ink(isHovered ? 0.14 : 0.07)
        case .primary: tint ?? .ink(0.1)
        case .tile: isSelected ? tint?.withAlphaComponent(0.16) : .ink(isHovered ? 0.1 : 0.05)
        }
        if let fill {
            fill.setFill()
            outline.fill()
        }
        if look == .tile, isSelected, let tint {
            tint.withAlphaComponent(0.8).setStroke()
            let border = NSBezierPath(roundedRect: bounds.insetBy(dx: 0.75, dy: 0.75), xRadius: 13.25, yRadius: 13.25)
            border.lineWidth = 1.5
            border.stroke()
        }
        super.draw(dirtyRect)
    }

    override var focusRingMaskBounds: NSRect { bounds }
    override func drawFocusRingMask() { outline.fill() }

    override func mouseEntered(with event: NSEvent) { isHovered = true }
    override func mouseExited(with event: NSEvent) { isHovered = false }
    override func mouseDown(with event: NSEvent) { isPressed = isEnabled }
    override func mouseDragged(with event: NSEvent) {
        isPressed = isEnabled && bounds.contains(convert(event.locationInWindow, from: nil))
    }
    override func mouseUp(with event: NSEvent) {
        guard isPressed else { return }
        isPressed = false
        clicked()
    }

    /// For the keyboard and VoiceOver.
    override func performClick(_ sender: Any?) {
        if isEnabled { clicked() }
    }

    @objc private func clicked() { onClick() }
}
