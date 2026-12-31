import WorldTestSupport
import XCTest
@testable import SimulationCore

final class FireContactTests: XCTestCase {
    private let frozen = ChunkRegion(x: 100...100, y: 100...100)

    func testExactContactBoundaryAndWorldEdges() {
        let body = CellPosition(x: 10, y: 20)
        let right = body.x + FixtureCharacter.width - 1
        let top = body.y + FixtureCharacter.height - 1
        func contact(_ material: Material, _ burning: Bool, _ cell: CellPosition,
                     player: CellPosition? = nil) -> Bool {
            BeaconRun.touchesFire(player ?? body, materialAt: { $0 == cell ? material : .empty },
                                  burningAt: { $0 == cell && burning })
        }
        for material in [Material.fire, .oil, .pitch] {
            for cell in [CellPosition(x: 10, y: 20), .init(x: right, y: top)] {
                XCTAssertTrue(contact(material, true, cell))
            }
            for cell in [CellPosition(x: 9, y: 20), .init(x: right + 1, y: top),
                         .init(x: 10, y: 19), .init(x: right, y: top + 1)] {
                XCTAssertEqual(contact(material, true, cell), material == .pitch)
            }
            for cell in [CellPosition(x: 9, y: 19), .init(x: right + 1, y: top + 1),
                         .init(x: 8, y: 20), .init(x: 10, y: top + 2)] {
                XCTAssertFalse(contact(material, true, cell))
            }
        }
        XCTAssertFalse(contact(.oil, false, body))
        XCTAssertFalse(contact(.pitch, false, body))
        XCTAssertFalse(contact(.pitch, false, .init(x: 9, y: 20)))
        let edge = CellPosition(x: Simulation.coordinateBounds.lowerBound, y: Simulation.coordinateBounds.lowerBound)
        XCTAssertTrue(contact(.fire, false, edge, player: edge))
        XCTAssertFalse(contact(.pitch, true, .init(x: edge.x - 1, y: edge.y), player: edge))
    }

    func testQueuedFireQuenchedOrErasedBeforeSamplingNeverHits() throws {
        var run = try BeaconRun(seed: DailyWorld.seed)
        for _ in 0..<30 { try run.advance(horizontal: 0, jump: false) }
        // Place fire and water just above the body.
        let p = CellPosition(x: 0, y: run.character.position.y + FixtureCharacter.height)
        try run.paint(.fire, at: p)
        try run.paint(.water, at: .init(x: 0, y: p.y + 1))
        try run.advance(horizontal: 0, jump: false)
        // Fire + water creates steam at water position; fire remains at p
        XCTAssertEqual(try run.simulation.snapshot.material(at: p), .fire)
        XCTAssertEqual(run.health, 3)
        try run.paint(.fire, at: p)
        try run.paint(.empty, at: p)
        try run.advance(horizontal: 0, jump: false, activeChunks: frozen)
        XCTAssertEqual(run.health, 3)
        XCTAssertNil(run.lastDamageSource)
    }

    func testMovementAwayAndFireExpirationBeforeSampling() throws {
        var run = try BeaconRun(seed: DailyWorld.seed)
        for _ in 0..<30 { try run.advance(horizontal: 0, jump: false) }
        try run.paint(.fire, at: .init(x: 0, y: 0))
        try run.advance(horizontal: 0, jump: true)
        XCTAssertEqual(run.character.position.y, 2)
        XCTAssertEqual(run.health, 3)

        run = try BeaconRun(seed: DailyWorld.seed)
        for _ in 0..<30 { try run.advance(horizontal: 0, jump: false) }
        let fire = CellPosition(x: run.character.position.x + FixtureCharacter.width, y: 0)
        try run.paint(.fire, at: fire)
        for _ in 0..<31 { try run.advance(horizontal: 0, jump: false) }
        XCTAssertEqual(try run.simulation.snapshot.material(at: fire), .fire)
        XCTAssertEqual(run.health, 3)
        try run.advance(horizontal: 1, jump: false)
        XCTAssertTrue(run.character.contains(fire))
        XCTAssertEqual(try run.simulation.snapshot.material(at: fire), .empty)
        XCTAssertEqual(run.health, 3)
    }

