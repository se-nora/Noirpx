import WorldTestSupport
import XCTest
@testable import SimulationCore

final class BeaconHazardTests: XCTestCase {
    private let frozen = ChunkRegion(x: 100...100, y: 100...100)

    /// The first column at which the body reaches the vent's left column.
    private static func contactX(of run: BeaconRun) -> Int {
        run.course.ventX.lowerBound + 1 - FixtureCharacter.width
    }

    /// Walks the seed's course to the first column where the body touches the vent.
    private func reachVent() throws -> BeaconRun {
        var run = try BeaconRun(seed: DailyWorld.seed)
        let contactX = Self.contactX(of: run)
        var jumped = false
        for _ in 0..<300 where run.outcome == .playing && run.character.position.x < contactX {
            let gap = !jumped && run.character.position.x >= run.course.gap.lowerBound - 5 && run.character.grounded
            if gap { jumped = true }
            try run.advance(horizontal: 1, jump: gap, pulse: run.character.position.x >= 50)
        }
        XCTAssertEqual(run.character.position.x, contactX)
        XCTAssertEqual(run.health, 2)
        XCTAssertEqual(run.collected, [true, true])
        return run
    }

    func testVentContactUsesHalfOpenBodyBoundaries() throws {
        let run = try BeaconRun(seed: DailyWorld.seed)
        let vent = run.course.ventX
        let contactX = Self.contactX(of: run)
        XCTAssertFalse(run.touchesVent(.init(x: contactX - 1, y: 0)))
        XCTAssertTrue(run.touchesVent(.init(x: contactX, y: 0)))
        XCTAssertTrue(run.touchesVent(.init(x: vent.upperBound, y: 6)))
        XCTAssertFalse(run.touchesVent(.init(x: vent.upperBound + 1, y: 0)))
        XCTAssertFalse(run.touchesVent(.init(x: vent.lowerBound, y: 7)))
        XCTAssertFalse(run.touchesVent(.init(x: vent.lowerBound, y: -FixtureCharacter.height)))
        XCTAssertTrue(run.touchesVent(.init(x: vent.lowerBound, y: 1 - FixtureCharacter.height)))
    }

    func testDamageCadenceAndFailureBeatsGoalAndPulse() throws {
        try skipUnlessSlowTier()
        var run = try reachVent()
        let vent = run.course.ventX.lowerBound
        let contactX = Self.contactX(of: run)
        for _ in 1..<BeaconRun.damageIntervalTicks {
            try run.advance(horizontal: 0, jump: false)
            XCTAssertEqual(run.health, 2)
        }
        try run.advance(horizontal: 0, jump: false)
        XCTAssertEqual(run.health, 1)
        XCTAssertEqual(run.damageCooldown, BeaconRun.damageIntervalTicks)
        for _ in 0..<6 { try run.advance(horizontal: 1, jump: false) }
        XCTAssertEqual(run.character.position.x, contactX + 6)
        while run.damageCooldown > 1 {
            try run.advance(horizontal: 0, jump: false)
        }
        try run.paint(.fire, at: .init(x: vent + 7, y: 0))
        try run.advance(horizontal: 1, jump: false, pulse: true)
        XCTAssertEqual(run.character.position.x, contactX + 7)
        XCTAssertEqual(run.health, 0)
        XCTAssertEqual(run.outcome, .exhausted)
        XCTAssertEqual(run.lastDamageSource, .fire)
        XCTAssertEqual(run.pulseCooldown, 0)
        let snapshot = run.simulation.snapshot
        try run.advance(horizontal: 1, jump: true, pulse: true)
        try run.paint(.water, at: .init(x: vent + 2, y: 1))
        XCTAssertEqual(run.simulation.snapshot, snapshot)
        XCTAssertEqual(run.health, 0)

        run = try BeaconRun(seed: DailyWorld.seed)
        XCTAssertEqual(run.health, BeaconRun.maximumHealth)
        XCTAssertEqual(run.damageCooldown, 0)
        XCTAssertEqual(run.ventCooling, 0)
        XCTAssertEqual(run.outcome, .playing)
        XCTAssertEqual(run.simulation.snapshot.tick, 0)
    }

