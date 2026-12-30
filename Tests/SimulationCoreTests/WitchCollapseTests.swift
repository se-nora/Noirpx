import WorldTestSupport
import XCTest
@testable import SimBenchmark
@testable import SimulationCore

/// The collapse of the witch's body in a dead `CaveRun`.
final class WitchCollapseTests: XCTestCase {
    /// She stands on the top floor row, 9, above the exit band of a 128-row level.
    private static let spawn = CellPosition(x: 120, y: 10)
    /// The most the solver adds in one step to the motion of a joint, in Q8.
    private static let solverAllowance: Int32 = 256
    private static let idleInput = CharacterInput(horizontal: 0, jump: false, heldJump: false)

    /// A level of indestructible ground, up to the row `groundTop` gives for a column.
    private func makeRun(spawn: CellPosition = spawn, groundTop: (Int) -> Int = { _ in 9 }) throws -> CaveRun {
        var cells: [CellPosition: Material] = [:]
        for x in 60..<190 {
            let top = groundTop(x)
            for y in 0...top { cells[CellPosition(x: x, y: y)] = .sanctuaryWall }
        }
        return try CaveRun.authored(seed: 42, width: 256, height: 128, cells: cells, playerPosition: spawn)
    }

    /// A run in which she stood still for a while, facing `facing`.
    private func makeStandingRun(_ facing: RagdollFacing = .right,
                                 groundTop: (Int) -> Int = { _ in 9 }) throws -> CaveRun {
        var run = try makeRun(groundTop: groundTop)
        if facing == .left {
            // The step back turns her.
            try run.advance(horizontal: 1, jump: false)
            try run.advance(horizontal: -1, jump: false)
        }
        try idle(&run, ticks: 40)
        XCTAssertEqual(run.character.position, Self.spawn)
        XCTAssertEqual(run.witchBody.facing, facing)
        return run
    }

    private func makeWalkedRun() throws -> CaveRun {
        var run = try CaveRun(seed: DailyWorld.seed, width: 256, height: 128)
        for _ in 0..<20 { try run.advance(horizontal: -1, jump: false) }
        XCTAssertEqual(run.outcome, .playing)
        return run
    }

    private func idle(_ run: inout CaveRun, ticks: Int = 1) throws {
        for _ in 0..<ticks { try run.advance(input: Self.idleInput) }
    }

    /// Idles until she is dead, at most `limit` ticks. Returns the ticks taken.
    @discardableResult
    private func idleUntilDeath(_ run: inout CaveRun, limit: Int) throws -> Int {
        var ticks = 0
        while run.outcome == .playing, ticks < limit {
            try idle(&run)
            ticks += 1
        }
        return ticks
    }

    private func kill(_ run: inout CaveRun, file: StaticString = #filePath, line: UInt = #line) {
        run.damagePlayer(thousandths: 1_000_000, cause: .explosion)
        XCTAssertEqual(run.outcome, .died, file: file, line: line)
        run.witchBody.assertIsReadyToCollapse(file: file, line: line)
    }

    private func finish(_ run: inout CaveRun, file: StaticString = #filePath, line: UInt = #line) {
        for _ in 0..<WitchBody.maximumCollapseSteps where !run.isCollapseFinished { run.advanceCollapse() }
        XCTAssertTrue(run.isCollapseFinished, file: file, line: line)
    }

    private func forceHatOff(_ run: inout CaveRun, file: StaticString = #filePath, line: UInt = #line) {
        let position = run.character.position
        XCTAssertTrue(run.witchBody.forceHatOffForTesting(
            at: position, awayFrom: CellPosition(x: position.x - 4, y: position.y)), file: file, line: line)
    }

    private func isBlocked(_ cell: CellPosition, in run: CaveRun) -> Bool {
        run.simulation.materialForGameplay(at: cell).blocksCharacter
    }

    private func saveState(_ run: CaveRun) throws -> RunSaveState {
        let runtimes = run.wands.map { wand in
            WandController.WandRuntimeState(
                manaCurrent: 100, cooldowns: Array(repeating: 0, count: wand.slots.count),
                castState: .idle, nextSlotIndex: 0, rngState: 42,
                modifierQueue: [], pendingAimOffsets: []
            )
        }
        return try XCTUnwrap(run.makeSaveState(wandRuntime: runtimes))
    }

