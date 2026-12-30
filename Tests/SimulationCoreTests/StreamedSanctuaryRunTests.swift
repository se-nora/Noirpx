import WorldTestSupport
import XCTest
import GamePresentation
@testable import SimulationCore

/// The sanctuary rules of a streamed run: a crossing of room 1 whose hall
/// landing costs nothing, the once-per-room heal, and a shell no write removes.
final class StreamedSanctuaryRunTests: XCTestCase {
    static let seed = StreamedRunTests.seed

    private static func depth(_ y: Int) -> Int { -1 - y }

    private static func room(_ index: Int) -> StreamedSanctuary {
        StreamedWorldGenerator(seed: seed).sanctuaries[index]
    }

    private func assertVisibleWindowResident(_ run: StreamedRun, _ message: String,
                                             file: StaticString = #filePath, line: UInt = #line) {
        let resident = run.residentChunks
        let missing = StreamedWorld.chunkWindow(around: run.character.cameraCenter, radius: StreamedWorld.visibleRadius)
            .positions.filter { !resident.contains($0) }
        XCTAssertTrue(missing.isEmpty, "\(message): \(missing.count) chunks not resident", file: file, line: line)
    }

    // MARK: - Crossing

    private struct Crossing {
        var run: StreamedRun
        var hallLandingFall: Int?
        var reachedBandOneTick: UInt64?
        var exitLandingFall: Int?
    }

    /// Room 1 of `seed` from 154 rows above its crossing depth: the descent
    /// controller down the corridor; no input from the ceiling's lower edge
    /// until the character lands on the hall floor; 60 ticks of rest; then the
    /// controller again, through the exit hole and the undercroft, until the
    /// camera center is 40 rows below the crossing in band 1 (at most 1,260
    /// ticks in all) and, for the report, up to 240 more ticks until the first
    /// landing below the room.
    private func crossRoomOne(workers: Int) throws -> Crossing {
        let room = Self.room(0)
        let crossing = room.crossingDepth
        var camera = StreamedRunCamera()
        var run = try StreamedRun(seed: Self.seed, start: .corridor(depth: crossing - 154), workers: workers) {
            camera.residency(focus: $0)
        }
        var controller = DescentController(generator: run.world.generator)
        var result = Crossing(run: run)
        var landingPosition: CellPosition?
        var restTicks = 0
        while run.currentTick < 1_500 {
            let feetDepth = Self.depth(run.character.position.y)
            var input = (horizontal: 0, jump: false, heldJump: false)
            if result.hallLandingFall == nil {
                if feetDepth < crossing - 30 {
                    input = controller.input(for: run.character)
                }
            } else if restTicks < 60 {
                restTicks += 1
            } else {
                input = controller.input(for: run.character)
            }
            let tick = run.currentTick
            let healthThousandths = run.vitals.healthThousandths
            try run.advance(horizontal: input.horizontal, jump: input.jump, heldJump: input.heldJump) { camera.residency(focus: $0) }
            XCTAssertEqual(run.currentTick, tick + 1)
            XCTAssertEqual(run.seed, Self.seed)
            assertVisibleWindowResident(run, "tick \(run.currentTick)")
            guard run.vitals.outcome == .playing else {
                XCTFail("died at tick \(run.currentTick) of \(String(describing: run.vitals.causeOfDeath))")
                break
            }
            let character = run.character
            if result.hallLandingFall == nil, character.landedThisTick, character.position.y == room.hallFloorTopY + 1 {
                let fall = character.lastLandingFallDistance
                result.hallLandingFall = fall
                landingPosition = character.position
                XCTAssertGreaterThan(fall, PlayerVitals.safeFallCells, "a fall longer than safe")
                XCTAssertGreaterThan(PlayerVitals.fallDamage(fallDistanceCells: fall), 0, "would hurt outside a room")
                XCTAssertEqual(run.vitals.healthThousandths, healthThousandths, "no landing damage in a room")
                XCTAssertEqual(run.vitals.health, PlayerVitals.baseMaxHealth)
                XCTAssertEqual(run.sanctuaryIndex, 0)
                XCTAssertEqual(run.usedSanctuaries, 1)
            }
            if restTicks == 60, let position = landingPosition {
                XCTAssertEqual(character.position, position, "rests where it landed")
                XCTAssertEqual(run.sanctuaryIndex, 0)
                landingPosition = nil
            }
            let centerDepth = Self.depth(character.cameraCenter.y)
            if result.reachedBandOneTick == nil, result.hallLandingFall != nil, centerDepth >= crossing + 40,
               run.world.generator.band(at: character.cameraCenter) == 1 {
                result.reachedBandOneTick = run.currentTick
            }
            if result.exitLandingFall == nil, feetDepth > crossing + 33, character.landedThisTick {
                result.exitLandingFall = character.lastLandingFallDistance
            }
            if let reached = result.reachedBandOneTick,
               result.exitLandingFall != nil || run.currentTick >= reached + 240 {
                break
            }
        }
        result.run = run
        return result
    }

