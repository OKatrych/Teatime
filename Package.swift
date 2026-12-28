// swift-tools-version: 6.2
import PackageDescription

let mainActor: [SwiftSetting] = [.defaultIsolation(MainActor.self)]

let package = Package(
    name: "Teatime",
    platforms: [.macOS(.v26)],
    targets: [
        // Everything lives in the library, so tests and the art tool can use it.
        .target(name: "TeatimeKit", swiftSettings: mainActor),
        .executableTarget(name: "Teatime", dependencies: ["TeatimeKit"], swiftSettings: mainActor),
        // Stand-ins for caffeinate and pmset.
        .target(name: "TeatimeFakes", dependencies: ["TeatimeKit"], swiftSettings: mainActor),
        // Development only: renders the app icon and the README screenshots.
        .executableTarget(name: "teatime-art", dependencies: ["TeatimeKit", "TeatimeFakes"], swiftSettings: mainActor),
        .testTarget(name: "TeatimeKitTests", dependencies: ["TeatimeKit", "TeatimeFakes", "Teatime"], swiftSettings: mainActor),
    ]
)
