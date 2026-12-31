import XCTest
@testable import SimulationCore

final class ThermalStateTests: XCTestCase {
    private let frozen = ChunkRegion(x: 100...100, y: 100...100)
    /// Two states with every carried field set, too close in temperature for a
    /// pair of cells to exchange energy: the heat pass leaves them as they are
    /// in a world closed off from the ambient.
    private let hot = ThermalCellState(temperature: 3, isBurning: true, burnElapsed: 19, fireElapsed: 7)
    private let warm = ThermalCellState(temperature: 1, burnElapsed: 3, fireElapsed: 11)

    private func place(_ material: Material, _ position: CellPosition, tick: UInt64,
                       in simulation: inout Simulation) throws {
        try simulation.enqueue(SimulationCommand(tick: tick, position: position, material: material))
    }

    private func prepare(_ entries: [(Material, CellPosition)]) throws -> Simulation {
        var simulation = Simulation(seed: 8)
        simulation.exchangesWithAmbient = false
        for (material, position) in entries {
            try place(material, position, tick: 1, in: &simulation)
        }
        try simulation.advance(activeChunks: frozen)
        return simulation
    }

    func testIndependentValuesSnapshotOwnershipAndReplacement() throws {
        let a = CellPosition(x: 0, y: 0)
        let b = CellPosition(x: 1, y: 0)
        var simulation = try prepare([(.pitch, a), (.pitch, b)])
        XCTAssertTrue(try simulation.setThermalState(hot, at: a))
        XCTAssertTrue(try simulation.setThermalState(warm, at: b))
        let old = simulation.snapshot
        XCTAssertEqual(try old.thermalState(at: a), hot)
        XCTAssertEqual(try old.thermalState(at: b), warm)
        XCTAssertEqual(old.fullChunks[0].thermalStates[0], hot)
        XCTAssertEqual(old.fullChunks[0].thermalStates[1], warm)

        try place(.pitch, a, tick: 2, in: &simulation)
        try simulation.advance(activeChunks: frozen)
        XCTAssertEqual(try simulation.snapshot.thermalState(at: a), .zero)
        XCTAssertEqual(try simulation.snapshot.thermalState(at: b), warm)
        XCTAssertEqual(try old.thermalState(at: a), hot)

        try place(.empty, b, tick: 3, in: &simulation)
        try simulation.advance(activeChunks: frozen)
        try place(.pitch, b, tick: 4, in: &simulation)
        try simulation.advance(activeChunks: frozen)
        XCTAssertEqual(try simulation.snapshot.thermalState(at: b), .zero)
    }

    func testSandMovesAcrossNegativeChunkEdgeWithThermalState() throws {
        let source = CellPosition(x: 0, y: 0)
        let destination = CellPosition(x: 0, y: -1)
        var simulation = try prepare([(.sand, source)])
        try simulation.setThermalState(hot, at: source)
        // Sand starts at rest and crosses its first cell on tick two.
        try simulation.advance()
        try simulation.advance()
        XCTAssertEqual(try simulation.snapshot.material(at: destination), .sand)
        XCTAssertEqual(try simulation.snapshot.thermalState(at: destination), hot)
        XCTAssertEqual(try simulation.snapshot.thermalState(at: source), .zero)
    }

    func testSandDisplacementSwapsThermalStateWithWater() throws {
        let sand = CellPosition(x: 0, y: 1)
        let water = CellPosition(x: 0, y: 0)
        let solids = [CellPosition(x: -1, y: 0), .init(x: 1, y: 0),
                      .init(x: -1, y: -1), .init(x: 0, y: -1), .init(x: 1, y: -1)]
        var simulation = try prepare(
            [(.sand, sand), (.water, water)] + solids.map { (.solid, $0) }
        )
        try simulation.setThermalState(hot, at: sand)
        try simulation.setThermalState(warm, at: water)
        try simulation.advance()
        XCTAssertEqual(try simulation.snapshot.thermalState(at: water), hot)
        XCTAssertEqual(try simulation.snapshot.thermalState(at: sand), warm)
        XCTAssertEqual(try simulation.snapshot.material(at: water), .sand)
        XCTAssertEqual(try simulation.snapshot.material(at: sand), .water)
    }

    func testWaterMovementAndSideDisplacementCarryState() throws {
        let water = CellPosition(x: 0, y: 1)
        var simulation = try prepare([(.water, water)])
        try simulation.setThermalState(warm, at: water)
        try simulation.advance()
        try simulation.advance()
        XCTAssertEqual(try simulation.snapshot.thermalState(at: .init(x: 0, y: 0)), warm)
        XCTAssertEqual(try simulation.snapshot.thermalState(at: water), .zero)

        let sand = CellPosition(x: 0, y: 1)
        let target = CellPosition(x: 0, y: 0)
        let solids = [CellPosition(x: -1, y: 0), .init(x: -1, y: -1),
                      .init(x: 0, y: -1), .init(x: 1, y: -1)]
        simulation = try prepare(
            [(.sand, sand), (.water, target), (.sand, .init(x: 1, y: 0))]
                + solids.map { (.solid, $0) }
        )
        try simulation.setThermalState(hot, at: sand)
        try simulation.setThermalState(warm, at: target)
        try simulation.advance()
        XCTAssertEqual(try simulation.snapshot.thermalState(at: target), hot)
        XCTAssertEqual(try simulation.snapshot.thermalState(at: .init(x: 1, y: 0)), warm)
        XCTAssertEqual(try simulation.snapshot.thermalState(at: sand), .zero)
    }

