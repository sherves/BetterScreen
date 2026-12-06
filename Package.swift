// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "BetterScreen",
    platforms: [.macOS(.v14)],
    products: [
        .executable(name: "betterscreen", targets: ["betterscreen"]),
        .executable(name: "BetterScreenApp", targets: ["BetterScreenApp"]),
    ],
    dependencies: [
        .package(path: "Vendor/Snug/Vendor/PermissionFlow"),
    ],
    targets: [
        // MARK: - BetterScreen Core & Apps (Swift 5 language mode)
        .target(
            name: "DisplayCore",
            swiftSettings: [.swiftLanguageMode(.v5)],
            linkerSettings: [
                .linkedFramework("CoreGraphics"),
                .linkedFramework("AppKit"),
                .linkedFramework("ColorSync"),
                .linkedFramework("IOKit"),
                .linkedFramework("Carbon"),
            ]
        ),
        .executableTarget(
            name: "betterscreen",
            dependencies: [
                "DisplayCore",
                "SnugCore",
                "SnugSystem",
                "RemoteUUSystem",
                "RemoteCrossDeskSystem",
                "RemoteAskLinkSystem",
                "RemoteRustDeskSystem",
            ],
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
        .executableTarget(
            name: "BetterScreenApp",
            dependencies: [
                "DisplayCore",
                "SnugCore",
                "SnugRuntime",
            ],
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),

        // MARK: - Vendored Snug v2.15.0 Modules (Swift 6)
        .target(
            name: "CGVirtualDisplayBridge",
            path: "Vendor/Snug/Sources/CGVirtualDisplayBridge"
        ),
        .target(
            name: "SnugCore",
            path: "Vendor/Snug/Sources/SnugCore"
        ),
        .target(
            name: "SnugSystem",
            dependencies: ["SnugCore", "CGVirtualDisplayBridge"],
            path: "Vendor/Snug/Sources/SnugSystem"
        ),
        .target(
            name: "RemoteUU",
            dependencies: ["SnugCore"],
            path: "Vendor/Snug/Sources/Remotes/UU/Logic"
        ),
        .target(
            name: "RemoteUUSystem",
            dependencies: ["RemoteUU", "SnugCore", "SnugSystem"],
            path: "Vendor/Snug/Sources/Remotes/UU/System"
        ),
        .target(
            name: "RemoteCrossDesk",
            dependencies: ["SnugCore"],
            path: "Vendor/Snug/Sources/Remotes/CrossDesk/Logic"
        ),
        .target(
            name: "RemoteCrossDeskSystem",
            dependencies: ["RemoteCrossDesk", "SnugCore", "SnugSystem"],
            path: "Vendor/Snug/Sources/Remotes/CrossDesk/System"
        ),
        .target(
            name: "RemoteAskLink",
            dependencies: ["SnugCore"],
            path: "Vendor/Snug/Sources/Remotes/AskLink/Logic"
        ),
        .target(
            name: "RemoteAskLinkSystem",
            dependencies: ["RemoteAskLink", "SnugCore", "SnugSystem"],
            path: "Vendor/Snug/Sources/Remotes/AskLink/System"
        ),
        .target(
            name: "RemoteRustDesk",
            dependencies: ["SnugCore"],
            path: "Vendor/Snug/Sources/Remotes/RustDesk/Logic"
        ),
        .target(
            name: "RemoteRustDeskSystem",
            dependencies: ["RemoteRustDesk", "SnugCore", "SnugSystem"],
            path: "Vendor/Snug/Sources/Remotes/RustDesk/System"
        ),
        .target(
            name: "Dock",
            dependencies: ["SnugCore"],
            path: "Vendor/Snug/Sources/Dock/Logic"
        ),
        .target(
            name: "DockSystem",
            dependencies: ["Dock", "SnugCore"],
            path: "Vendor/Snug/Sources/Dock/System"
        ),
        .target(
            name: "SnugRuntime",
            dependencies: [
                "SnugCore",
                "SnugSystem",
                "RemoteUUSystem",
                "RemoteCrossDeskSystem",
                "RemoteAskLinkSystem",
                "RemoteRustDeskSystem",
                "DockSystem",
                .product(name: "PermissionFlow", package: "PermissionFlow"),
            ],
            path: "Vendor/Snug/Sources/Snug",
            exclude: [
                "main.swift",
                "App/AppDelegate.swift",
                "UI/StatusBarController.swift",
                "Debug",
            ]
        ),

        // MARK: - Snug Test Suites
        .testTarget(
            name: "SnugCoreTests",
            dependencies: ["SnugCore"],
            path: "Vendor/Snug/Tests/SnugCoreTests"
        ),
        .testTarget(
            name: "DockTests",
            dependencies: ["Dock", "SnugCore"],
            path: "Vendor/Snug/Tests/Dock"
        ),
        .testTarget(
            name: "RemoteUUTests",
            dependencies: ["RemoteUU", "SnugCore"],
            path: "Vendor/Snug/Tests/Remotes/UU",
            resources: [.copy("Fixtures")]
        ),
        .testTarget(
            name: "RemoteCrossDeskTests",
            dependencies: ["RemoteCrossDesk", "SnugCore"],
            path: "Vendor/Snug/Tests/Remotes/CrossDesk",
            resources: [.copy("Fixtures")]
        ),
        .testTarget(
            name: "RemoteAskLinkTests",
            dependencies: ["RemoteAskLink", "SnugCore"],
            path: "Vendor/Snug/Tests/Remotes/AskLink",
            resources: [.copy("Fixtures")]
        ),
        .testTarget(
            name: "RemoteRustDeskTests",
            dependencies: ["RemoteRustDesk", "SnugCore"],
            path: "Vendor/Snug/Tests/Remotes/RustDesk",
            resources: [.copy("Fixtures")]
        ),
        .testTarget(
            name: "RemoteContractTests",
            dependencies: ["SnugCore", "RemoteUU", "RemoteCrossDesk", "RemoteAskLink", "RemoteRustDesk"],
            path: "Vendor/Snug/Tests/RemoteContractTests"
        ),
    ]
)
