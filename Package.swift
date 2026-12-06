// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "ClawdCompanion",
    platforms: [.macOS(.v14)],
    targets: [
        .target(name: "ClawdCore"),
        .executableTarget(name: "clawd-hook", dependencies: ["ClawdCore"]),
        .executableTarget(name: "ClawdCompanion", dependencies: ["ClawdCore"]),
        .executableTarget(name: "clawd-tests", dependencies: ["ClawdCore"]),
    ]
)
