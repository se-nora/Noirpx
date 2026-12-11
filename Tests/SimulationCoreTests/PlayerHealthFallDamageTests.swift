import XCTest
@testable import SimulationCore

/// Player hit-point pool, the single landing event, and the fall-damage curve.
final class PlayerHealthFallDamageTests: XCTestCase {

    // MARK: - Fixtures

    /// Builds a playable `CaveRun` over hand-placed solid cells (no creatures, no
    /// hazards), so fall geometry is exact. World metadata comes from a small
    /// generated cave; only the simulation is custom.
    private func run(solids: [CellPosition], character: FixtureCharacter) throws -> CaveRun {
        let seed: UInt64 = 42
        let generator = CaveWorldGenerator(seed: seed, width: 128, height: 64)
        let world = generator.generate()
        var simulation = Simulation(seed: seed)
        for position in solids {
            try simulation.enqueue(.init(tick: 1, position: position, material: .solid))
        }
        try simulation.advance()
        return CaveRun(
            seed: seed, size: CaveWorldSize(width: 128, height: 64),
            world: world, character: character,
            outcome: .playing, simulation: simulation, fallLimit: -1_000
        )
    }

    /// Floor whose top surface is y = -2 (standing y = -1), spanning x -30...30.
    private var floor: [CellPosition] {
        (-30...30).map { CellPosition(x: $0, y: -2) }
    }

    /// Advances until the character's landing event, returning the number of
    /// landing events seen (must be exactly one on the final tick).
    @discardableResult
    private func advanceUntilLanding(_ run: inout CaveRun, horizontal: Int = 0, heldJump: Bool = false,
                                     maxTicks: Int = 400) throws -> Int {
        for _ in 0..<maxTicks {
            try run.advance(horizontal: horizontal, jump: false, heldJump: heldJump)
            if run.character.landedThisTick { return 1 }
            if run.outcome != .playing { break }
        }
        XCTFail("no landing within \(maxTicks) ticks")
        return 0
    }

    // MARK: - Health pool

    func testNewRunStartsWithOneHundredHitPoints() throws {
        let run = try CaveRun(seed: 42, width: 128, height: 64)
        XCTAssertEqual(run.health, 100)
        XCTAssertEqual(run.maxHealth, 100)
        XCTAssertEqual(CaveRun.baseMaxHealth, 100)
    }

    func testHardcoreRunStartsWithOneHitPoint() throws {
        let run = try CaveRun(seed: 42, width: 128, height: 64, modifiers: .hardcore)
        XCTAssertEqual(run.health, 1)
        XCTAssertEqual(run.maxHealth, 100)
    }

    func testDamageUnitsConvertAtPlayerBoundary() throws {
        var run = try CaveRun(seed: 42, width: 128, height: 64)
        run.damagePlayer(units: 1, cause: .fire)
        XCTAssertEqual(run.health, 100 - CaveRun.playerHitPointsPerDamageUnit)
        XCTAssertEqual(run.health, 70)
        XCTAssertEqual(run.lastDamageCause, .fire)
        XCTAssertEqual(run.damageProtectionTimer, 30)
        XCTAssertEqual(run.outcome, .playing)
    }

    func testDamagePlayerClampsAtZeroAndRecordsDeath() throws {
        var run = try CaveRun(seed: 42, width: 128, height: 64)
        run.damagePlayer(units: 6, cause: .explosion)
        XCTAssertEqual(run.health, 0)
        XCTAssertEqual(run.outcome, .died)
        XCTAssertEqual(run.causeOfDeath, .explosion)
        XCTAssertEqual(run.lastDamageCause, .explosion)
    }

    func testDamagePlayerIgnoresNonPositiveDamage() throws {
        var run = try CaveRun(seed: 42, width: 128, height: 64)
        run.damagePlayer(hitPoints: 0, cause: .fallDamage)
        run.damagePlayer(hitPoints: -5, cause: .fallDamage)
        XCTAssertEqual(run.health, 100)
        XCTAssertNil(run.lastDamageCause)
        XCTAssertEqual(run.damageProtectionTimer, 0)
    }

    func testDisplayHealthRoundsUp() {
        let table = [0: 0, 1: 1, 1000: 1, 1001: 2]
        for (thousandths, shown) in table {
            XCTAssertEqual(CaveRun.displayHealth(thousandths: thousandths), shown, "\(thousandths) thousandths")
        }
    }

