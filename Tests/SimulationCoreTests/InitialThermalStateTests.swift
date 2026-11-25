import XCTest
@testable import SimulationCore

/// Tests that every material's initial thermal state and hardness are correctly
/// declared in its behavior file, and that `Simulation.set` / `ResidentSimulation.set`
/// seed through the same behavior hook with no hardcoded material literals.
final class InitialThermalStateTests: XCTestCase {

    private struct MaterialExpectation {
        let material: Material
        /// Initial heat in `Simulation` (deterministic mode).
        let simInitialHeat: UInt16
        /// Initial heat in `ResidentSimulation` (resident mode).
        let residentInitialHeat: UInt16
        let hardness: Int
    }

    // Expected initial thermal state and hardness for each material.
    // These values come from the behavior file constants and are the single
    // source of truth — if a behavior constant changes, only this table
    // needs updating (the test then validates the new value).
    private static let expectations: [MaterialExpectation] = [
        MaterialExpectation(material: .empty,         simInitialHeat: 0,   residentInitialHeat: 0,   hardness: 0),
        MaterialExpectation(material: .solid,         simInitialHeat: 0,   residentInitialHeat: 0,   hardness: 90),
        MaterialExpectation(material: .sand,          simInitialHeat: 0,   residentInitialHeat: 0,   hardness: 30),
        MaterialExpectation(material: .water,         simInitialHeat: 0,   residentInitialHeat: 0,   hardness: 5),
        MaterialExpectation(material: .fire,          simInitialHeat: 0,   residentInitialHeat: 0,   hardness: 0),
        MaterialExpectation(material: .pitch,         simInitialHeat: 0,   residentInitialHeat: 0,   hardness: 10),
        MaterialExpectation(material: .oil,           simInitialHeat: 0,   residentInitialHeat: 0,   hardness: 5),
        MaterialExpectation(material: .steam,         simInitialHeat: 1000, residentInitialHeat: 200, hardness: 0),
        MaterialExpectation(material: .lava,          simInitialHeat: 300,  residentInitialHeat: 300,  hardness: 20),
        MaterialExpectation(material: .acid,          simInitialHeat: 0,   residentInitialHeat: 0,   hardness: 15),
        MaterialExpectation(material: .blood,         simInitialHeat: 0,   residentInitialHeat: 0,   hardness: 5),
        MaterialExpectation(material: .slime,         simInitialHeat: 0,   residentInitialHeat: 0,   hardness: 15),
        MaterialExpectation(material: .ice,           simInitialHeat: 0,   residentInitialHeat: 0,   hardness: 40),
        MaterialExpectation(material: .gunpowder,     simInitialHeat: 0,   residentInitialHeat: 0,   hardness: 5),
        MaterialExpectation(material: .gold,          simInitialHeat: 0,   residentInitialHeat: 0,   hardness: 60),
        MaterialExpectation(material: .magicLiquid,   simInitialHeat: 0,   residentInitialHeat: 0,   hardness: 10),
        MaterialExpectation(material: .sanctuaryWall, simInitialHeat: 0,  residentInitialHeat: 0,   hardness: 255),
        MaterialExpectation(material: .crystal,       simInitialHeat: 0,   residentInitialHeat: 0,   hardness: 255),
    ]

    // MARK: - Behavior hook: initialThermalState(mode:)

    func testBehaviorHookInitialThermalStatePerMaterial() throws {
        for exp in Self.expectations {
            let behavior = MaterialBehavior.forMaterial(exp.material)

            let simState = behavior.initialThermalState(mode: .deterministic)
            let residentState = behavior.initialThermalState(mode: .resident)

            // Non-steam/lava materials should be cold (.zero) in both modes.
            // Steam diverges per-mode (1000 sim vs 200 resident) by design.
            // Lava is 300 in both modes.
            XCTAssertEqual(simState.heat, exp.simInitialHeat,
                "\(exp.material) sim initial heat should be \(exp.simInitialHeat)")
            XCTAssertEqual(residentState.heat, exp.residentInitialHeat,
                "\(exp.material) resident initial heat should be \(exp.residentInitialHeat)")
            XCTAssertEqual(simState.isBurning, false,
                "\(exp.material) sim should not be initially burning")
            XCTAssertEqual(residentState.isBurning, false,
                "\(exp.material) resident should not be initially burning")
            XCTAssertEqual(simState.burnElapsed, 0)
            XCTAssertEqual(residentState.burnElapsed, 0)
            XCTAssertEqual(simState.fireElapsed, 0)
            XCTAssertEqual(residentState.fireElapsed, 0)
            XCTAssertEqual(simState.steamDragPhase, 0)
            XCTAssertEqual(residentState.steamDragPhase, 0)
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
                "Material at focus should be \(exp.material)")
            XCTAssertEqual(simThermal.heat, exp.simInitialHeat,
                "\(exp.material) sim initial heat should be \(exp.simInitialHeat)")
            XCTAssertEqual(simThermal.isBurning, false,
                "\(exp.material) sim should not be initially burning")
            XCTAssertEqual(simThermal.burnElapsed, 0)
            XCTAssertEqual(simThermal.fireElapsed, 0)
            XCTAssertEqual(simThermal.steamDragPhase, 0)
        }
    }

    // MARK: - Verify set() methods use hook, not hardcoded literals

    func testSetMethodsUseHookNotHardcodedLiterals() throws {
        let simulationSource = try String(contentsOfFile:
            "/Users/nora/Noirpx-worktrees/material-initial-values/Sources/SimulationCore/Session/Simulation.swift",
            encoding: .utf8)
        let residentSource = try String(contentsOfFile:
            "/Users/nora/Noirpx-worktrees/material-initial-values/Sources/SimulationCore/Session/ResidentSimulation.swift",
            encoding: .utf8)

        // Simulation.set must call initialThermalState(mode: .deterministic)
        XCTAssertTrue(simulationSource.contains("initialThermalState(mode: .deterministic)"),
            "Simulation.set must call initialThermalState(mode: .deterministic)")
        // Simulation.set must not contain old hardcoded steam/lava branches
        XCTAssertFalse(simulationSource.contains("material == .steam && thermal == .zero"),
            "Simulation.set must not contain hardcoded steam branch")
        XCTAssertFalse(simulationSource.contains("material == .lava && thermal == .zero"),
            "Simulation.set must not contain hardcoded lava branch")

        // ResidentSimulation.set must call initialThermalState(mode: .resident)
        XCTAssertTrue(residentSource.contains("initialThermalState(mode: .resident)"),
            "ResidentSimulation.set must call initialThermalState(mode: .resident)")
        // ResidentSimulation.set must not contain old hardcoded steam/lava branches
        XCTAssertFalse(residentSource.contains("material == .steam && thermal == .zero"),
            "ResidentSimulation.set must not contain hardcoded steam branch")
        XCTAssertFalse(residentSource.contains("material == .lava && thermal == .zero"),
            "ResidentSimulation.set must not contain hardcoded lava branch")
    }
}