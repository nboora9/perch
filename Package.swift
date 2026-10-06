// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "Perch",
    platforms: [.macOS(.v14)],   // the free app; on-device AI will need macOS 26 (decision 14)
    targets: [
        .executableTarget(name: "Perch", path: "Sources/Perch"),
        // Pure logic only: layout geometry, Magnet, parsers, classifiers. Run: swift test
        .testTarget(name: "PerchTests", dependencies: ["Perch"], path: "Tests/PerchTests"),
    ]
)
