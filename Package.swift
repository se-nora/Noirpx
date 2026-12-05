// swift-tools-version: 6.0
import PackageDescription

/// The simulation and presentation hot loops (per-cell material behavior,
/// snapshot publishing, CPU rasterization) run at 1-2 FPS unoptimized, so the
/// game is unplayable in a Debug build at `-Onone`. These targets compile with
/// `-O` in Debug too; Debug keeps assertions, testability, and debug info, at
/// the cost of less precise stepping and variable inspection in these modules.
let optimizedInDebug: [SwiftSetting] = [.unsafeFlags(["-O"], .when(configuration: .debug))]

let package = Package(
    name: "Noirpx",
    platforms: [.macOS(.v15), .iOS(.v18)],
    products: [
        .library(name: "SimulationCore", targets: ["SimulationCore"]),
        .library(name: "GamePresentation", targets: ["GamePresentation"]),
        .library(name: "GamePersistence", targets: ["GamePersistence"]),
        .executable(name: "CaptureComparison", targets: ["CaptureComparison"]),
        .executable(name: "HUDRender", targets: ["HUDRender"]),
        .executable(name: "TestAnimationRenderer", targets: ["TestAnimationRenderer"]),
        .executable(name: "SimBenchmark", targets: ["SimBenchmark"]),
        .executable(name: "CaptureProjectile", targets: ["CaptureProjectile"]),
    ],
    targets: [
        .target(name: "SimulationCore", dependencies: ["GamePersistence"], swiftSettings: optimizedInDebug),
        .target(name: "GamePresentation", dependencies: ["SimulationCore", "GamePersistence"],
                swiftSettings: optimizedInDebug),
        .target(name: "GamePersistence", dependencies: []),
        .executableTarget(name: "CaptureComparison", dependencies: ["SimulationCore", "GamePresentation"]),
        .executableTarget(name: "HUDRender", dependencies: ["SimulationCore", "GamePresentation"]),
        .executableTarget(name: "TestAnimationRenderer", dependencies: ["SimulationCore", "GamePresentation"]),
        .executableTarget(name: "SimBenchmark", dependencies: ["SimulationCore", "GamePresentation"]),
        .executableTarget(name: "CaptureProjectile", dependencies: ["SimulationCore", "GamePresentation"]),
        .testTarget(name: "SimulationCoreTests", dependencies: ["SimulationCore", "SimBenchmark", "GamePersistence"]),
        .testTarget(name: "GamePresentationTests", dependencies: ["GamePresentation", "SimulationCore"]),
        .testTarget(name: "GamePersistenceTests", dependencies: ["GamePersistence"])
    ]
)
