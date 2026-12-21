// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "AlmaSnap",
    platforms: [.macOS(.v14)],
    products: [
        .executable(name: "AlmaSnap", targets: ["AlmaSnap"])
    ],
    targets: [
        .target(
            name: "AlmaSnapCore",
            path: "Sources/AlmaSnapCore",
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
        .executableTarget(
            name: "AlmaSnap",
            dependencies: ["AlmaSnapCore"],
            path: "Sources/AlmaSnap",
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
        .testTarget(
            name: "AlmaSnapCoreTests",
            dependencies: ["AlmaSnapCore"],
            path: "Tests/AlmaSnapCoreTests",
            swiftSettings: [.swiftLanguageMode(.v5)]
        )
    ]
)
