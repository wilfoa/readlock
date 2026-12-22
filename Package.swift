// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "ReadLock",
    platforms: [.macOS("27.0")],
    dependencies: [.package(url: "https://github.com/swiftlang/swift-markdown.git", exact: "0.9.0")],
    targets: [
        .target(name: "ReadLockCore", dependencies: [.product(name: "Markdown", package: "swift-markdown")]),
        .executableTarget(name: "readlock", dependencies: ["ReadLockCore"]),
        .executableTarget(name: "ReadLockApp", dependencies: ["ReadLockCore"], exclude: ["Resources"]),
        .executableTarget(name: "readlock-watchdog", dependencies: ["ReadLockCore"]),
        .testTarget(name: "ReadLockCoreTests", dependencies: ["ReadLockCore"]),
    ]
)
