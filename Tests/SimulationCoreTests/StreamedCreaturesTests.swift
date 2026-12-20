import XCTest
import GamePresentation
@testable import SimulationCore

/// Creatures of a streamed run: the population follows the generator's plan
/// over the simulated resident chunks, keeps a wandered creature's identity,
/// remembers kills, and steps with the run, which takes bite, blast and shot
/// damage, drops every queued write on death and saves without creatures.
final class StreamedCreaturesTests: XCTestCase {
    private typealias Identity = StreamedCreatures.SpawnIdentity

    private let seed = StreamedRunTests.seed
    private let codec = StreamedRunCodec()

    // MARK: - Scripted-focus world fixtures

    /// Focus of the scripted world tests: the center of chunk (143, -80),
    /// deep below the spawn room.
    private let baseFocus = CellPosition(x: 143 * 64 + 32, y: -80 * 64 + 32)
    /// A character far from every chunk the scripted world tests simulate.
    private let farCharacter = FixtureCharacter(position: CellPosition(x: 64, y: -200))

    /// The focus `chunks` chunk columns east of `baseFocus`.
    private func focus(shiftedBy chunks: Int) -> CellPosition {
        CellPosition(x: baseFocus.x + chunks * SimulationGrid.chunkSize, y: baseFocus.y)
    }

    /// A world loaded around `focus` and a population that has populated it.
    private func makeWorld(population: inout StreamedCreatures,
                           focus: CellPosition? = nil) throws -> StreamedWorld {
        var world = try StreamedWorld(seed: seed)
        _ = try world.recenter(on: focus ?? baseFocus)
        _ = population.advance(world: &world, character: farCharacter, stepCreatures: false)
        return world
    }

    /// One world tick at the current focus, then one population step.
    private func tick(_ world: inout StreamedWorld, _ population: inout StreamedCreatures,
                      stepCreatures: Bool) throws {
        _ = try world.advance(focus: try XCTUnwrap(world.focus))
        _ = population.advance(world: &world, character: farCharacter, stepCreatures: stepCreatures)
    }

    /// Jumps the world to `focus` and populates it without stepping.
    private func jump(_ world: inout StreamedWorld, _ population: inout StreamedCreatures,
                      to focus: CellPosition) throws {
        _ = try world.recenter(on: focus)
        _ = population.advance(world: &world, character: farCharacter, stepCreatures: false)
    }

    /// The plan of every chunk the population may populate in `world`.
    private func plan(of world: StreamedWorld) -> [Identity: StreamedCreatureSpawn] {
        var plan: [Identity: StreamedCreatureSpawn] = [:]
        for chunk in StreamedCreatures.eligibleChunks(of: world) {
            for (index, spawn) in world.generator.creatureSpawns(in: chunk).enumerated() {
                plan[Identity(chunk: chunk, index: index)] = spawn
            }
        }
        return plan
    }

    /// The listed creatures holding `identity`.
    private func holders(of identity: Identity, in population: StreamedCreatures) -> [Creature] {
        population.creatures.filter { population.identity(of: $0.id) == identity }
    }

    /// The planned identities of the listed creatures, in ascending order.
    private func listedIdentities(_ population: StreamedCreatures) -> [Identity] {
        population.creatures.compactMap { population.identity(of: $0.id) }.sorted()
    }

    // MARK: - Population follows the plan

    func testPopulationMatchesPlanOfSimulatedChunks() throws {
        var population = StreamedCreatures()
        let world = try makeWorld(population: &population)
        let eligible = StreamedCreatures.eligibleChunks(of: world)
        XCTAssertEqual(eligible.count, 81, "the 9 × 9 simulated chunks are resident")
        XCTAssertEqual(population.populatedChunks, Set(eligible))

        let plan = plan(of: world)
        XCTAssertGreaterThan(plan.count, 0, "the region has planned spawns")
        XCTAssertEqual(population.creatures.count, plan.count)
        XCTAssertEqual(listedIdentities(population), plan.keys.sorted())
        for creature in population.creatures {
            let identity = try XCTUnwrap(population.identity(of: creature.id))
            let spawn = try XCTUnwrap(plan[identity])
            XCTAssertEqual(creature.kind, spawn.kind, "\(identity)")
            XCTAssertEqual(creature.position, spawn.cell, "\(identity)")
            XCTAssertTrue(creature.alive, "\(identity)")
        }
        XCTAssertEqual(Set(population.creatures.map(\.id)).count, population.creatures.count)
    }

