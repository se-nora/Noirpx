import WorldTestSupport
import XCTest
import GamePresentation
@testable import SimulationCore

/// Territory membership of a streamed run's creatures: joined at spawn while
/// the territory has a place, and dropped when the creature is removed.
final class StreamedTerritoryAssignmentTests: XCTestCase {
    private typealias Identity = StreamedCreatures.SpawnIdentity

    private let seed = StreamedRunTests.seed

    // MARK: - Fixtures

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

    private func territoryGenerator() -> TerritoryGenerator {
        TerritoryGenerator(generator: StreamedWorldGenerator(seed: seed))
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

    /// A world and population with a listed member `accepts` picks, at the
    /// first of `homeShifts` that has one.
    private func makeWorldWithMember(
        where accepts: (Identity, ChunkPosition) -> Bool
    ) throws -> (world: StreamedWorld, population: StreamedCreatures, member: Creature, shift: Int) {
        for shift in homeShifts {
            var population = StreamedCreatures()
            let world = try makeWorld(population: &population, focus: focus(shiftedBy: shift))
            let homeChunk = ChunkPosition(cell: focus(shiftedBy: shift))
            let member = population.creatures.first {
                guard population.territory(of: $0.id) != nil,
                      let identity = population.identity(of: $0.id) else { return false }
                return accepts(identity, homeChunk)
            }
            if let member {
                return (world, population, member, shift)
            }
        }
        return try XCTUnwrap(nil, "no home focus has a fitting member")
    }

    /// The crawlers a synthetic plan of `chunk` spawns, 10 cells apart.
    private func crawlers(_ count: Int, in chunk: ChunkPosition) -> [StreamedCreatureSpawn] {
        (0..<count).map { index in
            StreamedCreatureSpawn(kind: .crawler,
                                  cell: CellPosition(x: chunk.x * SimulationGrid.chunkSize + 2 + 10 * index,
                                                     y: chunk.y * SimulationGrid.chunkSize + 32))
        }
    }

    /// The id of the listed creature holding `identity`.
    private func id(of identity: Identity, in population: StreamedCreatures) throws -> UInt64 {
        try XCTUnwrap(population.creatures.first { population.identity(of: $0.id) == identity }).id
    }

    private func assertMembershipConsistent(_ population: StreamedCreatures, _ generator: TerritoryGenerator,
                                            file: StaticString = #filePath, line: UInt = #line) {
        let listed = Set(population.creatures.map(\.id))
        var identities: Set<Identity> = []
        for id in population.territoryMemberIds {
            XCTAssertTrue(listed.contains(id), "member \(id) is not listed", file: file, line: line)
            guard let identity = population.identity(of: id), let territory = population.territory(of: id) else {
                XCTFail("member \(id) has no identity or territory", file: file, line: line)
                continue
            }
            XCTAssertEqual(territory, generator.territory(containing: identity.chunk), file: file, line: line)
            XCTAssertTrue(territory.contains(identity.chunk), file: file, line: line)
            XCTAssertLessThanOrEqual(population.territoryMemberCount(center: territory.center),
                                     StreamedCreatures.maxTerritoryMembers, file: file, line: line)
            XCTAssertTrue(identities.insert(identity).inserted, "\(identity) is a member twice",
                          file: file, line: line)
        }
    }

    // MARK: - Assignment

    func testRunPopulationAssignsCreaturesToTheirSpawnTerritory() throws {
        let generator = territoryGenerator()
        var camera = StreamedRunCamera()
        var run = try StreamedRun(seed: seed) { camera.residency(focus: $0) }
        run.testSetHealth(100_000)
        var controller = DescentController(generator: run.world.generator)
        var listed: Set<UInt64> = []
        var assigned: Set<UInt64> = []
        // The first 300 ticks from the spawn pad assign no creature (measured: 5 listed, 0 assigned).
        let ticks = 600
        for _ in 1...ticks {
            let input = controller.input(for: run.character)
            try run.advance(horizontal: input.horizontal, jump: input.jump, heldJump: input.heldJump) { camera.residency(focus: $0) }
            assertMembershipConsistent(run.creaturePopulation, generator)
            listed.formUnion(run.creatures.map(\.id))
            assigned.formUnion(run.creaturePopulation.territoryMemberIds)
        }
        XCTAssertGreaterThanOrEqual(assigned.count, 1)
        print("territory assignment: seed 0x\(String(seed, radix: 16)), start spawnPad, ticks \(ticks), "
            + "listed \(listed.count), assigned \(assigned.count), unassigned \(listed.subtracting(assigned).count)")
    }

    func testCapLimitsMembershipNotSpawningAcrossChunks() throws {
        let generator = territoryGenerator()
        let home = ChunkPosition(cell: baseFocus)
        let region = ChunkRegion(x: home.x - 4 ... home.x + 4, y: home.y - 4 ... home.y + 4)
        let territory = try XCTUnwrap(region.positions.lazy.compactMap { generator.territory(containing: $0) }.first)
        let first = territory.center
        let second = ChunkPosition(x: first.x + 1, y: first.y)

        var population = StreamedCreatures()
        for chunk in [first, second] {
            population.populate(chunk, plan: crawlers(3, in: chunk), territory: territory, held: [],
                                character: farCharacter)
            assertMembershipConsistent(population, generator)
        }

        let identities = [first, second].flatMap { chunk in (0..<3).map { Identity(chunk: chunk, index: $0) } }
        XCTAssertEqual(population.creatures.compactMap { population.identity(of: $0.id) }, identities)
        let expected = try (identities.prefix(4)).map { try id(of: $0, in: population) }
        XCTAssertEqual(population.territoryMemberIds, expected.sorted())
        XCTAssertEqual(population.territoryMemberCount(center: territory.center), 4)
    }

    func testEvictedMemberFreesPlaceWithoutPromotion() throws {
        let generator = territoryGenerator()
        var world = try StreamedWorld(seed: seed)
        _ = try world.recenter(on: baseFocus)
        let chunk = try XCTUnwrap(StreamedCreatures.eligibleChunks(of: world).first {
            generator.territory(containing: $0) != nil
        })
        let territory = try XCTUnwrap(generator.territory(containing: chunk))
        let plan = crawlers(6, in: chunk)

        var population = StreamedCreatures()
        population.populate(chunk, plan: plan, territory: territory, held: [], character: farCharacter)
        assertMembershipConsistent(population, generator)
        _ = population.advance(world: &world, character: farCharacter, stepCreatures: false)
        assertMembershipConsistent(population, generator)

        XCTAssertEqual(population.territoryMemberCount(center: territory.center), 4)
        for index in 4...5 {
            let over = try id(of: Identity(chunk: chunk, index: index), in: population)
            XCTAssertNil(population.territory(of: over), "index \(index)")
        }
        let unassigned = population.creatures.map(\.id).filter { id in
            guard let identity = population.identity(of: id) else { return false }
            return territory.contains(identity.chunk) && population.territory(of: id) == nil
        }
        XCTAssertGreaterThanOrEqual(unassigned.count, 2)

        let evicted = try id(of: Identity(chunk: chunk, index: 0), in: population)
        population.testMove(id: evicted, to: CellPosition(x: plan[0].cell.x - 10 * SimulationGrid.chunkSize,
                                                          y: plan[0].cell.y))
        try tick(&world, &population, stepCreatures: false)
        assertMembershipConsistent(population, generator)
        XCTAssertEqual(population.territoryMemberCount(center: territory.center), 3)
        XCTAssertNil(population.territory(of: evicted))
        let listed = Set(population.creatures.map(\.id))
        for id in unassigned {
            XCTAssertTrue(listed.contains(id), "creature \(id)")
            XCTAssertNil(population.territory(of: id), "creature \(id) was promoted")
        }

        population.populate(chunk, plan: [plan[0]], territory: territory, held: [], character: farCharacter)
        assertMembershipConsistent(population, generator)
        let replacement = try id(of: Identity(chunk: chunk, index: 0), in: population)
        XCTAssertNotEqual(replacement, evicted)
        XCTAssertEqual(population.territory(of: replacement), territory)
        XCTAssertEqual(population.territoryMemberCount(center: territory.center), 4)
    }

    func testDeadMemberKeepsPlaceUntilRemoved() throws {
        let generator = territoryGenerator()
        var (world, population, member, shift) = try makeWorldWithMember { _, _ in true }
        print("territory dead member: home focus shifted by \(shift)")
        assertMembershipConsistent(population, generator)
        population.testKill(id: member.id)
        for step in 1...6 {
            try tick(&world, &population, stepCreatures: true)
            assertMembershipConsistent(population, generator)
            XCTAssertNotNil(population.territory(of: member.id), "tick \(step)")
        }
        try tick(&world, &population, stepCreatures: true)
        assertMembershipConsistent(population, generator)
        XCTAssertNil(population.territory(of: member.id))
    }

    func testWanderedMemberKeepsMembershipAcrossRepopulation() throws {
        let generator = territoryGenerator()
        var (world, population, member, shift) = try makeWorldWithMember { identity, homeChunk in
            identity.chunk.x < homeChunk.x + StreamedWorld.simulatedRadius
        }
        print("territory wandered member: home focus shifted by \(shift)")
        assertMembershipConsistent(population, generator)
        let identity = try XCTUnwrap(population.identity(of: member.id))
        let territory = try XCTUnwrap(population.territory(of: member.id))

        func assertStillOneMember() {
            assertMembershipConsistent(population, generator)
            XCTAssertEqual(population.territory(of: member.id), territory)
            XCTAssertEqual(population.creatures.filter { population.identity(of: $0.id) == identity }.map(\.id),
                           [member.id])
            let members = population.territoryMemberIds.filter {
                population.territory(of: $0)?.center == territory.center
            }
            XCTAssertEqual(members.filter { $0 == member.id }.count, 1)
            XCTAssertLessThanOrEqual(population.territoryMemberCount(center: territory.center),
                                     StreamedCreatures.maxTerritoryMembers)
        }

        population.testMove(id: member.id, to: CellPosition(x: member.position.x + SimulationGrid.chunkSize,
                                                            y: member.position.y))
        let baseChunk = ChunkPosition(cell: baseFocus)
        try jump(&world, &population, to: focus(shiftedBy: identity.chunk.x + 5 - baseChunk.x))
        XCTAssertFalse(StreamedCreatures.eligibleChunks(of: world).contains(identity.chunk))
        assertStillOneMember()

        try jump(&world, &population, to: focus(shiftedBy: shift))
        XCTAssertTrue(population.populatedChunks.contains(identity.chunk))
        assertStillOneMember()
    }

    func testIdenticalEvictAndRepopulateRunsEndWithEqualMemberships() throws {
        let generator = territoryGenerator()
        let shift = try makeWorldWithMember { _, _ in true }.shift
        print("territory repopulation: home focus shifted by \(shift)")

        func run() throws -> StreamedCreatures {
            var population = StreamedCreatures()
            var world = try makeWorld(population: &population, focus: focus(shiftedBy: shift))
            assertMembershipConsistent(population, generator)
            for chunks in [shift + 10, shift] {
                try jump(&world, &population, to: focus(shiftedBy: chunks))
                assertMembershipConsistent(population, generator)
            }
            return population
        }

        let first = try run()
        let second = try run()
        XCTAssertFalse(first.territoryMemberIds.isEmpty)
        XCTAssertEqual(first.territoryMemberIds, second.territoryMemberIds)
        for id in first.territoryMemberIds {
            XCTAssertEqual(first.territory(of: id), second.territory(of: id), "creature \(id)")
        }
    }

    func testIdentityLessSpawnIsUnassigned() throws {
        let generator = territoryGenerator()
        let home = ChunkPosition(cell: baseFocus)
        let region = ChunkRegion(x: home.x - 4 ... home.x + 4, y: home.y - 4 ... home.y + 4)
        let chunk = try XCTUnwrap(region.positions.first { generator.territory(containing: $0) != nil })
        var population = StreamedCreatures()
        let added = population.testAdd(kind: .crawler, position: crawlers(1, in: chunk)[0].cell,
                                       character: farCharacter)
        XCTAssertNotEqual(added, 0)
        assertMembershipConsistent(population, generator)
        XCTAssertNil(population.territory(of: added))
    }
}

// MARK: - Territorial aggro

extension StreamedTerritoryAssignmentTests {
    /// The first listed member whose chase can be observed: it is hostile to
    /// the player (an unprovoked neutral species never chases), chases, has no
    /// attack that starts at any distance or removes the attacker, and loses
    /// interest well inside a territory's width.
    private func aggroCandidate(_ population: StreamedCreatures) -> Creature? {
        population.creatures.first { creature in
            let spec = species(for: creature.kind)
            return population.territory(of: creature.id) != nil && creature.alive
                && CreatureRelations.shipped.playerRelation(creature.kind) == .hostile
                && spec.attackMode != .stationaryTurret && spec.attackMode != .allyHealer
                && spec.attackMode != .suicideBlast
                && spec.movementMode != .burrower && spec.loseInterestRadius < 96
        }
    }

