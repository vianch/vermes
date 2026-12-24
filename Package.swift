// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "PRList",
    platforms: [.macOS(.v14)],
    targets: [
        .target(name: "InboxCore", path: "Sources/Core"),
        .testTarget(name: "InboxTests", dependencies: ["InboxCore"], path: "Tests")
    ]
)
