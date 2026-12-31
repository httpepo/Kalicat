// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "Kalico",
    platforms: [.macOS(.v26)],
    products: [
        .executable(name: "Kalicat", targets: ["KalicoApp"]),
    ],
    targets: [
        .target(name: "KalicoCore"),
        .executableTarget(name: "KalicoApp", dependencies: ["KalicoCore"]),
        .testTarget(name: "KalicoCoreTests", dependencies: ["KalicoCore"]),
    ],
    swiftLanguageModes: [.v6],
)
