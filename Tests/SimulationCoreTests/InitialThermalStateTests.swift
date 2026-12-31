import XCTest
@testable import SimulationCore

/// Tests that every material's initial thermal state and hardness are correctly
/// declared in its behavior file, and that `Simulation.set` seeds through the
/// behavior hook with no hardcoded material literals.
final class InitialThermalStateTests: XCTestCase {

    private struct MaterialExpectation {
        let material: Material
        let initialTemperature: Int16
        let hardness: Int
    }

    // Expected initial thermal state and hardness for each material.
    // These values come from the behavior file constants and are the single
    // source of truth — if a behavior constant changes, only this table
    // needs updating (the test then validates the new value).
    private static let expectations: [MaterialExpectation] = [
        MaterialExpectation(material: .empty,         initialTemperature: 0,      hardness: 0),
        MaterialExpectation(material: .solid,         initialTemperature: 0,      hardness: 90),
        MaterialExpectation(material: .sand,          initialTemperature: 0,      hardness: 30),
        MaterialExpectation(material: .water,         initialTemperature: 0,      hardness: 5),
        MaterialExpectation(material: .fire,          initialTemperature: 12_000, hardness: 0),
        MaterialExpectation(material: .pitch,         initialTemperature: 0,      hardness: 10),
        MaterialExpectation(material: .oil,           initialTemperature: 0,      hardness: 5),
        MaterialExpectation(material: .steam,         initialTemperature: 3_680,  hardness: 0),
        MaterialExpectation(material: .lava,          initialTemperature: 17_280, hardness: 20),
        MaterialExpectation(material: .acid,          initialTemperature: 0,      hardness: 15),
        MaterialExpectation(material: .blood,         initialTemperature: 0,      hardness: 5),
        MaterialExpectation(material: .slime,         initialTemperature: 0,      hardness: 15),
        MaterialExpectation(material: .ice,           initialTemperature: -640,   hardness: 40),
        MaterialExpectation(material: .gunpowder,     initialTemperature: 0,      hardness: 5),
        MaterialExpectation(material: .gold,          initialTemperature: 0,      hardness: 60),
        MaterialExpectation(material: .magicLiquid,   initialTemperature: 0,      hardness: 10),
        MaterialExpectation(material: .sanctuaryWall, initialTemperature: 0,      hardness: 255),
        MaterialExpectation(material: .crystal,       initialTemperature: 0,      hardness: 255),
    ]

    // MARK: - Behavior hook: initialThermalState(ambient:)

    func testBehaviorHookInitialThermalStatePerMaterial() throws {
        for exp in Self.expectations {
            let state = MaterialBehavior.forMaterial(exp.material).initialThermalState(ambient: 0)

            // Fire 770 °C, steam 250 °C, lava 1100 °C, ice -20 °C; every other material starts at 20 °C.
            XCTAssertEqual(state.temperature, exp.initialTemperature,
                "\(exp.material) initial temperature should be \(exp.initialTemperature)")
            XCTAssertEqual(state.isBurning, false,
                "\(exp.material) should not be initially burning")
            XCTAssertEqual(state.burnElapsed, 0)
            XCTAssertEqual(state.fireElapsed, 0)
            XCTAssertEqual(state.steamDragPhase, 0)
        }
    }

    // MARK: - Behavior hook: hardness

    func testBehaviorHardnessPerMaterial() throws {
        for exp in Self.expectations {
            let behavior = MaterialBehavior.forMaterial(exp.material)
            XCTAssertEqual(behavior.hardness, exp.hardness,
                "\(exp.material) hardness should be \(exp.hardness)")
        }
    }

    // MARK: - Integration: Simulation.set seeds through the hook

    func testSimulationSeedsThroughHook() throws {
        for exp in Self.expectations {
            var simulation = Simulation(seed: 42)
            simulation.set(exp.material, at: CellPosition(x: 0, y: 0))

            let simSnapshot = simulation.snapshot
            let simMaterial = try simSnapshot.material(at: CellPosition(x: 0, y: 0))
            let simThermal = try simSnapshot.thermalState(at: CellPosition(x: 0, y: 0))

            XCTAssertEqual(simMaterial, exp.material,
                "Material at the origin should be \(exp.material)")
            XCTAssertEqual(simThermal.temperature, exp.initialTemperature,
                "\(exp.material) initial temperature should be \(exp.initialTemperature)")
            XCTAssertEqual(simThermal.isBurning, false,
                "\(exp.material) should not be initially burning")
            XCTAssertEqual(simThermal.burnElapsed, 0)
            XCTAssertEqual(simThermal.fireElapsed, 0)
            XCTAssertEqual(simThermal.steamDragPhase, 0)
        }
    }

    // MARK: - Verify set() uses the hook, not hardcoded literals

    func testSetMethodsUseHookNotHardcodedLiterals() throws {
        let packageRoot = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        let simulationSource = try String(
            contentsOf: packageRoot.appendingPathComponent("Sources/SimulationCore/Session/Simulation.swift"),
            encoding: .utf8)

        // Simulation.set must share the workers' start state rule
        XCTAssertTrue(simulationSource.contains("PhasedWorker.storedThermalState(thermal, of: material,"),
            "Simulation.set must call PhasedWorker.storedThermalState")
        // Simulation.set must not contain old hardcoded steam/lava branches
        XCTAssertFalse(simulationSource.contains("material == .steam && thermal == .zero"),
            "Simulation.set must not contain hardcoded steam branch")
        XCTAssertFalse(simulationSource.contains("material == .lava && thermal == .zero"),
            "Simulation.set must not contain hardcoded lava branch")
    }
}
