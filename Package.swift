// swift-tools-version:6.0
import PackageDescription

let package = Package(
    name: "zola_fresh",
    platforms: [.macOS(.v14)],
    targets: [
        .executableTarget(
            name: "zola_fresh",
            path: "Sources/zola_fresh",
            swiftSettings: [.swiftLanguageMode(.v5)]
        )
    ]
)