    /// Along the scripted descent, the listed creatures stay in the simulated
    /// resident chunks and every one of those chunks is populated.
    func testCreaturesStayInSimulatedChunksWhileStreaming() throws {
        var camera = StreamedRunCamera()
        var run = try StreamedRun(seed: seed) { camera.residency(focus: $0) }
        run.testSetHealth(100_000)
        var controller = DescentController(generator: run.world.generator)
        var regions: Set<[ChunkPosition]> = []
        var sawCreature = false
        for tick in 1...300 {
            let input = controller.input(for: run.character)
            try run.advance(horizontal: input.horizontal, jump: input.jump) { camera.residency(focus: $0) }
            let eligible = StreamedCreatures.eligibleChunks(of: run.world)
            regions.insert(eligible)
            XCTAssertEqual(run.creaturePopulation.populatedChunks, Set(eligible), "tick \(tick)")
            for creature in run.creatures {
                XCTAssertTrue(eligible.contains(ChunkPosition(cell: creature.position)),
                              "tick \(tick): creature \(creature.id) outside the simulated chunks")
            }
            sawCreature = sawCreature || !run.creatures.isEmpty
        }
        XCTAssertGreaterThan(regions.count, 1, "the simulated chunks changed")
        XCTAssertTrue(sawCreature)
    }

    /// A creature that wandered into a neighbouring simulated chunk keeps its
    /// id and identity while its plan chunk leaves and returns, and is not
    /// spawned a second time.
    func testWanderedCreatureKeepsIdentityAndIsNotRespawned() throws {
        var population = StreamedCreatures()
        var world = try makeWorld(population: &population)
        let focusChunk = ChunkPosition(cell: baseFocus)
        let creature = try XCTUnwrap(population.creatures.first {
            (population.identity(of: $0.id)?.chunk.x ?? .max) < focusChunk.x + StreamedWorld.simulatedRadius
        }, "a planned creature with a simulated chunk east of its plan chunk")
        let identity = try XCTUnwrap(population.identity(of: creature.id))
        population.testMove(id: creature.id, to: CellPosition(x: creature.position.x + SimulationGrid.chunkSize,
                                                              y: creature.position.y))

        // The plan chunk leaves the simulated chunks; the creature's anchor,
        // one chunk east of it, stays.
        try jump(&world, &population, to: focus(shiftedBy: identity.chunk.x + 5 - focusChunk.x))
        XCTAssertFalse(StreamedCreatures.eligibleChunks(of: world).contains(identity.chunk))
        XCTAssertEqual(holders(of: identity, in: population).map(\.id), [creature.id])

        // The plan chunk returns and is populated without a second copy.
        try jump(&world, &population, to: baseFocus)
        XCTAssertTrue(population.populatedChunks.contains(identity.chunk))
        XCTAssertEqual(holders(of: identity, in: population).map(\.id), [creature.id])
        let listed = listedIdentities(population)
        XCTAssertEqual(Set(listed).count, listed.count, "every identity is listed once")
    }

    /// A creature carried out of the simulated chunks is evicted, not killed:
    /// it stays away while its plan chunk stays populated and returns, with a
    /// new id at its plan cell, once the chunk is populated again.
    func testCreatureLeavingSimulatedChunksReturnsFromPlan() throws {
        var population = StreamedCreatures()
        var world = try makeWorld(population: &population)
        let plan = plan(of: world)
        let creature = try XCTUnwrap(population.creatures.first)
        let identity = try XCTUnwrap(population.identity(of: creature.id))
        population.testMove(id: creature.id, to: CellPosition(x: creature.position.x - 10 * SimulationGrid.chunkSize,
                                                              y: creature.position.y))

        try tick(&world, &population, stepCreatures: false)
        XCTAssertTrue(holders(of: identity, in: population).isEmpty)
        XCTAssertFalse(population.isKilled(identity))
        try tick(&world, &population, stepCreatures: false)
        XCTAssertTrue(holders(of: identity, in: population).isEmpty, "a populated chunk is not populated again")

        try jump(&world, &population, to: focus(shiftedBy: 10))
        try jump(&world, &population, to: baseFocus)
        let returned = holders(of: identity, in: population)
        XCTAssertEqual(returned.count, 1)
        XCTAssertGreaterThan(try XCTUnwrap(returned.first).id, creature.id)
        XCTAssertEqual(returned.first?.position, plan[identity]?.cell)
    }

