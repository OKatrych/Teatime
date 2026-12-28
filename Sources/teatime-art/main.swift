// Renders Teatime's artwork: `swift run teatime-art icon <dir>` or `swift run teatime-art screens <dir>`.
import AppKit
import SwiftUI
import TeatimeFakes
import TeatimeKit

func write(_ image: NSBitmapImageRep, to url: URL) throws {
    try image.representation(using: .png, properties: [:])!.write(to: url)
    print(url.path)
}

/// Uses a plain backdrop, because the blur behind the real panel can't be captured.
func snapshot(_ view: NSView, dark: Bool) -> NSBitmapImageRep {
    let backdrop = NSBox(frame: NSRect(x: 1, y: 1, width: view.frame.width, height: view.frame.height))
    backdrop.boxType = .custom
    backdrop.borderWidth = 0
    backdrop.cornerRadius = 26
    backdrop.fillColor = dark ? NSColor(red: 0.16, green: 0.15, blue: 0.15, alpha: 1) : NSColor(red: 0.96, green: 0.95, blue: 0.94, alpha: 1)
    backdrop.contentViewMargins = .zero
    backdrop.contentView = view
    let margin = NSView(frame: backdrop.frame.insetBy(dx: -1, dy: -1))
    margin.addSubview(backdrop)
    return capture(stage(margin, dark: dark), scale: 2)
}

/// Puts the view in a real window, so it draws in the right appearance.
func stage(_ view: NSView, dark: Bool) -> NSView {
    let size = view.frame.size
    let window = NSWindow(contentRect: .zero, styleMask: .borderless, backing: .buffered, defer: false)
    window.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
    window.isOpaque = false
    window.backgroundColor = .clear
    window.contentView = view
    window.setContentSize(size)
    view.layoutSubtreeIfNeeded()
    RunLoop.main.run(until: .now + 0.3)
    return view
}

/// A label draws its text both by itself and in a subview. On screen only one of them shows, but a
/// capture has both, which makes the text too strong.
func hideDoubledText(in view: NSView) {
    for subview in view.subviews {
        if view is NSTextField { subview.isHidden = true } else { hideDoubledText(in: subview) }
    }
}

func capture(_ view: NSView, scale: CGFloat) -> NSBitmapImageRep {
    hideDoubledText(in: view)
    let size = view.bounds.size
    let image = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size.width * scale), pixelsHigh: Int(size.height * scale),
                                 bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                 colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    image.size = size
    view.cacheDisplay(in: view.bounds, to: image)
    return image
}

