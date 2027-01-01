// swift-tools-version: 6.2
import PackageDescription

/// The simulation and presentation hot loops (per-cell material behavior,
/// snapshot publishing, CPU rasterization) run at 1-2 FPS unoptimized, so the
/// game is unplayable in a Debug build at `-Onone`. These targets compile with
/// `-O` in Debug too. `-assert-config Debug` keeps `assert` and
/// `assertionFailure` active (plain `-O` compiles them out), and Debug keeps
/// testability and debug info; the cost is less precise stepping and variable
/// inspection in these modules. `unsafeFlags` is accepted because this package
/// is only consumed as the root or a local package.
let optimizedInDebug: [SwiftSetting] = [
    .unsafeFlags(["-O", "-assert-config", "Debug"], .when(configuration: .debug)),
]

/// Every target compiles with warnings as errors. An incremental build only
/// reports the warnings of the files it recompiles, so a warning that merely
/// prints scrolls past once and is never shown again; making it an error stops
/// the compile until it is fixed. To opt a target out, drop this setting from
/// that target and put a comment next to it justifying the exception.
let warningsAsErrors: [SwiftSetting] = [.treatAllWarnings(as: .error)]

let package = Package(
    name: "Noirpx",
    platforms: [.macOS(.v15), .iOS(.v18)],
    products: [
        .library(name: "SimulationCore", targets: ["SimulationCore"]),
        .library(name: "GamePresentation", targets: ["GamePresentation"]),
        .library(name: "GamePersistence", targets: ["GamePersistence"]),
        .library(name: "SandboxScenarios", targets: ["SandboxScenarios"]),
        .library(name: "InputAdapters", targets: ["InputAdapters"]),
        .executable(name: "CaptureComparison", targets: ["CaptureComparison"]),
        .executable(name: "HUDRender", targets: ["HUDRender"]),
        .executable(name: "SimBenchmark", targets: ["SimBenchmark"]),
        .executable(name: "CaptureProjectile", targets: ["CaptureProjectile"]),
    ],
    targets: [
        .target(name: "SimulationCore", dependencies: ["GamePersistence"],
                swiftSettings: optimizedInDebug + warningsAsErrors),
        .target(name: "GamePresentation", dependencies: ["SimulationCore", "GamePersistence"],
                swiftSettings: optimizedInDebug + warningsAsErrors),
        .target(name: "GamePersistence", dependencies: [], swiftSettings: warningsAsErrors),
        .target(name: "SandboxScenarios", dependencies: ["SimulationCore"], swiftSettings: warningsAsErrors),
        .target(name: "InputAdapters", dependencies: ["SimulationCore", "GamePresentation"],
                swiftSettings: warningsAsErrors),
        .executableTarget(name: "CaptureComparison", dependencies: ["SimulationCore", "GamePresentation", "SandboxScenarios"],
                          swiftSettings: warningsAsErrors),
        .executableTarget(name: "HUDRender", dependencies: ["SimulationCore", "GamePresentation", "GamePersistence"],
                          swiftSettings: warningsAsErrors),
        .executableTarget(name: "SimBenchmark", dependencies: ["SimulationCore", "GamePresentation"],
                          swiftSettings: warningsAsErrors),
        .executableTarget(name: "CaptureProjectile", dependencies: ["SimulationCore", "GamePresentation"],
                          swiftSettings: warningsAsErrors),
        // Test-only: imports XCTest, so no product carries it.
        .target(name: "WorldTestSupport", dependencies: ["SimulationCore"], swiftSettings: warningsAsErrors),
        .testTarget(name: "SimulationCoreTests",
                    dependencies: ["SimulationCore", "SimBenchmark", "GamePersistence", "GamePresentation",
                                   "InputAdapters", "WorldTestSupport"],
                    exclude: ["Fixtures"],
                    swiftSettings: warningsAsErrors),
        .testTarget(name: "GamePresentationTests", dependencies: ["GamePresentation", "SimulationCore", "WorldTestSupport"],
                    swiftSettings: warningsAsErrors),
        .testTarget(name: "HUDRenderTests", dependencies: ["HUDRender", "GamePresentation", "WorldTestSupport"],
                    swiftSettings: warningsAsErrors),
        .testTarget(name: "GamePersistenceTests", dependencies: ["GamePersistence"], swiftSettings: warningsAsErrors),
        .testTarget(name: "SandboxScenariosTests",
                    dependencies: ["SandboxScenarios", "SimulationCore", "GamePresentation", "CaptureComparison",
                                   "WorldTestSupport"],
                    swiftSettings: warningsAsErrors),
        .testTarget(name: "InputAdaptersTests", dependencies: ["InputAdapters", "SimulationCore", "GamePresentation", "WorldTestSupport"],
                    swiftSettings: warningsAsErrors),
    ]
)
