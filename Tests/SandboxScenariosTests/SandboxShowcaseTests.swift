@testable import SandboxScenarios
import SimulationCore
import XCTest

/// Each catalog scenario's advertised interaction happens inside its time box,
/// and the player stays alive (a dead player would freeze the world), with full
/// health unless the scenario is about damage.
final class SandboxShowcaseTests: XCTestCase {
    private func materialCounts(_ snapshot: SimulationSnapshot) -> [Material: Int] {
        var counts: [Material: Int] = [:]
        for chunk in snapshot.fullChunks {
            for material in chunk.cells where material != .empty {
                counts[material, default: 0] += 1
            }
        }
        return counts
    }

    private func cells(x: ClosedRange<Int>, y: ClosedRange<Int>) -> [CellPosition] {
        y.flatMap { cellY in x.map { CellPosition(x: $0, y: cellY) } }
    }

    private func assertPlayerUnharmed(_ runner: SandboxRunner, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertEqual(runner.run.outcome, .playing, "tick \(runner.tick)", file: file, line: line)
        XCTAssertEqual(runner.run.health, runner.run.maxHealth, "tick \(runner.tick)", file: file, line: line)
    }

    // MARK: - lava-meets-water

    func testLavaMeetsWaterMakesSteamAndStone() throws {
        var runner = try SandboxRunner(scenario: .lavaMeetsWater)
        let basin = cells(x: 44...83, y: 11...22)
        let snapshot = runner.run.simulation.snapshot
        XCTAssertTrue(try basin.allSatisfy { try snapshot.material(at: $0) == .water }, "basin starts all water")
        let initialWater = materialCounts(snapshot)[.water, default: 0]
        XCTAssertEqual(initialWater, basin.count)

        var sawSteam = false
        var sawWaterLoss = false
        while !runner.isFinished {
            try runner.step()
            let counts = materialCounts(runner.run.simulation.snapshot)
            sawSteam = sawSteam || counts[.steam, default: 0] > 0
            sawWaterLoss = sawWaterLoss || counts[.water, default: 0] < initialWater
            assertPlayerUnharmed(runner)
        }
        XCTAssertTrue(sawSteam, "water boiled into steam")
        XCTAssertTrue(sawWaterLoss, "water was consumed")
        let final = runner.run.simulation.snapshot
        // Lava no longer cools into stone on its own: it hardens only against
        // the water, as a crust on the basin surface (row 23), measured whole.
        let crust = cells(x: 44...83, y: 23...23)
        XCTAssertTrue(try crust.allSatisfy { try final.material(at: $0) == .solid }, "lava hardened to a stone crust over the basin")
        XCTAssertTrue(try cells(x: 44...83, y: 24...25).contains { try final.material(at: $0) == .lava }, "unquenched lava stays molten above the crust")
    }

    // MARK: - braked-fall

    func testBrakedFallHurtsOnceAndLandsTheSecondDropUnharmed() throws {
        var runner = try SandboxRunner(scenario: .brakedFall)
        var landings: [(tick: Int, y: Int, health: Int)] = []
        while !runner.isFinished {
            try runner.step()
            if runner.run.character.landedThisTick {
                landings.append((runner.tick, runner.run.character.position.y, runner.run.health))
            }
        }
        XCTAssertEqual(landings.map(\.y), [65, 11], "ledge, then floor")
        XCTAssertEqual(landings.map(\.health), [92, 92], "only the unbraked fall hurts")
        XCTAssertEqual(runner.run.outcome, .playing)
        // Without braking the second drop would have hurt as well.
        XCTAssertGreaterThan(65 - 11 - 2, 24, "beyond the safe fall distance")
    }

    // MARK: - lava-through-fire