    // MARK: - Max-health perk

    func testMaxHealthPerkAddsOneDamageUnitAndHealsItOnce() throws {
        var run = try CaveRun(seed: 42, width: 128, height: 64)
        run.testSetHealth(50)
        XCTAssertTrue(run.selectPerk(.maxHealth))
        XCTAssertEqual(run.perkMaxHealthBonus, 30)
        XCTAssertEqual(run.maxHealth + run.perkMaxHealthBonus, 130)
        XCTAssertEqual(run.health, 80, "selection heals +30")
        // Reapply is idempotent and does not heal again.
        run.reapplyActivePerks()
        XCTAssertEqual(run.health, 80)
    }

    func testMaxHealthPerkHealIsCappedAtNewMax() throws {
        var run = try CaveRun(seed: 42, width: 128, height: 64)
        XCTAssertTrue(run.selectPerk(.maxHealth))
        XCTAssertEqual(run.health, 130, "full health + 30 = new max 130")

        var hurt = try CaveRun(seed: 42, width: 128, height: 64)
        hurt.testSetHealth(99)
        XCTAssertTrue(hurt.selectPerk(.maxHealth))
        XCTAssertEqual(hurt.health, 129)
        XCTAssertEqual(CaveRun.maxHealthCeiling, 130)
    }

    // MARK: - Fall curve

    func testFallDamageCurveTable() {
        let table = [-3: 0, 0: 0, 24: 0, 28: 0, 29: 1, 74: 10, 200: 35, 201: 36, 253: 98, 254: 100]
        for (cells, hitPoints) in table {
            XCTAssertEqual(CaveRun.fallDamage(fallDistanceCells: cells), hitPoints, "\(cells) cells")
        }
    }

    // MARK: - Integration through CaveRun.advance

    func testFlatJumpOnFlatGroundDoesNoDamage() throws {
        var run = try run(solids: floor, character: FixtureCharacter(position: CellPosition(x: 0, y: -1)))
        try run.advance(horizontal: 0, jump: false) // settle: first tick lands at distance 0
        XCTAssertTrue(run.character.grounded)
        XCTAssertEqual(run.character.lastLandingFallDistance, 0)

        try run.advance(horizontal: 0, jump: true)
        XCTAssertFalse(run.character.grounded)
        try advanceUntilLanding(&run)
        XCTAssertEqual(run.character.position.y, -1)
        // A flat jump rises 19 cells (sum(12...1) / 4 = 19.5); the first 2 cells of
        // the way down are no faster than the safe landing speed.
        XCTAssertEqual(run.character.lastLandingFallDistance, 17)
        XCTAssertEqual(run.health, 100)
        XCTAssertNil(run.lastDamageCause)
    }

    func testFreeFallFromHighLedgeDealsCurveDamage() throws {
        // Regression: a fall that started airborne used to measure 0 cells.
        var run = try run(solids: floor, character: FixtureCharacter(position: CellPosition(x: 0, y: 60)))
        try advanceUntilLanding(&run)
        XCTAssertEqual(run.character.position.y, -1)
        XCTAssertEqual(run.character.lastLandingFallDistance, 59, "61 cells, 2 of them at safe speed")
        let expected = CaveRun.fallDamage(fallDistanceCells: 59)
        XCTAssertEqual(expected, 7)
        XCTAssertEqual(run.health, 100 - expected)
        XCTAssertEqual(run.lastDamageCause, .fallDamage)
        XCTAssertEqual(run.outcome, .playing)
    }

    func testSaveRestoreMidFallKeepsFallOrigin() throws {
        // A run saved while descending must charge the whole fall after restore,
        // identical to the uninterrupted run (no savescum through the fall origin).
        var run = try run(solids: floor, character: FixtureCharacter(position: CellPosition(x: 0, y: 60)))
        run.wands = try CaveRun(seed: 42, width: 128, height: 64).wands // restore requires a wand
        for _ in 0..<20 { try run.advance(horizontal: 0, jump: false) }
        XCTAssertFalse(run.character.grounded)
        XCTAssertEqual(run.character.fallStartY, 58)
        XCTAssertLessThan(run.character.position.y, 58)

        let codec = SaveCodec()
        var restored = try CaveRun.restore(from: try codec.decodeRun(try codec.encodeRun(run)))
        XCTAssertEqual(restored.character.fallStartY, 58)

        try advanceUntilLanding(&restored)
        XCTAssertEqual(restored.character.lastLandingFallDistance, 59)
        XCTAssertEqual(restored.health, 100 - CaveRun.fallDamage(fallDistanceCells: 59))
    }