    // MARK: - Determinism

    func testTwoRunsCollapseIdentically() throws {
        var run = try makeWalkedRun()
        var twin = try makeWalkedRun()
        forceHatOff(&run)
        forceHatOff(&twin)
        kill(&run)
        kill(&twin)

        for step in 1...WitchBody.maximumCollapseSteps {
            let before = run.witchBody.positions
            // The two ways to drive a collapse are the same.
            run.advanceCollapse()
            try twin.advance(horizontal: 1, jump: true)
            XCTAssertEqual(run.witchBody, twin.witchBody, "step \(step)")
            if step == 1 { XCTAssertNotEqual(run.witchBody.positions, before) }
        }

        XCTAssertTrue(run.isCollapseFinished)
        XCTAssertGreaterThan(run.witchBody.collapseSteps, 1)
    }

    func testTheCollapseChangesNoTickDigestOrSave() throws {
        var run = try makeWalkedRun()
        // Built on its own, not copied from `run`, so the control does not rely on copy independence.
        var control = try makeWalkedRun()
        kill(&run)
        kill(&control)
        let codec = SaveCodec()
        let savedRun = try codec.encodeRun(control)
        let savedState = try saveState(control)

        while !run.isCollapseFinished {
            try idle(&run)
            XCTAssertEqual(run.simulation.snapshot.tick, control.simulation.snapshot.tick)
            XCTAssertEqual(run.simulation.snapshot.digest, control.simulation.snapshot.digest)
            XCTAssertEqual(run.sessionDigest, control.sessionDigest)
            XCTAssertEqual(run.character, control.character)
            XCTAssertEqual(try codec.encodeRun(run), savedRun)
            XCTAssertEqual(try saveState(run), savedState)
        }
        XCTAssertNotEqual(run.witchBody, control.witchBody)
    }

    // MARK: - Death

    /// A run that has just died of `cause`: the next tick releases the body, once.
    private func assertReleasesOnce(_ run: inout CaveRun, cause: CaveRun.DamageCause,
                                    file: StaticString = #filePath, line: UInt = #line) throws {
        XCTAssertEqual(run.outcome, .died, file: file, line: line)
        XCTAssertEqual(run.causeOfDeath, cause, file: file, line: line)
        XCTAssertFalse(run.isLevelComplete, file: file, line: line)
        let placements = run.witchBody.discontinuityCount
        run.witchBody.assertIsReadyToCollapse(file: file, line: line)

        try idle(&run)

        run.witchBody.assertIsReleased(file: file, line: line)
        try idle(&run)
        XCTAssertFalse(run.witchBody.hasPoseToRelease, file: file, line: line)
        XCTAssertEqual(run.witchBody.discontinuityCount, placements, file: file, line: line)
    }

    func testDeathByFallingIceReleasesOnce() throws {
        var run = try makeRun()
        try idle(&run, ticks: 5)
        run.testSetHealth(1)
        run.biomeHazards = [BiomeHazard(
            id: 1, kind: .fallingIce,
            position: CellPosition(x: Self.spawn.x + 2, y: Self.spawn.y + FixtureCharacter.height),
            size: CellPosition(x: 1, y: 1), fallSpeed: 1, damage: 1)]
        let body = run.witchBody

        try idle(&run)

        XCTAssertEqual(run.witchBody, body, "the tick ends before the body follows her")
        try assertReleasesOnce(&run, cause: .fallingIce)
    }

    func testDeathByCreatureReleasesOnce() throws {
        var run = try makeRun()
        try idle(&run, ticks: 5)
        run.testSetHealth(1)
        XCTAssertNotNil(run.addCreature(
            kind: .crawler, at: CellPosition(x: Self.spawn.x + FixtureCharacter.width, y: Self.spawn.y)))
        try idleUntilDeath(&run, limit: 240)
        try assertReleasesOnce(&run, cause: .contact)
    }

    func testDeathByMaterialContactReleasesOnce() throws {
        var run = try makeRun()
        try idle(&run, ticks: 5)
        run.testSetHealth(1)
        for y in 0..<FixtureCharacter.height {
            for x in 0..<FixtureCharacter.width {
                try run.paint(.lava, at: CellPosition(x: Self.spawn.x + x, y: Self.spawn.y + y))
            }
        }
        try idle(&run)
        try assertReleasesOnce(&run, cause: .lava)
    }