    func testCrossingLandsOnTheHallFloorWithoutDamageAndLeavesIntoBandOne() throws {
        let crossing = try crossRoomOne(workers: 1)
        XCTAssertNotNil(crossing.hallLandingFall, "landed on the hall floor")
        let reached = try XCTUnwrap(crossing.reachedBandOneTick, "reached band 1 below the room")
        XCTAssertLessThanOrEqual(reached, 1_260)
        XCTAssertEqual(crossing.run.usedSanctuaries, 1)
        let exitFall = crossing.exitLandingFall.map(String.init) ?? "none"
        print("SANCTUARY-CROSSING seed=\(Self.seed) hallLandingFall=\(crossing.hallLandingFall ?? -1)"
              + " reachedBandOneTick=\(reached) exitLandingFall=\(exitFall)"
              + " health=\(crossing.run.vitals.health)")
    }

    func testCrossingReplaysAcrossWorkerCounts() throws {
        let one = try crossRoomOne(workers: 1)
        let four = try crossRoomOne(workers: 4)
        XCTAssertEqual(one.run.currentTick, four.run.currentTick)
        XCTAssertEqual(one.run.stateDigest, four.run.stateDigest)
    }

    // MARK: - Heal

    /// Falling into room 1 at 40 HP restores full health on the first tick
    /// the camera center is inside; a second drop to 40 HP in the same room,
    /// down to the undercroft floor, is not healed.
    func testHealsOncePerRoom() throws {
        let room = Self.room(0)
        var camera = StreamedRunCamera()
        var run = try StreamedRun(seed: Self.seed, start: .corridor(depth: room.crossingDepth - 60)) {
            camera.residency(focus: $0)
        }
        run.testDisableCreatures()
        run.testSetHealth(40)
        var controller = DescentController(generator: run.world.generator)
        while run.sanctuaryIndex == nil, run.currentTick < 400 {
            XCTAssertEqual(run.usedSanctuaries, 0)
            let input = controller.input(for: run.character)
            try run.advance(horizontal: input.horizontal, jump: input.jump, heldJump: input.heldJump) { camera.residency(focus: $0) }
        }
        XCTAssertEqual(run.sanctuaryIndex, 0)
        XCTAssertEqual(run.vitals.health, PlayerVitals.baseMaxHealth)
        XCTAssertNil(run.vitals.lastDamageCause)
        XCTAssertEqual(run.usedSanctuaries, 0b1)

        run.testSetHealth(40)
        let start = run.currentTick
        while !(run.character.grounded && Self.depth(run.character.position.y) > room.crossingDepth + 13),
              run.currentTick < start + 600 {
            let input = controller.input(for: run.character)
            try run.advance(horizontal: input.horizontal, jump: input.jump, heldJump: input.heldJump) { camera.residency(focus: $0) }
            XCTAssertEqual(run.sanctuaryIndex, 0, "tick \(run.currentTick)")
            XCTAssertEqual(run.vitals.health, 40, "tick \(run.currentTick)")
            XCTAssertEqual(run.usedSanctuaries, 0b1)
        }
        XCTAssertEqual(run.character.position.y, room.undercroftFloorTopY + 1, "stands on the undercroft floor")
    }

    /// A corridor start at room 2's crossing depth stands in its hall; the
    /// first tick heals and marks room 2 only.
    func testHealsInAnotherRoom() throws {
        let room = Self.room(1)
        var camera = StreamedRunCamera()
        var run = try StreamedRun(seed: Self.seed, start: .corridor(depth: room.crossingDepth)) {
            camera.residency(focus: $0)
        }
        run.testDisableCreatures()
        XCTAssertEqual(run.sanctuaryIndex, 1)
        XCTAssertEqual(run.usedSanctuaries, 0)
        run.testSetHealth(40)
        try run.advance(horizontal: 0, jump: false) { camera.residency(focus: $0) }
        XCTAssertEqual(run.vitals.health, PlayerVitals.baseMaxHealth)
        XCTAssertEqual(run.usedSanctuaries, 0b10)
    }

    func testDeadCharacterIsNeverHealed() throws {
        let room = Self.room(2)
        var camera = StreamedRunCamera()
        var run = try StreamedRun(seed: Self.seed, start: .corridor(depth: room.crossingDepth)) {
            camera.residency(focus: $0)
        }
        run.testDisableCreatures()
        run.testDamage(PlayerVitals.baseMaxHealth, cause: .fallDamage)
        XCTAssertEqual(run.vitals.outcome, .died)
        try run.advance(horizontal: 0, jump: false) { camera.residency(focus: $0) }
        XCTAssertEqual(run.sanctuaryIndex, 2)
        XCTAssertEqual(run.vitals.outcome, .died)
        XCTAssertEqual(run.vitals.health, 0)
        XCTAssertEqual(run.usedSanctuaries, 0)
    }