    func testLavaPoursThroughTheBurningFireColumn() throws {
        var runner = try SandboxRunner(scenario: .lavaThroughFire)
        let scenario = SandboxScenario.lavaThroughFire
        let world = cells(x: 0...127, y: 0...71)
        let initialSolid = materialCounts(runner.run.simulation.snapshot)[.solid, default: 0]
        let start = runner.run.simulation.snapshot
        var previousFire = Set(try world.filter { try start.material(at: $0) == .fire })
        var firstDisplacedFire: Int?
        let lastPaintTick = scenario.inputs.map(\.tick).max() ?? 0
        var allLavaInBasin: Int?

        while !runner.isFinished {
            try runner.step()
            let snapshot = runner.run.simulation.snapshot
            var fire: Set<CellPosition> = []
            var lavaAboveBasin = false
            for cell in world {
                switch try snapshot.material(at: cell) {
                case .fire:
                    fire.insert(cell)
                case .lava:
                    if firstDisplacedFire == nil, previousFire.contains(cell) { firstDisplacedFire = runner.tick }
                    if cell.y >= 23 { lavaAboveBasin = true }
                default:
                    break
                }
            }
            if allLavaInBasin == nil, runner.tick > lastPaintTick, !lavaAboveBasin { allLavaInBasin = runner.tick }
            previousFire = fire
            assertPlayerUnharmed(runner)
        }

        // Measured: lava displaces a fire cell at tick 3 and has all reached
        // the basin (no lava at y >= 23) at tick 108; the time box adds 30.
        XCTAssertLessThanOrEqual(try XCTUnwrap(firstDisplacedFire), 3, "lava moved into a cell that was burning")
        XCTAssertLessThanOrEqual(try XCTUnwrap(allLavaInBasin), scenario.durationTicks - 30, "all lava reached the basin with 30 ticks to spare")

        let final = runner.run.simulation.snapshot
        let basin = Set(cells(x: 44...83, y: 11...22))
        let lava = try world.filter { try final.material(at: $0) == .lava }
        XCTAssertGreaterThan(lava.count, 0, "lava still molten at the end")
        let heatFloor = UInt16(30000 - scenario.durationTicks / 4 - 1)
        for cell in lava {
            XCTAssertTrue(basin.contains(cell), "lava at \(cell) outside the basin")
            XCTAssertGreaterThanOrEqual(try final.thermalState(at: cell).heat, heatFloor, "lava at \(cell) cooled")
        }
        XCTAssertEqual(materialCounts(final)[.solid, default: 0], initialSolid, "no lava hardened")
    }

    // MARK: - firebolt-oil-pool

    func testFireboltsIgniteTheOilPool() throws {
        var runner = try SandboxRunner(scenario: .fireboltOilPool)
        let oilCells = cells(x: 73...114, y: 11...16)
        let nearOil = cells(x: 73...89, y: 11...20)
        let platform = cells(x: 1...18, y: 11...40)
        let initialOil = materialCounts(runner.run.simulation.snapshot)[.oil, default: 0]
        XCTAssertEqual(initialOil, oilCells.count)

        var lastSeen: [UInt64: (tick: Int, cell: CellPosition)] = [:]
        var nearBurningByTick: [Int: Bool] = [:]
        while !runner.isFinished {
            try runner.step()
            let snapshot = runner.run.simulation.snapshot
            for projectile in snapshot.projectiles {
                XCTAssertEqual(projectile.blueprintId, "firebolt")
                lastSeen[projectile.id] = (runner.tick, projectile.cell)
            }
            nearBurningByTick[runner.tick] = try nearOil.contains {
                try snapshot.material(at: $0) == .oil && snapshot.thermalState(at: $0).isBurning
            }
            assertPlayerUnharmed(runner)
        }

        XCTAssertEqual(lastSeen.keys.sorted(), [1, 2], "exactly two firebolts")
        let far = try XCTUnwrap(lastSeen[1])
        let near = try XCTUnwrap(lastSeen[2])
        XCTAssertGreaterThanOrEqual(far.cell.x, 98, "far bolt reaches the far end of the pool")
        XCTAssertGreaterThanOrEqual(near.cell.x, 78, "near bolt reaches the near end of the pool")
        // The near end is not burning before the near bolt lands (the far
        // fire front has not reached it), and it is burning within 4 ticks of
        // the bolt's last observed tick (measured: last seen at 113, impact
        // at 114, oil burning from 117).
        XCTAssertEqual(nearBurningByTick[near.tick - 1], false, "near end already burning before the near bolt landed")
        XCTAssertTrue((near.tick...near.tick + 4).contains { nearBurningByTick[$0] == true },
                      "near bolt ignites the near end")

        let final = runner.run.simulation.snapshot
        XCTAssertTrue(try platform.allSatisfy { try final.material(at: $0) == .solid }, "platform intact")
        let finalOil = materialCounts(final)[.oil, default: 0]
        XCTAssertLessThanOrEqual(finalOil * 2, initialOil, "at least half of the oil burned (\(finalOil) of \(initialOil) left)")
    }