    // MARK: - Killed spawns

    /// The killed-spawn tests' home focus, whose simulated chunks plan
    /// several creatures; `baseFocus` serves as the away focus.
    private var killedHome: CellPosition { focus(shiftedBy: 10) }

    func testKilledSpawnDoesNotReturn() throws {
        var population = StreamedCreatures()
        var world = try makeWorld(population: &population, focus: killedHome)
        XCTAssertGreaterThanOrEqual(population.creatures.count, 2, "the home chunks plan several creatures")
        let creature = try XCTUnwrap(population.creatures.first)
        let identity = try XCTUnwrap(population.identity(of: creature.id))
        population.testKill(id: creature.id)
        try tick(&world, &population, stepCreatures: true)
        XCTAssertTrue(population.isKilled(identity))
        XCTAssertEqual(population.killed, [identity])
        // Lets the world consume the writes the step queued before jumping.
        try tick(&world, &population, stepCreatures: false)

        try jump(&world, &population, to: baseFocus)
        XCTAssertTrue(holders(of: identity, in: population).isEmpty)
        try jump(&world, &population, to: killedHome)
        XCTAssertTrue(holders(of: identity, in: population).isEmpty)
        XCTAssertTrue(population.isKilled(identity))
        XCTAssertFalse(population.creatures.isEmpty, "the other planned creatures return")
    }

    /// With room for one living creature and two killed spawns, each kill
    /// makes way for the next planned creature, and the third kill forgets
    /// the first, which then returns.
    func testKilledRecordForgetsOldestKill() throws {
        var population = StreamedCreatures(maxLive: 1, maxKilled: 2)
        var world = try makeWorld(population: &population, focus: killedHome)
        XCTAssertGreaterThanOrEqual(plan(of: world).count, 3, "the home chunks plan three creatures")
        func living() -> [Creature] { population.creatures.filter(\.alive) }

        var spawned: [Identity] = []
        for round in 0..<4 {
            XCTAssertEqual(living().count, 1, "round \(round)")
            let creature = try XCTUnwrap(living().first)
            spawned.append(try XCTUnwrap(population.identity(of: creature.id)))
            guard round < 3 else { break }
            population.testKill(id: creature.id)
            try tick(&world, &population, stepCreatures: true)
            XCTAssertLessThanOrEqual(living().count, 1, "round \(round)")
            try tick(&world, &population, stepCreatures: false)
            XCTAssertLessThanOrEqual(living().count, 1, "round \(round)")
            try jump(&world, &population, to: baseFocus)
            XCTAssertLessThanOrEqual(living().count, 1, "round \(round)")
            try jump(&world, &population, to: killedHome)
        }
        XCTAssertEqual(spawned.count, 4)
        XCTAssertEqual(Set(spawned.prefix(3)).count, 3, "each kill makes way for another planned creature")
        XCTAssertEqual(spawned[3], spawned[0], "the forgotten first kill returns")
        XCTAssertEqual(population.killed, [spawned[1], spawned[2]])
        XCTAssertFalse(population.isKilled(spawned[0]))
    }

    // MARK: - Run fixtures

    /// A spawn-pad run whose spawn room has a solid floor row and empty rows
    /// above it 24 cells either side of the character, and an empty band 20
    /// to 31 rows above the pad 60 cells either side, after one tick.
    private func makePadRun(hitPoints: Int, camera: inout StreamedRunCamera) throws -> StreamedRun {
        var run = try StreamedRun(seed: seed) { camera.residency(focus: $0) }
        run.testSetHealth(hitPoints)
        for x in (run.spawn.x - 24)...(run.spawn.x + 24) {
            XCTAssertTrue(try run.paint(.solid, at: CellPosition(x: x, y: run.spawn.y - 1)))
            for y in run.spawn.y..<(run.spawn.y + 12) {
                let cell = CellPosition(x: x, y: y)
                if !run.character.contains(cell) {
                    XCTAssertTrue(try run.paint(.empty, at: cell))
                }
            }
        }
        for x in (run.spawn.x - 60)...(run.spawn.x + 60) {
            for y in (run.spawn.y + 20)...(run.spawn.y + 31) {
                XCTAssertTrue(try run.paint(.empty, at: CellPosition(x: x, y: y)))
            }
        }
        try run.advance(horizontal: 0, jump: false) { camera.residency(focus: $0) }
        return run
    }