    func testDeathByStatusReleasesOnce() throws {
        for (effect, cause) in [
            (StatusEffect(status: .burning, remainingTicks: 10_000, source: .spell, potency: 5), CaveRun.DamageCause.fire),
            (StatusEffect(status: .poisoned, remainingTicks: 10_000, source: .contact, potency: 3), .poison),
        ] {
            var run = try makeRun()
            try idle(&run, ticks: 5)
            run.testSetHealth(1)
            XCTAssertTrue(run.applyPlayerStatus(effect))
            try idleUntilDeath(&run, limit: 240)
            try assertReleasesOnce(&run, cause: cause)
        }
    }

    func testDeathByFallDamageReleasesOnce() throws {
        var run = try makeRun(spawn: CellPosition(x: Self.spawn.x, y: Self.spawn.y + 45))
        run.testSetHealth(1)
        XCTAssertGreaterThan(try idleUntilDeath(&run, limit: 240), 2)
        XCTAssertEqual(run.character.position, Self.spawn)
        try assertReleasesOnce(&run, cause: .fallDamage)
    }

    /// A run at the fall limit. A boss keeps the exit shut, so the level does not complete above it.
    private func makeFallLimitRun() throws -> CaveRun {
        var run = try CaveRun.authored(seed: 42, width: 160, height: 128, cells: [:],
                                       playerPosition: CellPosition(x: 140, y: 6))
        try run.attachBoss(arena: BossArena(originX: 28, originY: 5, mirrored: false))
        XCTAssertGreaterThan(try idleUntilDeath(&run, limit: 240), 2)
        return run
    }

    /// The body is below the world on its first step, which ends the collapse.
    func testDeathByFallLimitReleasesOnce() throws {
        var run = try makeFallLimitRun()
        try assertReleasesOnce(&run, cause: .fellBelowLimit)
        XCTAssertTrue(run.isCollapseFinished)
        XCTAssertEqual(run.witchBody.collapseSteps, 1)
    }

    // MARK: - The first step

    /// Each joint moves as in her last living tick, plus gravity and the tip.
    func testTheFirstStepKeepsHerMotion() throws {
        for facing in [RagdollFacing.right, .left] {
            let direction = Int(facing.sign)
            var idling = try makeStandingRun(facing)
            assertFirstStepKeepsMotion(&idling, before: idling.witchBody.positions, "idle, \(facing)")

            var walking = try makeRun()
            for _ in 0..<20 { try walking.advance(horizontal: direction, jump: false) }
            var previous = walking.witchBody.positions
            try walking.advance(horizontal: direction, jump: false)
            XCTAssertEqual(walking.witchBody.position(of: .root).x - previous[0].x, Int32(direction * 256))
            let rootX = walking.witchBody.position(of: .root).x
            assertFirstStepKeepsMotion(&walking, before: previous, "walking, \(facing)")
            // The allowance equals the walking speed, so this is what shows that her x velocity is kept.
            XCTAssertGreaterThanOrEqual((walking.witchBody.position(of: .root).x - rootX) * Int32(direction), 128,
                                        "\(facing)")

            var falling = try makeRun(spawn: CellPosition(x: Self.spawn.x, y: 100))
            for _ in 0..<12 { try falling.advance(horizontal: direction, jump: false) }
            previous = falling.witchBody.positions
            try falling.advance(horizontal: direction, jump: false)
            XCTAssertLessThanOrEqual(falling.witchBody.position(of: .root).y - previous[0].y, -512)
            assertFirstStepKeepsMotion(&falling, before: previous, "falling, \(facing)")
        }
    }

