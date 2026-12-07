// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Midtrack",
    platforms: [.macOS(.v15)],
    products: [
        .library(name: "MidtrackKit", targets: ["MidtrackKit"]),
        .executable(name: "Midtrack", targets: ["Midtrack"]),
    ],
    targets: [
        .target(name: "MidtrackKit"),
        .executableTarget(name: "Midtrack", dependencies: ["MidtrackKit"]),
        .testTarget(name: "MidtrackKitTests", dependencies: ["MidtrackKit"]),
    ],
    swiftLanguageModes: [.v6]
)
