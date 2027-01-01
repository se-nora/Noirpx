import GamePresentation
@testable import SimulationCore
import XCTest

/// Gold in the streamed run: kill drops, gold cells, pickups and what they
/// keep across rooms, chunk eviction and worker counts.
final class StreamedRunGoldTests: XCTestCase {
    private let seed = StreamedRunTests.seed
    /// Cave Run's drop spread.
    private let spread = [0, 1, -1, 2]

    // MARK: - Fixtures

    /// A run on a three-row solid floor with open air around the spawn and in
    /// a walled band above it with its own floor, one tick after painting.
    private func makePadRun(workers: Int = 1, camera: inout StreamedRunCamera) throws -> StreamedRun {
        var run = try StreamedRun(seed: seed, workers: workers) { camera.residency(focus: $0) }
        for x in (run.spawn.x - 24)...(run.spawn.x + 24) {
            for y in (run.spawn.y - 3)..<run.spawn.y {
                XCTAssertTrue(try run.paint(.solid, at: CellPosition(x: x, y: y)))
            }
            for y in run.spawn.y..<(run.spawn.y + FixtureCharacter.height + 3) {
                let cell = CellPosition(x: x, y: y)
                if !run.character.contains(cell) {
                    XCTAssertTrue(try run.paint(.empty, at: cell))
                }
            }
        }
        for x in (run.spawn.x - 62)...(run.spawn.x + 62) {
            for y in (run.spawn.y + 17)...(run.spawn.y + 31) {
                let isOpen = y >= run.spawn.y + 20 && abs(x - run.spawn.x) <= 60
                XCTAssertTrue(try run.paint(isOpen ? .empty : .solid, at: CellPosition(x: x, y: y)))
            }
        }
        try step(&run, camera: &camera)
        XCTAssertEqual(run.runGold, 0, "the fixture starts without gold")
        return run
    }

    private func step(_ run: inout StreamedRun, camera: inout StreamedRunCamera) throws {
        try run.advance(horizontal: 0, jump: false) { camera.residency(focus: $0) }
    }

    /// The floor-level cell `offset` columns from the character's left column.
    private func floorCell(_ run: StreamedRun, _ offset: Int) -> CellPosition {
        CellPosition(x: run.character.position.x + offset, y: run.character.position.y)
    }

    /// Paints gold at `cells` and runs the tick that writes it.
    private func placeGold(_ cells: [CellPosition], in run: inout StreamedRun,
                           camera: inout StreamedRunCamera) throws {
        for cell in cells {
            XCTAssertTrue(try run.paint(.gold, at: cell))
        }
        try step(&run, camera: &camera)
        XCTAssertEqual(cells.map { run.contactMaterial(at: $0) }, cells.map { _ in Material.gold })
    }

    private func rebuilt(_ run: StreamedRun, world: StreamedWorld? = nil, magnet: Double = 1,
                         gold: StreamedGold? = nil) throws -> StreamedRun {
        var character = run.character
        character.perkGoldMagnetMultiplier = magnet
        return try StreamedRun(restoring: run.start, world: world ?? run.world, character: character,
                               vitals: run.vitals, usedSanctuaries: run.usedSanctuaries, gold: gold ?? run.gold,
                               killed: run.creaturePopulation.killed)
    }

    private func onePickup(at position: CellPosition, amount: Int = 3) -> StreamedGold {
        StreamedGold(total: 0, pickups: [PickupEntity(id: 1, drop: .gold(amount: amount), position: position)],
                     nextPickupId: 2)
    }

    private func drops(of creature: Creature, deathTick: UInt64) -> [LootDrop] {
        LootTable.drops(for: species(for: creature.kind), carriedFlask: creature.carriedFlask,
                        seed: LootTable.seed(runSeed: seed, creatureId: creature.id, deathTick: deathTick))
    }

