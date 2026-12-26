// swift-tools-version: 5.10
import PackageDescription

let package = Package(
    name: "Glint",
    platforms: [.macOS(.v14)],
    targets: [
        .executableTarget(name: "Glint"),
        .testTarget(name: "GlintTests", dependencies: ["Glint"])
    ]
)
