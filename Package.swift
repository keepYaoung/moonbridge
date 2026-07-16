// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "moonbridge",
    platforms: [.macOS(.v13)],
    targets: [
        .executableTarget(
            name: "moonbridge",
            path: "Sources/moonbridge"
        )
    ]
)