    private func goldDrops(of creature: Creature, deathTick: UInt64) -> [LootDrop] {
        drops(of: creature, deathTick: deathTick).filter {
            if case .gold(let amount) = $0 { return amount > 0 }
            return false
        }
    }

    /// The first creature of `kind` at `position` whose death on `deathTick`
    /// drops `count` gold entries.
    private func deadCreature(_ kind: Creature.Kind, at position: CellPosition, deathTick: UInt64,
                              goldEntries count: Int, after lastId: UInt64 = 0) throws -> Creature {
        try XCTUnwrap((lastId + 1...lastId + 500).lazy
            .map { Creature(id: $0, kind: kind, position: position) }
            .first { self.goldDrops(of: $0, deathTick: deathTick).count == count })
    }

    // MARK: - Kill drops

    /// Kills a creature whose loot holds `goldEntries` gold entries and follows
    /// it until it leaves the list: it drops them once, on its death tick.
    private func assertKillPaysOnce(_ kind: Creature.Kind, goldEntries: Int, in run: inout StreamedRun,
                                    camera: inout StreamedRunCamera) throws {
        let origin = CellPosition(x: run.spawn.x - 40, y: run.spawn.y + 20)
        let id = run.testAddCreature(kind: kind, position: origin)
        XCTAssertNotEqual(id, 0)
        var waited = 0
        while let creature = run.creatures.first(where: { $0.id == id }),
              goldDrops(of: creature, deathTick: run.currentTick + 1).count != goldEntries, waited < 300 {
            try step(&run, camera: &camera)
            waited += 1
        }
        let alive = try XCTUnwrap(run.creatures.first { $0.id == id })
        XCTAssertEqual(goldDrops(of: alive, deathTick: run.currentTick + 1).count, goldEntries)
        let before = run.pickups
        let nextId = run.gold.nextPickupId

        run.testKillCreature(id: id)
        try step(&run, camera: &camera)
        let dead = try XCTUnwrap(run.creaturePopulation.stepDeaths.first { $0.id == id })
        XCTAssertEqual(run.creaturePopulation.stepDeaths.map(\.id), [id])
        let expected = goldDrops(of: alive, deathTick: run.currentTick)
        let added = run.pickups.filter { $0.id >= nextId }
        XCTAssertEqual(added.map(\.drop), expected)
        XCTAssertEqual(added.map(\.id), (0..<UInt64(goldEntries)).map { nextId + $0 })
        XCTAssertEqual(run.pickups.count, before.count + goldEntries)
        let all = drops(of: alive, deathTick: run.currentTick)
        let columns = all.indices.filter { expected.contains(all[$0]) }.map { dead.center.x + spread[$0] }
        XCTAssertEqual(added.map(\.position.x), columns)
        // The pickup step of the spawn tick already moved each drop one cell.
        XCTAssertEqual(added.map(\.position.y), added.map { _ in dead.position.y + dead.height - 1 })
        XCTAssertEqual(added.map(\.remainingTicks), added.map { _ in PickupEntity.lifetimeTicks - 1 })
        XCTAssertEqual(run.runGold, 0)

        let count = run.pickups.count
        let idAfterDeath = run.gold.nextPickupId
        var ticks = 0
        while run.creatures.contains(where: { $0.id == id }), ticks < 300 {
            try step(&run, camera: &camera)
            ticks += 1
            XCTAssertFalse(run.creaturePopulation.stepDeaths.contains { $0.id == id })
            XCTAssertEqual(run.pickups.count, count)
            XCTAssertEqual(run.gold.nextPickupId, idAfterDeath)
            XCTAssertEqual(run.runGold, 0)
        }
        XCTAssertFalse(run.creatures.contains { $0.id == id }, "the death pose ends")
    }

    func testKillWithRolledGoldDropsBothEntriesOnce() throws {
        var camera = StreamedRunCamera()
        var run = try makePadRun(camera: &camera)
        try assertKillPaysOnce(.crawler, goldEntries: 2, in: &run, camera: &camera)
    }