    /// The floor-level cell `gap` empty columns right of the character.
    private func rightOfCharacter(_ run: StreamedRun, gap: Int) -> CellPosition {
        CellPosition(x: run.character.position.x + FixtureCharacter.width + gap, y: run.character.position.y)
    }

    /// Adds a crawler in the pad run's open-air band, kills it and returns
    /// its body cells; the next step queues its remains. Slots 0 to 23 sit 5
    /// columns apart on the band's floor, slots 24 to 47 7 rows higher, so
    /// no helper lands where earlier remains lie.
    @discardableResult
    private func killHelper(in run: inout StreamedRun, slot: Int) -> [CellPosition] {
        XCTAssertLessThan(slot, 48, "the band holds 48 helpers")
        let origin = CellPosition(x: run.spawn.x - 60 + 5 * (slot % 24), y: run.spawn.y + 20 + 7 * (slot / 24))
        let id = run.testAddCreature(kind: .crawler, position: origin)
        XCTAssertNotEqual(id, 0, "helper \(slot) spawns")
        run.testKillCreature(id: id)
        let crawler = species(for: .crawler)
        return (0..<crawler.height).flatMap { dy in
            (0..<crawler.width).map { dx in CellPosition(x: origin.x + dx, y: origin.y + dy) }
        }
    }

    /// Steps `run` until `done` or `limit` ticks; returns the ticks taken.
    @discardableResult
    private func advance(_ run: inout StreamedRun, camera: inout StreamedRunCamera, limit: Int,
                         until done: (StreamedRun) -> Bool) throws -> Int {
        for elapsed in 1...limit {
            try run.advance(horizontal: 0, jump: false) { camera.residency(focus: $0) }
            if done(run) { return elapsed }
        }
        XCTFail("not reached within \(limit) ticks")
        return limit
    }

    // MARK: - Damage both ways

    func testCrawlerBitesCharacter() throws {
        var camera = StreamedRunCamera()
        var run = try makePadRun(hitPoints: 100, camera: &camera)
        XCTAssertNotEqual(run.testAddCreature(kind: .crawler, position: rightOfCharacter(run, gap: 3)), 0)
        try advance(&run, camera: &camera, limit: 120) { $0.vitals.lastDamageCause == .contact }
        XCTAssertEqual(run.vitals.healthThousandths, 94_000, "one 6 HP bite")
        XCTAssertEqual(run.vitals.outcome, .playing)
    }

    /// A cast firebolt kills a crawler, which stays listed for its death pose
    /// and is gone `deathRetentionTicks` steps after its death.
    func testCastSpellKillsCreature() throws {
        let blueprint = try XCTUnwrap(RecipeRegistry.blueprintById["firebolt"])
        var camera = StreamedRunCamera()
        var run = try makePadRun(hitPoints: 100_000, camera: &camera)
        let id = run.testAddCreature(kind: .crawler, position: rightOfCharacter(run, gap: 12))
        XCTAssertNotEqual(id, 0)
        func target(_ run: StreamedRun) -> Creature? { run.creatures.first { $0.id == id } }

        var died = false
        for elapsed in 0..<300 {
            if elapsed % 15 == 0, let crawler = target(run) {
                run.castSpell(blueprint: blueprint, origin: run.character.cameraCenter, toward: crawler.center)
            }
            try run.advance(horizontal: 0, jump: false) { camera.residency(focus: $0) }
            if target(run)?.alive == false {
                died = true
                break
            }
        }
        XCTAssertTrue(died, "the firebolts kill the crawler")
        for step in 1..<Int(StreamedCreatures.deathRetentionTicks) {
            try run.advance(horizontal: 0, jump: false) { camera.residency(focus: $0) }
            XCTAssertNotNil(target(run), "listed \(step) steps after its death")
        }
        try run.advance(horizontal: 0, jump: false) { camera.residency(focus: $0) }
        XCTAssertNil(target(run), "gone \(StreamedCreatures.deathRetentionTicks) steps after its death")
    }

