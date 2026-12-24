// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "Shapeshift",
    platforms: [.macOS(.v26)],
    products: [
        .executable(name: "Shapeshift", targets: ["Shapeshift"]),
    ],
    targets: [
        .target(
            name: "ShapeshiftCore",
            path: "Sources/ShapeshiftCore"
        ),
        .executableTarget(
            name: "Shapeshift",
            dependencies: ["ShapeshiftCore"],
            path: "Sources/Shapeshift",
            swiftSettings: [.defaultIsolation(MainActor.self)]
        ),
        .testTarget(
            name: "ShapeshiftCoreTests",
            dependencies: ["ShapeshiftCore"],
            path: "Tests/ShapeshiftCoreTests"
        ),
    ]
)