    /// A character whose center is the corner of `member`'s territory farthest
    /// from it.
    static func insideCharacter(for member: Creature,
                                in territory: TerritoryComponent) -> FixtureCharacter {
        let cells = territory.cells
        let corner = CellPosition(
            x: member.center.x - cells.minX > cells.maxX - member.center.x ? cells.minX : cells.maxX,
            y: member.center.y - cells.minY > cells.maxY - member.center.y ? cells.minY : cells.maxY)
        return FixtureCharacter(position: CellPosition(x: corner.x - FixtureCharacter.width / 2,
                                                       y: corner.y - FixtureCharacter.height / 2))
    }

    private func worldWithAggroCandidate() throws
        -> (world: StreamedWorld, population: StreamedCreatures, member: Creature) {
        for shift in homeShifts {
            var population = StreamedCreatures()
            let world = try makeWorld(population: &population, focus: focus(shiftedBy: shift))
            if let member = aggroCandidate(population) {
                return (world, population, member)
            }
        }
        return try XCTUnwrap(nil, "no home focus has an aggro candidate")
    }

    private func step(_ world: inout StreamedWorld, _ population: inout StreamedCreatures,
                      character: FixtureCharacter) throws {
        _ = try world.advance(focus: try XCTUnwrap(world.focus))
        _ = population.advance(world: &world, character: character, stepCreatures: true)
    }

