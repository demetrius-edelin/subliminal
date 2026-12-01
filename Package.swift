// swift-tools-version:5.10
import PackageDescription

let package = Package(
    name: "Subliminal",
    platforms: [.macOS(.v14)],
    targets: [
        .executableTarget(name: "Subliminal", path: "Sources/Subliminal")
    ]
)