    func testVentThenFireShareCooldownAndFireWinsSimultaneousContact() throws {
        var run = try reachVent()
        XCTAssertEqual(run.lastDamageSource, .vent)
        let body = CellPosition(x: run.character.position.x, y: 1)
        try run.paint(.fire, at: body)
        for _ in 1..<BeaconRun.damageIntervalTicks {
            try run.advance(horizontal: 0, jump: false, activeChunks: frozen)
            XCTAssertEqual(run.health, 2)
            XCTAssertEqual(run.lastDamageSource, .vent)
        }
        try run.advance(horizontal: 0, jump: false, activeChunks: frozen)
        XCTAssertEqual(run.health, 1)
        XCTAssertEqual(run.damageCooldown, BeaconRun.damageIntervalTicks)
        XCTAssertEqual(run.lastDamageSource, .fire)
    }

    func testWaterCoolsAfterPhysicsAndVentRecovers() throws {
        var run = try reachVent()
        let water = CellPosition(x: run.course.ventX.lowerBound + 3, y: 1)
        try run.paint(.water, at: water)
        try run.advance(horizontal: 0, jump: false)
        XCTAssertEqual(run.ventCooling, BeaconRun.ventCoolingTicks)
        let snapshot = run.simulation.snapshot
        XCTAssertTrue(run.course.ventX.contains { x in
            BeaconRun.ventSensorY.contains { y in
                (try? snapshot.material(at: .init(x: x, y: y))) == .water
            }
        })
        // Erase all water in the sensor and freeze physics, so no water can re-enter it.
        for x in run.course.ventX {
            for y in BeaconRun.ventSensorY { try run.paint(.empty, at: .init(x: x, y: y)) }
        }
        for _ in 1..<BeaconRun.ventCoolingTicks {
            try run.advance(horizontal: 0, jump: false, activeChunks: frozen)
            XCTAssertEqual(run.health, 2)
        }
        XCTAssertEqual(run.ventCooling, 1)
        try run.advance(horizontal: 0, jump: false, activeChunks: frozen)
        XCTAssertEqual(run.ventCooling, 0)
        XCTAssertEqual(run.health, 1)
    }

    func testWaterPaintedAtVisibleBaseCoolsAfterFallingOntoFloor() throws {
        var run = try reachVent()
        let base = CellPosition(x: run.course.ventX.lowerBound + 3, y: 0)
        let floor = CellPosition(x: base.x, y: -2)
        XCTAssertEqual(try run.simulation.snapshot.material(at: floor), .solid)
        while run.damageCooldown > 2 {
            try run.advance(horizontal: 0, jump: false)
        }
        try run.paint(.water, at: base)
        // Water starts at rest: half a cell on the first tick, one whole cell on the second.
        try run.advance(horizontal: 0, jump: false)
        try run.advance(horizontal: 0, jump: false)
        XCTAssertEqual(try run.simulation.snapshot.material(at: base), .empty)
        XCTAssertEqual(try run.simulation.snapshot.material(at: .init(x: base.x, y: -1)), .water)
        XCTAssertEqual(run.ventCooling, BeaconRun.ventCoolingTicks)
        XCTAssertEqual(run.damageCooldown, 0)
        XCTAssertEqual(run.health, 2)
    }

    func testLeavingAndReturningDoesNotResetProtection() throws {
        var run = try reachVent()
        try run.advance(horizontal: -1, jump: false)
        try run.advance(horizontal: 1, jump: false)
        XCTAssertEqual(run.health, 2)
        XCTAssertEqual(run.damageCooldown, BeaconRun.damageIntervalTicks - 2)
    }

