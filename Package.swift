// swift-tools-version: 6.0
// The Swift SDK, from packages/swift: SwiftPM reads a package's manifest at the repository's root.
import PackageDescription

let package = Package(
    name: "Invisit",
    platforms: [.iOS(.v15), .macOS(.v12), .tvOS(.v15), .visionOS(.v1)],
    products: [
        .library(name: "Invisit", targets: ["Invisit"]),
    ],
    targets: [
        .target(
            name: "Invisit",
            path: "packages/swift/Sources/Invisit",
            resources: [.copy("Resources/PrivacyInfo.xcprivacy")]
        ),
        .testTarget(
            name: "InvisitTests",
            dependencies: ["Invisit"],
            path: "packages/swift/Tests/InvisitTests"
        ),
    ],
    swiftLanguageModes: [.v6]
)