    /// `previous` are the joints one tick before the ones `run` has now.
    private func assertFirstStepKeepsMotion(_ run: inout CaveRun, before previous: [FixedPoint], _ message: String,
                                            file: StaticString = #filePath, line: UInt = #line) {
        kill(&run, file: file, line: line)
        let start = run.witchBody.positions
        let lowest = WitchRig.drivenJoints.map { start[$0.rawValue].y }.min() ?? 0
        let facing = Int32(run.witchBody.facing.sign)

        run.advanceCollapse()

        run.witchBody.assertIsReleased(file: file, line: line)
        for joint in WitchRig.Joint.allCases {
            let index = joint.rawValue
            let isDriven = WitchRig.drivenJoints.contains(joint)
            let tip = isDriven ? -facing * WitchBody.collapseTipPerCell * (start[index].y - lowest) / 256 : 0
            let moved = run.witchBody.positions[index]
            let extraX = moved.x - start[index].x - (start[index].x - previous[index].x) - tip
            let extraY = moved.y - start[index].y - (start[index].y - previous[index].y) + 40
            XCTAssertLessThanOrEqual(abs(extraX), Self.solverAllowance, "\(message) \(joint) x", file: file, line: line)
            XCTAssertLessThanOrEqual(abs(extraY), Self.solverAllowance, "\(message) \(joint) y", file: file, line: line)
        }
    }

    // MARK: - Lying down

    func testAStandingWitchEndsLyingDown() throws {
        for facing in [RagdollFacing.right, .left] {
            var run = try makeStandingRun(facing)
            kill(&run)
            finish(&run)

            let body = run.witchBody
            let feet = min(body.position(of: .footNear).y, body.position(of: .footFar).y)
            XCTAssertLessThanOrEqual(abs(body.position(of: .head).y - feet), 3 * 256, "\(facing)")
            XCTAssertEqual((body.position(of: .head).x - body.position(of: .footNear).x).signum(),
                           -Int32(facing.sign), "\(facing), backwards")
            XCTAssertLessThan(body.collapseSteps, WitchBody.maximumCollapseSteps, "\(facing)")
            XCTAssertFalse(body.isBuried, "\(facing)")
            XCTAssertNil(body.lastError, "\(facing)")
        }
    }

    func testTheCollapseFinishesWithinTheLimit() throws {
        let grounds: [(name: String, top: (Int) -> Int)] = [
            ("floor", { _ in 9 }),
            ("walls", Self.shaft),
            ("ledge", Self.ledge),
            ("slope", Self.slope),
        ]
        for ground in grounds {
            for facing in [RagdollFacing.right, .left] {
                var run = try makeStandingRun(facing, groundTop: ground.top)
                kill(&run)
                finish(&run)
                XCTAssertGreaterThan(run.witchBody.collapseSteps, 1, "\(ground.name), \(facing)")
            }
        }

        // Nothing to land on: only the limit ends it.
        var falling = try CaveRun.authored(seed: 42, width: 64, height: 1024, cells: [:],
                                           playerPosition: CellPosition(x: 30, y: 1000))
        try idle(&falling, ticks: 5)
        kill(&falling)
        finish(&falling)
        XCTAssertEqual(falling.witchBody.collapseSteps, WitchBody.maximumCollapseSteps)
        XCTAssertGreaterThan(falling.witchBody.position(of: .root).y, 0)
    }

    // MARK: - Finishing

    func testFallLimitBuriedAndNoPoseFinishOnTheFirstStep() throws {
        // Below the world.
        var fallen = try makeFallLimitRun()
        XCTAssertEqual(fallen.causeOfDeath, .fellBelowLimit)
        fallen.witchBody.assertIsReadyToCollapse()
        fallen.advanceCollapse()
        fallen.witchBody.assertIsReleased()
        XCTAssertTrue(fallen.isCollapseFinished)
        XCTAssertFalse(fallen.witchBody.isBuried)
        XCTAssertLessThan(RagdollCollision.cell(fallen.witchBody.position(of: .root).y), fallen.world.extents.minY)

        // Buried from the waist up: the tip of the hat is trapped.
        var trapped = try makeStandingRun()
        kill(&trapped)
        bury(&trapped, fromRow: 4)
        trapped.advanceCollapse()
        trapped.witchBody.assertIsReleased()
        XCTAssertTrue(trapped.isCollapseFinished)
        XCTAssertTrue(trapped.witchBody.isBuried)

        // Buried whole: no open cell to release her from.
        var buried = try makeStandingRun()
        kill(&buried)
        bury(&buried, fromRow: 0)
        var joints = buried.witchBody.positions
        buried.advanceCollapse()
        XCTAssertTrue(buried.isCollapseFinished)
        XCTAssertEqual(buried.witchBody.collapseSteps, 1)
        XCTAssertNil(buried.witchBody.lastError)
        XCTAssertEqual(buried.witchBody.positions, joints)

        // Moved on the tick she died: a body that was only placed has no pose.
        var moved = try CaveRun.authored(seed: 1, width: 64, height: 64, cells: [:],
                                         playerPosition: CellPosition(x: 30, y: 0))
        moved.character = FixtureCharacter(position: CellPosition(x: 30, y: moved.fallLimit + 3),
                                           grounded: false, verticalVelocity: -12, verticalRemainder: 0)
        try idle(&moved)
        XCTAssertEqual(moved.causeOfDeath, .fellBelowLimit)
        XCTAssertFalse(moved.witchBody.hasPoseToRelease)
        XCTAssertEqual(moved.witchBody.collapseSteps, 0)
        joints = moved.witchBody.positions
        moved.advanceCollapse()
        XCTAssertTrue(moved.isCollapseFinished)
        XCTAssertEqual(moved.witchBody.collapseSteps, 1)
        XCTAssertNil(moved.witchBody.lastError)
        XCTAssertEqual(moved.witchBody.positions, joints)
    }

