// swift-tools-version:6.0
import PackageDescription

// QuickCast — a free, native macOS radial-menu utility (a Luma Ring alternative).
//
// Layout:
//   QuickCastCore  — pure, UI-free logic: file-type detection, ring model/catalog,
//                    segment geometry, persisted settings, image conversion and
//                    file metadata. Fully unit-tested.
//   QuickCast      — the AppKit/SwiftUI application shell: menu-bar app, global
//                    input monitoring, the radial overlay, settings window and the
//                    action dispatcher.
//
// The Swift 6.0 compiler is used; the language mode is pinned to Swift 5 to keep the
// C-interop-heavy AppKit/CoreGraphics code (CGEventTap callbacks, NSApplication) free
// of strict-concurrency friction. A concurrency audit is planned for Phase 5.

let package = Package(
    name: "QuickCast",
    platforms: [.macOS(.v14)],
    targets: [
        .target(
            name: "QuickCastCore",
            path: "Sources/QuickCastCore",
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
        .executableTarget(
            name: "QuickCast",
            dependencies: ["QuickCastCore"],
            path: "Sources/QuickCast",
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
        .testTarget(
            name: "QuickCastTests",
            dependencies: ["QuickCastCore"],
            path: "Tests/QuickCastTests",
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
    ]
)