    // MARK: - creatures-lava-trench

    func testCreaturesChaseHaltAtTheTrenchesAndBurn() throws {
        var runner = try SandboxRunner(scenario: .creaturesLavaTrench)
        let scuttlerId = try XCTUnwrap(runner.run.creatures.first { $0.kind == .scuttler }?.id)
        let crawlerId = try XCTUnwrap(runner.run.creatures.first { $0.kind == .crawler }?.id)
        let scuttlerStartX = try XCTUnwrap(runner.run.creature(id: scuttlerId)).position.x
        let crawlerStartX = try XCTUnwrap(runner.run.creature(id: crawlerId)).position.x
        var previousX: [UInt64: Int] = [scuttlerId: scuttlerStartX, crawlerId: crawlerStartX]
        var deathTick: [UInt64: Int] = [:]
        let hazards: Set<Material> = [.fire, .lava, .gold]

        while !runner.isFinished {
            try runner.step()
            let tick = runner.tick
            for id in [scuttlerId, crawlerId] {
                let creature = try XCTUnwrap(runner.run.creature(id: id))
                if creature.alive {
                    XCTAssertNotEqual(creature.state, .idle, "creature \(id) idle at tick \(tick)")
                    XCTAssertNotEqual(creature.state, .wander, "creature \(id) wandering at tick \(tick)")
                    if tick >= 5 { XCTAssertEqual(creature.state, .chase, "creature \(id) at tick \(tick)") }
                } else if deathTick[id] == nil {
                    deathTick[id] = tick
                }
                let x = creature.position.x
                if id == scuttlerId {
                    XCTAssertGreaterThanOrEqual(x, previousX[id]!, "scuttler moved away at tick \(tick)")
                } else {
                    XCTAssertLessThanOrEqual(x, previousX[id]!, "crawler moved away at tick \(tick)")
                }
                previousX[id] = x
            }
            assertPlayerUnharmed(runner)
            let snapshot = runner.run.simulation.snapshot
            for cell in runner.run.character.bodyCells {
                XCTAssertFalse(hazards.contains(try snapshot.material(at: cell)), "\(cell) at tick \(tick)")
            }
        }

        let scuttler = try XCTUnwrap(runner.run.creature(id: scuttlerId))
        let crawler = try XCTUnwrap(runner.run.creature(id: crawlerId))
        for creature in [scuttler, crawler] {
            XCTAssertFalse(creature.alive, "\(creature.kind) died")
            XCTAssertEqual(creature.health, 0)
            XCTAssertEqual(creature.lastDamageSource, .material, "\(creature.kind) died to the trench's fire")
        }
        XCTAssertEqual(scuttler.position.x, 46, "scuttler halts at the left trench edge")
        XCTAssertEqual(crawler.position.x, 78, "crawler halts at the right trench edge")
        XCTAssertGreaterThanOrEqual(scuttler.position.x - scuttlerStartX, 10)
        XCTAssertGreaterThanOrEqual(crawlerStartX - crawler.position.x, 8)
        XCTAssertEqual(runner.run.runKills, 2)
        let lastDeath = try XCTUnwrap(deathTick.values.max())
        XCTAssertLessThanOrEqual(lastDeath, SandboxScenario.creaturesLavaTrench.durationTicks - 30,
                                 "time box leaves about half a second after the last death")
    }