    /// Fills the cells around her from `fromRow` of her box up, after her death.
    private func bury(_ run: inout CaveRun, fromRow: Int) {
        for y in (Self.spawn.y + fromRow)...(Self.spawn.y + 18) {
            for x in (Self.spawn.x - 10)...(Self.spawn.x + 14) {
                run.simulation.set(.sanctuaryWall, at: CellPosition(x: x, y: y))
            }
        }
    }

    func testAFinishedCollapseMovesNothing() throws {
        var run = try makeStandingRun()
        XCTAssertFalse(run.isCollapseFinished)
        let living = run.witchBody
        run.advanceCollapse()
        XCTAssertEqual(run.witchBody, living, "nothing collapses while she lives")
        forceHatOff(&run)
        kill(&run)
        finish(&run)
        let body = run.witchBody

        for _ in 0..<30 {
            run.advanceCollapse()
            try run.advance(horizontal: 1, jump: true)
        }

        XCTAssertEqual(run.witchBody, body)
    }

    // MARK: - Collision

    /// Walls as close as her box on both sides.
    private static func shaft(_ x: Int) -> Int {
        (spawn.x..<(spawn.x + FixtureCharacter.width)).contains(x) ? 9 : 40
    }

    /// Ground that ends under her box, five cells above the next.
    private static func ledge(_ x: Int) -> Int { x <= spawn.x + 2 ? 9 : 4 }

    /// Ground that falls by a cell a column to her right.
    private static func slope(_ x: Int) -> Int { min(max(9 - (x - spawn.x), 3), 30) }

    func testNoJointEntersABlockedCell() throws {
        for (name, groundTop) in [("walls", Self.shaft), ("ledge", Self.ledge), ("slope", Self.slope)] {
            for facing in [RagdollFacing.right, .left] {
                var run = try makeStandingRun(facing, groundTop: groundTop)
                forceHatOff(&run)
                kill(&run)
                while !run.isCollapseFinished {
                    run.advanceCollapse()
                    for cell in run.witchBody.jointCells + run.witchBody.hat.jointCells {
                        XCTAssertFalse(isBlocked(cell, in: run),
                                       "\(name), \(facing), step \(run.witchBody.collapseSteps): \(cell)")
                    }
                }
                XCTAssertGreaterThan(run.witchBody.collapseSteps, 1, "\(name), \(facing)")
            }
        }
    }

    // MARK: - Hat and wand

