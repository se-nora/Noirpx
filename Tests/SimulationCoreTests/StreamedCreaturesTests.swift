import WorldTestSupport
import XCTest
import GamePresentation
@testable import SimulationCore

/// Creatures of a streamed run: the population follows the generator's plan
/// over the simulated resident chunks, keeps a wandered creature's identity,
/// remembers kills, and steps with the run, which takes bite, blast and shot
/// damage and drops every queued write on death. A save holds the killed
/// record and no living creature, and a load skips the spawns near the player.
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

    /// Home focuses to look for planned creatures at, in chunk columns east of
    /// `baseFocus`: the simulated chunks of a single one may plan none.
    private let homeShifts = Array(stride(from: 0, through: 100, by: 10)) + Array(stride(from: -10, through: -130, by: -10))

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

    /// The first of `homeShifts` whose simulated chunks plan a creature.
    private func inhabitedHomeShift() throws -> Int {
        for shift in homeShifts {
            var population = StreamedCreatures()
            let world = try makeWorld(population: &population, focus: focus(shiftedBy: shift))
            if !plan(of: world).isEmpty { return shift }
        }
        return try XCTUnwrap(nil, "seed \(seed) has no home focus with a planned creature")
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
        let world = try makeWorld(population: &population, focus: focus(shiftedBy: inhabitedHomeShift()))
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
            try run.advance(horizontal: input.horizontal, jump: input.jump, heldJump: input.heldJump) { camera.residency(focus: $0) }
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
        // The first home focus east of `baseFocus` that lists a planned
        // creature with a simulated chunk east of its plan chunk.
        var population = StreamedCreatures()
        var world = try makeWorld(population: &population)
        var homeShift = 0
        func wanderer() -> Creature? {
            population.creatures.first {
                (population.identity(of: $0.id)?.chunk.x ?? .max)
                    < ChunkPosition(cell: focus(shiftedBy: homeShift)).x + StreamedWorld.simulatedRadius
            }
        }
        while wanderer() == nil, homeShift < 100 {
            homeShift += 10
            population = StreamedCreatures()
            world = try makeWorld(population: &population, focus: focus(shiftedBy: homeShift))
        }
        let creature = try XCTUnwrap(wanderer(), "no home focus lists such a creature")
        let identity = try XCTUnwrap(population.identity(of: creature.id))
        population.testMove(id: creature.id, to: CellPosition(x: creature.position.x + SimulationGrid.chunkSize,
                                                              y: creature.position.y))

        // The plan chunk leaves the simulated chunks; the creature's anchor,
        // one chunk east of it, stays.
        try jump(&world, &population, to: focus(shiftedBy: identity.chunk.x + 5 - ChunkPosition(cell: baseFocus).x))
        XCTAssertFalse(StreamedCreatures.eligibleChunks(of: world).contains(identity.chunk))
        XCTAssertEqual(holders(of: identity, in: population).map(\.id), [creature.id])

        // The plan chunk returns and is populated without a second copy.
        try jump(&world, &population, to: focus(shiftedBy: homeShift))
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
        let homeShift = try inhabitedHomeShift()
        var world = try makeWorld(population: &population, focus: focus(shiftedBy: homeShift))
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

        try jump(&world, &population, to: focus(shiftedBy: homeShift + 10))
        try jump(&world, &population, to: focus(shiftedBy: homeShift))
        let returned = holders(of: identity, in: population)
        XCTAssertEqual(returned.count, 1)
        XCTAssertGreaterThan(try XCTUnwrap(returned.first).id, creature.id)
        XCTAssertEqual(returned.first?.position, plan[identity]?.cell)
    }

    // MARK: - Killed spawns

    /// The killed-spawn tests' home focus: the first one away from `baseFocus`
    /// whose simulated chunks hold at least three planned creatures, one of
    /// them in a territory. `baseFocus` serves as the away focus.
    private func killedHome() throws -> CellPosition {
        for shift in homeShifts where shift != 0 {
            var population = StreamedCreatures()
            let home = focus(shiftedBy: shift)
            _ = try makeWorld(population: &population, focus: home)
            if population.creatures.count >= 3, !population.territoryMemberIds.isEmpty { return home }
        }
        return try XCTUnwrap(nil, "seed \(seed) has no home focus with three creatures and a territory")
    }

    func testKilledSpawnDoesNotReturn() throws {
        var population = StreamedCreatures()
        let home = try killedHome()
        var world = try makeWorld(population: &population, focus: home)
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
        try jump(&world, &population, to: home)
        XCTAssertTrue(holders(of: identity, in: population).isEmpty)
        XCTAssertTrue(population.isKilled(identity))
        XCTAssertFalse(population.creatures.isEmpty, "the other planned creatures return")
    }

    /// With room for one living creature and two killed spawns, each kill
    /// makes way for the next planned creature, and the third kill forgets
    /// the first, which then returns.
    func testKilledRecordForgetsOldestKill() throws {
        var population = StreamedCreatures(maxLive: 1, maxKilled: 2)
        let home = try killedHome()
        var world = try makeWorld(population: &population, focus: home)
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
            try jump(&world, &population, to: home)
        }
        XCTAssertEqual(spawned.count, 4)
        XCTAssertEqual(Set(spawned.prefix(3)).count, 3, "each kill makes way for another planned creature")
        XCTAssertEqual(spawned[3], spawned[0], "the forgotten first kill returns")
        XCTAssertEqual(population.killed, [spawned[1], spawned[2]])
        XCTAssertFalse(population.isKilled(spawned[0]))
    }

    // MARK: - Run fixtures

    /// A spawn-pad run whose spawn room has a solid floor and empty rows above
    /// it 24 cells either side of the character, and an empty band 20 to 35
    /// rows above the pad 60 cells either side, after one tick. The floor is
    /// deeper than a grub's blast, which would throw the world's own materials
    /// into a crawler's way.
    private func makePadRun(hitPoints: Int, camera: inout StreamedRunCamera) throws -> StreamedRun {
        var run = try StreamedRun(seed: seed) { camera.residency(focus: $0) }
        run.testSetHealth(hitPoints)
        for x in (run.spawn.x - 24)...(run.spawn.x + 24) {
            for y in (run.spawn.y - 6)..<run.spawn.y {
                XCTAssertTrue(try run.paint(.solid, at: CellPosition(x: x, y: y)))
            }
            for y in run.spawn.y..<(run.spawn.y + FixtureCharacter.height + 3) {
                let cell = CellPosition(x: x, y: y)
                if !run.character.contains(cell) {
                    XCTAssertTrue(try run.paint(.empty, at: cell))
                }
            }
        }
        for x in (run.spawn.x - 60)...(run.spawn.x + 60) {
            for y in (run.spawn.y + 20)...(run.spawn.y + 35) {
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
    /// columns apart, clear of the world's own creatures on the band's floor,
    /// slots 24 to 47 7 rows higher, so no helper lands where earlier remains lie.
    @discardableResult
    private func killHelper(in run: inout StreamedRun, slot: Int) -> [CellPosition] {
        XCTAssertLessThan(slot, 48, "the band holds 48 helpers")
        let origin = CellPosition(x: run.spawn.x - 60 + 5 * (slot % 24), y: run.spawn.y + 24 + 7 * (slot / 24))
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
        let seeds = DailyWorld.seedsThroughStartCreatures
        for seed in seeds {
            try checkRestoreRepopulatesFromPlan(seed: seed, expectsCreatures: seed == seeds.last)
        }
    }

    private func checkRestoreRepopulatesFromPlan(seed: UInt64, expectsCreatures: Bool) throws {
        var camera = StreamedRunCamera()
        var run = try StreamedRun(seed: seed) { camera.residency(focus: $0) }
        try run.advance(horizontal: 0, jump: false) { camera.residency(focus: $0) }
        XCTAssertEqual(!run.creatures.isEmpty, expectsCreatures, "seed \(seed): creatures planned near the spawn pad")

        var decoded = try codec.decode(try codec.encode(run, wands: .streamedRunStart(seed: run.seed))).run
        XCTAssertTrue(decoded.creatures.isEmpty)
        var decodedCamera = StreamedRunCamera()
        try decoded.advance(horizontal: 0, jump: false) { decodedCamera.residency(focus: $0) }
        let plan = plan(of: decoded.world)
        XCTAssertEqual(listedIdentities(decoded.creaturePopulation), plan.keys.sorted(), "seed \(seed)")
        for creature in decoded.creatures {
            let identity = try XCTUnwrap(decoded.creaturePopulation.identity(of: creature.id))
            XCTAssertEqual(creature.kind, plan[identity]?.kind, "\(identity)")
        }
    }

    // MARK: - Spawns near a loaded player

    /// Kinds that stand on a floor and hurt by touch.
    private let groundMeleeKinds: Set<Creature.Kind> = [.crawler, .scuttler, .basher, .broodmaw]

    private struct PlannedSpawn {
        let identity: Identity
        let spawn: StreamedCreatureSpawn

        /// The body the plan gives the creature, wherever it is now.
        var body: SimulationCore.CellRect {
            let species = species(for: spawn.kind)
            return SimulationCore.CellRect(minX: spawn.cell.x, minY: spawn.cell.y,
                                           maxX: spawn.cell.x + species.width - 1,
                                           maxY: spawn.cell.y + species.height - 1)
        }

        func gap(to character: FixtureCharacter) -> Int { StartExclusion.gap(body, character.bodyRect) }

        /// The player's cell on the spawn's row, `gap` cells to its right.
        func cellOnRight(gap: Int) -> CellPosition { CellPosition(x: body.maxX + 1 + gap, y: body.minY) }
    }

    /// Planned spawns near the home focuses of `homeShifts` that a player can
    /// be put beside: none has a sanctuary within reach of the cells
    /// `loadedRun` paints.
    private func plannedSpawns() throws -> [PlannedSpawn] {
        let generator = try StreamedWorld(seed: seed).generator
        let reach = 80
        var found: [PlannedSpawn] = []
        for shift in homeShifts {
            let window = StreamedWorld.chunkWindow(around: focus(shiftedBy: shift), radius: StreamedWorld.simulatedRadius)
            for chunk in window.positions {
                for (index, spawn) in generator.creatureSpawns(in: chunk).enumerated() {
                    let planned = PlannedSpawn(identity: Identity(chunk: chunk, index: index), spawn: spawn)
                    if generator.sanctuaries.allSatisfy({ StartExclusion.gap(planned.body, $0.outer) > reach }) {
                        found.append(planned)
                    }
                }
            }
        }
        return found
    }

    private func firstPlannedSpawn() throws -> PlannedSpawn {
        try XCTUnwrap(plannedSpawns().first, "seed \(seed) has no home focus with a planned creature")
    }

    /// A run saved with the player standing at `player` and loaded again. She
    /// stands on a solid floor with free cells above it, over `columns`, her
    /// own columns and a margin around both.
    private func loadedRun(playerAt player: CellPosition, clearing columns: ClosedRange<Int>? = nil) throws -> StreamedRun {
        let margin = 4
        let character = FixtureCharacter(position: player, grounded: true, verticalVelocity: 0, verticalRemainder: 0)
        let body = character.bodyRect
        let focus = StreamedRun.focus(forCameraCenter: character.cameraCenter)
        var world = try StreamedWorld(seed: seed)
        _ = try world.recenter(on: focus)
        let left = min(columns?.lowerBound ?? body.minX, body.minX) - margin
        let right = max(columns?.upperBound ?? body.maxX, body.maxX) + margin
        for y in (body.minY - 1)...(body.maxY + margin) {
            for x in left...right {
                try world.enqueue(SimulationCommand(tick: world.currentTick + 1, position: CellPosition(x: x, y: y),
                                                    material: y < body.minY ? .solid : .empty))
            }
        }
        _ = try world.advance(focus: focus)
        let run = try StreamedRun(restoring: .spawnPad, world: world, character: character, vitals: PlayerVitals(),
                                  usedSanctuaries: 0, gold: StreamedGold(), killed: [])
        return try reloaded(run)
    }

    /// `run` saved and loaded again.
    private func reloaded(_ run: StreamedRun) throws -> StreamedRun {
        try codec.decode(try codec.encode(run, wands: .streamedRunStart(seed: run.seed))).run
    }

    /// Moves `world` and `population`, copies of `run`'s, away until `chunk`
    /// is no longer simulated, and back to the run's focus.
    private func leaveAndReturn(_ world: inout StreamedWorld, _ population: inout StreamedCreatures,
                                of run: StreamedRun, reentering chunk: ChunkPosition) throws {
        // Lets the world consume the writes the last step queued: a recenter
        // refuses a world that still holds any.
        _ = try world.advance(focus: run.focus)
        let chunksAway = ChunkPosition(cell: run.focus).x < StreamedWorld.worldChunks.x.count / 2 ? 40 : -40
        _ = try world.recenter(on: CellPosition(x: run.focus.x + chunksAway * SimulationGrid.chunkSize, y: run.focus.y))
        _ = population.advance(world: &world, character: run.character, stepCreatures: false)
        XCTAssertFalse(StreamedCreatures.eligibleChunks(of: world).contains(chunk))

        _ = try world.recenter(on: run.focus)
        _ = population.advance(world: &world, character: run.character, stepCreatures: false)
        XCTAssertTrue(population.populatedChunks.contains(chunk))
    }

    /// Steps `run` for `ticks` without input; the causes of the damage taken.
    private func idle(_ run: inout StreamedRun, ticks: Int) throws -> Set<PlayerVitals.DamageCause> {
        var camera = StreamedRunCamera()
        var causes: Set<PlayerVitals.DamageCause> = []
        for _ in 0..<ticks {
            try run.advance(horizontal: 0, jump: false) { camera.residency(focus: $0) }
            if let cause = run.vitals.lastDamageCause { causes.insert(cause) }
        }
        return causes
    }

    /// A player saved one cell beside a planned spawn loads without it and
    /// without every other planned spawn near her; the rest return.
    func testLoadSkipsPlannedSpawnsNearThePlayer() throws {
        let planned = try firstPlannedSpawn()
        var run = try loadedRun(playerAt: planned.cellOnRight(gap: 1))
        XCTAssertTrue(run.creatures.isEmpty, "a loaded run lists no creature before its first step")
        _ = try idle(&run, ticks: 1)

        let all = plan(of: run.world).map { PlannedSpawn(identity: $0.key, spawn: $0.value) }
        XCTAssertTrue(all.contains { $0.identity == planned.identity }, "\(planned) is planned in a simulated chunk")
        XCTAssertTrue((0...1).contains(planned.gap(to: run.character)), "the player stays beside \(planned)")
        let far = all.filter { $0.gap(to: run.character) > StreamedWorldGenerator.creatureSafeDistance }
        XCTAssertEqual(listedIdentities(run.creaturePopulation), far.map(\.identity).sorted(), "seed \(seed)")
    }

    /// The gap counts the empty cells between the player's body and the
    /// planned one: a load skips 50 and rebuilds 51, to her right, to her left and below her.
    func testRestoredFirstPassSkipsGapFiftyAndRebuildsFiftyOne() throws {
        let planned = try firstPlannedSpawn()
        let body = planned.body
        for (gap, isListed) in [(50, false), (51, true)] {
            let players = [
                "right": CellPosition(x: body.minX - gap - FixtureCharacter.width, y: body.minY),
                "left": planned.cellOnRight(gap: gap),
                "below": CellPosition(x: body.minX, y: body.maxY + 1 + gap),
            ]
            for (side, player) in players.sorted(by: { $0.key < $1.key }) {
                var run = try loadedRun(playerAt: player)
                _ = try idle(&run, ticks: 1)
                let name = "seed \(seed): \(planned) at gap \(gap), side \(side)"
                XCTAssertEqual(planned.gap(to: run.character), gap, name)
                XCTAssertEqual(holders(of: planned.identity, in: run.creaturePopulation).count, isListed ? 1 : 0, name)
            }
        }
    }

    /// A player who stands still beside a planned melee creature takes no
    /// creature damage after a load. The same run without creatures leaves her
    /// unhurt, and with that creature rebuilt beside her it bites.
    func testStandingPlayerTakesNoCreatureDamageAfterLoad() throws {
        let ticks = 60
        for planned in try plannedSpawns() where groundMeleeKinds.contains(planned.spawn.kind) {
            let loaded = try loadedRun(playerAt: planned.cellOnRight(gap: 1), clearing: planned.body.minX...planned.body.maxX)
            let fullHealth = loaded.vitals.healthThousandths

            var empty = loaded
            empty.testDisableCreatures()
            let terrainCauses = try idle(&empty, ticks: ticks)
            guard terrainCauses.isEmpty, empty.vitals.healthThousandths == fullHealth,
                  empty.character.position == loaded.character.position else { continue }

            var bitten = loaded
            guard bitten.testAddCreature(kind: planned.spawn.kind, position: planned.spawn.cell) != 0 else { continue }
            guard try idle(&bitten, ticks: ticks).contains(.contact),
                  bitten.vitals.healthThousandths < fullHealth else { continue }

            var run = loaded
            _ = try idle(&run, ticks: 1)
            XCTAssertTrue(holders(of: planned.identity, in: run.creaturePopulation).isEmpty, "\(planned) is skipped")
            run = loaded
            let causes = try idle(&run, ticks: ticks)
            XCTAssertEqual(causes, [], "seed \(seed): damage beside \(planned)")
            XCTAssertEqual(run.vitals.healthThousandths, fullHealth, "seed \(seed): health beside \(planned)")
            return
        }
        XCTFail("seed \(seed) has no planned melee creature that bites a player standing beside it")
    }

    /// A skipped spawn is not killed: it returns when its chunk leaves the
    /// simulated chunks and comes back, also beside the player.
    func testSkippedSpawnReturnsAfterItsChunkReenters() throws {
        let planned = try firstPlannedSpawn()
        let run = try loadedRun(playerAt: planned.cellOnRight(gap: 1))
        var world = run.world
        var population = run.creaturePopulation

        _ = population.advance(world: &world, character: run.character, stepCreatures: false)
        XCTAssertTrue(population.populatedChunks.contains(planned.identity.chunk))
        XCTAssertTrue(holders(of: planned.identity, in: population).isEmpty, "\(planned) is skipped")
        XCTAssertFalse(population.isKilled(planned.identity))

        try leaveAndReturn(&world, &population, of: run, reentering: planned.identity.chunk)
        XCTAssertEqual(holders(of: planned.identity, in: population).count, 1, "\(planned) returns")
        XCTAssertLessThanOrEqual(planned.gap(to: run.character), StreamedWorldGenerator.creatureSafeDistance)
    }

    /// The save holds only kills: a spawn a load skipped is not in it, so a
    /// second load skips it again and it still returns with its chunk.
    func testSkippedSpawnNeverEntersTheSavedRecord() throws {
        let planned = try firstPlannedSpawn()
        var run = try loadedRun(playerAt: planned.cellOnRight(gap: 1))
        _ = try idle(&run, ticks: 1)
        XCTAssertTrue(run.creaturePopulation.populatedChunks.contains(planned.identity.chunk))
        XCTAssertTrue(holders(of: planned.identity, in: run.creaturePopulation).isEmpty, "\(planned) is skipped")

        let second = try reloaded(run)
        XCTAssertEqual(second.creaturePopulation.killed, [])
        var world = second.world
        var population = second.creaturePopulation
        _ = population.advance(world: &world, character: second.character, stepCreatures: false)
        XCTAssertTrue(holders(of: planned.identity, in: population).isEmpty, "\(planned) is skipped again")
        try leaveAndReturn(&world, &population, of: second, reentering: planned.identity.chunk)
        XCTAssertEqual(holders(of: planned.identity, in: population).count, 1, "\(planned) returns")
    }

    /// A creature killed before a save stays dead after the load, in the first
    /// step and when its chunk comes back, and pays no gold again. One left
    /// alive beside it returns, so the load rebuilds creatures there.
    func testKilledSpawnStaysDeadAfterLoad() throws {
        let safeDistance = StreamedWorldGenerator.creatureSafeDistance
        for planned in try plannedSpawns() {
            var run = try loadedRun(playerAt: planned.cellOnRight(gap: safeDistance + 1))
            _ = try idle(&run, ticks: 1)
            // No death yet, so the kill below is the only one the save holds.
            guard run.creaturePopulation.killed.isEmpty,
                  let victim = holders(of: planned.identity, in: run.creaturePopulation).first,
                  let control = listedIdentities(run.creaturePopulation).first(where: { $0 != planned.identity })
            else { continue }

            run.testKillCreature(id: victim.id)
            _ = try idle(&run, ticks: 1)
            XCTAssertEqual(run.creaturePopulation.killed, [planned.identity])
            // A save waits for queued blasts.
            for _ in 0..<10 where run.creaturePopulation.queuedBlastCount > 0 {
                _ = try idle(&run, ticks: 1)
            }

            var loaded = try reloaded(run)
            let plan = plan(of: loaded.world)
            for identity in [planned.identity, control] {
                let spawn = PlannedSpawn(identity: identity, spawn: try XCTUnwrap(plan[identity]))
                XCTAssertGreaterThan(spawn.gap(to: loaded.character), safeDistance, "the load does not skip \(spawn)")
            }
            _ = try idle(&loaded, ticks: 1)
            XCTAssertTrue(holders(of: planned.identity, in: loaded.creaturePopulation).isEmpty, "\(planned) stays dead")
            XCTAssertEqual(holders(of: control, in: loaded.creaturePopulation).count, 1, "\(control) returns")
            XCTAssertEqual(loaded.runGold, run.runGold)
            XCTAssertEqual(loaded.pickups.map(\.id), run.pickups.map(\.id))

            var world = loaded.world
            var population = loaded.creaturePopulation
            try leaveAndReturn(&world, &population, of: loaded, reentering: planned.identity.chunk)
            XCTAssertTrue(holders(of: planned.identity, in: population).isEmpty, "\(planned) stays dead")
            XCTAssertEqual(holders(of: control, in: population).count, 1, "\(control) returns")
            return
        }
        XCTFail("seed \(seed) has no two planned creatures listed together")
    }

    /// A step that throws runs no population pass, so the next one is still
    /// the first after the load.
    func testClearanceSurvivesAnAdvanceThatThrows() throws {
        let planned = try firstPlannedSpawn()
        var run = try loadedRun(playerAt: planned.cellOnRight(gap: 1))
        let elsewhere = ChunkRegion(x: 0...0, y: -1 ... -1)
        XCTAssertFalse(elsewhere.contains(ChunkPosition(cell: run.focus)))
        let tick = run.currentTick
        XCTAssertThrowsError(try run.advance(horizontal: 0, jump: false) { _ in (elsewhere, [:]) }) { error in
            XCTAssertEqual(error as? StreamedWorldError, .invalidVisibleRegion(elsewhere))
        }
        XCTAssertEqual(run.currentTick, tick)

        _ = try idle(&run, ticks: 1)
        XCTAssertEqual(run.currentTick, tick + 1)
        XCTAssertTrue(run.creaturePopulation.populatedChunks.contains(planned.identity.chunk))
        XCTAssertTrue(holders(of: planned.identity, in: run.creaturePopulation).isEmpty, "\(planned) is skipped")
    }

    /// Only a load keeps spawns away from the player: a fresh population
    /// lists the creature planned one cell beside her.
    func testFreshPopulationIgnoresTheClearance() throws {
        let planned = try firstPlannedSpawn()
        var world = try StreamedWorld(seed: seed)
        _ = try world.recenter(on: planned.spawn.cell)
        var population = StreamedCreatures()
        let player = FixtureCharacter(position: planned.cellOnRight(gap: 1))
        _ = population.advance(world: &world, character: player, stepCreatures: false)
        XCTAssertEqual(planned.gap(to: player), 1)
        XCTAssertEqual(holders(of: planned.identity, in: population).count, 1, "\(planned)")
    }

    // MARK: - Splits

    /// A killed streamed broodmaw leaves two broodmites at its split offsets,
    /// and the run that holds them saves, restores and keeps stepping.
    func testKilledBroodmawSplitsAndTheRunRoundTrips() throws {
        var camera = StreamedRunCamera()
        var run = try makePadRun(hitPoints: 100, camera: &camera)
        let origin = rightOfCharacter(run, gap: 10)
        let id = run.testAddCreature(kind: .broodmaw, position: origin)
        XCTAssertNotEqual(id, 0)
        let others = Set(run.creatures.map(\.id))
        run.testKillCreature(id: id)
        try run.advance(horizontal: 0, jump: false) { camera.residency(focus: $0) }

        let children = run.creatures.filter { !others.contains($0.id) && $0.kind == .broodmite }
        XCTAssertEqual(children.map(\.position), [CellPosition(x: origin.x - 3, y: origin.y),
                                                  CellPosition(x: origin.x + 5, y: origin.y)])

        let bytes = try codec.encode(run, wands: .streamedRunStart(seed: run.seed))
        var decoded = try codec.decode(bytes).run
        XCTAssertEqual(try codec.encode(decoded, wands: .streamedRunStart(seed: decoded.seed)), bytes)
        var decodedCamera = StreamedRunCamera()
        for _ in 0..<60 {
            try decoded.advance(horizontal: 0, jump: false) { decodedCamera.residency(focus: $0) }
        }
        XCTAssertNoThrow(try codec.encode(decoded, wands: .streamedRunStart(seed: decoded.seed)))
    }

    /// A split spawns only as many children as the live creature cap leaves
    /// room for.
    func testSplitSpawnsFewerChildrenAtTheCreatureCap() throws {
        let bystander = CellPosition(x: baseFocus.x + 30, y: baseFocus.y)
        for (maxLive, expected) in [(2, 1), (64, 2)] {
            var population = StreamedCreatures(maxLive: maxLive, maxKilled: 4)
            let id = population.testAdd(kind: .broodmaw, position: baseFocus, character: farCharacter)
            XCTAssertNotEqual(id, 0)
            XCTAssertNotEqual(population.testAdd(kind: .crawler, position: bystander, character: farCharacter), 0)
            var world = try makeWorld(population: &population)
            population.testKill(id: id)
            try tick(&world, &population, stepCreatures: true)
            XCTAssertEqual(population.creatures.filter { $0.kind == .broodmite }.count, expected,
                           "cap \(maxLive)")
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

    // MARK: - Settled skip against the full pass

    /// Folds one population step into `hash`, one word per value: the world's
    /// snapshot, the listed ids in list order, the population, the populated
    /// chunks, the damage, and the lengths of the event lists the step leaves
    /// on the simulation.
    private func fold(_ hash: UInt64, _ world: StreamedWorld, _ population: StreamedCreatures,
                      _ damage: StreamedCreatures.Damage) -> UInt64 {
        var hash = fnv1aAppendWord(hash, world.snapshot.digest)
        for creature in population.creatures {
            hash = fnv1aAppendWord(hash, creature.id)
        }
        hash = population.appendCreatureDigest(hash)
        for chunk in population.populatedChunks.sorted(by: { ($0.y, $0.x) < ($1.y, $1.x) }) {
            hash = fnv1aAppendWord(hash, UInt64(bitPattern: Int64(chunk.x)))
            hash = fnv1aAppendWord(hash, UInt64(bitPattern: Int64(chunk.y)))
        }
        for value in [damage.bite, damage.blast, damage.shot, world.simulation.explosionDamageEvents.count,
                      world.simulation.lastProjectilePaths.count] {
            hash = fnv1aAppendWord(hash, UInt64(value))
        }
        return hash
    }

    /// A scripted population steps while chunks load, creatures leave the
    /// simulated chunks by hand and by falling, a pack and a worm step, a
    /// territory member and the worm are killed, and the simulated chunks
    /// move by steps and by jumps. Returns the fold of every step so far at
    /// the end of each phase. With `forceFullPass` no step skips the
    /// population pass.
    private func scriptedStepPins(forceFullPass: Bool) throws -> [String: UInt64] {
        var world = try StreamedWorld(seed: seed, installBudgetPerTick: 2)
        var population = StreamedCreatures()
        var hash: UInt64 = 0
        var pins: [String: UInt64] = [:]
        func step(_ stepCreatures: Bool) {
            if forceFullPass { population.testForceFullPopulationPass() }
            let damage = population.advance(world: &world, character: farCharacter, stepCreatures: stepCreatures)
            hash = fold(hash, world, population, damage)
        }
        func advance(_ stepCreatures: Bool, focus: CellPosition? = nil) throws {
            let current = try XCTUnwrap(world.focus)
            _ = try world.advance(focus: focus ?? current)
            step(stepCreatures)
        }
        func isListed(_ id: UInt64) -> Bool { population.creatures.contains { $0.id == id } }

        // Without a focus no chunk is simulated, so every creature goes.
        let home = try killedHome()
        XCTAssertNotEqual(population.testAdd(kind: .crawler, position: home, character: farCharacter), 0)
        step(true)
        XCTAssertTrue(population.creatures.isEmpty)
        XCTAssertTrue(population.populatedChunks.isEmpty)
        step(true)
        pins["no focus"] = hash

        // Two chunks load per step until every simulated chunk is resident.
        var loadingSteps = 0
        while StreamedCreatures.eligibleChunks(of: world).count < 81, loadingSteps < 100 {
            _ = try world.stream(focus: home)
            step(loadingSteps % 2 == 0)
            loadingSteps += 1
        }
        XCTAssertGreaterThan(loadingSteps, 10)
        XCTAssertLessThan(loadingSteps, 100, "the simulated chunks load")
        pins["loading"] = hash

        // A pack of three and a worm step beside the planned creatures, in a
        // walled empty room so that no hazard of the cave reaches them.
        // Strokes, because a tick applies at most
        // `Simulation.maxSpellCommandsPerTick` single cells.
        for (radius, material) in [(15, Material.solid), (11, .empty)] {
            try world.enqueuePaintStroke(from: CellPosition(x: home.x - 48, y: home.y + 10),
                                         to: CellPosition(x: home.x + 48, y: home.y + 10),
                                         radius: radius, material: material, tick: world.currentTick + 1)
        }
        try advance(true)
        for x in (home.x - 48)...(home.x + 48) {
            XCTAssertEqual(world.simulation.material(at: CellPosition(x: x, y: home.y - 1)), .solid, "floor at \(x)")
            XCTAssertEqual(world.simulation.material(at: CellPosition(x: x, y: home.y)), .empty, "room at \(x)")
        }
        let leader = population.testAdd(kind: .scuttler, position: home, character: farCharacter)
        XCTAssertNotEqual(leader, 0)
        for offset in 1...2 {
            let position = CellPosition(x: home.x + 12 * offset, y: home.y)
            XCTAssertNotEqual(population.testAdd(kind: .scuttler, position: position, character: farCharacter,
                                                 packId: leader), 0)
        }
        XCTAssertNotEqual(population.testAdd(kind: .smallWorm, position: CellPosition(x: home.x - 40, y: home.y),
                                             character: farCharacter), 0)
        for _ in 0..<60 { try advance(true) }
        XCTAssertTrue(population.creatures.contains { $0.alive && $0.packId == leader })
        pins["stepping"] = hash

        // Moved by hand to a neighbouring simulated chunk, just past the
        // simulated chunks, and to chunks outside the world.
        let region = try XCTUnwrap(world.simulatedRegion)
        let west = region.x.lowerBound * SimulationGrid.chunkSize
        let moves = [(CellPosition(x: home.x + SimulationGrid.chunkSize, y: home.y), true),
                     (CellPosition(x: west - 1, y: home.y), false),
                     (CellPosition(x: -1, y: home.y), false),
                     (CellPosition(x: home.x, y: 5), false)]
        for (index, move) in moves.enumerated() {
            let id = population.testAdd(kind: .crawler, position: CellPosition(x: home.x - 100, y: home.y + 40 * index),
                                        character: farCharacter)
            XCTAssertNotEqual(id, 0)
            population.testMove(id: id, to: move.0)
            try advance(index % 2 == 0)
            XCTAssertEqual(isListed(id), move.1, "\(move.0)")
        }
        pins["moved out"] = hash

        // A creature falls out of the lowest simulated row during a step.
        let bottom = region.y.lowerBound * SimulationGrid.chunkSize
        // The shaft is walled and roofed so that nothing loose slides into it.
        // Strokes write only the simulated rows; commands dig the rows below.
        for (radius, material) in [(8, Material.solid), (6, .empty)] {
            try world.enqueuePaintStroke(from: CellPosition(x: home.x + 3, y: bottom + 12),
                                         to: CellPosition(x: home.x + 3, y: bottom),
                                         radius: radius, material: material, tick: world.currentTick + 1)
        }
        for y in (bottom - 10)..<bottom {
            for x in (home.x - 2)...(home.x + 8) {
                try world.enqueue(SimulationCommand(tick: world.currentTick + 1, position: CellPosition(x: x, y: y),
                                                    material: .empty))
            }
        }
        try advance(true)
        let falling = population.testAdd(kind: .crawler, position: CellPosition(x: home.x, y: bottom + 6),
                                         character: farCharacter)
        XCTAssertNotEqual(falling, 0)
        var fallTicks = 0
        while isListed(falling), fallTicks < 120 {
            try advance(true)
            fallTicks += 1
        }
        XCTAssertGreaterThan(fallTicks, 1)
        XCTAssertFalse(isListed(falling), "the crawler falls out")
        pins["fell out"] = hash

        // A killed territory member and a killed worm keep their death pose,
        // also over a step that steps no creature.
        let worm = population.testAdd(kind: .smallWorm, position: CellPosition(x: home.x - 40, y: home.y + 60),
                                      character: farCharacter)
        XCTAssertNotEqual(worm, 0)
        let member = try XCTUnwrap(population.territoryMemberIds.first)
        let retention = Int(StreamedCreatures.deathRetentionTicks)
        population.testKill(id: member)
        population.testKill(id: worm)
        for elapsed in 0...retention {
            try advance(elapsed != 2)
            XCTAssertEqual(isListed(member), elapsed < retention, "step \(elapsed)")
            XCTAssertEqual(isListed(worm), elapsed < retention, "step \(elapsed)")
        }
        XCTAssertNil(population.territory(of: member))
        XCTAssertEqual(population.killed.count, 1, "the worm has no planned identity")
        pins["killed"] = hash

        // The simulated chunks move on by two chunk columns.
        for offset in 1...16 {
            try advance(true, focus: CellPosition(x: home.x + 8 * offset, y: home.y))
        }
        XCTAssertNotEqual(world.simulatedRegion, region)
        pins["walked"] = hash

        // Jumps away, to the world's corner, where the simulated region is
        // clipped and holds the character, and back.
        for focus in [baseFocus, CellPosition(x: 96, y: -96), home] {
            try advance(false)
            _ = try world.recenter(on: focus)
            step(false)
            for _ in 0..<20 { try advance(true) }
            XCTAssertEqual(population.populatedChunks, Set(StreamedCreatures.eligibleChunks(of: world)))
        }
        XCTAssertFalse(population.creatures.isEmpty)
        pins["jumped"] = hash

        return pins
    }

    /// A scripted run fights with bites, a creature's blast, a painted blast
    /// and spells, ticks on after the character's death, then a run without
    /// creatures ticks. Returns, at the end of each phase, the fold of every
    /// tick so far: the run's state digest, creature list, vitals and event
    /// list lengths. With `forceFullPass` no tick skips the population pass.
    private func scriptedRunPins(forceFullPass: Bool) throws -> [String: UInt64] {
        let blueprint = try XCTUnwrap(RecipeRegistry.blueprintById["firebolt"])
        var camera = StreamedRunCamera()
        var run = try makePadRun(hitPoints: 100, camera: &camera)
        var hash: UInt64 = 0
        var pins: [String: UInt64] = [:]
        func advance() throws {
            if forceFullPass { run.testForceFullPopulationPass() }
            try run.advance(horizontal: 0, jump: false) { camera.residency(focus: $0) }
            for creature in run.creatures {
                hash = fnv1aAppendWord(hash, creature.id)
            }
            for word in [run.stateDigest, UInt64(run.vitals.healthThousandths),
                         UInt64(run.world.simulation.explosionDamageEvents.count),
                         UInt64(run.world.simulation.lastProjectilePaths.count)] {
                hash = fnv1aAppendWord(hash, word)
            }
        }

        XCTAssertNotEqual(run.testAddCreature(kind: .suicidegrub, position: rightOfCharacter(run, gap: 1)), 0)
        // Beside the character: one grain of the grub's remains would stop a
        // crawler that still had to walk up.
        let target = run.testAddCreature(kind: .crawler, position: CellPosition(
            x: run.spawn.x - species(for: .crawler).width, y: run.spawn.y))
        XCTAssertNotEqual(target, 0)
        var bitten = false
        var largestLoss = 0
        for elapsed in 0..<150 {
            if elapsed == 60 {
                let center = CellPosition(x: run.spawn.x + 20, y: run.spawn.y + 24)
                XCTAssertTrue(try run.enqueuePaintedBlast(center: center, radius: 4))
            }
            if elapsed >= 90, elapsed % 15 == 0 {
                XCTAssertNotEqual(run.castSpell(blueprint: blueprint, origin: run.character.cameraCenter,
                                                toward: CellPosition(x: run.spawn.x - 20, y: run.spawn.y + 2)), 0)
            }
            let healthBefore = run.vitals.healthThousandths
            let blastQueued = run.creaturePopulation.queuedBlastCount > 0
            try advance()
            bitten = bitten || run.vitals.lastDamageCause == .contact
            if blastQueued {
                largestLoss = max(largestLoss, healthBefore - run.vitals.healthThousandths)
            }
        }
        XCTAssertEqual(run.vitals.outcome, .playing)
        XCTAssertTrue(bitten)
        XCTAssertGreaterThanOrEqual(largestLoss, 24_000, "the grub's blast, radius 4 × 6 HP")
        pins["fight"] = hash

        run.testDamage(1000, cause: .contact)
        for _ in 0..<20 { try advance() }
        XCTAssertEqual(run.vitals.outcome, .died)
        pins["died"] = hash

        camera = StreamedRunCamera()
        run = try StreamedRun(seed: seed) { camera.residency(focus: $0) }
        run.testDisableCreatures()
        for _ in 0..<10 { try advance() }
        XCTAssertTrue(run.creatures.isEmpty)
        pins["no creatures"] = hash

        return pins
    }

    func testSettledSkipMatchesFullPassOverScriptedSteps() throws {
        XCTAssertEqual(try scriptedStepPins(forceFullPass: false), try scriptedStepPins(forceFullPass: true))
    }

    func testSettledSkipMatchesFullPassOverScriptedRunTicks() throws {
        XCTAssertEqual(try scriptedRunPins(forceFullPass: false), try scriptedRunPins(forceFullPass: true))
    }
}
