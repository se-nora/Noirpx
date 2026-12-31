@testable import CaptureComparison
import Foundation
@testable import GamePresentation
@testable import SandboxScenarios
@testable import SimulationCore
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

    func testLavaMeetsWaterBoilsFarMoreWaterThanItTurnsToStone() throws {
        var runner = try SandboxRunner(scenario: .lavaMeetsWater)
        let basin = cells(x: 44...83, y: 11...40)
        let basinWater = { (snapshot: SimulationSnapshot) throws -> Int in
            try basin.filter { try snapshot.material(at: $0) == .water }.count
        }
        let start = runner.run.simulation.snapshot
        let initialWater = try basinWater(start)
        XCTAssertEqual(initialWater, cells(x: 44...83, y: 11...22).count, "basin starts all water")
        let initialSolid = materialCounts(start)[.solid, default: 0]

        var peakDeficit = 0
        var steamTick: Int?
        while !runner.isFinished {
            try runner.step()
            let snapshot = runner.run.simulation.snapshot
            peakDeficit = max(peakDeficit, initialWater - (try basinWater(snapshot)))
            if steamTick == nil, materialCounts(snapshot)[.steam, default: 0] > 0 { steamTick = runner.tick }
            assertPlayerUnharmed(runner)
        }
        // Steam is first seen at tick 36 and the last lava hardens at tick 331.
        XCTAssertLessThanOrEqual(try XCTUnwrap(steamTick, "water boiled into steam"), 40)
        let final = materialCounts(runner.run.simulation.snapshot)
        XCTAssertEqual(final[.lava, default: 0], 0, "all the lava hardened")
        XCTAssertEqual(final[.steam, default: 0], 0, "the last steam has condensed by the end of the time box")
        let stone = final[.solid, default: 0] - initialSolid
        XCTAssertGreaterThan(stone, 0, "lava hardened to stone")
        // A fresh lava cell boils up to ten water cells before it hardens;
        // measured: peak deficit 135 basin cells for 9 stone cells.
        XCTAssertGreaterThanOrEqual(peakDeficit, 10 * stone, "peak basin deficit \(peakDeficit), stone \(stone)")
    }

    // MARK: - braked-fall

    func testBrakedFallClimbsAtFullSpeedThenBrakesTheDropAndLandsUnharmed() throws {
        var runner = try SandboxRunner(scenario: .brakedFall)
        var landings: [(tick: Int, y: Int, health: Int)] = []
        var positions = [runner.run.character.position]
        while !runner.isFinished {
            try runner.step()
            positions.append(runner.run.character.position)
            if runner.run.character.landedThisTick {
                landings.append((runner.tick, runner.run.character.position.y, runner.run.health))
            }
        }
        XCTAssertEqual(landings.map(\.y), [65, 11], "ledge, then floor")
        XCTAssertEqual(landings.map(\.health), [92, 92], "only the unbraked fall hurts")
        XCTAssertEqual(runner.run.outcome, .playing)
        // Without braking the second drop would have hurt as well.
        XCTAssertGreaterThan(65 - 11 - 2, 24, "beyond the safe fall distance")

        let rises = zip(positions, positions.dropFirst()).map { $1.y - $0.y }
        XCTAssertTrue((0...(rises.count - 40)).contains { start in
            let window = rises[start..<start + 40]
            return window.allSatisfy { (1...2).contains($0) } && window.reduce(0, +) == 60
        }, "40 ticks of full-speed climb cover 60 cells")
        let thrust = SandboxScenario.brakedFall.inputs.compactMap { input -> (tick: Int, held: Bool)? in
            guard case .levitate(let held) = input.action else { return nil }
            return (input.tick, held)
        }
        let release = try XCTUnwrap(thrust.first { !$0.held }?.tick)
        let brake = try XCTUnwrap(thrust.last { $0.held }?.tick)
        XCTAssertGreaterThanOrEqual(positions[release].x, 124, "clear of the ledge before the drop")
        XCTAssertTrue(rises[release..<brake].contains(-3), "the drop is a real free fall")
        let apex = try XCTUnwrap(positions[release...].map(\.y).max())
        XCTAssertGreaterThan(apex - 11, CaveRun.safeFallCells, "an unbraked drop from here would hurt")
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
        // A heat turn, every fourth tick, takes at most 1 energy unit to the
        // ambient and 2 through each of the four faces; a temperature step of
        // lava is 4 units.
        let temperatureFloor = 17_280 - (scenario.durationTicks / 4 + 1) * 9 / 4 - 1
        for cell in lava {
            XCTAssertTrue(basin.contains(cell), "lava at \(cell) outside the basin")
            XCTAssertGreaterThanOrEqual(Int(try final.thermalState(at: cell).temperature), temperatureFloor,
                                        "lava at \(cell) cooled")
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
        var fadingSnapshot: SimulationSnapshot?

        while !runner.isFinished {
            try runner.step()
            assertPlayerUnharmed(runner)
            let snapshot = runner.run.simulation.snapshot
            guard !snapshot.blastFlash.cells.isEmpty else { continue }
            presentTicks.append(runner.tick)
            let age = snapshot.tick - snapshot.blastFlash.tick
            ageByTick[runner.tick] = age
            if age == 3 { fadingSnapshot = snapshot }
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

        let fading = try XCTUnwrap(fadingSnapshot, "the flash reached age 3")
        try assertSharedRingPixelsBlendOnce(fading, cave: XCTUnwrap(scenario.cave))
    }

    /// At flash age 3 the shockwave rings have radius 24 and the flash alpha
    /// 191. Every pixel on two or more rings is the flash-free picture's pixel
    /// with the flash blended over it once.
    private func assertSharedRingPixelsBlendOnce(_ snapshot: SimulationSnapshot, cave: SandboxCaveWorld) throws {
        let viewport = try XCTUnwrap(ScenarioRender.caveViewport(cave, width: 640, height: 360))
        let withoutFlash = SimulationSnapshot(
            tick: snapshot.tick, seed: snapshot.seed, randomState: snapshot.randomState, chunks: snapshot.chunks,
            blastFlash: BlastFlash(cells: [], tick: snapshot.tick),
            projectiles: snapshot.projectiles, debris: snapshot.debris, rigidBodies: snapshot.rigidBodies,
            chunkFlows: snapshot.chunkFlows
        )
        let flashed = FixturePixels.rasterize(snapshot: snapshot, viewport: viewport).pixels
        let plain = FixturePixels.rasterize(snapshot: withoutFlash, viewport: viewport).pixels
        let flashCells = snapshot.blastFlash.cells
        var ringsByCell: [CellPosition: Int] = [:]
        var wronglyBlended: [CellPosition] = []
        for row in 0..<viewport.rows {
            for column in 0..<viewport.columns {
                let cell = CellPosition(x: viewport.center.x - viewport.columns / 2 + column,
                                        y: viewport.center.y + viewport.rows / 2 - 1 - row)
                let rings = flashCells.filter { flashCell in
                    let dx = cell.x - flashCell.x, dy = cell.y - flashCell.y
                    let squared = dx * dx + dy * dy
                    return squared > 23 * 23 && squared <= 24 * 24
                }.count
                guard rings >= 2, !flashCells.contains(cell) else { continue }
                ringsByCell[cell] = rings
                let pixel = row * viewport.columns + column
                let blendedOnce = FixturePixels.blendBlastFlash(
                    onto: FixturePixels.loadRGBA(plain, pixel: pixel), alpha: 191
                )
                if FixturePixels.loadRGBA(flashed, pixel: pixel) != blendedOnce { wronglyBlended.append(cell) }
            }
        }
        XCTAssertEqual(ringsByCell[CellPosition(x: 31, y: 27)], 7, "seven rings cross above the strip")
        XCTAssertEqual(wronglyBlended.count, 0, """
        of \(ringsByCell.count) pixels on several rings not blended once, first \
        \(wronglyBlended.first.map { "(\($0.x), \($0.y)) on \(ringsByCell[$0, default: 0]) rings" } ?? "none")
        """)
    }

    // MARK: - bomb-crater

    func testBombCraterDigsSandAndRockWithinTimeBox() throws {
        let scenario = SandboxScenario.bombCrater
        var runner = try SandboxRunner(scenario: scenario)
        let sandBed = cells(x: 51...60, y: 8...27) // the slope to the pool starts at x 61
        let rockBlock = cells(x: 0...45, y: 8...27)
        let initial = runner.run.simulation.snapshot
        let initialRock = try rockBlock.filter { try initial.material(at: $0) == .solid }
        XCTAssertEqual(try sandBed.filter { try initial.material(at: $0) == .sand }.count, sandBed.count)

        var flashTicks: [Int] = []
        var flashColumns: [ClosedRange<Int>] = []
        var flashing = false
        var lastBusyTick = 0
        while !runner.isFinished {
            try runner.step()
            assertPlayerUnharmed(runner)
            let snapshot = runner.run.simulation.snapshot
            if !snapshot.projectiles.isEmpty || !snapshot.blastFlash.cells.isEmpty || !snapshot.debris.isEmpty {
                lastBusyTick = runner.tick
            }
            if !flashing, !snapshot.blastFlash.cells.isEmpty {
                flashTicks.append(runner.tick)
                let columns = snapshot.blastFlash.cells.map(\.x)
                flashColumns.append(try XCTUnwrap(columns.min())...XCTUnwrap(columns.max()))
                if flashTicks.count == 1 {
                    XCTAssertLessThan(try sandBed.filter { try snapshot.material(at: $0) == .sand }.count,
                                      sandBed.count, "the first bomb digs the sand bed")
                } else {
                    XCTAssertTrue(try initialRock.contains {
                        let material = try snapshot.material(at: $0)
                        return material != .solid && material != .sand
                    }, "the second bomb destroys rock")
                }
            }
            flashing = !snapshot.blastFlash.cells.isEmpty
        }

        // Measured: the flashes are created at ticks 21 and 50 (impacts at
        // cells (58, 27) and (40, 27)) and the second one last shows at tick 61.
        XCTAssertEqual(flashTicks, [21, 50], "one flash per bomb")
        XCTAssertGreaterThanOrEqual(flashColumns.first?.lowerBound ?? 0, 51, "the first blast stays right of the pillar")
        XCTAssertLessThanOrEqual(flashColumns.last?.upperBound ?? 96, 45, "the second blast stays left of the pillar")
        let final = runner.run.simulation.snapshot
        XCTAssertTrue(final.projectiles.isEmpty)
        XCTAssertTrue(final.blastFlash.cells.isEmpty)
        XCTAssertTrue(final.debris.isEmpty)
        XCTAssertEqual(scenario.durationTicks, lastBusyTick + 1, "no idle tail")
    }

    func testBombCraterDebrisLandsInWater() throws {
        let firstBlastTick = 21
        let secondBlastTick = 50
        var runner = try SandboxRunner(scenario: .bombCrater)
        // Grid cells plus particles of one material.
        func amount(of material: Material, in snapshot: SimulationSnapshot) -> Int {
            materialCounts(snapshot)[material, default: 0]
                + snapshot.debris.filter { $0.material == material }.count
        }

        var previous = runner.run.simulation.snapshot
        var landingTicks: [Int] = []
        var sandAmounts: Set<Int> = []
        var rockAmounts: Set<Int> = []
        while !runner.isFinished {
            try runner.step()
            let snapshot = runner.run.simulation.snapshot
            let liveIDs = Set(snapshot.debris.map(\.id))
            for grain in previous.debris where grain.material == .sand && !liveIDs.contains(grain.id) {
                // The grain now rests in a cell within one tick's flight (at
                // most 2 cells per axis) that was empty, on top of water.
                let reach = cells(x: grain.cell.x - 2...grain.cell.x + 2, y: grain.cell.y - 2...grain.cell.y + 2)
                let landed = try reach.contains {
                    try previous.material(at: $0) == .empty && snapshot.material(at: $0) == .sand
                        && snapshot.material(at: CellPosition(x: $0.x, y: $0.y - 1)) == .water
                }
                if landed { landingTicks.append(runner.tick) }
            }
            // The second blast crumbles rock into sand, so sand counts up to
            // it and rock from it on.
            if (firstBlastTick..<secondBlastTick).contains(runner.tick) {
                sandAmounts.insert(amount(of: .sand, in: snapshot))
            }
            if runner.tick >= secondBlastTick {
                rockAmounts.insert(amount(of: .solid, in: snapshot))
            }
            previous = snapshot
        }

        // Measured: the grain thrown to the right settles on the pool at tick 26.
        XCTAssertEqual(landingTicks, [26], "thrown sand stops against the water")
        XCTAssertEqual(sandAmounts.count, 1, "no sand is lost between the blasts: \(sandAmounts)")
        XCTAssertEqual(rockAmounts.count, 1, "no rock is lost after the second blast: \(rockAmounts)")
        XCTAssertTrue(previous.debris.isEmpty, "every piece is deposited at the end")
    }

    // MARK: - explosion-blast-shape

    func testExplosionBlastShapeCratersRoundAndShadowsBehindWallWithinTimeBox() throws {
        let scenario = SandboxScenario.explosionBlastShape
        var runner = try SandboxRunner(scenario: scenario)
        // The two pockets are equal discs around (18, 21) and (38, 21); the wall
        // stands at x = 42, against the second pocket's right edge (x = 41).
        // `open` and `shadowed` sit at the same place relative to their pocket,
        // two cells right of its edge: one in open rock, one behind the wall.
        let open = CellPosition(x: 23, y: 22)
        let shadowed = CellPosition(x: 43, y: 22)
        let behindWall = cells(x: 43...57, y: 4...33)
        let wall = cells(x: 42...42, y: 15...27)
        func disc(centerX: Int) -> [CellPosition] {
            cells(x: centerX - 1...centerX + 1, y: 18...18) + cells(x: centerX - 2...centerX + 2, y: 19...19)
                + cells(x: centerX - 3...centerX + 3, y: 20...22) + cells(x: centerX - 2...centerX + 2, y: 23...23)
                + cells(x: centerX - 1...centerX + 1, y: 24...24)
        }
        let openPocket = disc(centerX: 18)
        let wallPocket = disc(centerX: 38)
        let view = cells(x: 9...49, y: 10...32)
        func assertShadowSideWhole(_ snapshot: SimulationSnapshot) throws {
            XCTAssertEqual(try behindWall.map { try snapshot.material(at: $0) },
                           Array(repeating: .solid, count: behindWall.count), "tick \(runner.tick)")
            XCTAssertEqual(try wall.map { try snapshot.material(at: $0) },
                           Array(repeating: .crystal, count: wall.count), "tick \(runner.tick)")
        }
        func isWholeGunpowder(_ pocket: [CellPosition], _ snapshot: SimulationSnapshot) throws -> Bool {
            try pocket.allSatisfy { try snapshot.material(at: $0) == .gunpowder }
        }
        var creationTicks: [Int] = []
        var flashed: Set<CellPosition> = []
        var previousView = try view.map { try runner.run.simulation.snapshot.material(at: $0) }
        var lastMaterialChange = 0

        try assertShadowSideWhole(runner.run.simulation.snapshot)
        assertPlayerUnharmed(runner)
        while !runner.isFinished {
            try runner.step()
            assertPlayerUnharmed(runner)
            let snapshot = runner.run.simulation.snapshot
            try assertShadowSideWhole(snapshot)
            if runner.tick < 9 { XCTAssertTrue(try isWholeGunpowder(openPocket, snapshot), "tick \(runner.tick)") }
            if runner.tick < 31 { XCTAssertTrue(try isWholeGunpowder(wallPocket, snapshot), "tick \(runner.tick)") }
            let currentView = try view.map { try snapshot.material(at: $0) }
            if currentView != previousView { lastMaterialChange = runner.tick }
            previousView = currentView
            // The flash expiry writes an empty flash stamped with the current tick.
            guard snapshot.blastFlash.tick == snapshot.tick, !snapshot.blastFlash.cells.isEmpty else { continue }
            creationTicks.append(runner.tick)
            flashed.formUnion(snapshot.blastFlash.cells)
        }

        let final = runner.run.simulation.snapshot
        // Measured: the open cell crumbles to sand, which falls to the crater floor.
        XCTAssertEqual(try final.material(at: open), .empty, "the open rock is blown out")
        XCTAssertFalse(flashed.contains(shadowed))
        XCTAssertEqual(try final.material(at: shadowed), .solid, "the wall shields the same cell beside the second pocket")
        // Round in open rock: row 21 is opened (destroyed or crumbled) from
        // x = 13 to x = 23, five cells each side of the pocket's center.
        for x in 13...23 {
            XCTAssertNotEqual(try final.material(at: CellPosition(x: x, y: 21)), .solid, "x \(x)")
        }
        XCTAssertEqual(try final.material(at: CellPosition(x: 12, y: 21)), .solid)
        XCTAssertEqual(try final.material(at: CellPosition(x: 24, y: 21)), .solid)
        XCTAssertTrue(try final.material(at: CellPosition(x: 18, y: 16)) == .sand, "crumbled rock settles as the crater floor")
        // The rock mass holds the craters: its outer ring stays whole.
        for position in cells(x: 4...57, y: 4...10) + cells(x: 4...57, y: 31...33) + cells(x: 4...8, y: 11...30) {
            XCTAssertEqual(try final.material(at: position), .solid, "\(position)")
        }
        XCTAssertNil(materialCounts(final)[.gunpowder], "both pockets exploded")
        // Measured: the open pocket's chain flashes at ticks 9, 10, 12 and 14,
        // the pocket at the wall at ticks 31 and 32 (fire painted at 8 and 30).
        // That pocket throws one grain of gunpowder, which comes to rest on a
        // burning cell at tick 35 and flashes at tick 36.
        XCTAssertEqual(creationTicks, [9, 10, 12, 14, 31, 32, 36])
        XCTAssertEqual(lastMaterialChange, 68, "the aftermath settles at tick 68")
        XCTAssertEqual(scenario.durationTicks, 68 + 31, "a half-second hold after the last visible change")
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

    // MARK: - level-exit-band

    /// The video frames carry the exit marker on world row 4 across rock, the
    /// empty pocket, and rock: dashes in the marker colour though the row is
    /// dark, gap cells exactly the lit scene, the pattern stepping with the
    /// simulation tick and looping after 32 ticks. Ticks here are scenario
    /// ticks; the authored run's snapshot tick is one ahead (it starts at 1),
    /// which keeps both loop ends in the same pattern step.
    func testLevelExitBandShowcaseDrawsMarkerThroughScenarioRender() throws {
        let scenario = SandboxScenario.levelExitBand
        let cave = try XCTUnwrap(scenario.cave)
        let worldBounds = FixtureViewport.CellRange(x: 0...cave.worldWidth - 1, y: 0...cave.worldHeight - 1)
        let viewport = try XCTUnwrap(FixtureViewport(drawableWidth: 640, drawableHeight: 360,
                                                     center: cave.camera.center,
                                                     longEdgeCells: cave.camera.longEdgeCells,
                                                     worldBounds: worldBounds))
        let boundaryRow = 4
        let screenRow = try XCTUnwrap(ExitBandMarker.screenRow(boundaryRow: boundaryRow, cameraY: viewport.center.y,
                                                               rows: viewport.rows), "the boundary row is in view")
        let worldXAtColumnZero = viewport.center.x - viewport.columns / 2
        let pocket = 44...83

        var runner = try SandboxRunner(scenario: scenario)
        var markerRows: [Int: [UInt8]] = [:]
        func checkFrame() throws {
            let run = runner.run
            let snapshot = run.simulation.snapshot
            let tick = runner.tick
            XCTAssertEqual(snapshot.tick, UInt64(tick) + 1)
            XCTAssertEqual(run.exitBoundaryRow, boundaryRow, "tick \(tick)")
            let frame = ScenarioRender.frameCells(run, viewport: viewport, frame: 0, ambient: ScenarioRender.ambientLevel).cells
            let lit = ScenarioRender.litCells(run, viewport: viewport, frame: 0, ambient: ScenarioRender.ambientLevel).cells
            var dashes = 0
            var pocketGaps = 0
            var rockGaps = 0
            for row in 0..<viewport.rows where row != screenRow {
                let start = row * viewport.columns * 4
                XCTAssertEqual(frame[start..<(start + viewport.columns * 4)], lit[start..<(start + viewport.columns * 4)],
                               "tick \(tick): only the boundary row changes, row \(row)")
            }
            for column in 0..<viewport.columns {
                let worldX = worldXAtColumnZero + column
                let index = (screenRow * viewport.columns + column) * 4
                let pixel = Array(frame[index..<(index + 4)])
                if ExitBandMarker.isDash(worldX: worldX, tick: snapshot.tick) {
                    let color = ExitBandMarker.color
                    XCTAssertEqual(pixel, [color.r, color.g, color.b, 255], "tick \(tick), x \(worldX)")
                    dashes += 1
                } else {
                    XCTAssertEqual(pixel, Array(lit[index..<(index + 4)]), "tick \(tick), gap x \(worldX)")
                    let material = try snapshot.material(at: CellPosition(x: worldX, y: boundaryRow))
                    if pocket.contains(worldX) {
                        XCTAssertEqual(material, .empty, "x \(worldX)")
                        pocketGaps += 1
                    } else if material == .solid {
                        rockGaps += 1
                    }
                }
            }
            XCTAssertEqual(dashes, viewport.columns / ExitBandMarker.period * ExitBandMarker.dashLength, "tick \(tick)")
            XCTAssertGreaterThan(pocketGaps, 0, "tick \(tick): gap cells in the empty pocket")
            XCTAssertGreaterThan(rockGaps, 0, "tick \(tick): gap cells in the rock")

            let light = FixturePixels.lightMap(snapshot: snapshot, viewport: viewport, character: run.character)
            for column in 0..<viewport.columns {
                let index = (screenRow * viewport.columns + column) * 4
                for channel in index..<(index + 3) {
                    XCTAssertLessThanOrEqual(light[channel], 26, "tick \(tick): the boundary row is dark, column \(column)")
                }
            }
            let body = run.character.position.y...(run.character.position.y + FixtureCharacter.height - 1)
            for y in [body.lowerBound, body.upperBound] {
                XCTAssertNotNil(ExitBandMarker.screenRow(boundaryRow: y, cameraY: viewport.center.y, rows: viewport.rows),
                                "tick \(tick): the player is in view")
            }
            markerRows[tick] = Array(frame[(screenRow * viewport.columns * 4)..<((screenRow + 1) * viewport.columns * 4)])
        }

        try checkFrame()
        while !runner.isFinished {
            try runner.step()
            assertPlayerUnharmed(runner)
            try checkFrame()
        }
        XCTAssertEqual(runner.tick, 33)
        XCTAssertEqual(runner.run.exitBoundaryRow, boundaryRow, "the row is still published at the last tick")
        let start = try XCTUnwrap(markerRows[0])
        XCTAssertNotEqual(markerRows[8], start, "the dashes step after 8 ticks")
        XCTAssertEqual(markerRows[32], start, "the pattern loops after 32 ticks")
        XCTAssertEqual(scenario.durationTicks,
                       Int(ExitBandMarker.stepTicks) * ExitBandMarker.period + 1,
                       "one full loop and its closing frame")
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

    // MARK: - wand-part-salvage

    func testWandPartDropsAndIsCollectedInsideTimeBox() throws {
        let scenario = SandboxScenario.wandPartSalvage
        var runner = try SandboxRunner(scenario: scenario)
        var seenParts: [WandPart] = []
        var lastCollectionTick: Int?

        while !runner.isFinished {
            let carried = runner.run.carriedParts.count
            try runner.step()
            for pickup in runner.run.pickups {
                if case .wandPart(let part) = pickup.drop, !seenParts.contains(part) {
                    seenParts.append(part)
                }
            }
            if runner.run.carriedParts.count > carried { lastCollectionTick = runner.tick }
            assertPlayerUnharmed(runner)
        }

        XCTAssertEqual(runner.run.runKills, 1, "the firebolt killed the turretmoth")
        XCTAssertEqual(seenParts.count, 3, "three distinct wand parts lay on the ground")
        XCTAssertEqual(runner.run.carriedParts.count, 3, "the player collected all three wand parts")
        XCTAssertTrue(runner.run.carriedParts.allSatisfy { seenParts.contains($0) },
                      "every carried part was seen on the ground")
        XCTAssertEqual(lastCollectionTick, scenario.durationTicks, "no idle tail")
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

    // MARK: - nested-payload-chain

    func testNestedPayloadChainReleasesBothHopsInsideTimeBox() throws {
        let scenario = SandboxScenario.nestedPayloadChain
        var runner = try SandboxRunner(scenario: scenario)
        var firebolts: Set<UInt64> = []
        var goldenTouches: Set<UInt64> = []
        var bombs: Set<UInt64> = []
        var firstReleaseTick: Int?
        var secondReleaseTick: Int?
        var explosionTick: Int?
        var lastGoldenTouchCell: CellPosition?
        var lastInFlightTick = 0
        var lastFlashTick = 0

        while !runner.isFinished {
            try runner.step()
            assertPlayerUnharmed(runner)
            let snapshot = runner.run.simulation.snapshot
            for projectile in snapshot.projectiles {
                if projectile.blueprintId == "firebolt" { firebolts.insert(projectile.id) }
                if projectile.blueprintId == "golden_touch" { goldenTouches.insert(projectile.id) }
                if projectile.blueprintId == "bomb" { bombs.insert(projectile.id) }
            }
            if !snapshot.projectiles.isEmpty { lastInFlightTick = runner.tick }
            if !snapshot.blastFlash.cells.isEmpty { lastFlashTick = runner.tick }
            if firstReleaseTick == nil,
               let golden = snapshot.projectiles.first(where: { $0.blueprintId == "golden_touch" }) {
                firstReleaseTick = runner.tick
                let carrier = try XCTUnwrap(snapshot.projectiles.first { $0.blueprintId == "firebolt" })
                XCTAssertEqual(golden.age, 0, "the golden touch is released fresh")
                XCTAssertEqual(carrier.age, 60, "the timer releases at the carrier's 60th tick of flight")
                XCTAssertEqual(golden.position.cell(), carrier.position.cell(),
                               "the golden touch starts in the firebolt's cell")
                XCTAssertFalse(snapshot.projectiles.contains { $0.blueprintId == "bomb" }, "no bomb yet")
            }
            if let golden = snapshot.projectiles.first(where: { $0.blueprintId == "golden_touch" }) {
                lastGoldenTouchCell = golden.position.cell()
            }
            if secondReleaseTick == nil, let bomb = snapshot.projectiles.first(where: { $0.blueprintId == "bomb" }) {
                secondReleaseTick = runner.tick
                let lastGolden = try XCTUnwrap(lastGoldenTouchCell, "the golden touch flew before the release")
                XCTAssertEqual(bomb.age, 0, "the bomb is released fresh")
                XCTAssertFalse(snapshot.projectiles.contains { $0.blueprintId == "golden_touch" },
                               "the golden touch ended where it released the bomb")
                XCTAssertEqual(bomb.position.cell().x, 82, "the bomb starts in the wall cell the golden touch hit")
                XCTAssertLessThanOrEqual(abs(bomb.position.cell().x - lastGolden.x), 2,
                                         "the golden touch flies 2 cells a tick, so the impact cell is at most 2 further")
                XCTAssertLessThanOrEqual(abs(bomb.position.cell().y - lastGolden.y), 1)
                XCTAssertTrue(snapshot.blastFlash.cells.isEmpty, "nothing has exploded yet")
            }
            if secondReleaseTick != nil, explosionTick == nil, !snapshot.blastFlash.cells.isEmpty {
                explosionTick = runner.tick
            }
        }

        XCTAssertEqual(firebolts.count, 1, "one carrier")
        XCTAssertEqual(goldenTouches.count, 1, "one released golden touch")
        XCTAssertEqual(bombs.count, 1, "one released bomb")
        let first = try XCTUnwrap(firstReleaseTick)
        let second = try XCTUnwrap(secondReleaseTick, "the golden touch released the bomb")
        let explosion = try XCTUnwrap(explosionTick, "a blast flash is created after the second release")
        XCTAssertGreaterThan(second, first)
        XCTAssertGreaterThan(explosion, second)
        XCTAssertLessThan(second, scenario.durationTicks)
        let final = runner.run.simulation.snapshot
        XCTAssertTrue(final.projectiles.isEmpty, "nothing is left in flight")
        XCTAssertTrue(final.blastFlash.cells.isEmpty, "the flash is gone at the end of the time box")
        // Measured: the flash (created at tick 79, 12 ticks long) last shows at
        // tick 90; the firebolt hits the wall that survives the blast and is
        // last in flight at tick 88.
        XCTAssertEqual(scenario.durationTicks, max(lastInFlightTick, lastFlashTick) + 1,
                       "the time box ends on the first tick with nothing in flight and no flash")
        XCTAssertEqual(first, 71)
        XCTAssertEqual(second, 78)
        XCTAssertEqual(explosion, 79)
    }

    // MARK: - payload-speed-up

    /// One released bomb over a run: when and where it appeared, and the last
    /// snapshot that still held it in flight.
    private struct BombFlight: Equatable {
        let releaseTick: Int
        let releaseCell: CellPosition
        var lastTick: Int
        var lastCell: CellPosition
    }

    /// `scenario` stepped to the end of its time box: the released bombs in
    /// release order and the last ticks with anything in flight or flashing.
    private func runBombFlights(_ scenario: SandboxScenario)
        throws -> (runner: SandboxRunner, bombs: [BombFlight], lastInFlightTick: Int, lastFlashTick: Int) {
        var runner = try SandboxRunner(scenario: scenario)
        var bombs: [UInt64: BombFlight] = [:]
        var lastInFlightTick = 0
        var lastFlashTick = 0
        while !runner.isFinished {
            try runner.step()
            assertPlayerUnharmed(runner)
            let snapshot = runner.run.simulation.snapshot
            for projectile in snapshot.projectiles where projectile.blueprintId == "bomb" {
                let cell = projectile.position.cell()
                var flight = bombs[projectile.id]
                    ?? BombFlight(releaseTick: runner.tick, releaseCell: cell, lastTick: runner.tick, lastCell: cell)
                flight.lastTick = runner.tick
                flight.lastCell = cell
                bombs[projectile.id] = flight
            }
            if !snapshot.projectiles.isEmpty { lastInFlightTick = runner.tick }
            if !snapshot.blastFlash.cells.isEmpty { lastFlashTick = runner.tick }
        }
        let final = runner.run.simulation.snapshot
        XCTAssertTrue(final.projectiles.isEmpty, "nothing is left in flight")
        XCTAssertTrue(final.blastFlash.cells.isEmpty, "the flash is gone at the end of the time box")
        return (runner, bombs.sorted { $0.key < $1.key }.map(\.value), lastInFlightTick, lastFlashTick)
    }

    func testPayloadSpeedUpThrowsTheSecondBombFarther() throws {
        let scenario = SandboxScenario.payloadSpeedUp
        let cave = try XCTUnwrap(scenario.cave)
        let layout = SandboxLayout(shapes: cave.layout.shapes, player: cave.layout.player,
                                   spells: cave.layout.spells.filter { $0 != "speed_up" })
        let control = SandboxScenario(id: scenario.id, title: scenario.title, summary: scenario.summary,
                                      durationTicks: scenario.durationTicks,
                                      durationRationale: scenario.durationRationale,
                                      worldWidth: cave.worldWidth, worldHeight: cave.worldHeight,
                                      seed: scenario.seed, layout: layout, inputs: scenario.inputs,
                                      camera: cave.camera)
        let modified = try runBombFlights(scenario)
        let plain = try runBombFlights(control)

        XCTAssertEqual(modified.bombs.count, 2, "one bomb per carrier")
        XCTAssertEqual(plain.bombs.count, 2, "one bomb per carrier")
        let first = try XCTUnwrap(modified.bombs.first)
        let fast = try XCTUnwrap(modified.bombs.last)
        let unmodified = try XCTUnwrap(plain.bombs.last)
        XCTAssertEqual(first, plain.bombs.first, "the first bomb is not modified")
        XCTAssertEqual(fast.releaseTick, unmodified.releaseTick)
        XCTAssertEqual(fast.releaseCell, unmodified.releaseCell)
        XCTAssertNotEqual(fast.lastCell, unmodified.lastCell, "speed_up moves the impact")
        XCTAssertGreaterThan(fast.lastCell.x, unmodified.lastCell.x, "the faster bomb lands farther along")

        // Below the top row, where the sand settles on its own.
        let farSand = cells(x: 92...98, y: 8...10)
        let intact = farSand.filter { plain.runner.run.simulation.material(at: $0) == .sand }.count
        let remaining = farSand.filter { modified.runner.run.simulation.material(at: $0) == .sand }.count
        XCTAssertEqual(intact, farSand.count, "without speed_up the far sand is untouched")
        XCTAssertLessThan(remaining, farSand.count, "the faster bomb craters the far sand")

        // Measured: the bombs are released at ticks 71 and 73, the plain one is
        // gone at tick 77 and the faster one at tick 80, as is the second one
        // without speed_up, short of it; the second 12-tick flash last shows at
        // tick 91.
        XCTAssertEqual([first.releaseTick, fast.releaseTick], [71, 73])
        XCTAssertEqual([first.lastTick + 1, fast.lastTick + 1, unmodified.lastTick + 1], [77, 80, 80])
        XCTAssertEqual(scenario.durationTicks, max(modified.lastInFlightTick, modified.lastFlashTick) + 1,
                       "the time box ends on the first tick with nothing in flight and no flash")
    }

    // MARK: - light-through-liquids

    /// Every cell's material with fire read as empty (lava keeps lighting and
    /// dropping fire above itself), in chunk order.
    private func materialsIgnoringFire(_ snapshot: SimulationSnapshot) -> [Material] {
        snapshot.fullChunks.flatMap { chunk in chunk.cells.map { $0 == .fire ? .empty : $0 } }
    }

    /// Per-channel RGB sums of `pixels` (128 texels per row) over world cells
    /// `x` at row `y`; the camera maps world (x, y) to texel (x, 71 - y).
    private func channelSums(_ pixels: [UInt8], x: ClosedRange<Int>, y: Int) -> SIMD3<Double> {
        x.reduce(SIMD3<Double>.zero) { sum, cellX in
            let offset = ((71 - y) * 128 + cellX) * 4
            return sum + SIMD3(Double(pixels[offset]), Double(pixels[offset + 1]), Double(pixels[offset + 2]))
        }
    }

    func testLightThroughLiquidsTintsSubmergedSand() throws {
        let scenario = SandboxScenario.lightThroughLiquids
        var runner = try SandboxRunner(scenario: scenario)
        let initialCounts = materialCounts(runner.run.simulation.snapshot)
        var previousMaterials = materialsIgnoringFire(runner.run.simulation.snapshot)
        var previousPlayer = runner.run.character.position
        var lastChange = 0
        while !runner.isFinished {
            try runner.step()
            assertPlayerUnharmed(runner)
            let materials = materialsIgnoringFire(runner.run.simulation.snapshot)
            XCTAssertFalse(materials.contains(.steam), "steam at tick \(runner.tick)")
            if materials != previousMaterials || runner.run.character.position != previousPlayer {
                lastChange = runner.tick
            }
            previousMaterials = materials
            previousPlayer = runner.run.character.position
        }
        // Measured: nothing but fire changes after tick 0, so the time box is
        // only the 120-tick hold.
        let stableTick = lastChange
        XCTAssertLessThanOrEqual(stableTick, scenario.durationTicks - 120,
                                 "the layout holds still for the 120-tick capture hold")

        let run = runner.run
        let snapshot = run.simulation.snapshot
        let finalCounts = materialCounts(snapshot)
        for material in [Material.water, .sand, .lava] {
            XCTAssertEqual(finalCounts[material, default: 0], initialCounts[material, default: 0], "\(material) count")
        }
        XCTAssertNil(finalCounts[.steam], "no steam")

        let dry = 8...15, submerged = 64...71, sandRow = 13
        let receiver = 100...119, receiverRow = 20
        for cellX in Array(dry) + Array(submerged) {
            XCTAssertEqual(try snapshot.material(at: CellPosition(x: cellX, y: sandRow)), .sand)
        }
        for cellX in receiver {
            XCTAssertEqual(try snapshot.material(at: CellPosition(x: cellX, y: receiverRow)), .sand)
        }

        let cave = try XCTUnwrap(scenario.cave)
        let worldBounds = FixtureViewport.CellRange(x: 0...cave.worldWidth - 1, y: 0...cave.worldHeight - 1)
        let viewport = try XCTUnwrap(FixtureViewport(drawableWidth: 800, drawableHeight: 450,
                                                     center: cave.camera.center,
                                                     longEdgeCells: cave.camera.longEdgeCells,
                                                     worldBounds: worldBounds))
        XCTAssertEqual(viewport.columns, 128)
        XCTAssertEqual(viewport.rows, 72)
        let base = FixturePixels.rasterize(snapshot: snapshot, viewport: viewport,
                                           character: run.character, creatures: run.creatures).pixels
        var animationTracking = CreatureAnimationTracking()
        let frame = RenderFrameBuilder.make(
            snapshot: snapshot,
            character: run.character,
            witch: nil,
            creatures: run.creatures,
            blastFlash: snapshot.blastFlash,
            projectileSnapshots: snapshot.projectiles,
            debrisSnapshots: snapshot.debris,
            rigidBodySnapshots: snapshot.rigidBodies,
            animationTracking: &animationTracking
        )
        let ambient = frame.ambientLevel
        let lightMap = FixturePixels.lightMapFromRenderFrame(renderFrame: frame, viewport: viewport, snapshot: snapshot,
                                                             residentChunks: nil)
        var lit = base
        FixturePixels.applyLightMap(to: &lit, lightMap: lightMap, width: 128, height: 72, ambient: ambient)
        let playerMap = LightingPass.lightMap(lightSources: frame.lightSources.filter { $0.id == 0 },
                                              snapshot: snapshot, viewport: viewport)

        let baseDry = channelSums(base, x: dry, y: sandRow)
        let baseSubmerged = channelSums(base, x: submerged, y: sandRow)
        let baseReceiver = channelSums(base, x: receiver, y: receiverRow)
        let litDry = channelSums(lit, x: dry, y: sandRow)
        let litSubmerged = channelSums(lit, x: submerged, y: sandRow)
        let litReceiver = channelSums(lit, x: receiver, y: receiverRow)
        // Light factor per channel, lit over unlit: independent of the sand palette.
        let factorDry = litDry / baseDry
        let factorSubmerged = litSubmerged / baseSubmerged
        let factorReceiver = litReceiver / baseReceiver
        let blueOverRedDry = factorDry.z / factorDry.x
        let gain = (factorSubmerged.z / factorSubmerged.x) / blueOverRedDry
        let rawGain = (litSubmerged.z / litSubmerged.x) / (litDry.z / litDry.x)
        let playerReceiver = channelSums(playerMap, x: receiver, y: receiverRow)
        let lavaPlayerBlueOverRed = playerReceiver.z / playerReceiver.x

        print("LIGHT_TINT_M3 T_stable=\(stableTick) gain=\(gain) raw_gain=\(rawGain) lava_player_BR=\(lavaPlayerBlueOverRed)")
        for (name, sums) in [("dry", baseDry), ("submerged", baseSubmerged), ("receiver", baseReceiver)] {
            print("LIGHT_TINT_BASE rect=\(name) R=\(Int(sums.x)) G=\(Int(sums.y)) B=\(Int(sums.z))")
        }
        if let path = ProcessInfo.processInfo.environment["NOIRPX_LIGHT_TINT_PNG"] {
            try PNGWriter.write(lit, width: 128, height: 72, to: path)
        }

        // (a) Both beds show the same sand colours unlit.
        XCTAssertLessThanOrEqual(abs((baseSubmerged.z / baseSubmerged.x) / (baseDry.z / baseDry.x) - 1), 0.01,
                                 "unlit dry and submerged sand have the same blue/red")
        // (b) The dry bed is lit white: sand stays red-dominant and its light is untinted.
        XCTAssertGreaterThan(litDry.x, litDry.z, "dry sand stays red-dominant")
        XCTAssertLessThanOrEqual(abs(blueOverRedDry - 1), 0.01, "light on the dry bed is untinted")
        // (c) Light through the water reaches the submerged bed bluer.
        XCTAssertGreaterThanOrEqual(gain, 1.08, "light under water is bluer than on the dry bed")
        XCTAssertGreaterThanOrEqual(rawGain, 1.08, "submerged sand looks bluer than dry sand")
        for cellX in Array(dry) + Array(submerged) {
            let offset = ((71 - sandRow) * 128 + cellX) * 4
            for channel in offset..<offset + 3 {
                // (d) No channel saturates, so the factors measure the light.
                XCTAssertLessThan(ambient + Float(lightMap[channel]) / 255, 1, "x \(cellX) channel \(channel - offset)")
            }
        }
        // (e) No sample cell is in a shadow: one blocked disc ray costs 25%.
        for rect in [dry, submerged] {
            let blues = rect.map { Double(playerMap[((71 - sandRow) * 128 + $0) * 4 + 2]) }
            let median = blues.sorted()[blues.count / 2]
            for (cellX, blue) in zip(rect, blues) {
                XCTAssertGreaterThanOrEqual(blue, 0.85 * median, "player light blue at x \(cellX)")
            }
        }
        // (f) Under the lava the player's light is orange: blue well below red.
        XCTAssertLessThanOrEqual(playerReceiver.z, 0.5 * playerReceiver.x, "player light under lava is red-dominant")
        XCTAssertGreaterThanOrEqual(playerReceiver.x / Double(receiver.count), 10, "player light reaches the receiver")
        XCTAssertLessThanOrEqual(factorReceiver.z, factorReceiver.x, "receiver composite is not bluer than red")
    }

    // MARK: - water-glint

    func testWaterGlintLightsSurfaceAtGrazingAngles() throws {
        let scenario = SandboxScenario.waterGlint
        var runner = try SandboxRunner(scenario: scenario)
        let initialCounts = materialCounts(runner.run.simulation.snapshot)
        var previousMaterials = materialsIgnoringFire(runner.run.simulation.snapshot)
        var previousPlayer = runner.run.character.position
        var lastChange = 0
        while !runner.isFinished {
            try runner.step()
            assertPlayerUnharmed(runner)
            let materials = materialsIgnoringFire(runner.run.simulation.snapshot)
            XCTAssertFalse(materials.contains(.steam), "steam at tick \(runner.tick)")
            if materials != previousMaterials || runner.run.character.position != previousPlayer {
                lastChange = runner.tick
            }
            previousMaterials = materials
            previousPlayer = runner.run.character.position
        }
        // Measured: nothing changes after tick 0, so the time box is only the
        // 120-tick hold.
        XCTAssertLessThanOrEqual(lastChange, scenario.durationTicks - 120,
                                 "the layout holds still for the 120-tick capture hold")

        let run = runner.run
        let snapshot = run.simulation.snapshot
        XCTAssertEqual(materialCounts(snapshot)[.water, default: 0], initialCounts[.water, default: 0], "water count")

        let cave = try XCTUnwrap(scenario.cave)
        let worldBounds = FixtureViewport.CellRange(x: 0...cave.worldWidth - 1, y: 0...cave.worldHeight - 1)
        let viewport = try XCTUnwrap(FixtureViewport(drawableWidth: 800, drawableHeight: 450,
                                                     center: cave.camera.center,
                                                     longEdgeCells: cave.camera.longEdgeCells,
                                                     worldBounds: worldBounds))
        let width = viewport.columns, height = viewport.rows
        XCTAssertEqual(width, 128)
        XCTAssertEqual(height, 72)

        var animationTracking = CreatureAnimationTracking()
        let frame = RenderFrameBuilder.make(
            snapshot: snapshot,
            character: run.character,
            witch: run.witchBody,
            creatures: run.creatures,
            blastFlash: snapshot.blastFlash,
            projectileSnapshots: snapshot.projectiles,
            debrisSnapshots: snapshot.debris,
            rigidBodySnapshots: snapshot.rigidBodies,
            animationTracking: &animationTracking
        )
        let sceneLights = frame.lightSources.filter { $0.type != .ambient }
        XCTAssertEqual(sceneLights.map(\.id), [0, RenderLightSource.wandLightId],
                       "the player and the wand are the only lights")
        // The glint is measured under the player's light alone.
        let lights = sceneLights.filter { $0.id == 0 }
        let light = try XCTUnwrap(lights.first).position

        let masks = LightingPass.lightMasks(snapshot: snapshot, viewport: viewport, residentChunks: nil)
        let packed = LightingPass.packedLights(
            from: lights,
            camera: LightingPass.projectionCamera(for: nil, viewport: viewport),
            width: width,
            height: height
        )
        let tileLists = LightTileLists(lights: packed, width: width, height: height)
        func lightMap(glintStrength: Float) -> [UInt8] {
            LightingPass.lightMap(packedLights: packed, tileLists: tileLists,
                                  attenuationMask: masks.attenuation, glintMask: masks.glint,
                                  width: width, height: height, glintStrength: glintStrength)
        }
        let glinting = lightMap(glintStrength: LightingPass.glintStrength)
        let plain = lightMap(glintStrength: 0)

        // The composite of the captures: the same base under each light map at
        // the capture ambient.
        let ambient: Float = 0.5
        let base = FixturePixels.rasterize(snapshot: snapshot, viewport: viewport,
                                           character: run.character, creatures: run.creatures,
                                           background: .cave(run.biomeName)).pixels
        var on = base
        FixturePixels.applyLightMap(to: &on, lightMap: glinting, width: width, height: height, ambient: ambient)
        var off = base
        FixturePixels.applyLightMap(to: &off, lightMap: plain, width: width, height: height, ambient: ambient)

        let scenePacked = LightingPass.packedLights(
            from: sceneLights,
            camera: LightingPass.projectionCamera(for: nil, viewport: viewport),
            width: width,
            height: height
        )
        let sceneMap = LightingPass.lightMap(
            packedLights: scenePacked, tileLists: LightTileLists(lights: scenePacked, width: width, height: height),
            attenuationMask: masks.attenuation, glintMask: masks.glint,
            width: width, height: height, glintStrength: LightingPass.glintStrength
        )
        var sceneCells = base
        FixturePixels.applyLightMap(to: &sceneCells, lightMap: sceneMap, width: width, height: height, ambient: ambient)
        XCTAssertEqual(sceneCells, ScenarioRender.litCells(run, viewport: viewport, frame: 0,
                                                           ambient: ScenarioRender.ambientLevel).cells,
                       "the rendered scenario shows the glinting composite")

        // The surface is the top row of the pool and nothing else; the camera
        // maps world (x, y) to texel (x, 71 - y).
        let surfaceRow = 20
        let surface = masks.glint.indices.filter {
            LightGlintMask.flags(masks.glint[$0]) & LightGlintMask.surfaceFlag != 0
        }
        XCTAssertEqual(surface, (34...123).map { (height - 1 - surfaceRow) * width + $0 })

        var thetas: [Double] = []
        var gains: [Double] = []
        for index in surface {
            let x = index % width
            for channel in index * 4..<index * 4 + 3 {
                XCTAssertLessThan(ambient + Float(glinting[channel]) / 255, 1,
                                  "x \(x) channel \(channel - index * 4) is unclipped")
            }
            // Angle between the flat surface's upward normal and the light.
            let theta = atan2(Double(abs(x - light.x)), Double(light.y - surfaceRow)) * 180 / .pi
            guard theta >= 75 else { continue }
            XCTAssertEqual(masks.glint[index], SIMD4(0, -4, Float(Material.water.rawValue), 1), "flat surface at x \(x)")
            XCTAssertGreaterThan(glinting[index * 4 + 2], plain[index * 4 + 2], "glint at x \(x)")
            thetas.append(theta)
            gains.append(Double(on[index * 4 + 2]) - Double(off[index * 4 + 2]))
        }
        XCTAssertGreaterThanOrEqual(thetas.count, 60)
        let meanGain = gains.reduce(0, +) / Double(max(1, gains.count))
        XCTAssertGreaterThanOrEqual(meanGain, 8, "mean composite blue gain of the grazing surface")
        print("WATER_GLINT T_stable=\(lastChange) surface=\(surface.count) grazing=\(thetas.count) "
              + "theta_min=\(thetas.min() ?? 0) theta_max=\(thetas.max() ?? 0) mean_blue_gain=\(meanGain) "
              + "blue_gain_min=\(gains.min() ?? 0) blue_gain_max=\(gains.max() ?? 0) "
              + "max_light_byte=\(surface.flatMap { glinting[$0 * 4..<$0 * 4 + 3] }.max() ?? 0)")

        if let directory = ProcessInfo.processInfo.environment["NOIRPX_WATER_GLINT_PNG_DIR"] {
            // Each cell as an 8x8 block, so the one-cell surface row can be seen.
            let scale = 8
            for (name, pixels) in [("on", on), ("off", off)] {
                var enlarged: [UInt8] = []
                enlarged.reserveCapacity(pixels.count * scale * scale)
                for y in 0..<height * scale {
                    for x in 0..<width * scale {
                        let offset = (y / scale * width + x / scale) * 4
                        enlarged.append(contentsOf: pixels[offset..<offset + 4])
                    }
                }
                try PNGWriter.write(enlarged, width: width * scale, height: height * scale,
                                    to: "\(directory)/water-glint-\(name).png")
            }
        }
    }

    // MARK: - emissive-self-light

    func testEmissiveSelfLightKeepsLoneEmittersReadable() throws {
        let scenario = SandboxScenario.emissiveSelfLight
        let fire = CellPosition(x: 112, y: 11), lava = CellPosition(x: 122, y: 9)
        func assertEmittersPresent(_ snapshot: SimulationSnapshot, tick: Int,
                                   file: StaticString = #filePath, line: UInt = #line) throws {
            XCTAssertEqual(try snapshot.material(at: fire), .fire, "fire at tick \(tick)", file: file, line: line)
            XCTAssertEqual(try snapshot.material(at: lava), .lava, "lava at tick \(tick)", file: file, line: line)
        }

        var runner = try SandboxRunner(scenario: scenario)
        try assertEmittersPresent(runner.run.simulation.snapshot, tick: 0)
        try assertEmittersReadable(scenario, run: runner.run)
        while !runner.isFinished {
            try runner.step()
            assertPlayerUnharmed(runner)
            try assertEmittersPresent(runner.run.simulation.snapshot, tick: runner.tick)
        }
        try assertEmittersReadable(scenario, run: runner.run)

        // The box ends on the last tick with fire: one more tick burns it out.
        var after = runner.run
        try after.advance(horizontal: 0, jump: false, heldJump: false, activeChunks: nil)
        XCTAssertEqual(try after.simulation.snapshot.material(at: fire), .empty, "the fire burns out on the next tick")
        XCTAssertEqual(try after.simulation.snapshot.material(at: lava), .lava)
    }

    /// The player's light misses both glowing cells, yet the light map raises
    /// each to the self-light floor, so each composites at no less than 0.65 of
    /// its unlit colour; a far rock cell keeps only the ambient.
    private func assertEmittersReadable(_ scenario: SandboxScenario, run: CaveRun,
                                        file: StaticString = #filePath, line: UInt = #line) throws {
        let snapshot = run.simulation.snapshot
        let cave = try XCTUnwrap(scenario.cave)
        let worldBounds = FixtureViewport.CellRange(x: 0...cave.worldWidth - 1, y: 0...cave.worldHeight - 1)
        let viewport = try XCTUnwrap(FixtureViewport(drawableWidth: 800, drawableHeight: 450,
                                                     center: cave.camera.center,
                                                     longEdgeCells: cave.camera.longEdgeCells,
                                                     worldBounds: worldBounds))
        let width = viewport.columns, height = viewport.rows
        XCTAssertEqual(width, 128, file: file, line: line)
        XCTAssertEqual(height, 72, file: file, line: line)

        var animationTracking = CreatureAnimationTracking()
        let frame = RenderFrameBuilder.make(
            snapshot: snapshot,
            character: run.character,
            witch: nil,
            creatures: run.creatures,
            blastFlash: snapshot.blastFlash,
            projectileSnapshots: snapshot.projectiles,
            debrisSnapshots: snapshot.debris,
            rigidBodySnapshots: snapshot.rigidBodies,
            animationTracking: &animationTracking
        )
        let ambient = frame.ambientLevel
        XCTAssertEqual(ambient, 0.15, accuracy: 1e-6, "game ambient", file: file, line: line)
        let playerLights = frame.lightSources.filter { $0.id == 0 }
        XCTAssertEqual(playerLights.map(\.radius), [110], "the player's light", file: file, line: line)

        // Player light alone, without the floor.
        let masks = LightingPass.lightMasks(snapshot: snapshot, viewport: viewport, residentChunks: nil)
        let packed = LightingPass.packedLights(
            from: playerLights,
            camera: LightingPass.projectionCamera(for: nil, viewport: viewport),
            width: width,
            height: height
        )
        let playerMap = LightingPass.lightMap(packedLights: packed,
                                              tileLists: LightTileLists(lights: packed, width: width, height: height),
                                              attenuationMask: masks.attenuation, glintMask: masks.glint,
                                              width: width, height: height, selfLightFloor: 0)
        let lightMap = FixturePixels.lightMapFromRenderFrame(renderFrame: frame, viewport: viewport, snapshot: snapshot,
                                                             residentChunks: nil)
        let unlit = FixturePixels.rasterize(snapshot: snapshot, viewport: viewport,
                                            character: run.character, creatures: run.creatures).pixels
        var lit = unlit
        FixturePixels.applyLightMap(to: &lit, lightMap: lightMap, width: width, height: height, ambient: ambient)

        // The camera maps world (x, y) to texel (x, 71 - y).
        func offset(_ cell: CellPosition) -> Int { ((height - 1 - cell.y) * width + cell.x) * 4 }
        for cell in [CellPosition(x: 112, y: 11), CellPosition(x: 122, y: 9)] {
            let texel = offset(cell)
            for channel in texel..<texel + 3 {
                let name = "\(cell) channel \(channel - texel)"
                XCTAssertEqual(playerMap[channel], 0, "player light reaches \(name)", file: file, line: line)
                XCTAssertGreaterThanOrEqual(lightMap[channel], 128, "self-light floor at \(name)", file: file, line: line)
                XCTAssertGreaterThanOrEqual(Double(lit[channel]), Double(unlit[channel]) * 0.65 - 2,
                                            "composite at \(name)", file: file, line: line)
            }
        }
        let rock = CellPosition(x: 94, y: 40)
        XCTAssertEqual(try snapshot.material(at: rock), .solid, file: file, line: line)
        let rockTexel = offset(rock)
        for channel in rockTexel..<rockTexel + 3 {
            XCTAssertEqual(lightMap[channel], 0, "no light on rock channel \(channel - rockTexel)", file: file, line: line)
            let ambientOnly = (Double(unlit[channel]) * Double(ambient)).rounded()
            XCTAssertEqual(Double(lit[channel]), ambientOnly, accuracy: 1,
                           "rock channel \(channel - rockTexel) keeps the ambient", file: file, line: line)
        }
    }

    // MARK: - turretmoth-bolt-hits-player

    func testTurretmothBoltLowersPlayerHealthOnce() throws {
        let scenario = SandboxScenario.turretmothBoltHitsPlayer
        var runner = try SandboxRunner(scenario: scenario)
        var health = runner.run.health
        var drops: [(tick: Int, amount: Int, cause: CaveRun.DamageCause?)] = []

        while !runner.isFinished {
            try runner.step()
            if runner.run.health < health {
                drops.append((runner.tick, health - runner.run.health, runner.run.lastDamageCause))
            }
            health = runner.run.health
        }

        XCTAssertEqual(drops.map(\.amount), [14], "exactly one hit")
        let hit = try XCTUnwrap(drops.first)
        XCTAssertEqual(hit.cause, .creatureProjectile)
        XCTAssertLessThanOrEqual(hit.tick, scenario.durationTicks - 15, "time box shows the aftermath of the hit")
        XCTAssertLessThanOrEqual(scenario.durationTicks - hit.tick, 30, "no idle tail")
        XCTAssertEqual(runner.run.outcome, .playing)
        let turret = try XCTUnwrap(runner.run.creatures.first { $0.kind == .turretmoth })
        XCTAssertEqual(turret.health, turret.maxHealth)
    }

    // MARK: - hexmage-volley

    func testHexmageVolleyHitsThePlayer() throws {
        let scenario = SandboxScenario.hexmageVolley
        var runner = try SandboxRunner(scenario: scenario)
        var health = runner.run.health
        var drops: [(tick: Int, amount: Int, cause: CaveRun.DamageCause?)] = []
        var boltIds: Set<UInt64> = []
        var castTicks: [Int] = []

        while !runner.isFinished {
            try runner.step()
            for bolt in runner.run.simulation.snapshot.projectiles where boltIds.insert(bolt.id).inserted {
                castTicks.append(runner.tick)
            }
            if runner.run.health < health {
                drops.append((runner.tick, health - runner.run.health, runner.run.lastDamageCause))
            }
            health = runner.run.health
        }

        XCTAssertEqual(castTicks, [9, 10, 11, 12, 47, 48, 49, 50], "the second volley leaves but does not land")
        XCTAssertEqual(drops.map(\.amount), [7, 7, 7, 7], "one volley hits, at ticks \(drops.map(\.tick))")
        XCTAssertEqual(drops.map(\.tick), [41, 42, 43, 44])
        XCTAssertEqual(drops.map(\.cause), Array(repeating: .creatureProjectile, count: 4))
        let lastHit = try XCTUnwrap(drops.last)
        XCTAssertLessThanOrEqual(lastHit.tick, scenario.durationTicks - 15, "time box shows the aftermath of the volley")
        XCTAssertLessThanOrEqual(scenario.durationTicks - lastHit.tick, 30, "no idle tail")
        XCTAssertEqual(runner.run.outcome, .playing)
    }

    // MARK: - perk-glass-cannon-melee-immunity

    func testGlassCannonShardKillsTheCrawlerWhoseBiteDoesNoHarm() throws {
        let scenario = SandboxScenario.perkGlassCannonMeleeImmunity
        var runner = try SandboxRunner(scenario: scenario)
        var biteTick: Int?
        var killTick: Int?

        while !runner.isFinished {
            try runner.step()
            XCTAssertEqual(runner.run.health, 100, "the bite does no harm, tick \(runner.tick)")
            if biteTick == nil, runner.run.creatures.contains(where: { $0.bitePauseRemaining > 0 }) {
                biteTick = runner.tick
            }
            if killTick == nil, runner.run.runKills == 1 { killTick = runner.tick }
        }

        let bite = try XCTUnwrap(biteTick, "the crawler bites inside the time box")
        let kill = try XCTUnwrap(killTick, "the crawler dies inside the time box")
        XCTAssertLessThan(bite, kill)
        XCTAssertLessThanOrEqual(kill, scenario.durationTicks - 15, "time box shows the aftermath of the kill")
        XCTAssertLessThanOrEqual(scenario.durationTicks - kill, 30, "no idle tail")

        let unperked = try runGlassCannonScenario(perks: [], ticks: kill)
        XCTAssertTrue(unperked.hurt, "without the perks the bite takes health before the kill tick")

        let immuneOnly = try runGlassCannonScenario(perks: [.meleeImmunity], ticks: kill)
        XCTAssertEqual(immuneOnly.run.runKills, 0, "without glass cannon the crawler survives the shard")
        XCTAssertEqual(immuneOnly.run.creatures.count, 1)
        XCTAssertGreaterThan(immuneOnly.run.creatures.first?.health ?? 0, 0)
    }

    /// The glass cannon scenario with only its perks replaced, stepped `ticks`
    /// times; `hurt` is whether the player ever lost health.
    private func runGlassCannonScenario(perks: [PerkType], ticks: Int) throws -> (run: CaveRun, hurt: Bool) {
        let base = SandboxScenario.perkGlassCannonMeleeImmunity
        let cave = try XCTUnwrap(base.cave)
        let layout = SandboxLayout(shapes: cave.layout.shapes, player: cave.layout.player,
                                   creatures: cave.layout.creatures, spells: cave.layout.spells, perks: perks)
        let scenario = SandboxScenario(id: base.id, title: base.title, summary: base.summary,
                                       durationTicks: base.durationTicks, durationRationale: base.durationRationale,
                                       worldWidth: cave.worldWidth, worldHeight: cave.worldHeight, seed: base.seed,
                                       layout: layout, inputs: base.inputs, camera: cave.camera)
        var runner = try SandboxRunner(scenario: scenario)
        var hurt = false
        for _ in 0..<ticks {
            try runner.step()
            if runner.run.health < 100 { hurt = true }
        }
        return (runner.run, hurt)
    }

    // MARK: - hazard-damage-ticks

    func testHazardDamageTicksLowersHealthEveryTick() throws {
        let scenario = SandboxScenario.hazardDamageTicks
        var runner = try SandboxRunner(scenario: scenario)
        var health = runner.run.health
        var dropTicks = 0
        var deathTick: Int?

        while !runner.isFinished {
            try runner.step()
            XCTAssertLessThanOrEqual(runner.run.health, health, "health never rises, tick \(runner.tick)")
            if deathTick == nil {
                if runner.run.health < health { dropTicks += 1 }
                if runner.run.outcome != .playing { deathTick = runner.tick }
            }
            health = runner.run.health
        }

        let death = try XCTUnwrap(deathTick, "the player dies inside the time box")
        XCTAssertGreaterThanOrEqual(dropTicks * 5, death * 4, "health drops on at least 80% of the ticks before death")
        XCTAssertEqual(runner.run.lastDamageCause, .lava)
        XCTAssertLessThanOrEqual(death, scenario.durationTicks - 15, "time box shows the aftermath of the death")
        XCTAssertLessThanOrEqual(scenario.durationTicks - death, 30, "no idle tail")
    }

    // MARK: - player-hazard-statuses

    func testPlayerHazardStatusesOutlastContact() throws {
        let scenario = SandboxScenario.playerHazardStatuses
        var runner = try SandboxRunner(scenario: scenario)
        var healthThousandths = runner.run.healthThousandths
        var contactTicks = 0
        var firstPoisonedTick: Int?
        var firstFreeTick: Int?
        var lastDropTick = 0
        var drops: [Int: Int] = [:]
        var poisonedAtFreeTick = false
        var slotClearedTick: Int?

        while !runner.isFinished {
            try runner.step()
            let run = runner.run
            let acid = CaveRun.hazardCellCounts(origin: run.character.position) {
                run.simulation.materialForGameplay(at: $0)
            }.acid
            let poison = run.playerStatuses[.poisoned]
            if acid > 0 { contactTicks += 1 }
            if poison != nil, firstPoisonedTick == nil {
                firstPoisonedTick = runner.tick
                XCTAssertEqual(poison?.source, .materialAcid)
            }
            if acid == 0, firstFreeTick == nil {
                firstFreeTick = runner.tick
                poisonedAtFreeTick = poison != nil
            }
            if poison == nil, firstPoisonedTick != nil, slotClearedTick == nil { slotClearedTick = runner.tick }
            if run.healthThousandths < healthThousandths { lastDropTick = runner.tick }
            drops[runner.tick] = healthThousandths - run.healthThousandths
            healthThousandths = run.healthThousandths
        }

        let poisonedTick = try XCTUnwrap(firstPoisonedTick)
        let freeTick = try XCTUnwrap(firstFreeTick)
        XCTAssertEqual(contactTicks, 12, "the player walks 12 ticks through the acid")
        XCTAssertEqual(poisonedTick, 1, "acid poisons the player on the first contact tick")
        XCTAssertEqual(freeTick, 13, "the step-up leaves the acid on tick 13")
        XCTAssertTrue(poisonedAtFreeTick, "poison outlasts the contact")
        for tick in poisonedTick...lastDropTick {
            XCTAssertGreaterThan(drops[tick] ?? 0, 0,"health falls on tick \(tick)")
        }
        XCTAssertEqual(lastDropTick, 251, "poison drains health until tick 251")
        XCTAssertEqual(slotClearedTick, lastDropTick, "the slot empties on the last drop tick")
        for tick in (lastDropTick + 1)...scenario.durationTicks {
            XCTAssertEqual(drops[tick], 0, "health is constant after the poison ends, tick \(tick)")
        }
        XCTAssertNil(runner.run.playerStatuses[.poisoned])
        XCTAssertEqual(runner.run.outcome, .playing)
        XCTAssertLessThanOrEqual(scenario.durationTicks - lastDropTick, 30, "no idle tail")
    }

    // MARK: - player-status-effects

    func testPlayerStatusEffectsShowsBurningThenWetThenStun() throws {
        let scenario = SandboxScenario.playerStatusEffects
        var runner = try SandboxRunner(scenario: scenario)
        var firstBurningTick: Int?
        var firstWetTick: Int?
        var burningAtFirstWet = false
        var stunTick: Int?
        var xByTick: [Int: Int] = [:]

        while !runner.isFinished {
            try runner.step()
            let run = runner.run
            let tick = runner.tick
            xByTick[tick] = run.character.position.x
            if run.playerStatuses[.burning] != nil, firstBurningTick == nil { firstBurningTick = tick }
            if run.playerStatuses[.wet] != nil, firstWetTick == nil {
                firstWetTick = tick
                burningAtFirstWet = run.playerStatuses[.burning] != nil
            }
            if firstWetTick != nil, run.playerStatuses[.stunned] != nil, stunTick == nil { stunTick = tick }
        }

        let burningTick = try XCTUnwrap(firstBurningTick, "the fire ignites the player")
        let wetTick = try XCTUnwrap(firstWetTick, "the water wets the player")
        let stunned = try XCTUnwrap(stunTick, "the blast stuns the wet player")
        XCTAssertLessThan(burningTick, wetTick)
        XCTAssertFalse(burningAtFirstWet, "water puts the fire out on the tick it wets the player")
        XCTAssertEqual(burningTick, 8, "tick the rationale names")
        XCTAssertEqual(wetTick, 30, "tick the rationale names")
        XCTAssertEqual(stunned, 41, "tick the rationale names")

        let xBlast = try XCTUnwrap(xByTick[stunned])
        for tick in (stunned + 1)...(stunned + 59) {
            XCTAssertEqual(xByTick[tick], xBlast, "the held move is blocked while stunned, tick \(tick)")
        }
        let walkTick = stunned + 60
        XCTAssertGreaterThan(try XCTUnwrap(xByTick[walkTick]), xBlast, "the player walks on when the stun ends")
        XCTAssertLessThan(walkTick, scenario.durationTicks)
        XCTAssertEqual(scenario.durationTicks, walkTick + 15, "no idle tail")
        XCTAssertEqual(runner.run.outcome, .playing)
    }

    // MARK: - creature-underpass-chase

    func testCreatureUnderpassChaseReachesPlayer() throws {
        let scenario = SandboxScenario.creatureUnderpassChase
        var runner = try SandboxRunner(scenario: scenario)
        var passedTick: Int?
        var attackTick: Int?
        while !runner.isFinished {
            try runner.step()
            let creature = try XCTUnwrap(runner.run.creatures.first)
            XCTAssertTrue(creature.alive, "tick \(runner.tick)")
            if runner.tick >= 5 {
                XCTAssertTrue(creature.state == .chase || creature.state == .attack,
                              "\(creature.state) at tick \(runner.tick)")
            }
            if passedTick == nil, creature.position.x > 71 { passedTick = runner.tick }
            if attackTick == nil, creature.state == .attack { attackTick = runner.tick }
        }
        let passed = try XCTUnwrap(passedTick, "the scuttler never passes x 71")
        let attacked = try XCTUnwrap(attackTick, "no attack within the time box")
        XCTAssertLessThan(passed, attacked)
        XCTAssertEqual(passed, 52, "tick the rationale names")
        XCTAssertEqual(attacked, 72, "tick the rationale names")
        XCTAssertEqual(scenario.durationTicks, attacked + 20, "no idle tail")
        XCTAssertLessThan(runner.run.health, runner.run.maxHealth, "the bite lands")
        XCTAssertEqual(runner.run.outcome, .playing)
    }

    // MARK: - jump-buffer-landing

    /// What a run of `scenario` shows: the advance index of each landing, of each
    /// jump (a tick that rose after the previous tick ended grounded) and the
    /// first completed tick at the highest y.
    private func jumpTimeline(_ scenario: SandboxScenario) throws -> (landings: [Int], jumps: [Int], apexTick: Int) {
        var runner = try SandboxRunner(scenario: scenario)
        var landings: [Int] = []
        var jumps: [Int] = []
        var previous = runner.run.character
        var apexY = previous.position.y
        var apexTick = 0
        while !runner.isFinished {
            try runner.step()
            let character = runner.run.character
            let advance = runner.tick - 1
            if character.landedThisTick { landings.append(advance) }
            if previous.grounded, character.position.y > previous.position.y { jumps.append(advance) }
            if character.position.y > apexY {
                apexY = character.position.y
                apexTick = runner.tick
            }
            previous = character
        }
        return (landings, jumps, apexTick)
    }

    func testJumpBufferLandingJumpsOnFirstGroundedTick() throws {
        let scenario = SandboxScenario.jumpBufferLanding
        let timeline = try jumpTimeline(scenario)
        let landing = 10
        let firstGrounded = 11
        XCTAssertEqual(timeline.landings, [landing], "one drop, one landing, advance index the rationale names")
        XCTAssertEqual(timeline.jumps.first, firstGrounded, "the buffered press fires on the first grounded tick")
        XCTAssertEqual(firstGrounded, landing + 1)
        XCTAssertLessThan(firstGrounded, scenario.durationTicks)
        XCTAssertEqual(scenario.inputs.map(\.tick), [firstGrounded - 4], "pressed while airborne, the oldest tick the buffer still holds")
        XCTAssertEqual(timeline.apexTick, 22, "tick the rationale names")
        XCTAssertEqual(scenario.durationTicks, timeline.apexTick + 2, "no idle tail")
        XCTAssertLessThan(try XCTUnwrap(scenario.cave).layout.player.y - 11, CaveRun.safeFallCells, "an unharmed drop")

        let cave = try XCTUnwrap(scenario.cave)
        let tooEarly = SandboxScenario(
            id: scenario.id, title: scenario.title, summary: scenario.summary,
            durationTicks: scenario.durationTicks, durationRationale: scenario.durationRationale,
            worldWidth: cave.worldWidth, worldHeight: cave.worldHeight, seed: scenario.seed,
            layout: cave.layout, inputs: [SandboxInput(tick: firstGrounded - 6, action: .jump)],
            camera: cave.camera
        )
        let early = try jumpTimeline(tooEarly)
        XCTAssertEqual(early.landings, [landing])
        XCTAssertEqual(early.jumps, [], "a press 6 ticks before the first grounded tick has left the buffer and never jumps")
    }

    // MARK: - liquid-current-carry

    /// The player's x displacement from the start after each completed tick,
    /// the completed tick of each landing, and the completed tick of the first
    /// displacement of at least `target` cells.
    private func currentCarry(_ scenario: SandboxScenario, target: Int) throws
        -> (displacements: [Int], landings: [Int], reachedTick: Int?) {
        var runner = try SandboxRunner(scenario: scenario)
        let startX = runner.run.character.position.x
        var displacements: [Int] = []
        var landings: [Int] = []
        var reachedTick: Int?
        while !runner.isFinished {
            try runner.step()
            let displacement = runner.run.character.position.x - startX
            displacements.append(displacement)
            if runner.run.character.landedThisTick { landings.append(runner.tick) }
            if reachedTick == nil, displacement >= target { reachedTick = runner.tick }
        }
        return (displacements, landings, reachedTick)
    }

    func testLiquidCurrentCarryMovesTheAirbornePlayerDownstream() throws {
        let scenario = SandboxScenario.liquidCurrentCarry
        let target = 9
        let carry = try currentCarry(scenario, target: target)
        for input in scenario.inputs {
            if case .move = input.action { XCTFail("the scenario scripts no move input: tick \(input.tick)") }
        }
        XCTAssertGreaterThanOrEqual(try XCTUnwrap(carry.displacements.last), target, "carried downstream by the current alone")
        XCTAssertEqual(carry.reachedTick, 39, "tick the rationale names")
        XCTAssertEqual(carry.landings, [25], "tick the rationale names")
        XCTAssertEqual(scenario.durationTicks, 40, "the measured tick rounded up to an even tick, no idle tail")
        XCTAssertEqual(scenario.durationTicks, ((try XCTUnwrap(carry.reachedTick) + 1) / 2) * 2)
        XCTAssertEqual(carry.displacements.first(where: { $0 > 0 }), 1, "the carry moves one cell at a time")
        XCTAssertEqual(carry.displacements, carry.displacements.sorted(), "downstream only")

        let cave = try XCTUnwrap(scenario.cave)
        let dryLayout = SandboxLayout(
            shapes: cave.layout.shapes.filter { $0.material != .water },
            player: cave.layout.player
        )
        let dry = SandboxScenario(
            id: scenario.id, title: scenario.title, summary: scenario.summary,
            durationTicks: scenario.durationTicks, durationRationale: scenario.durationRationale,
            worldWidth: cave.worldWidth, worldHeight: cave.worldHeight, seed: scenario.seed,
            layout: dryLayout, inputs: scenario.inputs.filter { $0.action == .jump },
            camera: cave.camera
        )
        let dryCarry = try currentCarry(dry, target: target)
        XCTAssertEqual(Set(dryCarry.displacements), [0], "the same hops without water never move sideways")
    }

    // MARK: - draw-many-volley

    func testDrawManyVolleyFiresTwoSpellsTogetherAndThirdOneStepLater() throws {
        let scenario = SandboxScenario.drawManyVolley
        var runner = try SandboxRunner(scenario: scenario)
        var firstSeen: [String: Int] = [:]
        var projectileIds: [String: Set<UInt64>] = [:]
        var lastInFlightTick = 0
        var lastFireTick = 0
        var sawWater = false
        var sawIce = false

        while !runner.isFinished {
            try runner.step()
            assertPlayerUnharmed(runner)
            let snapshot = runner.run.simulation.snapshot
            for projectile in snapshot.projectiles {
                projectileIds[projectile.blueprintId, default: []].insert(projectile.id)
                if firstSeen[projectile.blueprintId] == nil {
                    firstSeen[projectile.blueprintId] = runner.tick
                    XCTAssertEqual(projectile.age, 1, "\(projectile.blueprintId) is seen on its first tick of flight")
                }
            }
            let counts = materialCounts(snapshot)
            sawWater = sawWater || counts[.water, default: 0] > 0
            sawIce = sawIce || counts[.ice, default: 0] > 0
            if !snapshot.projectiles.isEmpty { lastInFlightTick = runner.tick }
            if counts[.fire, default: 0] > 0 { lastFireTick = runner.tick }
        }

        // The wand casts at tick 10; the sandbox wand has no cast delay, so
        // draw_many fires the two spells after it in that one step and the
        // third slot follows one step later.
        XCTAssertEqual(firstSeen["firebolt"], 11)
        XCTAssertEqual(firstSeen["ice_shard"], 11, "drawn together with the firebolt")
        XCTAssertEqual(firstSeen["waterjet"], 12, "the third spell is one step later")
        XCTAssertEqual(Set(projectileIds.keys), ["firebolt", "ice_shard", "waterjet"])
        for (blueprint, ids) in projectileIds {
            XCTAssertEqual(ids.count, 1, "\(blueprint) is cast exactly once")
        }
        XCTAssertTrue(sawWater, "the waterjet left water")
        XCTAssertTrue(sawIce, "the ice shard left ice")
        let final = runner.run.simulation.snapshot
        XCTAssertTrue(final.projectiles.isEmpty, "nothing is left in flight")
        XCTAssertEqual(materialCounts(final)[.fire, default: 0], 0, "the fire is out at the end of the time box")
        // Measured: the last projectile (the firebolt) is in flight at tick 46
        // and the fire it lights is last alight at tick 78.
        XCTAssertEqual(lastInFlightTick, 46)
        XCTAssertEqual(scenario.durationTicks, max(lastInFlightTick, lastFireTick) + 1,
                       "the time box ends on the first tick with nothing in flight and no fire")
    }

    // MARK: - wand-part-flags

    /// A projectile as first seen: its spell, the tick and its velocity.
    private struct FirstSight: Equatable {
        let blueprint: String
        let tick: Int
        let velocity: FixedPoint
    }

    /// Steps `scenario` to its end, returning every projectile's first sight in
    /// spawn order.
    private func firstSights(_ scenario: SandboxScenario) throws -> [FirstSight] {
        var runner = try SandboxRunner(scenario: scenario)
        var sights: [UInt64: FirstSight] = [:]
        while !runner.isFinished {
            try runner.step()
            for projectile in runner.run.simulation.snapshot.projectiles where sights[projectile.id] == nil {
                sights[projectile.id] = FirstSight(blueprint: projectile.blueprintId, tick: runner.tick,
                                                   velocity: projectile.velocity)
            }
        }
        return sights.sorted { $0.key < $1.key }.map { $0.value }
    }

    /// The first-tick velocity of `blueprint` cast straight at the scenario's
    /// aim, with no wand involved.
    private func straightVelocity(_ blueprint: String, in scenario: SandboxScenario) throws -> FixedPoint {
        var run = try SandboxRunner(scenario: scenario).run
        let aim = try XCTUnwrap(scenario.inputs.compactMap { input -> CellPosition? in
            guard case .castWand(let aim) = input.action else { return nil }
            return aim
        }.first)
        _ = run.castSpell(blueprint: try XCTUnwrap(RecipeRegistry.blueprintById[blueprint]),
                          origin: run.character.cameraCenter, toward: aim)
        try run.advance(horizontal: 0, jump: false, heldJump: false, activeChunks: nil)
        return try XCTUnwrap(run.simulation.snapshot.projectiles.first).velocity
    }

    /// The `wand-part-flags` scenario with `flag` removed from its parts.
    private func wandPartFlagsScenario(without flag: WandPartFlags) throws -> SandboxScenario {
        let scenario = SandboxScenario.wandPartFlags
        let cave = try XCTUnwrap(scenario.cave)
        let parts = cave.layout.wandParts.map { part in
            WandPart(partType: part.partType, tier: part.tier, statDeltas: part.statDeltas,
                     flags: part.flags.subtracting(flag), partId: part.partId)
        }
        return SandboxScenario(
            id: scenario.id, title: scenario.title, summary: scenario.summary,
            durationTicks: scenario.durationTicks, durationRationale: scenario.durationRationale,
            worldWidth: cave.worldWidth, worldHeight: cave.worldHeight, seed: scenario.seed,
            layout: SandboxLayout(shapes: cave.layout.shapes, player: cave.layout.player,
                                  spells: cave.layout.spells, wandParts: parts),
            inputs: scenario.inputs, camera: cave.camera
        )
    }

    func testWandPartFlagsCastsBothGroupsFreeStraightAndChained() throws {
        let scenario = SandboxScenario.wandPartFlags
        let wand = try SandboxRunner(scenario: scenario).wandController.wand
        XCTAssertEqual(wand.flags, .allKnown)
        XCTAssertEqual(wand.capacity, 4)
        XCTAssertEqual(wand.castDelayTicks, 20)
        let cheapest = try XCTUnwrap(wand.slots.compactMap { $0?.blueprint.manaCost }.min())
        XCTAssertLessThan(wand.manaMax, cheapest, "no spell is affordable without manaFree")
        XCTAssertGreaterThanOrEqual(wand.spreadDegrees, 30, "the cone is wide without noSpread")

        // One step casts two slots, each followed by a firebolt; the other two
        // slots follow after the cast delay.
        let group = ["waterjet", "firebolt", "ice_shard", "firebolt"]
        let sights = try firstSights(scenario)
        XCTAssertEqual(sights.map(\.blueprint), group + group)
        XCTAssertEqual(sights.map(\.tick), [11, 11, 11, 11, 32, 32, 32, 32])
        for sight in sights {
            XCTAssertEqual(sight.velocity, try straightVelocity(sight.blueprint, in: scenario),
                           "\(sight.blueprint) at tick \(sight.tick) has a zero aim offset")
        }
    }

    func testWandPartFlagsInteractionFinishesInsideTheTimeBox() throws {
        let scenario = SandboxScenario.wandPartFlags
        var runner = try SandboxRunner(scenario: scenario)
        var lastInFlightTick = 0
        var lastFireTick = 0
        var sawWater = false
        var sawIce = false

        while !runner.isFinished {
            try runner.step()
            assertPlayerUnharmed(runner)
            let snapshot = runner.run.simulation.snapshot
            let counts = materialCounts(snapshot)
            sawWater = sawWater || counts[.water, default: 0] > 0
            sawIce = sawIce || counts[.ice, default: 0] > 0
            if !snapshot.projectiles.isEmpty { lastInFlightTick = runner.tick }
            if counts[.fire, default: 0] > 0 { lastFireTick = runner.tick }
        }

        XCTAssertTrue(sawWater, "the waterjets left water")
        XCTAssertTrue(sawIce, "the ice shards left ice")
        let final = runner.run.simulation.snapshot
        XCTAssertTrue(final.projectiles.isEmpty, "nothing is left in flight")
        XCTAssertEqual(materialCounts(final)[.fire, default: 0], 0, "the fire is out at the end of the time box")
        // Measured: the second group's firebolts are in flight until tick 67 and
        // the fire they light is last alight at tick 99.
        XCTAssertEqual(lastInFlightTick, 67)
        XCTAssertEqual(scenario.durationTicks, max(lastInFlightTick, lastFireTick) + 1,
                       "the time box ends on the first tick with nothing in flight and no fire")
    }

    func testWandPartFlagsWithoutManaFreeCannotStartTheCast() throws {
        let control = try wandPartFlagsScenario(without: .manaFree)
        let manaMax = try SandboxRunner(scenario: control).wandController.wand.manaMax
        let cost = try XCTUnwrap(RecipeRegistry.blueprintById["waterjet"]).manaCost
        XCTAssertThrowsError(try firstSights(control)) { error in
            XCTAssertEqual(error as? SandboxError,
                           .wandCastFailed(tick: 10, result: .insufficientMana(required: cost, available: manaMax)))
        }
    }

    func testWandPartFlagsWithoutChainCastFiresOneSpellPerStep() throws {
        let sights = try firstSights(try wandPartFlagsScenario(without: .chainCast))
        let spells = sights.filter { $0.blueprint != "firebolt" }
        XCTAssertEqual(spells.map(\.blueprint), ["waterjet", "ice_shard", "waterjet", "ice_shard"])
        XCTAssertEqual(spells.map(\.tick), [11, 32, 53, 74], "the second spell comes 21 ticks later")
    }

    func testWandPartFlagsWithoutAlwaysCastFiresNoFirebolts() throws {
        let sights = try firstSights(try wandPartFlagsScenario(without: .alwaysCast))
        XCTAssertEqual(sights.map(\.blueprint), ["waterjet", "ice_shard", "waterjet", "ice_shard"])
    }

    func testWandPartFlagsWithoutNoSpreadScattersTheSpells() throws {
        let control = try wandPartFlagsScenario(without: .noSpread)
        var scattered = 0
        for sight in try firstSights(control) {
            let straight = try straightVelocity(sight.blueprint, in: control)
            if sight.blueprint == "firebolt" {
                XCTAssertEqual(sight.velocity, straight, "always-cast firebolts never spread")
            } else if sight.velocity != straight {
                scattered += 1
            }
        }
        XCTAssertEqual(scattered, 4, "every slotted spell leaves the aim line")
    }

    // MARK: - liquid-impact-splash

    private struct RecordedContact: Equatable, CustomStringConvertible {
        let tick: Int
        let material: Material
        let secondary: Material?
        let position: CellPosition

        var description: String {
            "(\(tick), .\(material), .\(secondary.map { "\($0)" } ?? "none"), \(position.x), \(position.y))"
        }
    }

    private final class ContactRecorder: AudioPlayback, @unchecked Sendable {
        private var _contacts: [RecordedContact] = []
        private let lock = NSLock()
        var contacts: [RecordedContact] { lock.withLock { _contacts } }

        func play(_ event: AudioEvent) {
            guard case .materialContact(let material, let secondary, let position, _, let tick) = event else { return }
            // The simulation starts one tick ahead of the runner.
            let contact = RecordedContact(tick: Int(tick) - 1, material: material, secondary: secondary, position: position)
            lock.withLock { _contacts.append(contact) }
        }
    }

    func testLiquidImpactSplashPlaysEachLanding() throws {
        let scenario = SandboxScenario.liquidImpactSplash
        var runner = try SandboxRunner(scenario: scenario)
        let recorder = ContactRecorder()
        runner.run.setAudioPlayback(recorder)
        while !runner.isFinished {
            try runner.step()
            assertPlayerUnharmed(runner)
        }

        func splash(_ tick: Int, _ material: Material, _ x: Int) -> RecordedContact {
            RecordedContact(tick: tick, material: material, secondary: .water, position: CellPosition(x: x, y: 19))
        }
        // Row 19 is the first above the still surface. A drop whose cells land
        // over two ticks plays in both.
        XCTAssertEqual(recorder.contacts, [
            splash(7, .sand, 33), splash(8, .sand, 32),
            splash(37, .water, 81), splash(38, .water, 82),
            splash(68, .sand, 33), splash(69, .sand, 32),
            splash(97, .water, 81),
        ])
        XCTAssertEqual(scenario.durationTicks, try XCTUnwrap(recorder.contacts.last).tick + 30,
                       "30 ticks show the last splash settling")
    }

    // MARK: - creature-species-gallery

    /// A species has walked once it moves this many columns from where it started.
    private static let galleryWalkColumns = 3

    func testCreatureSpeciesGalleryShowsEverySpeciesWalkingAndAttackingInFrame() throws {
        let scenario = SandboxScenario.creatureSpeciesGallery
        let cave = try XCTUnwrap(scenario.cave)
        let visible = try XCTUnwrap(ScenarioRender.caveViewport(cave, width: 640, height: 360)).visibleCellRange
        var runner = try SandboxRunner(scenario: scenario)
        let startColumns = Dictionary(uniqueKeysWithValues: runner.run.creatures.map { ($0.id, $0.position.x) })
        var lastColumns = startColumns
        var firstWalk: [Creature.Kind: Int] = [:]
        var firstAttack: [Creature.Kind: Int] = [:]
        while !runner.isFinished {
            try runner.step()
            for creature in runner.run.creatures where creature.alive {
                let moved = lastColumns.updateValue(creature.position.x, forKey: creature.id) != creature.position.x
                guard let start = startColumns[creature.id], creature.bodyCells.allSatisfy({ cell in
                    visible.x.contains(cell.x) && visible.y.contains(cell.y)
                }) else { continue }
                switch creature.state {
                case .attack, .windingUp:
                    if firstAttack[creature.kind] == nil { firstAttack[creature.kind] = runner.tick }
                case .idle, .wander, .chase, .fleeing:
                    if moved, abs(creature.position.x - start) >= Self.galleryWalkColumns, firstWalk[creature.kind] == nil {
                        firstWalk[creature.kind] = runner.tick
                    }
                case .dead:
                    break
                }
            }
        }

        for kind in Creature.Kind.allCases {
            if species(for: kind).attackMode != .stationaryTurret {
                XCTAssertNotNil(firstWalk[kind], "\(kind) never walks \(Self.galleryWalkColumns) columns in frame")
            }
            XCTAssertNotNil(firstAttack[kind], "\(kind) never attacks or winds up in frame")
        }
        XCTAssertEqual(runner.run.outcome, .playing, "the player survives")
        XCTAssertFalse(runner.run.isLevelComplete, "a completed level stands still")
        let lastRequired = try XCTUnwrap((Array(firstWalk.values) + firstAttack.values).max())
        XCTAssertEqual(scenario.durationTicks, lastRequired + 30, "30 ticks show the last attack through")
    }

    // MARK: - material-terrain-tiers

    func testMaterialTerrainTiersInteractionsWithinTimeBox() throws {
        var runner = try SandboxRunner(scenario: .materialTerrainTiers)
        let row = cells(x: 25...135, y: 20...39)
        let troughs: [(material: Material, x: Int)] = [
            (.topsoil, 44), (.sandstone, 60), (.volcanicRock, 76), (.denseRock, 92),
        ]
        var halfCorroded = [Int?](repeating: nil, count: troughs.count)
        var firstMelt: Int?
        var lastMelt = 0
        var permafrost = 100
        var coalIgnited: Int?
        var woodIgnited: Int?
        var coalBurnedOut: Int?
        var woodBurnedOut: Int?
        while !runner.isFinished {
            try runner.step()
            let snapshot = runner.run.simulation.snapshot
            let counts = materialCounts(snapshot)
            let burning = Set(try row.filter { try snapshot.thermalState(at: $0).isBurning }
                .map { try snapshot.material(at: $0) })
            if counts[.permafrost, default: 0] < permafrost {
                permafrost = counts[.permafrost, default: 0]
                firstMelt = firstMelt ?? runner.tick
                lastMelt = runner.tick
            }
            if coalIgnited == nil, burning.contains(.coal) { coalIgnited = runner.tick }
            if woodIgnited == nil, burning.contains(.wood) { woodIgnited = runner.tick }
            if coalBurnedOut == nil, counts[.coal, default: 0] == 0 { coalBurnedOut = runner.tick }
            if woodBurnedOut == nil, counts[.wood, default: 0] == 0 { woodBurnedOut = runner.tick }
            for (index, trough) in troughs.enumerated() where halfCorroded[index] == nil {
                let left = try cells(x: (trough.x + 1)...(trough.x + 10), y: 41...50)
                    .filter { try snapshot.material(at: $0) == trough.material }.count
                if left <= 20 { halfCorroded[index] = runner.tick }
            }
            assertPlayerUnharmed(runner)
        }
        // Measured: permafrost melts from tick 5 to 37, coal ignites at 2 and is
        // gone at 83, wood ignites at 3 and is gone at 112.
        XCTAssertLessThanOrEqual(try XCTUnwrap(firstMelt, "permafrost melted"), 5)
        XCTAssertLessThanOrEqual(lastMelt, 37)
        XCTAssertLessThanOrEqual(try XCTUnwrap(coalIgnited, "coal ignited"), 2)
        XCTAssertLessThanOrEqual(try XCTUnwrap(woodIgnited, "wood ignited"), 3)
        XCTAssertLessThanOrEqual(try XCTUnwrap(coalBurnedOut, "coal burned out"), 83)
        XCTAssertLessThanOrEqual(try XCTUnwrap(woodBurnedOut, "wood burned out"), 112)
        let final = runner.run.simulation.snapshot
        let standing = try row.map { try final.material(at: $0) }
        for material in [Material.sandstone, .topsoil, .denseRock, .volcanicRock, .metal, .glass] {
            XCTAssertEqual(standing.filter { $0 == material }.count, 100, "\(material) in the row is unchanged")
        }
        // The softer the tier, the sooner acid has eaten half of its trough.
        // Measured: topsoil at tick 6, sandstone 12, volcanic rock 35 and dense
        // rock 128.
        let halfTicks = try halfCorroded.map { try XCTUnwrap($0, "half of a trough corroded") }
        for (softer, harder) in zip(halfTicks, halfTicks.dropFirst()) {
            XCTAssertLessThan(softer, harder)
        }
        for (tick, measured) in zip(halfTicks, [6, 12, 35, 128]) {
            XCTAssertLessThanOrEqual(tick, measured)
        }
    }
}
