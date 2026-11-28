// swift-tools-version:5.9
import PackageDescription
let package = Package(
    name: "BetterScreen",
    platforms: [.macOS(.v13)],
    products: [
        .executable(name: "betterscreen", targets: ["betterscreen"]),
        .executable(name: "BetterScreenApp", targets: ["BetterScreenApp"]),
    ],
    targets: [
        .target(name: "DisplayCore", linkerSettings: [.linkedFramework("CoreGraphics"), .linkedFramework("AppKit"), .linkedFramework("ColorSync"), .linkedFramework("IOKit"), .linkedFramework("Carbon")]),
        .executableTarget(name: "betterscreen", dependencies: ["DisplayCore"]),
        .executableTarget(name: "BetterScreenApp", dependencies: ["DisplayCore"]),
    ]
)