    // MARK: - creature-palette-lineup

    func testCreaturePaletteLineupKeepsAllSixSpeciesAliveBesideLava() throws {
        let scenario = SandboxScenario.creaturePaletteLineup
        var runner = try SandboxRunner(scenario: scenario)
        let kinds = runner.run.creatures.map(\.kind)
        XCTAssertEqual(Set(kinds).count, 6, "six distinct species")
        XCTAssertTrue(kinds.contains(.emberwing))
        let snapshot0 = runner.run.simulation.snapshot
        XCTAssertGreaterThan(materialCounts(snapshot0)[.lava] ?? 0, 0, "lava accent is present")

        while !runner.isFinished {
            try runner.step()
            assertPlayerUnharmed(runner)
            XCTAssertEqual(runner.run.creatures.filter(\.alive).count, 6, "all six alive at tick \(runner.tick)")
        }
        XCTAssertEqual(runner.run.runKills, 0)
        XCTAssertGreaterThan(materialCounts(runner.run.simulation.snapshot)[.lava] ?? 0, 0, "lava still present")
    }

    // MARK: - explosion-flash

    func testExplosionFlashBurstFadesWithinTimeBox() throws {
        let scenario = SandboxScenario.explosionFlash
        var runner = try SandboxRunner(scenario: scenario)
        // Ticks are time-box ticks (`runner.tick` after each step): the run's
        // simulation starts one tick ahead, and flash ages are differences of
        // simulation ticks, so the offset cancels.
        var presentTicks: [Int] = []
        var creationTicks: [Int] = []
        var ageByTick: [Int: UInt64] = [:]

        while !runner.isFinished {
            try runner.step()
            assertPlayerUnharmed(runner)
            let snapshot = runner.run.simulation.snapshot
            guard !snapshot.blastFlash.cells.isEmpty else { continue }
            presentTicks.append(runner.tick)
            ageByTick[runner.tick] = snapshot.tick - snapshot.blastFlash.tick
            if snapshot.blastFlash.tick == snapshot.tick { creationTicks.append(runner.tick) }
        }

        let firstPresent = try XCTUnwrap(presentTicks.first, "a blast flash appeared")
        let lastPresent = try XCTUnwrap(presentTicks.last)
        XCTAssertEqual(presentTicks, Array(firstPresent...lastPresent), "the flash shows over one contiguous interval")
        let firstCreation = try XCTUnwrap(creationTicks.first)
        let lastCreation = try XCTUnwrap(creationTicks.last)
        // Measured: the fire painted at tick 8 ignites the strip in that same
        // advance, so the first flash is created at tick 9.
        XCTAssertLessThanOrEqual(firstCreation, 10, "the strip ignites right after the fire is painted")
        // Measured: all eight cells blast in that one tick, so the last
        // creation is also tick 9 (0 ticks after the first).
        XCTAssertEqual(lastCreation - firstCreation, 0, "the burst lasts as measured")
        let lifetime = Int(BlastFlash.maxLifetimeTicks)
        for tick in lastCreation...lastCreation + lifetime - 1 {
            XCTAssertEqual(ageByTick[tick], UInt64(tick - lastCreation), "flash fades from the last creation at tick \(tick)")
        }

        let final = runner.run.simulation.snapshot
        XCTAssertTrue(final.blastFlash.cells.isEmpty, "the flash is gone at the end of the time box")
        XCTAssertEqual(lastPresent, runner.tick - 1, "the flash showed on the step before the end")
        XCTAssertEqual(scenario.durationTicks, lastCreation + lifetime, "the time box ends on the first flash-free tick")
        XCTAssertNil(materialCounts(final)[.gunpowder], "the whole strip exploded")
    }