    private func listed(_ id: UInt64, in population: StreamedCreatures) throws -> Creature {
        try XCTUnwrap(population.creatures.first { $0.id == id }, "creature \(id) is not listed")
    }

    func testPlannedMemberChasesUnassignedTwinDoesNot() throws {
        var (world, population, member) = try worldWithAggroCandidate()
        let territory = try XCTUnwrap(population.territory(of: member.id))
        let character = Self.insideCharacter(for: member, in: territory)
        let twin = population.testAdd(kind: member.kind,
                                      position: CellPosition(x: member.position.x, y: member.position.y + 40),
                                      character: farCharacter)
        XCTAssertNotEqual(twin, 0)
        population.testMove(id: twin, to: member.position)
        XCTAssertNil(population.territory(of: twin))

        try step(&world, &population, character: character)

        XCTAssertTrue(try listed(member.id, in: population).alive)
        XCTAssertTrue(try listed(twin, in: population).alive)
        XCTAssertEqual(try listed(member.id, in: population).state, .chase, "\(member.kind)")
        XCTAssertNotEqual(try listed(twin, in: population).state, .chase, "\(member.kind)")
    }

    func testOverCapCreatureDoesNotChase() throws {
        let generator = territoryGenerator()
        let home = ChunkPosition(cell: baseFocus)
        let region = ChunkRegion(x: home.x - 4 ... home.x + 4, y: home.y - 4 ... home.y + 4)
        let territory = try XCTUnwrap(region.positions.lazy.compactMap { generator.territory(containing: $0) }.first)

        var population = StreamedCreatures()
        population.populate(territory.center, plan: crawlers(5, in: territory.center), territory: territory,
                            held: [], character: farCharacter)
        XCTAssertEqual(population.creatures.count, 5)
        let row = try XCTUnwrap(population.creatures.first).position.y
        let spawns = population.creatures.map(\.center.x)
        let cells = territory.cells
        let farEdge = try XCTUnwrap(spawns.min()) - cells.minX > cells.maxX - XCTUnwrap(spawns.max())
            ? cells.minX : cells.maxX
        let character = CellPosition(x: farEdge - FixtureCharacter.width / 2,
                                     y: row - FixtureCharacter.height / 2)

        for (index, creature) in population.creatures.enumerated() {
            var stepped = creature
            XCTAssertEqual(population.territory(of: creature.id) != nil, index < 4, "index \(index)")
            XCTAssertGreaterThan(abs(creature.center.x - farEdge), creature.detectionRadius, "index \(index)")
            stepped.advance(bounds: StreamedWorld.worldCells.minX...StreamedWorld.worldCells.maxX,
                            materialAt: { $0.y == row - 1 ? .solid : .empty },
                            characterPosition: character, characterBody: .empty,
                            territory: population.territory(of: creature.id))
            XCTAssertEqual(stepped.state, index < 4 ? .chase : .idle, "index \(index)")
        }
    }

