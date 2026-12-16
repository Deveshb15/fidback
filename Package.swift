// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Fidback",
    platforms: [.macOS(.v14)],
    targets: [
        .target(name: "FidbackCore"),
        .executableTarget(name: "Fidback", dependencies: ["FidbackCore"]),
        .testTarget(name: "FidbackCoreTests", dependencies: ["FidbackCore"]),
    ],
    swiftLanguageModes: [.v5]
)