    func testKillDiscardsTheCarriedFlaskAndDropsTheGuaranteedGold() throws {
        XCTAssertNotNil(Creature(id: 1, kind: .healmender, position: CellPosition(x: 0, y: -100)).carriedFlask)
        var camera = StreamedRunCamera()
        var run = try makePadRun(camera: &camera)
        try assertKillPaysOnce(.healmender, goldEntries: 1, in: &run, camera: &camera)
    }

    func testDropsSpreadAboveTheDeadCreatureKeepingDiscardedPlaces() throws {
        let position = CellPosition(x: 500, y: -600)
        let crawler = try deadCreature(.crawler, at: position, deathTick: 9, goldEntries: 2)
        var gold = StreamedGold()
        gold.spawnDrops(of: [crawler], runSeed: seed, deathTick: 9)
        let row = position.y + crawler.height
        XCTAssertEqual(gold.pickups.map(\.position),
                       [CellPosition(x: crawler.center.x, y: row), CellPosition(x: crawler.center.x + 1, y: row)])

        let mender = try deadCreature(.healmender, at: position, deathTick: 9, goldEntries: 2)
        var menderGold = StreamedGold()
        menderGold.spawnDrops(of: [mender], runSeed: seed, deathTick: 9)
        XCTAssertEqual(menderGold.pickups.map(\.position.x), [mender.center.x + 1, mender.center.x - 1],
                       "the discarded flask keeps the first place of the spread")
        XCTAssertEqual(menderGold.pickups.map(\.id), [1, 2])
    }

    func testDropsAreClampedToTheWorld() throws {
        let cells = StreamedWorld.worldCells
        let left = Creature(id: 1, kind: .crawler, position: CellPosition(x: cells.minX - 20, y: cells.maxY))
        let right = Creature(id: 2, kind: .crawler, position: CellPosition(x: cells.maxX, y: cells.maxY))
        var gold = StreamedGold()
        gold.spawnDrops(of: [left, right], runSeed: seed, deathTick: 9)
        XCTAssertTrue(gold.pickups.allSatisfy { cells.contains($0.position) })
        XCTAssertEqual(gold.pickups.first?.position, CellPosition(x: cells.minX, y: cells.maxY))
        XCTAssertEqual(gold.pickups.last?.position, CellPosition(x: cells.maxX, y: cells.maxY))
    }

    func testTheTwentyFifthPickupEvictsTheOldest() throws {
        var gold = StreamedGold()
        var lastId: UInt64 = 0
        for _ in 0...CaveRun.maxLivePickups {
            let dead = try deadCreature(.crawler, at: CellPosition(x: 500, y: -600), deathTick: 9,
                                        goldEntries: 1, after: lastId)
            lastId = dead.id
            gold.spawnDrops(of: [dead], runSeed: seed, deathTick: 9)
        }
        XCTAssertEqual(gold.pickups.map(\.id), Array(2...25))
        XCTAssertEqual(gold.nextPickupId, 26)
    }

    // MARK: - Pickups

    private let body = FixtureCharacter(position: CellPosition(x: 100, y: -200)).bodyRect

    func testPickupFallsOneCellPerTickAndHoldsWhileAgeing() {
        let start = CellPosition(x: 300, y: -100)
        var gold = onePickup(at: start)
        for _ in 0..<3 {
            gold.advancePickups(body: body, radius: 1) { _ in .empty }
        }
        XCTAssertEqual(gold.pickups.map(\.position), [CellPosition(x: 300, y: -103)])
        gold.advancePickups(body: body, radius: 1) { _ in .solid }
        gold.advancePickups(body: body, radius: 1) { _ in nil }
        XCTAssertEqual(gold.pickups.map(\.position), [CellPosition(x: 300, y: -103)])
        XCTAssertEqual(gold.pickups.map(\.remainingTicks), [PickupEntity.lifetimeTicks - 5])

        let bottom = CellPosition(x: 300, y: StreamedWorld.worldCells.minY)
        var lowest = onePickup(at: bottom)
        lowest.advancePickups(body: body, radius: 1) { _ in .empty }
        XCTAssertEqual(lowest.pickups.map(\.position), [bottom])
    }