    func testAFreeHatKeepsMovingAndIsNotWornAgain() throws {
        // Off for longer than a living witch waits for it.
        var waited = try makeStandingRun()
        forceHatOff(&waited)
        try idle(&waited, ticks: DetachedPiece.maximumTicksFree - 5)
        XCTAssertEqual(waited.witchBody.hat.ticksFree, DetachedPiece.maximumTicksFree - 5)
        var count = waited.witchBody.hat.discontinuityCount
        kill(&waited)
        finish(&waited)
        XCTAssertGreaterThan(waited.witchBody.hat.ticksFree, DetachedPiece.maximumTicksFree)
        XCTAssertFalse(waited.witchBody.isHatWorn)
        XCTAssertEqual(waited.witchBody.hat.discontinuityCount, count)

        // Between two walls the hat comes down on her.
        var met = try makeStandingRun(groundTop: Self.shaft)
        forceHatOff(&met)
        try idle(&met, ticks: 2)
        count = met.witchBody.hat.discontinuityCount
        kill(&met)
        let start = met.witchBody.hat.positions
        var touches = 0
        while !met.isCollapseFinished {
            let before = met.witchBody.hat
            met.advanceCollapse()
            XCTAssertEqual(met.witchBody.hat.ticksFree, before.ticksFree + 1)
            if met.witchBody.collapseSteps == 1 { XCTAssertNotEqual(met.witchBody.hat.positions, start) }
            if met.witchBody.hat.ticksFree >= DetachedPiece.minimumTicksFree,
               met.witchBody.hat.jointCells.contains(where: met.character.contains) { touches += 1 }
        }
        XCTAssertGreaterThan(touches, 0)
        XCTAssertFalse(met.witchBody.isHatWorn)
        XCTAssertEqual(met.witchBody.hat.discontinuityCount, count)
    }

    func testAWornHatStaysOn() throws {
        var run = try makeStandingRun()
        kill(&run)
        let hat = run.witchBody.hat
        while !run.isCollapseFinished {
            run.advanceCollapse()
            XCTAssertTrue(run.witchBody.isHatWorn)
            XCTAssertTrue(run.witchBody.isWandHeld)
        }
        XCTAssertEqual(run.witchBody.hat, hat)
    }

    /// A blast beside her takes the hat off only while she lives.
    func testABlastEventChangesNothing() throws {
        var run = try makeStandingRun()
        let position = run.character.position
        // A tick clears its own events, so this one is published by hand.
        run.simulation.explosionDamageEvents = [ExplosionDamageEvent(
            center: CellPosition(x: position.x - 3, y: position.y + 2), power: paintedBlastPower(radius: 3), radius: 3,
            tick: run.simulation.snapshot.tick)]
        var living = run
        living.stepWitchBody(before: living.character, after: living.character, horizontal: 0)
        XCTAssertFalse(living.witchBody.isHatWorn, "the event blows the hat off a living witch")
        kill(&run)
        let hat = run.witchBody.hat
        XCTAssertTrue(run.witchBody.isHatWorn)

        finish(&run)

        XCTAssertFalse(run.simulation.explosionDamageEvents.isEmpty)
        XCTAssertEqual(run.witchBody.hat, hat)
    }

    // MARK: - Allocation

    /// Nothing else holds the body, so the steps change it in place.
    func testACollapseStepAllocatesNothing() throws {
        let meter = try AllocationMeter()
        defer { meter.remove() }
        func makeDeadRun() throws -> CaveRun {
            var run = try makeStandingRun()
            forceHatOff(&run)
            kill(&run)
            return run
        }
        var warmUp = try makeDeadRun()
        while !warmUp.isCollapseFinished { warmUp.advanceCollapse() }

        var run = try makeDeadRun()
        let count = try meter.count { while !run.isCollapseFinished { run.advanceCollapse() } }

        XCTAssertEqual(count.callingThread, 0)
        XCTAssertGreaterThan(run.witchBody.collapseSteps, 1)
        XCTAssertFalse(run.witchBody.isHatWorn)
        XCTAssertEqual(run.witchBody, warmUp.witchBody)
    }
}

extension WitchBody {
    /// The cell of every joint, in joint order.
    var jointCells: [CellPosition] { positions.map(RagdollGeometry.cell) }

    /// After the tick she died on and before the first step of the collapse.
    func assertIsReadyToCollapse(file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertTrue(hasPoseToRelease, file: file, line: line)
        XCTAssertEqual(collapseSteps, 0, file: file, line: line)
        XCTAssertFalse(isCollapseFinished, file: file, line: line)
    }

    /// After the first step of the collapse.
    func assertIsReleased(file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertFalse(hasPoseToRelease, file: file, line: line)
        XCTAssertEqual(collapseSteps, 1, file: file, line: line)
        XCTAssertNil(lastError, file: file, line: line)
    }
}

extension DetachedPiece {
    /// The cell of every joint, in the joint order of its rig.
    var jointCells: [CellPosition] { positions.map(RagdollGeometry.cell) }
}
