// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "NexusMenuBar",
    platforms: [
        .macOS(.v15)
    ],
    products: [
        .library(name: "NexusMenuBarCore", targets: ["NexusMenuBarCore"]),
        .executable(name: "NexusMenuBar", targets: ["NexusMenuBar"]),
        .executable(name: "nexus-menubar-mcp", targets: ["NexusMenuBarMCP"])
    ],
    targets: [
        .target(
            name: "NexusMenuBarCore",
            path: "Sources/NexusMenuBarCore",
            linkerSettings: [
                .linkedFramework("AppKit"),
                .linkedFramework("ApplicationServices"),
                .linkedFramework("CoreGraphics"),
                .linkedFramework("ScreenCaptureKit"),
                .linkedFramework("ServiceManagement")
            ]
        ),
        .executableTarget(
            name: "NexusMenuBar",
            dependencies: ["NexusMenuBarCore"],
            path: "Sources/NexusMenuBar",
            linkerSettings: [
                .linkedFramework("AppKit"),
                .linkedFramework("SwiftUI"),
                .linkedFramework("ApplicationServices"),
                .linkedFramework("CoreGraphics"),
                .linkedFramework("ScreenCaptureKit")
            ]
        ),
        .executableTarget(
            name: "NexusMenuBarMCP",
            dependencies: ["NexusMenuBarCore"],
            path: "Sources/NexusMenuBarMCP",
            linkerSettings: [
                .linkedFramework("AppKit"),
                .linkedFramework("ApplicationServices"),
                .linkedFramework("CoreGraphics"),
                .linkedFramework("ScreenCaptureKit")
            ]
        ),
        .testTarget(
            name: "NexusMenuBarCoreTests",
            dependencies: ["NexusMenuBarCore"],
            path: "Tests/NexusMenuBarCoreTests"
        )
    ]
)