    func testPickupCollectsWithinTheMagnetRadius() {
        var character = FixtureCharacter(position: CellPosition(x: 100, y: -200))
        for (magnet, reach) in [(1.0, 1), (2.0, 2)] {
            character.perkGoldMagnetMultiplier = magnet
            let radius = StreamedGold.collectRadius(of: character)
            XCTAssertEqual(radius, reach)
            var inside = onePickup(at: CellPosition(x: body.maxX + reach, y: body.maxY + reach))
            inside.advancePickups(body: body, radius: radius) { _ in .solid }
            XCTAssertEqual(inside.total, 3, "magnet \(magnet)")
            XCTAssertTrue(inside.pickups.isEmpty)
            var outside = onePickup(at: CellPosition(x: body.maxX + reach + 1, y: body.minY))
            outside.advancePickups(body: body, radius: radius) { _ in .solid }
            XCTAssertEqual(outside.total, 0, "magnet \(magnet)")
            XCTAssertEqual(outside.pickups.count, 1)
        }
    }

    func testPickupExpiresAfterItsLifetime() {
        var gold = onePickup(at: CellPosition(x: 300, y: -100))
        for _ in 1..<PickupEntity.lifetimeTicks {
            gold.advancePickups(body: body, radius: 1) { _ in .solid }
        }
        XCTAssertEqual(gold.pickups.map(\.remainingTicks), [1])
        gold.advancePickups(body: body, radius: 1) { _ in .solid }
        XCTAssertTrue(gold.pickups.isEmpty)
        XCTAssertEqual(gold.total, 0)
    }

    func testTotalSaturates() {
        var gold = StreamedGold(total: Int.max - 2, pickups: [], nextPickupId: 1)
        gold.credit(5)
        XCTAssertEqual(gold.total, Int.max)
    }

    func testRunCollectsAPickupFallingIntoReach() throws {
        var camera = StreamedRunCamera()
        var run = try makePadRun(camera: &camera)
        let above = CellPosition(x: run.character.position.x + FixtureCharacter.width,
                                 y: run.character.position.y + 4)
        run = try rebuilt(run, gold: onePickup(at: above))
        try step(&run, camera: &camera)
        XCTAssertEqual(run.runGold, 3)
        XCTAssertTrue(run.pickups.isEmpty)
    }

    func testPickupHoldsAboveANonResidentChunkAndFallsAboveAResidentEmptyCell() throws {
        var camera = StreamedRunCamera()
        var run = try StreamedRun(seed: seed) { camera.residency(focus: $0) }
        var resident = run.residentChunks
        var settled = 0
        for _ in 0..<300 where settled < 5 {
            try step(&run, camera: &camera)
            settled = run.residentChunks == resident ? settled + 1 : 0
            resident = run.residentChunks
        }
        XCTAssertEqual(settled, 5, "residency settles")

        let home = ChunkPosition(cell: run.character.position)
        let edge = try XCTUnwrap(resident
            .filter { !resident.contains(ChunkPosition(x: $0.x, y: $0.y - 1)) && $0.y * 64 > StreamedWorld.worldCells.minY }
            .max { (abs($0.x - home.x), $0.x, $0.y) < (abs($1.x - home.x), $1.x, $1.y) })
        let below = ChunkPosition(x: edge.x, y: edge.y - 1)
        let cell = CellPosition(x: edge.x * 64 + 32, y: edge.y * 64)
        XCTAssertEqual(ChunkPosition(cell: cell), edge)
        XCTAssertEqual(ChunkPosition(cell: CellPosition(x: cell.x, y: cell.y - 1)), below)
        var held = try rebuilt(run, gold: onePickup(at: cell))
        var heldCamera = camera
        try step(&held, camera: &heldCamera)
        XCTAssertFalse(held.residentChunks.contains(below))
        XCTAssertEqual(held.pickups.map(\.position), [cell])
        XCTAssertEqual(held.pickups.map(\.remainingTicks), [PickupEntity.lifetimeTicks - 1])

        let body = run.character.bodyRect
        let open = try XCTUnwrap(resident.sorted { ($0.x, $0.y) < ($1.x, $1.y) }.lazy.flatMap { chunk in
            (1..<63).lazy.flatMap { dy in
                (1..<63).lazy.map { dx in CellPosition(x: chunk.x * 64 + dx, y: chunk.y * 64 + dy) }
            }
        }.first { candidate in
            abs(candidate.x - body.minX) > 16 && (-1...1).allSatisfy { dx in
                (-2...0).allSatisfy { dy in
                    run.contactMaterial(at: CellPosition(x: candidate.x + dx, y: candidate.y + dy)) == .empty
                }
            }
        })
        var falling = try rebuilt(run, gold: onePickup(at: open))
        try step(&falling, camera: &camera)
        XCTAssertEqual(falling.pickups.map(\.position), [CellPosition(x: open.x, y: open.y - 1)])
    }

