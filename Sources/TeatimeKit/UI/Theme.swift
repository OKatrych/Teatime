import AppKit

extension NSColor {
    /// A faint label color. It only fits the current appearance, so ask for it again on every draw.
    static func ink(_ opacity: Double) -> NSColor { .labelColor.withAlphaComponent(0.85 * opacity) }

    /// For small text. The system's secondary color is too faint for that in light mode.
    static let dim = adaptive(light: NSColor(white: 0, alpha: 0.6), dark: NSColor(white: 1, alpha: 0.6))
    /// Dark enough for white text.
    static let amber = NSColor(srgbRed: 0.66, green: 0.34, blue: 0.04, alpha: 1)
    static let amberSymbol = adaptive(light: amber, dark: NSColor(srgbRed: 0.90, green: 0.60, blue: 0.18, alpha: 1))

    private static func adaptive(light: NSColor, dark: NSColor) -> NSColor {
        NSColor(name: nil) { $0.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? dark : light }
    }
}

extension NSFont {
    static func body(_ weight: Weight = .regular) -> NSFont { .systemFont(ofSize: 13, weight: weight) }
    static func title(_ size: CGFloat = 17) -> NSFont { .monospacedDigitSystemFont(ofSize: size, weight: .semibold) }
    static let caption = NSFont.systemFont(ofSize: 11)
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

func separator(width: CGFloat) -> NSView {
    let line = NSBox()
    line.boxType = .separator
    line.widthAnchor.constraint(equalToConstant: width).isActive = true
    return line
}

/// A title, a line that explains it, and a switch.
final class SwitchRow: NSStackView {
    private let toggle = NSSwitch()
    private let detail: NSTextField
    private let onChange: (Bool) -> Void

    init(_ title: String, _ explanation: String = "", width: CGFloat, onChange: @escaping (Bool) -> Void) {
        self.onChange = onChange
        detail = label(explanation, .caption, .dim, width: width - 46)
        super.init(frame: .zero)
        let text = stack(.vertical, spacing: 1, [label(title), detail])
        text.alignment = .leading
        distribution = .equalSpacing
        for view in [text, toggle] { addArrangedSubview(view) }
        toggle.controlSize = .mini
        toggle.spoken.setAccessibilityLabel(title)
        toggle.target = self
        toggle.action = #selector(changed)
        heightAnchor.constraint(greaterThanOrEqualToConstant: 38).isActive = true
        heightAnchor.constraint(greaterThanOrEqualTo: text.heightAnchor, constant: 14).isActive = true
        widthAnchor.constraint(equalToConstant: width).isActive = true
        explain(explanation)
    }

    required init?(coder: NSCoder) { fatalError() }

    func show(_ isOn: Bool) { toggle.state = isOn ? .on : .off }

    func explain(_ explanation: String) {
        detail.stringValue = explanation
        detail.isHidden = explanation.isEmpty
        toggle.spoken.setAccessibilityHelp(explanation)
    }

    @objc private func changed() { onChange(toggle.state == .on) }
}

/// Handles the mouse with plain events. NSButton's own way is a loop that reads the event queue,
/// and that would end the tests.
final class PanelButton: NSButton {
    enum Look { case icon, chip, tile, pill }
    enum Fill { case faint, accent, ink }

    private let look: Look
    private let fill: Fill
    private let onClick: () -> Void
    private var isHovered = false { didSet { needsDisplay = true } }
    private var isPressed = false { didSet { alphaValue = isPressed ? 0.7 : 1 } }

    /// The hint says more than the title. It is the tooltip and what VoiceOver reads.
    init(
        _ look: Look, _ title: String = "", symbol: String? = nil, fill: Fill = .faint, hint: String? = nil,
        onClick: @escaping () -> Void
    ) {
        self.look = look
        self.fill = fill
        self.onClick = onClick
        super.init(frame: .zero)
        self.title = title
        isBordered = false
        target = self
        action = #selector(clicked)
        if let symbol {
            image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)
            imagePosition = .imageOnly
        }
        if let hint {
            spoken.setAccessibilityLabel(hint)
            toolTip = hint
        }
        font = look == .icon ? .systemFont(ofSize: 14, weight: .medium) : .body(.semibold)
        contentTintColor =
            switch fill {
            case .faint: look == .icon ? .dim : .labelColor
            case .accent: .white
            case .ink: .windowBackgroundColor
            }
        let height: CGFloat =
            switch look {
            case .icon, .chip: 28
            case .tile: 44
            case .pill: 40
            }
        heightAnchor.constraint(equalToConstant: height).isActive = true
        if look == .icon { widthAnchor.constraint(equalToConstant: 28).isActive = true }
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self))
    }

    required init?(coder: NSCoder) { fatalError() }

    /// Otherwise the shape of the symbol changes the size of the button. A flat one made it too low.
    override var alignmentRectInsets: NSEdgeInsets { NSEdgeInsetsZero }

    private var outline: NSBezierPath {
        let radius = look == .tile ? 12 : bounds.height / 2
        return NSBezierPath(roundedRect: bounds, xRadius: radius, yRadius: radius)
    }

    override func draw(_ dirtyRect: NSRect) {
        let color: NSColor =
            switch fill {
            case .faint: .ink(look == .icon ? (isHovered ? 0.1 : 0) : (isHovered ? 0.15 : 0.09))
            case .accent: .amber
            case .ink: .labelColor
            }
        color.setFill()
        outline.fill()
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
