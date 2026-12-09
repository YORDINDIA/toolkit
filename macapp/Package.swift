// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "ToolKitMac",
    platforms: [.macOS(.v13)],
    products: [
        .executable(name: "ToolKitMac", targets: ["ToolKitMac"]),
    ],
    targets: [
        .executableTarget(name: "ToolKitMac", path: "Sources/ToolKitMac"),
    ]
)