    // MARK: - explosion-blast-shape

    func testExplosionBlastShapeCratersRoundAndShadowsBehindWallWithinTimeBox() throws {
        let scenario = SandboxScenario.explosionBlastShape
        var runner = try SandboxRunner(scenario: scenario)
        // (31,11) is a charge of the first wave; `shadowed` and `destroyed` are
        // both three cells from it, one behind the wall and one in the open.
        let shadowed = CellPosition(x: 34, y: 11)
        let destroyed = CellPosition(x: 31, y: 14)
        // Both two cells from the nearest charge column (x = 32 and x = 28),
        // one behind the wall and one in the open.
        let shadowedBesidePocket = CellPosition(x: 34, y: 12)
        let openBesidePocket = CellPosition(x: 26, y: 12)
        let crumbled = CellPosition(x: 29, y: 7)
        // Rock outside every charge's disk.
        let cornerRock = CellPosition(x: 26, y: 15)
        let behindWall = cells(x: 34...44, y: 4...15)
        let wall = cells(x: 33...33, y: 0...23)
        let pocket = cells(x: 29...31, y: 9...9) + cells(x: 28...32, y: 10...12) + cells(x: 29...31, y: 13...13)
        func assertShadowSideWhole(_ snapshot: SimulationSnapshot) throws {
            XCTAssertEqual(try snapshot.material(at: shadowed), .solid, "tick \(runner.tick)")
            XCTAssertEqual(try behindWall.map { try snapshot.material(at: $0) },
                           Array(repeating: .solid, count: behindWall.count), "tick \(runner.tick)")
            XCTAssertEqual(try wall.map { try snapshot.material(at: $0) },
                           Array(repeating: .sanctuaryWall, count: wall.count), "tick \(runner.tick)")
        }
        var creationTicks: [Int] = []
        var flashed: Set<CellPosition> = []

        try assertShadowSideWhole(runner.run.simulation.snapshot)
        assertPlayerUnharmed(runner)
        while !runner.isFinished {
            try runner.step()
            assertPlayerUnharmed(runner)
            let snapshot = runner.run.simulation.snapshot
            try assertShadowSideWhole(snapshot)
            // The flash expiry writes an empty flash stamped with the current tick.
            guard snapshot.blastFlash.tick == snapshot.tick, !snapshot.blastFlash.cells.isEmpty else {
                if creationTicks.isEmpty {
                    XCTAssertEqual(try pocket.map { try snapshot.material(at: $0) },
                                   Array(repeating: .gunpowder, count: pocket.count), "the charge rests until lit")
                }
                continue
            }
            creationTicks.append(runner.tick)
            flashed.formUnion(snapshot.blastFlash.cells)
        }

        let final = runner.run.simulation.snapshot
        XCTAssertTrue(flashed.contains(destroyed), "the open cell is destroyed, not only crumbled")
        XCTAssertEqual(try final.material(at: destroyed), .empty)
        XCTAssertFalse(flashed.contains(crumbled))
        XCTAssertEqual(try final.material(at: crumbled), .sand, "rock at the crater floor ends as sand")
        XCTAssertEqual(try final.material(at: openBesidePocket), .empty, "open rock beside the pocket changes")
        XCTAssertEqual(try final.material(at: shadowedBesidePocket), .solid, "the wall shields its mirror cell")
        XCTAssertEqual(try final.material(at: cornerRock), .solid, "rock off the crater's corner stays whole")
        XCTAssertNil(materialCounts(final)[.gunpowder], "the whole pocket exploded")
        // Measured: the fire painted at tick 8 sets off the cells around it on
        // tick 9, and the fire they leave sets off the rest on tick 10.
        XCTAssertEqual(creationTicks, [9, 10])
        let lastCreation = try XCTUnwrap(creationTicks.last)
        XCTAssertEqual(scenario.durationTicks, lastCreation + Int(BlastFlash.maxLifetimeTicks),
                       "the time box ends on the first flash-free tick")
        XCTAssertTrue(final.blastFlash.cells.isEmpty, "the flash is gone at the end of the time box")
    }

