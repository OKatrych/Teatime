// Renders Teatime's artwork: `swift run teatime-art icon <dir>` or `swift run teatime-art screens <dir>`.
import AppKit
import SwiftUI
import TeatimeFakes
import TeatimeKit

func write(_ image: NSBitmapImageRep, to url: URL) throws {
    try image.representation(using: .png, properties: [:])!.write(to: url)
    print(url.path)
}

func snapshot(_ view: some View, dark: Bool) -> NSBitmapImageRep {
    let backdrop = dark ? Color(red: 0.16, green: 0.15, blue: 0.15) : Color(red: 0.96, green: 0.95, blue: 0.94)
    return capture(stage(view.background(backdrop, in: .rect(cornerRadius: 26)).padding(1), dark: dark), scale: 2)
}

/// Puts the view in a real window, because ImageRenderer skips everything from AppKit.
func stage(_ view: some View, dark: Bool) -> NSView {
    let hosting = NSHostingView(rootView: view)
    let window = NSWindow(contentRect: .zero, styleMask: .borderless, backing: .buffered, defer: false)
    window.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
    window.isOpaque = false
    window.backgroundColor = .clear
    window.contentView = hosting
    window.setContentSize(hosting.fittingSize)
    hosting.layoutSubtreeIfNeeded()
    RunLoop.main.run(until: .now + 1.2)
    return hosting
}

func capture(_ view: NSView, scale: CGFloat) -> NSBitmapImageRep {
    let size = view.bounds.size
    let image = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size.width * scale), pixelsHigh: Int(size.height * scale),
                                 bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                 colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    image.size = size
    view.cacheDisplay(in: view.bounds, to: image)
    return image
}

func renderScreens(to folder: URL) throws {
    func scene(_ name: String, dark: Bool, page: PanelView.Page = .main, hasPermission: Bool = true,
               power: PowerState = PowerState(onBattery: true, batteryLevel: 84),
               setUp: (AwakeController, Preferences) -> Void = { _, _ in }) throws {
        let suite = "teatime-art"
        UserDefaults().removePersistentDomain(forName: suite)
        let preferences = Preferences(UserDefaults(suiteName: suite)!)
        let controller = AwakeController(preferences: preferences, blocker: FakeBlocker(),
                                         lid: FakeLid(isPermissionInstalled: hasPermission),
                                         lidGuard: FakeGuard(), power: power)
        setUp(controller, preferences)
        let view = PanelView(controller: controller, preferences: preferences, loginItem: FakeLoginItem(), page: page)
        try write(snapshot(view, dark: dark), to: folder.appending(path: "\(name)-\(dark ? "dark" : "light").png"))
        UserDefaults().removePersistentDomain(forName: suite)
    }

    for dark in [false, true] {
        try scene("off", dark: dark)
        try scene("light", dark: dark) { controller, preferences in
            preferences.minutes = 120
            controller.start(.minutes(120), brew: .light)
        }
        try scene("strong", dark: dark) { controller, preferences in
            preferences.brew = .strong
            controller.start(.indefinite, brew: .strong)
        }
        try scene("permission", dark: dark, hasPermission: false) { controller, preferences in
            preferences.brew = .strong
            controller.start(.minutes(60), brew: .strong)
        }
        try scene("settings", dark: dark, page: .settings)
    }

    let icons = HStack(spacing: 24) {
        ForEach([MenuBarIcon.off, .light, .strong], id: \.self) { Image(nsImage: $0.image) }
    }
    for dark in [false, true] {
        try write(snapshot(icons.padding(8), dark: dark), to: folder.appending(path: "menubar-\(dark ? "dark" : "light").png"))
    }
}

struct AppIcon: View {
    static let cupScale = 4.3
    /// Drawn at `cupScale`, because ImageRenderer can't draw the tea.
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
    let cup = stage(TeacupView(level: 0.86, strength: 0, isAnimated: false), dark: true)
    let icon = AppIcon(cup: capture(cup, scale: AppIcon.cupScale))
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