    func testRestoreFullHealthRaisesOnlyALivingCharacterBelowFull() {
        var hurt = PlayerVitals(healthThousandths: 40_000)
        hurt.damage(thousandths: 1, cause: .fire)
        hurt.restoreFullHealth()
        XCTAssertEqual(hurt.healthThousandths, PlayerVitals.baseMaxHealth * 1000)
        XCTAssertNil(hurt.lastDamageCause)

        var above = PlayerVitals(healthThousandths: 150_000)
        above.restoreFullHealth()
        XCTAssertEqual(above.healthThousandths, 150_000)

        var dead = PlayerVitals(healthThousandths: 1_000)
        dead.damage(thousandths: 1_000, cause: .lava)
        dead.restoreFullHealth()
        XCTAssertEqual(dead.outcome, .died)
        XCTAssertEqual(dead.healthThousandths, 0)
        XCTAssertEqual(dead.causeOfDeath, .lava)
    }

    // MARK: - Shell

    /// From room 1's hall: a sand stroke and an erase stroke across the hall
    /// and through both side walls, a paint into the ceiling and a blast of
    /// radius 96 at the room's center, which damages a solid patch in the
    /// hall, leave every shell cell in place.
    func testShellSurvivesWrites() throws {
        let room = Self.room(0)
        var camera = StreamedRunCamera()
        var run = try StreamedRun(seed: Self.seed, start: .corridor(depth: room.crossingDepth)) {
            camera.residency(focus: $0)
        }
        run.testDisableCreatures()
        let generator = run.world.generator
        var shell: [CellPosition] = []
        for y in room.outer.minY...room.outer.maxY {
            let corridorX = generator.corridorCenterX(atY: y)
            for x in room.outer.minX...room.outer.maxX
            where room.material(atX: x, depth: Self.depth(y), corridorX: corridorX) == .sanctuaryWall {
                shell.append(CellPosition(x: x, y: y))
            }
        }
        XCTAssertFalse(shell.isEmpty)
        func assertShell(_ step: String, file: StaticString = #filePath, line: UInt = #line) {
            let lost = shell.filter { run.world.simulation.material(at: $0) != .sanctuaryWall }
            XCTAssertTrue(lost.isEmpty, "\(step): \(lost.count) shell cells lost, e.g. \(lost.prefix(1))",
                          file: file, line: line)
        }
        func advance() throws {
            try run.advance(horizontal: 0, jump: false) { camera.residency(focus: $0) }
        }

        let rowY = -1 - (room.crossingDepth - 10)
        let from = CellPosition(x: room.centerX - 100, y: rowY)
        let to = CellPosition(x: room.centerX + 100, y: rowY)
        try run.enqueuePaintStroke(from: from, to: to, radius: 4, material: .sand)
        try advance()
        let interior = room.interior
        let sand = (interior.minY...interior.maxY).reduce(0) { count, y in
            count + (interior.minX...interior.maxX).filter {
                run.world.simulation.material(at: CellPosition(x: $0, y: y)) == .sand
            }.count
        }
        XCTAssertGreaterThan(sand, 0, "the stroke wrote sand in the hall")
        assertShell("sand stroke")
        let written = (room.outer.maxX + 1...to.x).filter {
            run.world.simulation.material(at: CellPosition(x: $0, y: rowY)) != .empty
        }
        XCTAssertFalse(written.isEmpty, "the sand stroke reached beyond the shell")

        try run.enqueuePaintStroke(from: from, to: to, radius: 4, material: .empty)
        try advance()
        let cleared = written.filter {
            run.world.simulation.material(at: CellPosition(x: $0, y: rowY)) == .empty
        }
        XCTAssertFalse(cleared.isEmpty, "the erase stroke cleared terrain beyond the shell")
        assertShell("erase stroke")

        let ceiling = CellPosition(x: room.outer.minX + 4, y: room.interior.maxY + 1)
        XCTAssertEqual(run.world.simulation.material(at: ceiling), .sanctuaryWall)
        let painted = try run.paint(.empty, at: ceiling)
        XCTAssertTrue(painted)
        try advance()
        assertShell("paint")

        let center = CellPosition(x: room.centerX, y: -1 - room.crossingDepth)
        let patch = (center.y - 2...center.y + 2).flatMap { y in
            (center.x + 32...center.x + 40).map { CellPosition(x: $0, y: y) }
        }
        try run.enqueuePaintStroke(from: CellPosition(x: center.x + 32, y: center.y),
                                   to: CellPosition(x: center.x + 40, y: center.y), radius: 4, material: .solid)
        try advance()
        XCTAssertTrue(patch.allSatisfy { run.world.simulation.material(at: $0) == .solid },
                      "the stroke wrote a solid patch in the hall")

        let queued = try run.enqueuePaintedBlast(center: center, radius: 96)
        XCTAssertTrue(queued)
        for _ in 0..<4 {
            try advance()
        }
        XCTAssertTrue(patch.contains { run.world.simulation.material(at: $0) != .solid },
                      "the blast damaged the solid patch")
        assertShell("blast")
    }
}
