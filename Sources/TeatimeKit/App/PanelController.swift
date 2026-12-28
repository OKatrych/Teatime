import AppKit

/// Shows the panel under the menu bar icon. The panel only exists while it is open, so the
/// animations cost nothing when it's closed.
package final class PanelController: NSObject, NSWindowDelegate {
    private let makeContent: () -> PanelView
    private let shouldStayOpen: () -> Bool
    private var panel: NSPanel?
    private weak var button: NSStatusBarButton?
    private var clickMonitor: Any?
    private var closedAt = Date.distantPast

    /// Gives the blur its round corners. The window shadow follows it.
    private static let mask: NSImage = {
        let radius: CGFloat = 26
        let mask = NSImage(size: NSSize(width: 2 * radius + 1, height: 2 * radius + 1), flipped: false) { bounds in
            NSBezierPath(roundedRect: bounds, xRadius: radius, yRadius: radius).fill()
            return true
        }
        mask.capInsets = NSEdgeInsets(top: radius, left: radius, bottom: radius, right: radius)
        return mask
    }()

    package init(content: @escaping () -> PanelView, shouldStayOpen: @escaping () -> Bool) {
        makeContent = content
        self.shouldStayOpen = shouldStayOpen
    }

    package func toggle(under button: NSStatusBarButton) {
        if panel != nil {
            close()
        } else if closedAt.timeIntervalSinceNow < -0.2 {
            // The click on the icon can close the panel by itself first. Don't reopen it then.
            open(under: button)
        }
    }

    package func open(under button: NSStatusBarButton) {
        guard panel == nil else { return }
        self.button = button

        let content = makeContent()
        content.onHeightChange = { [weak self] in self?.resize(toHeight: $0) }

        let blur = NSVisualEffectView()
        blur.material = .popover
        blur.state = .active
        blur.maskImage = Self.mask
        let panel = MenuPanel(contentRect: frame(height: content.frame.height), styleMask: [.borderless, .nonactivatingPanel],
                              backing: .buffered, defer: false)
        panel.contentView = blur
        content.frame = blur.bounds
        content.autoresizingMask = [.width, .height]
        blur.addSubview(content)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.level = .popUpMenu
        panel.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary, .ignoresCycle]
        panel.isReleasedWhenClosed = false
        panel.animationBehavior = .utilityWindow
        panel.delegate = self
        panel.onCancel = { [weak self] in self?.close() }
        self.panel = panel
        panel.makeKeyAndOrderFront(nil)
        // Otherwise the time field takes the focus, and with it the Return key.
        panel.makeFirstResponder(nil)

        clickMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            self?.closeUnlessBusy()
        }
        // The button clears its own highlight after this click, so set it afterwards.
        DispatchQueue.main.async { [weak self] in
            if self?.panel != nil { button.highlight(true) }
        }
    }

    package func close() {
        guard let panel else { return }
        self.panel = nil
        closedAt = .now
        if let clickMonitor { NSEvent.removeMonitor(clickMonitor) }
        clickMonitor = nil
        button?.highlight(false)
        panel.delegate = nil
        panel.orderOut(nil)
    }

    package func windowDidResignKey(_ notification: Notification) { closeUnlessBusy() }

    /// The administrator prompt takes the focus, but the panel should still be there afterwards.
    private func closeUnlessBusy() {
        if !shouldStayOpen() { close() }
    }

    private func resize(toHeight height: CGFloat) {
        guard let panel, abs(panel.frame.height - height) > 0.5 else { return }
        panel.animator().setFrame(frame(height: height), display: true)
    }

    private func frame(height: CGFloat) -> NSRect {
        guard let button, let window = button.window else { return NSRect(x: 0, y: 0, width: PanelView.width, height: height) }
        let anchor = window.convertToScreen(button.convert(button.bounds, to: nil))
        let screen = (window.screen ?? NSScreen.main)?.visibleFrame ?? anchor
        let x = min(max(anchor.midX - PanelView.width / 2, screen.minX + 8), screen.maxX - PanelView.width - 8)
        // On half a point, an animated resize would make the window one point too large.
        return NSRect(x: x.rounded(), y: (anchor.minY - 6 - height).rounded(), width: PanelView.width, height: height)
    }
}

private final class MenuPanel: NSPanel {
    var onCancel: () -> Void = {}
    override var canBecomeKey: Bool { true }
    override func cancelOperation(_ sender: Any?) { onCancel() }

    /// There is no main menu that could handle Command-Q.
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if super.performKeyEquivalent(with: event) { return true }
        guard event.modifierFlags.contains(.command), event.charactersIgnoringModifiers == "q" else { return false }
        NSApp.terminate(nil)
        return true
    }
}