    func testSplitChildrenOfMemberDoNotChase() throws {
        let generator = territoryGenerator()
        let home = ChunkPosition(cell: baseFocus)
        let region = ChunkRegion(x: home.x - 4 ... home.x + 4, y: home.y - 4 ... home.y + 4)
        let territory = try XCTUnwrap(region.positions.lazy.compactMap { generator.territory(containing: $0) }.first)
        let size = SimulationGrid.chunkSize
        let center = CellPosition(x: territory.center.x * size + size / 2, y: territory.center.y * size + size / 2)
        var world = try StreamedWorld(seed: seed)
        _ = try world.recenter(on: center)

        var population = StreamedCreatures()
        population.populate(territory.center, plan: [StreamedCreatureSpawn(kind: .broodmaw, cell: center)],
                            territory: territory, held: [], character: farCharacter)
        let parent = try XCTUnwrap(population.creatures.first)
        XCTAssertNotNil(population.territory(of: parent.id))

        population.testKill(id: parent.id)
        try step(&world, &population, character: farCharacter)
        let children = population.creatures.filter { $0.kind == .broodmite && population.identity(of: $0.id) == nil }
        XCTAssertFalse(children.isEmpty, "the member did not split")

        // Generated footing around the parent is not guaranteed, so each child
        // is stepped on a flat floor with the membership the run stored for it.
        let character = Self.insideCharacter(for: parent, in: territory)
        for child in children {
            XCTAssertNil(population.territory(of: child.id), "child \(child.id)")
            var stepped = child
            XCTAssertTrue(stepped.alive, "child \(child.id)")
            XCTAssertGreaterThan(abs(stepped.center.x - character.position.x - FixtureCharacter.width / 2),
                                 stepped.detectionRadius, "child \(child.id)")
            stepped.advance(bounds: StreamedWorld.worldCells.minX...StreamedWorld.worldCells.maxX,
                            materialAt: { $0.y == child.position.y - 1 ? .solid : .empty },
                            characterPosition: character.position, characterBody: .empty,
                            territory: population.territory(of: child.id))
            XCTAssertTrue(stepped.alive, "child \(child.id)")
            XCTAssertEqual(stepped.state, .idle, "child \(child.id)")
        }
    }