    func testBurningStateAdvancesIndependentlyOfFire() throws {
        let fire = CellPosition(x: 0, y: 0)
        let pitch = CellPosition(x: 1, y: 0)
        var simulation = try prepare([(.fire, fire), (.pitch, pitch)])
        try simulation.setThermalState(
            ThermalCellState(ignitionUnits: 500, isBurning: true, burnElapsed: 19, fireElapsed: 7), at: pitch)
        try simulation.setThermalState(.flame(fireElapsed: 11), at: fire)
        try simulation.advance()
        XCTAssertEqual(try simulation.snapshot.thermalState(at: pitch).burnElapsed, 20)
        XCTAssertEqual(try simulation.snapshot.thermalState(at: fire).fireElapsed, 12)
        XCTAssertEqual(try simulation.snapshot.material(at: pitch), .pitch)
        XCTAssertEqual(try simulation.snapshot.material(at: fire), .fire)
        try simulation.advance()
        XCTAssertEqual(try simulation.snapshot.thermalState(at: pitch).burnElapsed, 21)
    }

    func testDeletedChunkCannotRetainThermalState() throws {
        let position = CellPosition(x: -65, y: 0)
        var simulation = try prepare([(.pitch, position)])
        try simulation.setThermalState(hot, at: position)
        let before = simulation.snapshot
        try place(.empty, position, tick: 2, in: &simulation)
        try simulation.advance(activeChunks: frozen)
        XCTAssertTrue(simulation.snapshot.fullChunks.isEmpty)
        try place(.pitch, position, tick: 3, in: &simulation)
        try simulation.advance(activeChunks: frozen)
        XCTAssertEqual(try simulation.snapshot.thermalState(at: position), .zero)
        XCTAssertEqual(try before.thermalState(at: position), hot)
    }

    func testDigestAndEqualityIncludeEveryThermalField() throws {
        let position = CellPosition(x: 0, y: 0)
        var baseline = try prepare([(.pitch, position)])
        let before = baseline.snapshot
        let values = [
            ThermalCellState(temperature: 256), ThermalCellState(latentHeat: 256),
            ThermalCellState(isBurning: true), ThermalCellState(turnCount: 1),
            ThermalCellState(burnElapsed: 256), ThermalCellState(fireElapsed: 256)
        ]
        for value in values {
            var other = baseline
            try other.setThermalState(value, at: position)
            XCTAssertNotEqual(before, other.snapshot)
            XCTAssertNotEqual(before.digest, other.snapshot.digest)
        }
        try baseline.setThermalState(hot, at: position)
        var replay = baseline
        try baseline.advance()
        try replay.advance()
        XCTAssertEqual(baseline.snapshot, replay.snapshot)
        XCTAssertEqual(baseline.snapshot.digest, replay.snapshot.digest)
    }

    /// Solid does not act, so its chunks sleep once settled. A thermal write next
    /// to the x 64 chunk edge wakes both chunks for one tick: tile 1 of chunk
    /// (0, 0) runs in phase 1 and tile 2 of chunk (1, 0) in phase 0.
    func testSafeAccessAndThermalChangesWakeAdjacentChunks() throws {
        let a = CellPosition(x: 63, y: 10)
        let b = CellPosition(x: 64, y: 10)
        var simulation = try prepare([(.solid, a), (.solid, b)])
        for _ in 0..<3 { try simulation.advance() }
        XCTAssertEqual(simulation.phasedDiagnostics.unitsPerPhase, [0, 0, 0, 0])
        XCTAssertTrue(try simulation.setThermalState(hot, at: a))
        try simulation.advance()
        XCTAssertEqual(simulation.phasedDiagnostics.unitsPerPhase, [1, 1, 0, 0])
        try simulation.advance()
        XCTAssertEqual(simulation.phasedDiagnostics.unitsPerPhase, [0, 0, 0, 0])
        XCTAssertEqual(try simulation.thermalState(at: a), hot)
        try place(.solid, a, tick: simulation.snapshot.tick + 1, in: &simulation)
        try simulation.advance()
        XCTAssertEqual(simulation.phasedDiagnostics.unitsPerPhase, [1, 1, 0, 0])
        XCTAssertEqual(try simulation.thermalState(at: a), .zero)

        let empty = CellPosition(x: 4, y: 4)
        XCTAssertFalse(try simulation.setThermalState(hot, at: empty))
        XCTAssertEqual(try simulation.thermalState(at: empty), .zero)
        XCTAssertEqual(try simulation.snapshot.thermalState(at: empty), .zero)
        XCTAssertThrowsError(try simulation.setThermalState(hot, at: .init(x: 1_000_001, y: 0)))
        XCTAssertThrowsError(try simulation.snapshot.thermalState(at: .init(x: 1_000_001, y: 0)))
    }
}