    func testBurningOilMovesIntoBodyAndQuenchesBeforeContact() throws {
        // A shelf 4 cells above her top row (y -1 + height - 1) carries the oil.
        let shelfY = FixtureCharacter.height + 2
        func setup() throws -> BeaconRun {
            var run = try BeaconRun(seed: DailyWorld.seed)
            for _ in 0..<30 { try run.advance(horizontal: 0, jump: false) }
            for p in [CellPosition(x: 0, y: shelfY), .init(x: 1, y: shelfY + 1)] {
                try run.paint(.solid, at: p)
            }
            try run.paint(.fire, at: .init(x: -1, y: shelfY + 1))
            try run.paint(.oil, at: .init(x: 0, y: shelfY + 1))
            // The fire ignites the oil in the fourth tick.
            for _ in 0..<4 { try run.advance(horizontal: 0, jump: false) }
            XCTAssertTrue(try run.simulation.snapshot.thermalState(at: .init(x: 0, y: shelfY + 1)).isBurning)
            XCTAssertEqual(run.health, 3)
            return run
        }
        var run = try setup()
        try run.paint(.empty, at: .init(x: 0, y: shelfY))
        for _ in 0..<5 { try run.advance(horizontal: 0, jump: false) }
        XCTAssertEqual(try run.simulation.snapshot.material(at: .init(x: 0, y: FixtureCharacter.height - 2)), .oil)
        XCTAssertEqual(run.health, 2)
        XCTAssertEqual(run.lastDamageSource, .fire)

        run = try setup()
        try run.paint(.water, at: .init(x: 0, y: shelfY + 2))
        try run.paint(.empty, at: .init(x: 0, y: shelfY))
        try run.advance(horizontal: 0, jump: false)
        // Oil + water creates steam at water position; oil is extinguished
        XCTAssertEqual(try run.simulation.snapshot.material(at: .init(x: 0, y: shelfY + 2)), .steam)
        // The oil is extinguished but material remains
        let oilThermal = try run.simulation.snapshot.thermalState(at: .init(x: 0, y: shelfY + 1))
        XCTAssertFalse(oilThermal.isBurning)
        XCTAssertLessThan(oilThermal.ignitionUnits, 80, "below its ignition point")
        // The oil falls onto her, now extinguished, so no damage
        for _ in 0..<6 { try run.advance(horizontal: 0, jump: false) }
        // Oil is extinguished so no damage
        XCTAssertEqual(run.health, 3)
        XCTAssertNil(run.lastDamageSource)
    }

    func testRealBurningPitchEdgeAndWaterQuench() throws {
        var run = try BeaconRun(seed: DailyWorld.seed)
        for _ in 0..<30 { try run.advance(horizontal: 0, jump: false) }
        // Build a burning pitch cell just beyond the player's right edge.
        let pitch = CellPosition(x: run.character.position.x + FixtureCharacter.width, y: 2)
        try run.paint(.pitch, at: pitch)
        try run.paint(.fire, at: .init(x: pitch.x + 1, y: 2))
        for _ in 0..<3 { try run.advance(horizontal: 0, jump: false) }
        XCTAssertGreaterThan(try run.simulation.snapshot.thermalState(at: pitch).ignitionUnits, 0)
        XCTAssertFalse(try run.simulation.snapshot.thermalState(at: pitch).isBurning)
        XCTAssertEqual(run.health, 3)
        try run.advance(horizontal: 0, jump: false)
        XCTAssertTrue(try run.simulation.snapshot.thermalState(at: pitch).isBurning)
        XCTAssertEqual(run.health, 2)
        XCTAssertEqual(run.lastDamageSource, .fire)
        try run.paint(.water, at: .init(x: pitch.x, y: 3))
        try run.paint(.empty, at: .init(x: pitch.x + 1, y: 2))
        try run.advance(horizontal: 0, jump: false)
        // Water becomes steam, pitch is extinguished (preserves burnElapsed)
        XCTAssertEqual(try run.simulation.snapshot.material(at: .init(x: pitch.x, y: 3)), .steam)
        let pitchThermal = try run.simulation.snapshot.thermalState(at: pitch)
        XCTAssertFalse(pitchThermal.isBurning)
        XCTAssertLessThan(pitchThermal.ignitionUnits, 100, "below its ignition point")
        // burnElapsed is preserved for reignition
        XCTAssertGreaterThanOrEqual(pitchThermal.burnElapsed, 0)
        for _ in 0..<30 { try run.advance(horizontal: 0, jump: false) }
        // Pitch is extinguished, no more damage
        XCTAssertEqual(run.health, 2)
        XCTAssertNil(run.lastDamageSource)
    }

