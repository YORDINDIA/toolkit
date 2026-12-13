// swift-tools-version: 5.9
import PackageDescription
let package = Package(
    name: "ToolKitCore",
    platforms: [.macOS(.v13), .iOS(.v16)],
    products: [.library(name: "ToolKitCore", targets: ["ToolKitCore"])], targets: [.target(name: "ToolKitCore", resources: [.copy("Generated/catalog.v1.json")]), .testTarget(name: "ToolKitCoreTests", dependencies: ["ToolKitCore"], resources: [.copy("Fixtures")])])
