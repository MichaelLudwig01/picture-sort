// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "PictureSort",
    platforms: [.macOS("26.0")],
    targets: [
        .executableTarget(
            name: "PictureSort",
            path: "Sources/PictureSort",
            swiftSettings: [.swiftLanguageMode(.v5)]
        )
    ]
)
