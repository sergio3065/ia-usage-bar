// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "IAUsageBar",
    platforms: [.macOS(.v14)],
    targets: [
        .target(name: "UsageCore"),
        .executableTarget(name: "UsageBar", dependencies: ["UsageCore"], resources: [.copy("Logos")]),
        .testTarget(name: "UsageCoreTests", dependencies: ["UsageCore"])
    ]
)