    func testWalkingOffHighLedgeDealsCurveDamage() throws {
        // Platform top y = 59 (standing y = 60) over x -30...-1; floor below.
        let platform = (-30...(-1)).map { CellPosition(x: $0, y: 59) }
        let character = FixtureCharacter(position: CellPosition(x: -6, y: 60), grounded: true,
                                         verticalVelocity: 0, verticalRemainder: 0)
        var run = try run(solids: floor + platform, character: character)
        // Walk right until airborne (takeoff recorded at the platform height).
        while run.character.grounded {
            try run.advance(horizontal: 1, jump: false)
        }
        XCTAssertEqual(run.character.fallStartY, 60)
        try advanceUntilLanding(&run)
        XCTAssertEqual(run.character.lastLandingFallDistance, 59)
        XCTAssertEqual(run.health, 100 - CaveRun.fallDamage(fallDistanceCells: 59))
    }

    func testLevitationResetsFallApexSoOnlyFinalDropCounts() throws {
        // Fall about 50 cells, levitate (resets the fall start), release, land.
        var run = try run(solids: floor, character: FixtureCharacter(position: CellPosition(x: 0, y: 90)))
        while run.character.position.y > 40 {
            try run.advance(horizontal: 0, jump: false)
        }
        // Hold jump: decelerate, then climb at the levitation cap for a while.
        var climbTicks = 0
        while climbTicks < 8 {
            try run.advance(horizontal: 0, jump: false, heldJump: true)
            XCTAssertFalse(run.character.landedThisTick)
            if run.character.verticalVelocity == FixtureCharacter.levitationClimbCap { climbTicks += 1 }
        }
        let releaseY = try XCTUnwrap(run.character.fallStartY)
        XCTAssertEqual(releaseY, run.character.position.y, "fall start follows the levitating character")
        XCTAssertLessThan(releaseY, 50, "fall start is reset far below the y=90 takeoff")

        // Release and drop to the floor.
        try advanceUntilLanding(&run)
        XCTAssertEqual(run.character.position.y, -1)
        // After release the body coasts up 4 cells, then falls 2 cells no faster
        // than the safe speed (>= -4), which still resets the fall start.
        let finalDrop = releaseY - run.character.position.y + 2
        XCTAssertEqual(run.character.lastLandingFallDistance, finalDrop)
        XCTAssertEqual(run.health, 100 - CaveRun.fallDamage(fallDistanceCells: finalDrop))
        XCTAssertEqual(run.outcome, .playing)
    }

    // MARK: - Braking

    func testBrakingToSafeSpeedResetsTheAccumulatedFall() throws {
        var run = try run(solids: floor, character: FixtureCharacter(position: CellPosition(x: 0, y: 300)))
        while run.character.position.y > 33 {
            try run.advance(horizontal: 0, jump: false)
        }
        XCTAssertEqual(run.character.verticalVelocity, -12)
        // Brake only until the safe speed is reached, then let go.
        while run.character.verticalVelocity < -FixtureCharacter.safeLandingSpeed {
            try run.advance(horizontal: 0, jump: false, heldJump: true)
            XCTAssertFalse(run.character.landedThisTick)
        }
        XCTAssertEqual(run.character.fallStartY, run.character.position.y)
        let remaining = run.character.position.y - (-1)
        XCTAssertLessThan(remaining, CaveRun.safeFallCells + 8)
        try advanceUntilLanding(&run)
        XCTAssertLessThanOrEqual(run.character.lastLandingFallDistance, remaining)
        XCTAssertEqual(run.health, 100, "a braked 300-cell fall costs nothing")
    }

    func testBrakeThatStaysTooFastDoesNotResetTheFall() throws {
        var run = try run(solids: floor, character: FixtureCharacter(position: CellPosition(x: 0, y: 150)))
        while run.character.position.y > 80 {
            try run.advance(horizontal: 0, jump: false)
        }
        for _ in 0..<3 { try run.advance(horizontal: 0, jump: false, heldJump: true) }
        XCTAssertLessThan(run.character.verticalVelocity, -FixtureCharacter.safeLandingSpeed)
        XCTAssertEqual(run.character.fallStartY, 148)
        try advanceUntilLanding(&run)
        XCTAssertEqual(run.character.lastLandingFallDistance, 149)
        XCTAssertEqual(run.health, 100 - CaveRun.fallDamage(fallDistanceCells: 149))
    }