    func testSameSeedAggroRunsHaveEqualDigests() throws {
        var first = try worldWithAggroCandidate()
        var second = try worldWithAggroCandidate()
        XCTAssertEqual(first.member.id, second.member.id)
        let id = first.member.id
        let territory = try XCTUnwrap(first.population.territory(of: id))
        let inside = Self.insideCharacter(for: first.member, in: territory)

        for tick in 1...80 {
            let character = tick <= 20 ? inside : farCharacter
            try step(&first.world, &first.population, character: character)
            try step(&second.world, &second.population, character: character)
            XCTAssertEqual(first.population.appendCreatureDigest(0), second.population.appendCreatureDigest(0),
                           "tick \(tick)")
            if tick == 20 {
                XCTAssertEqual(try listed(id, in: first.population).state, .chase)
            }
            if tick == 79 {
                XCTAssertEqual(try listed(id, in: first.population).state, .chase)
            }
            if tick == 80 {
                XCTAssertEqual(try listed(id, in: first.population).state, .wander)
            }
        }
    }

    func testDigestIncludesMemberships() throws {
        let generator = territoryGenerator()
        let home = ChunkPosition(cell: baseFocus)
        let region = ChunkRegion(x: home.x - 4 ... home.x + 4, y: home.y - 4 ... home.y + 4)
        let territory = try XCTUnwrap(region.positions.lazy.compactMap { generator.territory(containing: $0) }.first)

        func populated(_ territory: TerritoryComponent?, at center: ChunkPosition) -> StreamedCreatures {
            var population = StreamedCreatures()
            population.populate(center, plan: crawlers(3, in: center), territory: territory, held: [],
                                character: farCharacter)
            return population
        }

        let member = populated(territory, at: territory.center)
        let unassigned = populated(nil, at: territory.center)
        XCTAssertEqual(member.creatures.count, 3)
        XCTAssertEqual(member.creatures.map(\.id), unassigned.creatures.map(\.id))
        XCTAssertEqual(member.creatures.map(\.position), unassigned.creatures.map(\.position))
        XCTAssertEqual(member.creatures.map { member.identity(of: $0.id) },
                       unassigned.creatures.map { unassigned.identity(of: $0.id) })
        XCTAssertNotEqual(member.appendCreatureDigest(0), unassigned.appendCreatureDigest(0))
        XCTAssertEqual(member.appendCreatureDigest(0),
                       populated(territory, at: territory.center).appendCreatureDigest(0))
    }
}
