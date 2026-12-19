import XCTest
@testable import SimulationCore

/// Tests that every material's initial thermal state and hardness are correctly
/// declared in its behavior file, and that `Simulation.set` seeds through the
/// behavior hook with no hardcoded material literals.
final class InitialThermalStateTests: XCTestCase {

    private struct MaterialExpectation {
        let material: Material
        let initialHeat: UInt16
        let hardness: Int
    }

    // Expected initial thermal state and hardness for each material.
    // These values come from the behavior file constants and are the single
    // source of truth — if a behavior constant changes, only this table
    // needs updating (the test then validates the new value).
    private static let expectations: [MaterialExpectation] = [
        MaterialExpectation(material: .empty,         initialHeat: 0,     hardness: 0),
        MaterialExpectation(material: .solid,         initialHeat: 0,     hardness: 90),
        MaterialExpectation(material: .sand,          initialHeat: 0,     hardness: 30),
        MaterialExpectation(material: .water,         initialHeat: 0,     hardness: 5),
        MaterialExpectation(material: .fire,          initialHeat: 0,     hardness: 0),
        MaterialExpectation(material: .pitch,         initialHeat: 0,     hardness: 10),
        MaterialExpectation(material: .oil,           initialHeat: 0,     hardness: 5),
        MaterialExpectation(material: .steam,         initialHeat: 1000,  hardness: 0),
        MaterialExpectation(material: .lava,          initialHeat: 30000, hardness: 20),
        MaterialExpectation(material: .acid,          initialHeat: 0,     hardness: 15),
        MaterialExpectation(material: .blood,         initialHeat: 0,     hardness: 5),
        MaterialExpectation(material: .slime,         initialHeat: 0,     hardness: 15),
        MaterialExpectation(material: .ice,           initialHeat: 0,     hardness: 40),
        MaterialExpectation(material: .gunpowder,     initialHeat: 0,     hardness: 5),
        MaterialExpectation(material: .gold,          initialHeat: 0,     hardness: 60),
        MaterialExpectation(material: .magicLiquid,   initialHeat: 0,     hardness: 10),
        MaterialExpectation(material: .sanctuaryWall, initialHeat: 0,     hardness: 255),
        MaterialExpectation(material: .crystal,       initialHeat: 0,     hardness: 255),
    ]

    // MARK: - Behavior hook: initialThermalState()

    func testBehaviorHookInitialThermalStatePerMaterial() throws {
        for exp in Self.expectations {
            let state = MaterialBehavior.forMaterial(exp.material).initialThermalState()

            // Steam (1000) and lava (30000) start hot; every other material is cold.
            XCTAssertEqual(state.heat, exp.initialHeat,
                "\(exp.material) initial heat should be \(exp.initialHeat)")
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
            XCTAssertEqual(simThermal.heat, exp.initialHeat,
                "\(exp.material) initial heat should be \(exp.initialHeat)")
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

        // Simulation.set must call initialThermalState()
        XCTAssertTrue(simulationSource.contains("initialThermalState()"),
            "Simulation.set must call initialThermalState()")
        // Simulation.set must not contain old hardcoded steam/lava branches
        XCTAssertFalse(simulationSource.contains("material == .steam && thermal == .zero"),
            "Simulation.set must not contain hardcoded steam branch")
        XCTAssertFalse(simulationSource.contains("material == .lava && thermal == .zero"),
            "Simulation.set must not contain hardcoded lava branch")
    }
}