    // MARK: - Gold cells

    func testEachGoldCellPaysOneAndEmpties() throws {
        var camera = StreamedRunCamera()
        var run = try makePadRun(camera: &camera)
        let cells = [floorCell(run, -1), floorCell(run, FixtureCharacter.width)]
        try placeGold(cells, in: &run, camera: &camera)
        XCTAssertEqual(run.runGold, 0, "gold written this tick was not in reach before it")
        try step(&run, camera: &camera)
        XCTAssertEqual(run.runGold, 2)
        XCTAssertEqual(cells.map { run.contactMaterial(at: $0) }, [.empty, .empty])
        for _ in 0..<10 {
            try step(&run, camera: &camera)
        }
        XCTAssertEqual(run.runGold, 2)

        try run.enqueuePaintStroke(from: cells[1], to: cells[1], radius: 1, material: .gold)
        try step(&run, camera: &camera)
        let body = run.character.bodyRect
        let painted = (body.minX - 1...body.maxX + 1).flatMap { x in
            (body.minY - 1...body.maxY + 1).map { CellPosition(x: x, y: $0) }
        }.filter { run.contactMaterial(at: $0) == .gold }
        XCTAssertFalse(painted.isEmpty)
        try step(&run, camera: &camera)
        XCTAssertEqual(run.runGold, 2 + painted.count, "brush-painted gold counts")
    }

    func testGoldCellReachFollowsTheMagnet() throws {
        var camera = StreamedRunCamera()
        var run = try makePadRun(camera: &camera)
        let width = FixtureCharacter.width
        let near = [floorCell(run, -1), floorCell(run, width)]
        let middle = [floorCell(run, -2), floorCell(run, width + 1)]
        let far = [floorCell(run, -3), floorCell(run, width + 2)]
        try placeGold(near + middle + far, in: &run, camera: &camera)
        try step(&run, camera: &camera)
        XCTAssertEqual(run.runGold, 2)
        XCTAssertEqual((middle + far).map { run.contactMaterial(at: $0) }, [.gold, .gold, .gold, .gold])

        run = try rebuilt(run, magnet: 2)
        try step(&run, camera: &camera)
        XCTAssertEqual(run.runGold, 4)
        XCTAssertEqual(middle.map { run.contactMaterial(at: $0) }, [.empty, .empty])
        XCTAssertEqual(far.map { run.contactMaterial(at: $0) }, [.gold, .gold])
    }

