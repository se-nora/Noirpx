import WorldTestSupport
import XCTest
@testable import SimulationCore

final class BeaconRunTests: XCTestCase {
    func testCourseCanBeCompletedAndTerminalStateIsFrozen() throws {
        var run = try BeaconRun(seed: DailyWorld.seed)
        var jumpedGap = false
        var jumpedSand = false
        for _ in 0..<300 where run.outcome == .playing {
            let x = run.character.position.x
            let gap = !jumpedGap && x >= run.course.gap.lowerBound - 5 && run.character.grounded
            let sand = !jumpedSand && x >= run.course.sand.lowerBound - 6 && run.character.grounded
            if gap { jumpedGap = true }
            if sand { jumpedSand = true }
            try run.advance(horizontal: 1, jump: gap || sand, pulse: x >= run.course.goal.x - 5)
        }
        XCTAssertTrue(jumpedGap)
        XCTAssertTrue(jumpedSand)
        XCTAssertEqual(run.collected, [true, true])
        XCTAssertEqual(run.outcome, .won)
        XCTAssertEqual(run.pulseCooldown, 0)
        XCTAssertTrue(run.pulseFlash.isEmpty)
        let snapshot = run.simulation.snapshot
        let character = run.character
        try run.paint(.solid, at: .init(x: 0, y: 30))
        try run.advance(horizontal: -1, jump: true, pulse: true)
        XCTAssertEqual(run.simulation.snapshot, snapshot)
        XCTAssertEqual(run.character, character)
        XCTAssertEqual(run.pulseCooldown, 0)
        run = try BeaconRun(seed: DailyWorld.seed)
        XCTAssertEqual(run.outcome, .playing)
        XCTAssertEqual(run.collected, [false, false])
        XCTAssertEqual(run.simulation.snapshot.tick, 0)
    }

    func testFallRestartAndReplay() throws {
        func fall() throws -> BeaconRun {
            var run = try BeaconRun(seed: DailyWorld.seed)
            for _ in 0..<150 where run.outcome == .playing {
                try run.advance(horizontal: 1, jump: false)
            }
            return run
        }
        var run = try fall()
        XCTAssertEqual(run.outcome, .fell)
        XCTAssertEqual(run.collected, [true, false])
        let snapshot = run.simulation.snapshot
        try run.advance(horizontal: 1, jump: true)
        try run.paint(.solid, at: .init(x: run.course.gap.lowerBound + 4, y: -2))
        XCTAssertEqual(run.simulation.snapshot, snapshot)
        let replay = try fall()
        XCTAssertEqual(replay.simulation.snapshot, snapshot)
        XCTAssertEqual(replay.character, run.character)
        run = try BeaconRun(seed: DailyWorld.seed)
        XCTAssertEqual(run.outcome, .playing)
        XCTAssertEqual(run.collected, [false, false])
        XCTAssertEqual(run.simulation.snapshot.tick, 0)
        XCTAssertEqual(run.character, FixtureCharacter())
    }

    func testPaintCommandsAndBodyProtection() throws {
        var run = try BeaconRun(seed: DailyWorld.seed)
        let inside = run.character.position
        let outside = CellPosition(x: 0, y: 30)
        try run.paint(.solid, at: inside)
        try run.paint(.solid, at: outside)
        XCTAssertEqual(run.simulation.snapshot.tick, 0)
        try run.advance(horizontal: 0, jump: false)
        XCTAssertEqual(try run.simulation.snapshot.material(at: inside), .empty)
        XCTAssertEqual(try run.simulation.snapshot.material(at: outside), .solid)
        try run.paint(.empty, at: outside)
        try run.advance(horizontal: 0, jump: false)
        XCTAssertEqual(try run.simulation.snapshot.material(at: outside), .empty)
        try run.paint(.solid, at: outside)
        run = try BeaconRun(seed: DailyWorld.seed)
        try run.advance(horizontal: 0, jump: false)
        XCTAssertEqual(try run.simulation.snapshot.material(at: outside), .empty)
    }

    func testGateRemainsLockedWhenBeaconIsSkipped() throws {
        var run = try BeaconRun(seed: DailyWorld.seed)
        // A bridge makes it possible to test skipping the first beacon independently.
        for x in run.course.gap { try run.paint(.solid, at: .init(x: x, y: -2)) }
        var skipped = false
        for _ in 0..<240 {
            let jump = !skipped && run.character.position.x >= run.course.beacons[0].x - 12 && run.character.grounded
            if jump { skipped = true }
            try run.advance(horizontal: 1, jump: jump)
            if run.character.position.x > 140 { break }
        }
        XCTAssertTrue(skipped)
        XCTAssertFalse(run.collected[0])
        XCTAssertTrue(run.collected[1])
        XCTAssertGreaterThan(run.character.position.x, run.course.goal.x)
        XCTAssertEqual(run.outcome, .playing)
    }
}