    // MARK: - level-transition-showcase

    func testLevelTransitionShowcaseErasesFallsAndLatchesInTheBand() throws {
        let scenario = SandboxScenario.levelTransitionShowcase
        var runner = try SandboxRunner(scenario: scenario)
        let shelfTop = 48
        let shelfUnderBody = cells(x: 62...66, y: 40...47)
        let basin = cells(x: 87...126, y: 1...56)
        func water(_ snapshot: SimulationSnapshot) throws -> Set<CellPosition> {
            Set(try basin.filter { try snapshot.material(at: $0) == .water })
        }
        var eraseTick: Int?
        var fallTick: Int?
        var latchTick: Int?
        var frozenSnapshot: SimulationSnapshot?
        var waterBeforeStep = try water(runner.run.simulation.snapshot)
        var waterMovedOnLatchTick = false

        while !runner.isFinished {
            try runner.step()
            assertPlayerUnharmed(runner)
            let run = runner.run
            let snapshot = run.simulation.snapshot
            if eraseTick == nil, try shelfUnderBody.allSatisfy({ try snapshot.material(at: $0) == .empty }) {
                eraseTick = runner.tick
            }
            if fallTick == nil, run.character.position.y < shelfTop {
                fallTick = runner.tick
            }
            guard run.isLevelComplete else {
                waterBeforeStep = try water(snapshot)
                continue
            }
            if let frozen = frozenSnapshot {
                XCTAssertEqual(snapshot.tick, frozen.tick, "the world stays frozen after the latch, tick \(runner.tick)")
                XCTAssertEqual(snapshot.digest, frozen.digest, "the world stays frozen after the latch, tick \(runner.tick)")
            } else {
                latchTick = runner.tick
                frozenSnapshot = snapshot
                XCTAssertLessThanOrEqual(run.cellsToExitBand, 0, "the body is in the exit band")
                waterMovedOnLatchTick = try water(snapshot) != waterBeforeStep
            }
        }

        let erase = try XCTUnwrap(eraseTick, "the shelf under the body was erased")
        let fall = try XCTUnwrap(fallTick, "the body fell below the shelf top")
        let latch = try XCTUnwrap(latchTick, "the level completed within the time box")
        XCTAssertLessThan(erase, fall, "the body falls only after the erase")
        XCTAssertLessThan(fall, latch, "completion latches only after the fall")
        // Measured: erase at tick 11, fall at tick 13, latch at tick 31.
        XCTAssertTrue(waterMovedOnLatchTick, "the water is still moving when the world freezes")
        XCTAssertEqual(scenario.durationTicks, latch + 10,
                       "the time box shows 10 frozen ticks after the latch (erase \(erase), fall \(fall), latch \(latch))")
    }

    // MARK: - corpse-burn-loot

    func testCorpseSettlesBurnsToAshAndLootIsCollected() throws {
        var runner = try SandboxRunner(scenario: .corpseBurnLoot)
        XCTAssertEqual(runner.run.runGold, 0)
        let pit = cells(x: 1...40, y: 1...30)
        var sawSettledCorpse = false
        var sawAshWithFire = false
        var sawPickup = false

        while !runner.isFinished {
            try runner.step()
            let snapshot = runner.run.simulation.snapshot
            let counts = materialCounts(snapshot)
            if counts[.corpse, default: 0] > 0, !sawSettledCorpse {
                let corpseCells = try pit.filter { try snapshot.material(at: $0) == .corpse }
                XCTAssertEqual(corpseCells.count, counts[.corpse], "every corpse cell lies at the platform foot")
                sawSettledCorpse = try corpseCells.allSatisfy {
                    try snapshot.material(at: CellPosition(x: $0.x, y: $0.y - 1)) != .empty
                }
            }
            if sawSettledCorpse, counts[.ash, default: 0] > 0, counts[.fire, default: 0] > 0 {
                sawAshWithFire = true
            }
            sawPickup = sawPickup || !runner.run.pickups.isEmpty
            assertPlayerUnharmed(runner)
        }

        XCTAssertEqual(runner.run.runKills, 1, "the firebolt killed the crawler")
        XCTAssertTrue(sawSettledCorpse, "the corpse rested on the ground with every cell supported")
        XCTAssertTrue(sawAshWithFire, "the corpse burned into ash while fire was still alight")
        XCTAssertTrue(sawPickup, "the crawler dropped a loot pickup")
        XCTAssertTrue(runner.run.pickups.isEmpty, "every pickup was collected")
        XCTAssertGreaterThan(runner.run.runGold, 0, "the gold pickup credited the run")
        XCTAssertEqual(runner.run.outcome, .playing)
    }

