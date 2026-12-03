// swift-tools-version: 6.0
//
// MediaInfoViewer - native macOS port (AppKit + Foundation).
//
// The Windows and Linux builds are completely independent of this package:
// `swift build` / `make` in this directory never touches them.

import PackageDescription

let package = Package(
    name: "MediaInfoViewer",
    platforms: [
        .macOS(.v12),
    ],
    products: [
        .executable(name: "MediaInfoViewer", targets: ["MediaInfoViewer"]),
        .library(name: "MediaInfoCore", targets: ["MediaInfoCore"]),
    ],
    targets: [
        .target(name: "MediaInfoCore"),
        .executableTarget(
            name: "MediaInfoViewer",
            dependencies: ["MediaInfoCore"]
        ),
        .testTarget(
            name: "MediaInfoCoreTests",
            dependencies: ["MediaInfoCore"]
        ),
    ],
    // The AppKit code is deliberately written in Swift 5 language mode so the
    // SwiftPM build works with both older and current Xcode toolchains.
    swiftLanguageModes: [.v5]
)