    /// A creature blast queued for the next tick blocks a save for that one
    /// tick, then hurts the character by Cave Run's blast damage: 24 HP kill
    /// by explosion, and at full health the blast and the contact damage of
    /// its fire in the same tick leave between 75 and 76 HP.
    func testCreatureBlastHurtsAndBlocksSaveWhileQueued() throws {
        var camera = StreamedRunCamera()
        var run = try makePadRun(hitPoints: 100, camera: &camera)
        XCTAssertNotEqual(run.testAddCreature(kind: .suicidegrub, position: rightOfCharacter(run, gap: 1)), 0)
        try advance(&run, camera: &camera, limit: 120) { $0.creaturePopulation.queuedBlastCount > 0 }
        XCTAssertThrowsError(try codec.encode(run, wands: .streamedRunStart(seed: run.seed))) { error in
            XCTAssertEqual(error as? StreamedRunSaveError, .invalidBrush)
        }

        var lethal = run
        var lethalCamera = camera
        lethal.testSetHealth(24)
        run.testSetHealth(100)
        try lethal.advance(horizontal: 0, jump: false) { lethalCamera.residency(focus: $0) }
        XCTAssertEqual(lethal.vitals.outcome, .died)
        XCTAssertEqual(lethal.vitals.causeOfDeath, .explosion, "radius 4 × 6 HP")
        XCTAssertEqual(lethal.vitals.healthThousandths, 0)
        XCTAssertTrue(lethal.world.simulation.pendingCommands.isEmpty)
        XCTAssertTrue(lethal.world.simulation.pendingExplosions.isEmpty)
        XCTAssertNoThrow(try codec.encode(lethal, wands: .streamedRunStart(seed: lethal.seed)))

        try run.advance(horizontal: 0, jump: false) { camera.residency(focus: $0) }
        XCTAssertEqual(run.vitals.outcome, .playing)
        XCTAssertLessThanOrEqual(run.vitals.healthThousandths, 76_000, "radius 4 × 6 HP")
        XCTAssertGreaterThan(run.vitals.healthThousandths, 75_000, "under 1 HP of fire contact")
        XCTAssertEqual(run.creaturePopulation.queuedBlastCount, 0)
        XCTAssertNoThrow(try codec.encode(run, wands: .streamedRunStart(seed: run.seed)))
    }

    /// Deliberate tradeoff: only creature-caused blasts damage the streamed
    /// player. A painted blast (the Explosion brush) whose disk reaches the
    /// body goes off and costs no health.
    func testPaintedBlastDoesNotDamageStreamedCharacter() throws {
        var camera = StreamedRunCamera()
        var run = try makePadRun(hitPoints: 100, camera: &camera)
        // No creature may bite or queue a blast of its own.
        run.testDisableCreatures()
        let radius = 4
        let center = CellPosition(x: run.character.position.x + FixtureCharacter.width + 2,
                                  y: run.character.position.y + 4)
        XCTAssertTrue(CreatureTick.blastReachesBody(center: center, radius: radius,
                                                    characterPosition: run.character.position),
                      "a creature blast of this shape would hurt")
        // A wall cell on the far side of the disk shows the blast went off.
        let marker = CellPosition(x: center.x + 2, y: center.y)
        XCTAssertTrue(try run.paint(.solid, at: marker))
        try run.advance(horizontal: 0, jump: false) { camera.residency(focus: $0) }
        XCTAssertEqual(run.world.simulation.material(at: marker), .solid)

        XCTAssertTrue(try run.enqueuePaintedBlast(center: center, radius: radius))
        try run.advance(horizontal: 0, jump: false) { camera.residency(focus: $0) }
        XCTAssertNotEqual(run.world.simulation.material(at: marker), .solid, "the blast went off")
        for _ in 0..<3 {
            XCTAssertEqual(run.vitals.healthThousandths, 100_000)
            XCTAssertNil(run.vitals.lastDamageCause)
            XCTAssertEqual(run.vitals.outcome, .playing)
            try run.advance(horizontal: 0, jump: false) { camera.residency(focus: $0) }
        }
    }

