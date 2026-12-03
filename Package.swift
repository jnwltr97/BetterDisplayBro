// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "BetterDisplayBro",
    platforms: [.macOS(.v14)],
    products: [
        .executable(name: "BetterDisplayBro", targets: ["BetterDisplayBro"]),
        .executable(name: "BetterDisplayBroLauncher", targets: ["BetterDisplayBroLauncher"]),
        .executable(name: "BetterDisplayBroScaling", targets: ["BetterDisplayBroScaling"]),
        .library(name: "BetterDisplayBroCore", targets: ["BetterDisplayBroCore"])
    ],
    targets: [
        .target(name: "BetterDisplayBroCore"),
        .executableTarget(name: "BetterDisplayBroLauncher", dependencies: ["BetterDisplayBroCore"]),
        .executableTarget(name: "BetterDisplayBroScaling", dependencies: ["BetterDisplayBroCore"]),
        .target(name: "BetterDisplayBroVirtual",
                publicHeadersPath: "include",
                cSettings: [.unsafeFlags(["-fobjc-arc"])],
                linkerSettings: [.linkedFramework("Foundation"), .linkedFramework("CoreGraphics"), .linkedFramework("IOKit"), .linkedFramework("ColorSync")]),
        .executableTarget(
            name: "BetterDisplayBro",
            dependencies: ["BetterDisplayBroCore", "BetterDisplayBroVirtual"],
            linkerSettings: [
                .linkedFramework("AppKit"),
                .linkedFramework("CoreGraphics"),
                .linkedFramework("ColorSync"),
                .linkedFramework("Carbon"),
                .linkedFramework("IOKit"),
                .linkedFramework("ScreenCaptureKit"),
                .linkedFramework("AVFoundation"),
                .linkedFramework("ServiceManagement")
            ]
        ),
        .testTarget(name: "BetterDisplayBroLauncherTests", dependencies: ["BetterDisplayBroLauncher"]),
        .testTarget(name: "BetterDisplayBroCoreTests", dependencies: ["BetterDisplayBroCore", "BetterDisplayBroVirtual"])
    ]
)