    func testWaterPreventsAdjacentPitchIgnitionDamage() throws {
        var run = try BeaconRun(seed: DailyWorld.seed)
        for _ in 0..<30 { try run.advance(horizontal: 0, jump: false) }
        let pitch = CellPosition(x: run.character.position.x + FixtureCharacter.width, y: 2)
        try run.paint(.pitch, at: pitch)
        try run.paint(.fire, at: .init(x: pitch.x + 1, y: 2))
        for _ in 0..<3 { try run.advance(horizontal: 0, jump: false) }
        XCTAssertGreaterThan(try run.simulation.snapshot.thermalState(at: pitch).ignitionUnits, 0)
        try run.paint(.water, at: .init(x: pitch.x, y: 3))
        try run.advance(horizontal: 0, jump: false)
        // Water becomes steam, pitch is quenched
        XCTAssertEqual(try run.simulation.snapshot.material(at: .init(x: pitch.x, y: 3)), .steam)
        let pitchThermal = try run.simulation.snapshot.thermalState(at: pitch)
        XCTAssertFalse(pitchThermal.isBurning)
        XCTAssertLessThan(pitchThermal.ignitionUnits, 100, "below its ignition point")
        // Pitch is quenched, no damage
        XCTAssertEqual(run.health, 3)
        XCTAssertNil(run.lastDamageSource)
    }

    func testFallPrecedesFireAndRestartClearsHitAndEdits() throws {
        let session = BeaconRunSession(seed: DailyWorld.seed)
        var run = try session.restart()
        while run.outcome == .playing && run.character.position.y > -17 {
            try run.advance(horizontal: 1, jump: false)
        }
        XCTAssertEqual(run.outcome, .playing)
        let p = run.character.position
        for y in -23 ... -17 { try run.paint(.fire, at: .init(x: p.x, y: y)) }
        try run.advance(horizontal: 0, jump: false, activeChunks: frozen)
        XCTAssertEqual(run.outcome, .fell)
        XCTAssertEqual(run.health, 3)
        XCTAssertNil(run.lastDamageSource)
        run = try session.restart()
        XCTAssertEqual(run.health, 3)
        XCTAssertEqual(run.damageCooldown, 0)
        XCTAssertNil(run.lastDamageSource)
        try run.advance(horizontal: 0, jump: false, activeChunks: frozen)
        XCTAssertEqual(try run.simulation.snapshot.material(at: .init(x: p.x, y: -20)), .empty)
    }

    func testFireReplayIncludesHitState() throws {
        func play() throws -> BeaconRun {
            var run = try BeaconRun(seed: DailyWorld.seed)
            try run.paint(.fire, at: run.character.position)
            for _ in 0..<45 { try run.advance(horizontal: 0, jump: false, activeChunks: frozen) }
            return run
        }
        let a = try play(), b = try play()
        XCTAssertEqual(a.simulation.snapshot, b.simulation.snapshot)
        XCTAssertEqual(a.character, b.character)
        XCTAssertEqual(a.health, b.health)
        XCTAssertEqual(a.damageCooldown, b.damageCooldown)
        XCTAssertEqual(a.lastDamageSource, b.lastDamageSource)
        XCTAssertEqual(a.outcome, b.outcome)
    }
}
