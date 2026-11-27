// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "MacHealth",
    platforms: [.macOS("26.0")],
    targets: [
        .executableTarget(name: "MacHealth", path: "Sources/MacHealth")
    ]
)