    func testSandStrokeOverACollectedCellStillPaysAndIsErased() throws {
        var camera = StreamedRunCamera()
        var run = try makePadRun(camera: &camera)
        let cell = floorCell(run, FixtureCharacter.width)
        let beside = floorCell(run, FixtureCharacter.width + 1)
        try placeGold([cell], in: &run, camera: &camera)
        try run.enqueuePaintStroke(from: cell, to: beside, radius: 1, material: .sand)
        try step(&run, camera: &camera)
        XCTAssertEqual(run.runGold, 1)
        XCTAssertNotEqual(run.contactMaterial(at: cell), .gold)
        XCTAssertEqual(run.contactMaterial(at: beside), .sand, "the stroke ran")
        try step(&run, camera: &camera)
        XCTAssertEqual(run.runGold, 1)
    }

    func testSanctuaryWallStrokeOverACollectedCellPaysOnceAndStays() throws {
        var camera = StreamedRunCamera()
        var run = try makePadRun(camera: &camera)
        let cell = floorCell(run, FixtureCharacter.width)
        let beside = floorCell(run, FixtureCharacter.width + 1)
        try placeGold([cell], in: &run, camera: &camera)
        try run.enqueuePaintStroke(from: cell, to: beside, radius: 1, material: .sanctuaryWall)
        try step(&run, camera: &camera)
        XCTAssertEqual(run.runGold, 1)
        XCTAssertEqual(run.contactMaterial(at: cell), .sanctuaryWall)
        XCTAssertEqual(run.contactMaterial(at: beside), .sanctuaryWall, "the stroke ran")
        try step(&run, camera: &camera)
        XCTAssertEqual(run.runGold, 1)
        XCTAssertEqual(run.contactMaterial(at: cell), .sanctuaryWall)
    }

    /// Queues `spell` spell commands and `plain` plain ones for the next tick
    /// on a copy of the world, each rewriting an open-air cell with what it
    /// holds.
    private func crowded(_ run: StreamedRun, spell: Int, plain: Int, magnet: Double = 1) throws -> StreamedRun {
        var world = run.world
        for index in 0..<(spell + plain) {
            let cell = CellPosition(x: run.spawn.x + 8 + index % 16, y: run.spawn.y + index / 16 % 10)
            try world.enqueue(SimulationCommand(tick: run.currentTick + 1, position: cell,
                                                material: run.contactMaterial(at: cell),
                                                isSpellCommand: index < spell))
        }
        return try rebuilt(run, world: world, magnet: magnet)
    }

    func testAFullSpellBudgetLeavesGoldForTheNextTick() throws {
        var camera = StreamedRunCamera()
        var run = try makePadRun(camera: &camera)
        let cell = floorCell(run, FixtureCharacter.width)
        try placeGold([cell], in: &run, camera: &camera)
        run = try crowded(run, spell: Simulation.maxSpellCommandsPerTick, plain: 0)
        try step(&run, camera: &camera)
        XCTAssertEqual(run.runGold, 0)
        XCTAssertEqual(run.contactMaterial(at: cell), .gold)
        try step(&run, camera: &camera)
        XCTAssertEqual(run.runGold, 1)
        XCTAssertEqual(run.contactMaterial(at: cell), .empty)
        try step(&run, camera: &camera)
        XCTAssertEqual(run.runGold, 1)
    }

    func testCreditEqualsRemovedCellsOnAnOverfullTick() throws {
        var camera = StreamedRunCamera()
        var run = try makePadRun(camera: &camera)
        let width = FixtureCharacter.width
        let cells = [floorCell(run, -2), floorCell(run, -1), floorCell(run, width), floorCell(run, width + 1)]
        try placeGold(cells, in: &run, camera: &camera)
        run = try crowded(run, spell: Simulation.maxSpellCommandsPerTick - 2, plain: 40, magnet: 2)
        try step(&run, camera: &camera)
        XCTAssertEqual(run.runGold, 2)
        XCTAssertEqual(cells.filter { run.contactMaterial(at: $0) == .empty }.count, 2)
        try step(&run, camera: &camera)
        XCTAssertEqual(run.runGold, 4)
        XCTAssertEqual(cells.filter { run.contactMaterial(at: $0) == .empty }.count, 4)
    }