func renderScreens(to folder: URL) throws {
    func scene(_ name: String, dark: Bool, page: PanelView.Page = .main, lid: FakeLid = FakeLid(),
               power: PowerState = PowerState(onBattery: true, batteryLevel: 84),
               setUp: (AwakeController, Preferences) -> Void = { _, _ in }) throws {
        let suite = "teatime-art"
        UserDefaults().removePersistentDomain(forName: suite)
        let preferences = Preferences(UserDefaults(suiteName: suite)!)
        let controller = AwakeController(preferences: preferences, blocker: FakeBlocker(),
                                         lid: lid,
                                         lidGuard: FakeGuard(), power: power)
        setUp(controller, preferences)
        let view = PanelView(controller: controller, preferences: preferences, loginItem: FakeLoginItem(), page: page)
        try write(snapshot(view, dark: dark), to: folder.appending(path: "\(name)-\(dark ? "dark" : "light").png"))
        UserDefaults().removePersistentDomain(forName: suite)
    }

    for dark in [false, true] {
        try scene("off", dark: dark)
        try scene("running", dark: dark) { controller, _ in controller.start(.minutes(120), brew: .light) }
        try scene("no-limit", dark: dark) { controller, _ in controller.start(.indefinite, brew: .light) }
        try scene("lid-closed", dark: dark) { controller, preferences in
            preferences.letsDisplaySleep = true
            controller.start(.minutes(300), brew: .strong)
        }
        try scene("stopped", dark: dark) { controller, _ in
            controller.start(.minutes(60), brew: .light)
            controller.stop(.lowBattery(20))
        }
        try scene("permission", dark: dark, lid: FakeLid(isPermissionInstalled: false)) { controller, _ in controller.select(.strong) }
        try scene("battery-too-low", dark: dark, power: PowerState(onBattery: true, batteryLevel: 12)) { controller, _ in
            controller.start(.minutes(60), brew: .strong)
        }
        try scene("too-hot", dark: dark, power: PowerState(isOverheating: true)) { controller, _ in
            controller.start(.minutes(60), brew: .strong)
        }
        let otherApp = FakeLid()
        otherApp.isSleepDisabled = true
        try scene("another-app", dark: dark, lid: otherApp)
        let broken = FakeLid()
        try scene("sleep-still-off", dark: dark, lid: broken) { controller, _ in
            controller.start(.minutes(60), brew: .strong)
            broken.isBroken = true
            controller.stop(.user)
        }
        try scene("settings", dark: dark, page: .settings)
    }

    for dark in [false, true] {
        let icons = NSStackView(views: [MenuBarIcon.off, .light, .strong].map { NSImageView(image: $0.image) })
        icons.spacing = 24
        icons.edgeInsets = NSEdgeInsets(top: 8, left: 8, bottom: 8, right: 8)
        icons.setFrameSize(icons.fittingSize)
        try write(snapshot(icons, dark: dark), to: folder.appending(path: "menubar-\(dark ? "dark" : "light").png"))
    }
}

struct AppIcon: View {
    static let cupScale = 4.3
    /// Drawn at `cupScale`, because ImageRenderer skips everything from AppKit.
    let cup: NSBitmapImageRep

    var body: some View {
        // Apple's icon grid: an 824 point tile on a 1024 point canvas.
        RoundedRectangle(cornerRadius: 185, style: .continuous)
            .fill(LinearGradient(colors: [Color(red: 0.17, green: 0.42, blue: 0.35), Color(red: 0.06, green: 0.20, blue: 0.18)],
                                 startPoint: .top, endPoint: .bottom))
            .overlay {
                Image(decorative: cup.cgImage!, scale: 1)
                    .interpolation(.high)
                    .offset(x: 14, y: 6)
            }
            .frame(width: 824, height: 824)
            .clipShape(.rect(cornerRadius: 185, style: .continuous))
            .shadow(color: .black.opacity(0.25), radius: 12, y: 10)
            .frame(width: 1024, height: 1024)
            .environment(\.colorScheme, .dark)
    }
}

func renderIcon(to folder: URL) throws {
    let iconset = folder.appending(path: "AppIcon.iconset")
    try FileManager.default.createDirectory(at: iconset, withIntermediateDirectories: true)
    let cup = TeacupView(isAnimated: false)
    cup.show(level: 0.86, isStrong: false)
    let icon = AppIcon(cup: capture(stage(cup, dark: true), scale: AppIcon.cupScale))
    for points in [16, 32, 128, 256, 512] {
        for scale in [1, 2] {
            let renderer = ImageRenderer(content: icon)
            renderer.scale = CGFloat(points * scale) / 1024
            let name = "icon_\(points)x\(points)\(scale == 2 ? "@2x" : "").png"
            try write(NSBitmapImageRep(cgImage: renderer.cgImage!), to: iconset.appending(path: name))
        }
    }
}

let arguments = CommandLine.arguments
guard arguments.count == 3, ["icon", "screens"].contains(arguments[1]) else {
    print("usage: teatime-art icon|screens <dir>")
    exit(64)
}
NSApplication.shared.setActivationPolicy(.prohibited)
let folder = URL(fileURLWithPath: arguments[2])
try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
if arguments[1] == "icon" { try renderIcon(to: folder) } else { try renderScreens(to: folder) }