    func testVeryHighFallKills() throws {
        var run = try run(solids: floor, character: FixtureCharacter(position: CellPosition(x: 0, y: 260)))
        try advanceUntilLanding(&run)
        XCTAssertEqual(run.health, 0)
        XCTAssertEqual(run.outcome, .died)
        XCTAssertEqual(run.causeOfDeath, .fallDamage)
    }

    func testSidewaysMoveOntoLedgeIsOneLandingMeasuredFromApex() throws {
        // Walk off a high platform (takeoff y = 100), fall beside a rock ledge,
        // levitate up its wall while holding right until above the ledge top, then
        // sink at a safe speed to its standing height and step sideways onto it.
        // The landing happens on the horizontal move (standing at the start of
        // the tick while the stored `grounded` is false).
        let platform = (-30...(-1)).map { CellPosition(x: $0, y: 99) }
        let ledgeTop = 40
        var ledge: [CellPosition] = []
        for x in 8...20 {
            for y in -1...ledgeTop { ledge.append(CellPosition(x: x, y: y)) }
        }
        let character = FixtureCharacter(position: CellPosition(x: -5, y: 100), grounded: true,
                                         verticalVelocity: 0, verticalRemainder: 0)
        var run = try run(solids: floor + platform + ledge, character: character)

        while run.character.grounded {
            try run.advance(horizontal: 1, jump: false)
        }
        XCTAssertEqual(run.character.fallStartY, 100, "takeoff recorded")
        // Free fall to below the ledge top so the wall blocks the sideways move.
        while run.character.position.y > ledgeTop - 2 {
            try run.advance(horizontal: 0, jump: false)
            XCTAssertFalse(run.character.landedThisTick)
        }

        var landings = 0
        var landingTick: (wasGrounded: Bool, startY: Int, startX: Int)? = nil
        var climbedPastTop = false
        for _ in 0..<400 {
            let before = run.character
            if before.position.y > ledgeTop + 1 { climbedPastTop = true }
            let horizontal: Int
            let heldJump: Bool
            if !climbedPastTop {
                horizontal = before.position.y <= ledgeTop ? 1 : 0
                heldJump = true
            } else if before.position.y == ledgeTop + 1 && before.verticalVelocity <= 0 {
                horizontal = 1
                heldJump = false
            } else {
                horizontal = 0
                heldJump = before.verticalVelocity <= -3
            }
            try run.advance(horizontal: horizontal, jump: false, heldJump: heldJump)
            if run.character.landedThisTick {
                landings += 1
                landingTick = (before.grounded, before.position.y, before.position.x)
                break
            }
        }
        XCTAssertEqual(landings, 1)
        let landing = try XCTUnwrap(landingTick)
        XCTAssertFalse(landing.wasGrounded, "stored grounded was false")
        XCTAssertEqual(landing.startY, ledgeTop + 1, "already at standing height: sideways landing")
        XCTAssertEqual(run.character.position, CellPosition(x: landing.startX + 1, y: ledgeTop + 1))
        XCTAssertTrue(run.character.grounded)
        XCTAssertEqual(run.character.lastLandingFallDistance, 0, "apex is the hover height, not the takeoff")
        XCTAssertNil(run.character.fallStartY)
        XCTAssertEqual(run.health, 100, "no takeoff-height damage")
        XCTAssertNil(run.lastDamageCause)
        XCTAssertEqual(run.outcome, .playing)

        // The following tick is not another landing.
        try run.advance(horizontal: 0, jump: false)
        XCTAssertFalse(run.character.landedThisTick)
    }

    func testLandingDuringProtectionDoesNoFallDamage() throws {
        var run = try run(solids: floor, character: FixtureCharacter(position: CellPosition(x: 0, y: 60)))
        // Start a protection window that outlasts the fall's last tick.
        var probe = run
        try advanceUntilLanding(&probe)
        let ticksToLand = Int(probe.currentTick - run.currentTick)
        XCTAssertLessThan(ticksToLand, 30)
        run.damagePlayer(units: 1, cause: .contact)
        try advanceUntilLanding(&run)
        XCTAssertEqual(run.health, 70, "only the contact hit; the landing was protected")
        XCTAssertEqual(run.lastDamageCause, .contact)
    }
}
