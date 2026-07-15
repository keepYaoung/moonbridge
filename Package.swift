// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "eclipse",
    platforms: [.macOS(.v13)],
    targets: [
        .executableTarget(
            name: "eclipse",
            path: "Sources/eclipse"
        )
    ]
)
