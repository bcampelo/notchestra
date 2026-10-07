// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Notchestra",
    platforms: [.macOS(.v14)],
    products: [
        .library(name: "NotchestraCore", targets: ["NotchestraCore"]),
        .executable(name: "notchestra", targets: ["NotchestraCLI"]),
    ],
    dependencies: [
        // See docs/decisoes/0001-swift-argument-parser.md
        .package(url: "https://github.com/apple/swift-argument-parser", exact: "1.5.0"),
    ],
    targets: [
        .target(
            name: "NotchestraCore",
            path: "Sources/NotchestraCore"
        ),
        .executableTarget(
            name: "NotchestraCLI",
            dependencies: [
                "NotchestraCore",
                .product(name: "ArgumentParser", package: "swift-argument-parser"),
            ],
            path: "Sources/NotchestraCLI"
        ),
        .testTarget(
            name: "NotchestraCoreTests",
            dependencies: ["NotchestraCore"],
            path: "Tests/NotchestraCoreTests"
        ),
    ],
    swiftLanguageModes: [.v6]
)