    // MARK: - timer-payload-bomb

    func testTimerBoltReleasesItsBombSixtyTicksIntoFlight() throws {
        let scenario = SandboxScenario.timerPayloadBomb
        var runner = try SandboxRunner(scenario: scenario)
        var firebolts: Set<UInt64> = []
        var bombs: Set<UInt64> = []
        var releaseTick: Int?
        var explosionTick: Int?
        var lastInFlightTick = 0
        var lastFlashTick = 0

        while !runner.isFinished {
            try runner.step()
            assertPlayerUnharmed(runner)
            let snapshot = runner.run.simulation.snapshot
            for projectile in snapshot.projectiles {
                if projectile.blueprintId == "firebolt" { firebolts.insert(projectile.id) }
                if projectile.blueprintId == "bomb" { bombs.insert(projectile.id) }
            }
            if !snapshot.projectiles.isEmpty { lastInFlightTick = runner.tick }
            if !snapshot.blastFlash.cells.isEmpty { lastFlashTick = runner.tick }
            if releaseTick == nil, let bomb = snapshot.projectiles.first(where: { $0.blueprintId == "bomb" }) {
                releaseTick = runner.tick
                // The wand ticks before the run advances, so the carrier fires
                // at castWand tick + 1 and is already age 1 in the snapshot of
                // the step that spawns it; the release is checked by state.
                let carrier = try XCTUnwrap(snapshot.projectiles.first { $0.blueprintId == "firebolt" })
                XCTAssertEqual(bomb.age, 0, "the bomb is released fresh")
                XCTAssertEqual(carrier.age, 60, "the timer releases at the carrier's 60th tick of flight")
                XCTAssertEqual(bomb.position.cell(), carrier.position.cell(), "the bomb starts in the carrier's cell")
                XCTAssertTrue(snapshot.blastFlash.cells.isEmpty, "nothing has exploded yet")
            }
            if releaseTick != nil, explosionTick == nil, !snapshot.blastFlash.cells.isEmpty {
                explosionTick = runner.tick
            }
        }

        XCTAssertEqual(firebolts.count, 1, "one carrier")
        XCTAssertEqual(bombs.count, 1, "one released bomb")
        let release = try XCTUnwrap(releaseTick)
        let explosion = try XCTUnwrap(explosionTick, "a blast flash is created after the release")
        XCTAssertGreaterThan(explosion, release)
        let final = runner.run.simulation.snapshot
        XCTAssertTrue(final.projectiles.isEmpty, "nothing is left in flight")
        XCTAssertTrue(final.blastFlash.cells.isEmpty, "the flash is gone at the end of the time box")
        // Measured: the carrier is last in flight at tick 84 and the flash
        // (created at tick 77, 12 ticks long) last shows at tick 88.
        XCTAssertEqual(scenario.durationTicks, max(lastInFlightTick, lastFlashTick) + 1,
                       "the time box ends on the first tick with nothing in flight and no flash")
        XCTAssertEqual(release, 71)
        XCTAssertEqual(explosion, 77)
    }
}