    func testAFailedWorldStepKeepsGoldAndQueuedCommands() throws {
        var camera = StreamedRunCamera()
        var run = try makePadRun(camera: &camera)
        let cell = floorCell(run, FixtureCharacter.width)
        try placeGold([cell], in: &run, camera: &camera)
        run = try rebuilt(run, gold: onePickup(at: CellPosition(x: run.spawn.x + 12, y: run.spawn.y + 5)))
        XCTAssertTrue(try run.paint(.sand, at: CellPosition(x: run.spawn.x + 20, y: run.spawn.y)))
        let gold = run.gold
        let commands = run.world.simulation.pendingCommands

        XCTAssertThrowsError(try run.advance(horizontal: 0, jump: false) { focus in
            (camera.residency(focus: focus).visible, [:])
        })
        XCTAssertEqual(run.gold, gold)
        XCTAssertEqual(run.world.simulation.pendingCommands, commands)
        XCTAssertEqual(run.contactMaterial(at: cell), .gold)

        try step(&run, camera: &camera)
        XCTAssertEqual(run.runGold, 1)
    }

    // MARK: - Death

    func testNothingIsCollectedFallsOrAgesAfterDeath() throws {
        var camera = StreamedRunCamera()
        var run = try makePadRun(camera: &camera)
        let cell = floorCell(run, FixtureCharacter.width)
        try placeGold([cell], in: &run, camera: &camera)
        run.testDamage(1_000, cause: .contact)
        XCTAssertEqual(run.vitals.outcome, .died)
        let gold = onePickup(at: CellPosition(x: cell.x, y: cell.y + 4))
        run = try rebuilt(run, gold: gold)
        for _ in 0..<5 {
            try step(&run, camera: &camera)
        }
        XCTAssertEqual(run.gold, gold)
        XCTAssertEqual(run.contactMaterial(at: cell), .gold)
    }

    func testAKillOnTheDeathTickLeavesItsDropFrozen() throws {
        var camera = StreamedRunCamera()
        var run = try makePadRun(camera: &camera)
        let victim = run.testAddCreature(kind: .crawler,
                                         position: CellPosition(x: run.spawn.x - 40, y: run.spawn.y + 20))
        XCTAssertNotEqual(victim, 0)
        run.testSetHealth(1)
        XCTAssertNotEqual(run.testAddCreature(kind: .crawler,
                                              position: floorCell(run, FixtureCharacter.width + 3)), 0)
        var bitten = false
        for _ in 0..<120 where !bitten {
            var probe = run
            var probeCamera = camera
            try step(&probe, camera: &probeCamera)
            bitten = probe.vitals.outcome == .died
            if !bitten {
                run = probe
                camera = probeCamera
            }
        }
        XCTAssertTrue(bitten, "the crawler bites")

        run.testKillCreature(id: victim)
        try step(&run, camera: &camera)
        XCTAssertEqual(run.vitals.outcome, .died)
        let dead = try XCTUnwrap(run.creaturePopulation.stepDeaths.first { $0.id == victim })
        let dropped = run.pickups
        XCTAssertFalse(dropped.isEmpty)
        XCTAssertEqual(dropped.map(\.position.y), dropped.map { _ in dead.position.y + dead.height })
        XCTAssertEqual(dropped.map(\.remainingTicks), dropped.map { _ in PickupEntity.lifetimeTicks })
        for _ in 0..<5 {
            try step(&run, camera: &camera)
        }
        XCTAssertEqual(run.pickups, dropped)
        XCTAssertEqual(run.runGold, 0)
    }

    // MARK: - Rooms, chunks and workers

