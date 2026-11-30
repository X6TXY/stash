// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "Stash",
    platforms: [.macOS("15.0")],
    targets: [
        .target(name: "Common"),
        .executableTarget(name: "Stash", dependencies: ["Common"]),
    ]
)
