// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "ToolkitLoveMac",
    platforms: [.macOS(.v13)],
    products: [
        .executable(name: "ToolkitLoveMac", targets: ["ToolkitLoveMac"]),
    ],
    targets: [
        .executableTarget(name: "ToolkitLoveMac", path: "Sources/ToolkitLoveMac"),
    ]
)