    /// Once the character is dead the run's creatures stay where they are,
    /// while the same creatures of a living twin move on.
    func testCreaturesStayFrozenAfterCharacterDies() throws {
        var camera = StreamedRunCamera()
        var run = try makePadRun(hitPoints: 100_000, camera: &camera)
        let id = run.testAddCreature(kind: .crawler, position: rightOfCharacter(run, gap: 14))
        XCTAssertNotEqual(id, 0)
        try run.advance(horizontal: 0, jump: false) { camera.residency(focus: $0) }

        var living = run
        var livingCamera = camera
        let origin = run.character.position
        for y in (origin.y - 1)...(origin.y + FixtureCharacter.height) {
            for x in (origin.x - 1)...(origin.x + FixtureCharacter.width) {
                let cell = CellPosition(x: x, y: y)
                XCTAssertTrue(try run.paint(run.character.contains(cell) ? .lava : .solid, at: cell), "\(cell)")
            }
        }
        run.testSetHealth(1)
        try run.advance(horizontal: 0, jump: false) { camera.residency(focus: $0) }
        XCTAssertEqual(run.vitals.outcome, .died)
        try living.advance(horizontal: 0, jump: false) { livingCamera.residency(focus: $0) }

        func positions(_ run: StreamedRun) -> [UInt64: CellPosition] {
            Dictionary(uniqueKeysWithValues: run.creatures.map { ($0.id, $0.position) })
        }
        let frozen = positions(run)
        let livingAtDeath = positions(living)
        XCTAssertNotNil(frozen[id])
        for tick in 1...30 {
            try run.advance(horizontal: 0, jump: false) { camera.residency(focus: $0) }
            try living.advance(horizontal: 0, jump: false) { livingCamera.residency(focus: $0) }
            XCTAssertEqual(positions(run), frozen, "tick \(tick) after death")
        }
        XCTAssertNotEqual(positions(living)[id], livingAtDeath[id], "the living twin's crawler moves")
    }

    // MARK: - Death drops queued writes

    /// A bite that kills drops the remains the same step queued; a living
    /// step keeps them, and so does the same step at higher health.
    func testContactDeathDropsQueuedWrites() throws {
        var camera = StreamedRunCamera()
        var run = try makePadRun(hitPoints: 1, camera: &camera)
        XCTAssertNotEqual(run.testAddCreature(kind: .crawler, position: rightOfCharacter(run, gap: 4)), 0)

        var livingTicks = 0
        for slot in 0..<48 {
            killHelper(in: &run, slot: slot)
            let before = run
            var beforeCamera = camera
            try run.advance(horizontal: 0, jump: false) { camera.residency(focus: $0) }
            guard run.vitals.outcome == .died else {
                livingTicks += 1
                XCTAssertFalse(run.world.simulation.pendingCommands.isEmpty, "tick \(slot): remains queued")
                continue
            }
            XCTAssertEqual(run.vitals.causeOfDeath, .contact)
            XCTAssertTrue(run.world.simulation.pendingCommands.isEmpty)
            XCTAssertTrue(run.world.simulation.pendingExplosions.isEmpty)
            let restored = try codec.decode(try codec.encode(run, wands: .streamedRunStart(seed: run.seed))).run
            XCTAssertEqual(restored.vitals, run.vitals)

            var probe = before
            probe.testSetHealth(100)
            try probe.advance(horizontal: 0, jump: false) { beforeCamera.residency(focus: $0) }
            XCTAssertEqual(probe.vitals.outcome, .playing)
            XCTAssertEqual(probe.vitals.lastDamageCause, .contact, "the same step bites")
            XCTAssertFalse(probe.world.simulation.pendingCommands.isEmpty, "the same step queues remains")
            break
        }
        XCTAssertEqual(run.vitals.outcome, .died, "the crawler kills the character")
        XCTAssertGreaterThan(livingTicks, 0)
    }

