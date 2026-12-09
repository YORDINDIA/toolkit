// swift-tools-version: 5.9
import PackageDescription
let package = Package(name: "ToolKitCore", products: [.library(name: "ToolKitCore", targets: ["ToolKitCore"])], targets: [.target(name: "ToolKitCore"), .testTarget(name: "ToolKitCoreTests", dependencies: ["ToolKitCore"], resources: [.copy("Fixtures")])])