    func testSensorSamplesAfterFireReactionAndHeldWaterRefreshesCooling() throws {
        var run = try reachVent()
        let water = CellPosition(x: run.course.ventX.lowerBound + 3, y: 0)
        let fire = CellPosition(x: water.x - 1, y: 0)
        try run.paint(.water, at: water)
        try run.paint(.fire, at: fire)
        try run.advance(horizontal: 0, jump: false)
        // Fire + water creates steam at water position; fire remains and ages
        XCTAssertEqual(try run.simulation.snapshot.material(at: water), .steam)
        XCTAssertEqual(try run.simulation.snapshot.material(at: fire), .fire)
        XCTAssertEqual(run.ventCooling, 0)

        try run.paint(.water, at: water)
        for _ in 0..<4 {
            try run.advance(horizontal: 0, jump: false, activeChunks: frozen)
            XCTAssertEqual(run.ventCooling, BeaconRun.ventCoolingTicks)
        }
        // Steam cools and condenses to water
        XCTAssertEqual(try run.simulation.snapshot.material(at: water), .water)
    }

    func testFireDamagesWhenFrozenAndExpiresWhenThawed() throws {
        var run = try BeaconRun(seed: DailyWorld.seed)
        let body = run.character.position
        try run.paint(.fire, at: body)
        try run.advance(horizontal: 0, jump: false, activeChunks: frozen)
        XCTAssertEqual(try run.simulation.snapshot.material(at: body), .fire)
        XCTAssertEqual(run.health, 2)
        XCTAssertEqual(run.lastDamageSource, .fire)
        try run.advance(horizontal: 0, jump: false)
        XCTAssertEqual(try run.simulation.snapshot.material(at: body), .fire)
        for _ in 0..<31 { try run.advance(horizontal: 0, jump: false) }
        XCTAssertEqual(try run.simulation.snapshot.material(at: body), .empty)
        XCTAssertEqual(run.health, 1)
        XCTAssertEqual(run.lastDamageSource, .fire)
    }

    func testJumpAvoidsVentAndCompletesCourseUnhurt() throws {
        var run = try BeaconRun(seed: DailyWorld.seed)
        var gapJump = false
        var ventJump = false
        for _ in 0..<300 where run.outcome == .playing {
            let x = run.character.position.x
            let gap = !gapJump && x >= run.course.gap.lowerBound - 5 && run.character.grounded
            let vent = !ventJump && x >= run.course.ventX.lowerBound - 10 && run.character.grounded
            if gap { gapJump = true }
            if vent { ventJump = true }
            try run.advance(horizontal: x < run.course.goal.x ? 1 : 0, jump: gap || vent, pulse: x >= 50)
        }
        XCTAssertTrue(ventJump)
        XCTAssertEqual(run.outcome, .won)
        XCTAssertEqual(run.health, BeaconRun.maximumHealth)
    }

    func testIdenticalReplayAndSurvivingGoal() throws {
        func play() throws -> BeaconRun {
            var run = try reachVent()
            try run.paint(.water, at: .init(x: run.course.ventX.lowerBound + 3, y: 1))
            for _ in 0..<15 where run.outcome == .playing {
                try run.advance(horizontal: 1, jump: false)
            }
            return run
        }
        let a = try play()
        let b = try play()
        XCTAssertEqual(a.outcome, .won)
        XCTAssertEqual(a.health, 2)
        XCTAssertGreaterThan(a.ventCooling, 0)
        XCTAssertEqual(a.simulation.snapshot, b.simulation.snapshot)
        XCTAssertEqual(a.character, b.character)
        XCTAssertEqual(a.health, b.health)
        XCTAssertEqual(a.damageCooldown, b.damageCooldown)
        XCTAssertEqual(a.ventCooling, b.ventCooling)
        XCTAssertEqual(a.outcome, b.outcome)
    }
}
