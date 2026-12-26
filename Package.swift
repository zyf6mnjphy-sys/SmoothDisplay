// swift-tools-version: 5.10
import PackageDescription

let package = Package(
    name: "SmoothDisplay",
    platforms: [
        .macOS(.v13)
    ],
    products: [
        .library(name: "SmoothDisplayCore", targets: ["SmoothDisplayCore"]),
        .executable(name: "SmoothDisplay", targets: ["SmoothDisplay"])
    ],
    targets: [
        .target(
            name: "CSmoothDisplayBridge",
            path: "Sources/CSmoothDisplayBridge",
            publicHeadersPath: "include",
            linkerSettings: [
                .linkedFramework("CoreGraphics"),
                .linkedFramework("Foundation")
            ]
        ),
        .target(
            name: "SmoothDisplayCore",
            dependencies: ["CSmoothDisplayBridge"],
            path: "Sources/SmoothDisplayCore",
            linkerSettings: [
                .linkedFramework("CoreGraphics"),
                .linkedFramework("AppKit"),
                .linkedFramework("IOKit")
            ]
        ),
        .executableTarget(
            name: "SmoothDisplay",
            dependencies: ["SmoothDisplayCore"],
            path: "Sources/SmoothDisplay",
            linkerSettings: [
                .linkedFramework("AppKit"),
                .linkedFramework("SwiftUI"),
                .linkedFramework("CoreGraphics")
            ]
        ),
        .testTarget(
            name: "SmoothDisplayCoreTests",
            dependencies: ["SmoothDisplayCore"],
            path: "Tests/SmoothDisplayCoreTests"
        )
    ]
)
