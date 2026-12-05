// swift-tools-version: 6.0
import PackageDescription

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
        .target(name: "SimulationCore", dependencies: ["GamePersistence"]),
        .target(name: "GamePresentation", dependencies: ["SimulationCore", "GamePersistence"]),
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