    /// Lava contact that kills drops the remains the same step queued.
    func testMaterialDeathDropsQueuedWrites() throws {
        var camera = StreamedRunCamera()
        var run = try makePadRun(hitPoints: 1, camera: &camera)
        let origin = run.character.position
        for y in (origin.y - 1)...(origin.y + FixtureCharacter.height) {
            for x in (origin.x - 1)...(origin.x + FixtureCharacter.width) {
                let cell = CellPosition(x: x, y: y)
                XCTAssertTrue(try run.paint(run.character.contains(cell) ? .lava : .solid, at: cell), "\(cell)")
            }
        }
        killHelper(in: &run, slot: 0)
        try run.advance(horizontal: 0, jump: false) { camera.residency(focus: $0) }
        XCTAssertEqual(run.vitals.outcome, .died)
        XCTAssertEqual(run.vitals.causeOfDeath, .lava)
        XCTAssertTrue(run.world.simulation.pendingCommands.isEmpty)
        XCTAssertTrue(run.world.simulation.pendingExplosions.isEmpty)
        XCTAssertNoThrow(try codec.encode(run, wands: .streamedRunStart(seed: run.seed)))
    }

    // MARK: - Save and restore

    /// A run bitten by a creature, with creature remains queued, round-trips
    /// exactly apart from its creatures.
    func testCreatureDamagedRunRoundTrips() throws {
        var camera = StreamedRunCamera()
        var run = try makePadRun(hitPoints: 100, camera: &camera)
        XCTAssertNotEqual(run.testAddCreature(kind: .crawler, position: rightOfCharacter(run, gap: 3)), 0)
        try advance(&run, camera: &camera, limit: 120) { $0.vitals.lastDamageCause == .contact }
        let body = killHelper(in: &run, slot: 0)
        for cell in body {
            XCTAssertEqual(run.world.simulation.material(at: cell), .empty, "helper body \(cell) is open air")
        }
        try run.advance(horizontal: 0, jump: false) { camera.residency(focus: $0) }
        XCTAssertFalse(run.world.simulation.pendingCommands.isEmpty, "the helper's remains are queued")
        XCTAssertEqual(run.vitals.lastDamageCause, .contact)

        let bytes = try codec.encode(run, wands: .streamedRunStart(seed: run.seed))
        let decoded = try codec.decode(bytes).run
        XCTAssertEqual(try codec.encode(decoded, wands: .streamedRunStart(seed: decoded.seed)), bytes)
        XCTAssertEqual(decoded.vitals, run.vitals)
        XCTAssertEqual(decoded.character, run.character)
        XCTAssertEqual(decoded.snapshot.digest, run.snapshot.digest)
        XCTAssertEqual(decoded.world.simulation.pendingCommands, run.world.simulation.pendingCommands)
        XCTAssertTrue(decoded.creatures.isEmpty)
    }

    /// A restore lists no creature until its first step, which populates
    /// every simulated resident chunk from the plan.
    func testRestoreDropsCreaturesAndRepopulatesFromPlan() throws {
        var camera = StreamedRunCamera()
        var run = try StreamedRun(seed: seed) { camera.residency(focus: $0) }
        try run.advance(horizontal: 0, jump: false) { camera.residency(focus: $0) }
        XCTAssertFalse(run.creatures.isEmpty, "the spawn room's simulated chunks have planned creatures")

        var decoded = try codec.decode(try codec.encode(run, wands: .streamedRunStart(seed: run.seed))).run
        XCTAssertTrue(decoded.creatures.isEmpty)
        var decodedCamera = StreamedRunCamera()
        try decoded.advance(horizontal: 0, jump: false) { decodedCamera.residency(focus: $0) }
        let plan = plan(of: decoded.world)
        XCTAssertEqual(listedIdentities(decoded.creaturePopulation), plan.keys.sorted())
        for creature in decoded.creatures {
            let identity = try XCTUnwrap(decoded.creaturePopulation.identity(of: creature.id))
            XCTAssertEqual(creature.kind, plan[identity]?.kind, "\(identity)")
        }
    }

    /// The fixtures' disabled population spawns nothing and draws no id.
    func testDisabledPopulationSpawnsNothing() throws {
        var camera = StreamedRunCamera()
        var run = try StreamedRun(seed: seed) { camera.residency(focus: $0) }
        run.testDisableCreatures()
        for _ in 0..<10 {
            try run.advance(horizontal: 0, jump: false) { camera.residency(focus: $0) }
        }
        XCTAssertTrue(run.creatures.isEmpty)
        XCTAssertEqual(run.testAddCreature(kind: .crawler, position: rightOfCharacter(run, gap: 3)), 0)
        XCTAssertEqual(run.creaturePopulation.nextCreatureId, 1, "a fresh population's next id")
    }
}