    func testEnteringASanctuaryKeepsTheTotalAndCollectionWorksInside() throws {
        let room = StreamedWorldGenerator(seed: seed).sanctuaries[0]
        var camera = StreamedRunCamera()
        var run = try StreamedRun(seed: seed, start: .corridor(depth: room.crossingDepth)) {
            camera.residency(focus: $0)
        }
        run = try rebuilt(run, gold: StreamedGold(total: 7, pickups: [], nextPickupId: 1))
        try step(&run, camera: &camera)
        XCTAssertEqual(run.sanctuaryIndex, 0)
        XCTAssertEqual(run.usedSanctuaries, 0b1)
        XCTAssertEqual(run.runGold, 7)

        let above = CellPosition(x: run.character.position.x + FixtureCharacter.width,
                                 y: run.character.position.y + 4)
        run = try rebuilt(run, gold: StreamedGold(total: 7, pickups: onePickup(at: above).pickups,
                                                  nextPickupId: 2))
        try step(&run, camera: &camera)
        XCTAssertEqual(run.sanctuaryIndex, 0)
        XCTAssertEqual(run.runGold, 10)
    }

    func testACollectedCellStaysEmptyAfterItsChunkIsEvictedAndReinstalled() throws {
        var camera = StreamedRunCamera()
        var run = try makePadRun(camera: &camera)
        let cell = floorCell(run, FixtureCharacter.width)
        try placeGold([cell], in: &run, camera: &camera)
        try step(&run, camera: &camera)
        XCTAssertEqual(run.runGold, 1)

        let chunk = ChunkPosition(cell: cell)
        var world = run.world
        var focus = run.focus
        func move(by dx: Int) throws -> StreamedWorld.StepReport {
            focus = CellPosition(x: focus.x + dx, y: focus.y)
            let input = camera.residency(focus: focus)
            return try world.advance(focus: focus, visible: input.visible, priorities: input.priorities)
        }
        let speed = StreamedWorld.maxFocusStepPerTick
        for _ in 0..<400 where world.isResident(chunk) {
            _ = try move(by: speed)
        }
        XCTAssertFalse(world.isResident(chunk))
        XCTAssertNotNil(world.store.chunk(at: chunk))
        var fromStore = false
        for _ in 0..<600 where focus != run.focus || !world.isResident(chunk) {
            let report = try move(by: -min(speed, focus.x - run.focus.x))
            fromStore = fromStore || report.installedFromStore.contains(chunk)
        }
        XCTAssertTrue(fromStore)

        run = try rebuilt(run, world: world)
        XCTAssertEqual(run.contactMaterial(at: cell), .empty)
        for _ in 0..<5 {
            try step(&run, camera: &camera)
        }
        XCTAssertEqual(run.runGold, 1)
    }

    func testWorkerCountsAgreeOnGoldPickupsAndDigest() throws {
        var cameras = [StreamedRunCamera(), StreamedRunCamera()]
        var one = try makePadRun(workers: 1, camera: &cameras[0])
        var four = try makePadRun(workers: 4, camera: &cameras[1])
        let cells = [floorCell(one, -1), floorCell(one, FixtureCharacter.width)]
        let origin = CellPosition(x: one.spawn.x - 40, y: one.spawn.y + 20)
        for cell in cells {
            XCTAssertTrue(try one.paint(.gold, at: cell))
            XCTAssertTrue(try four.paint(.gold, at: cell))
        }
        let victim = one.testAddCreature(kind: .crawler, position: origin)
        XCTAssertEqual(four.testAddCreature(kind: .crawler, position: origin), victim)
        XCTAssertNotEqual(victim, 0)
        for tick in 0..<60 {
            if tick == 5 {
                one.testKillCreature(id: victim)
                four.testKillCreature(id: victim)
            }
            try step(&one, camera: &cameras[0])
            try step(&four, camera: &cameras[1])
            XCTAssertEqual(one.runGold, four.runGold, "tick \(tick)")
            XCTAssertEqual(one.pickups, four.pickups, "tick \(tick)")
            XCTAssertEqual(one.stateDigest, four.stateDigest, "tick \(tick)")
        }
        XCTAssertEqual(one.runGold, 2)
        XCTAssertFalse(one.pickups.isEmpty)
    }
}
