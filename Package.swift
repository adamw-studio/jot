// swift-tools-version:6.0
import PackageDescription

let package = Package(
    name: "QuickNote",
    platforms: [.macOS(.v15)],
    targets: [
        .executableTarget(name: "QuickNote", path: "Sources/QuickNote")
    ],
    swiftLanguageModes: [.v5]
)
