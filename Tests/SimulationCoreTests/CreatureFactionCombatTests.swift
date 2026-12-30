/// Creature factions in combat: who targets whom, creature bites, the
/// friendly-fire gate on creature shots and blasts, provocation of species
/// neutral to the player, target locks and the relation digest words.
@testable import SimulationCore
import XCTest

final class CreatureFactionCombatTests: XCTestCase {
    private typealias ProjectilePath = (projectileId: UInt64, cells: [CellPosition], damageType: DamageType,
                                        damageBonus: Int, owner: ProjectileOwner)

    private let digestSeed: UInt64 = 0xcbf2_9ce4_8422_2325
    /// The floor's top row is y 10, so a creature standing on it has y 11.
    private static let groundY = 11

    /// A flat stone floor over y 0...10 across `width` cells.
    private static func floorCells(width: Int) -> [CellPosition: Material] {
        var cells: [CellPosition: Material] = [:]
        for x in 0..<width {
            for y in 0...10 {
                cells[CellPosition(x: x, y: y)] = .solid
            }
        }
        return cells
    }

    /// A cave run on the flat floor with the player standing at `playerX`,
    /// far from the creatures the tests add near the left wall.
    private func makeRun(playerX: Int = 180) throws -> CaveRun {
        try CaveRun.authored(seed: 5, width: 192, height: 48, cells: Self.floorCells(width: 192),
                             playerPosition: CellPosition(x: playerX, y: Self.groundY))
    }

    /// A row of cells across `creature`'s body at its center height.
    private func pathThrough(_ creature: Creature) -> [CellPosition] {
        (creature.position.x - 2...creature.position.x + creature.width + 1).map {
            CellPosition(x: $0, y: creature.center.y)
        }
    }

    private func isMeleeBiter(_ kind: Creature.Kind) -> Bool {
        species(for: kind).attackMode == .melee && species(for: kind).biteHitPoints > 0
    }

    /// The creature pass driven directly, so a test sets the relations and
    /// reads the pass outcome. Ids are handed out in add order, so the list
    /// stays sorted by id.
    private struct Pass {
        var creatures: [Creature] = []
        var state = CreatureTick.State(nextCreatureId: 1, playerHitProjectileIds: [], wormExcavationTotals: [:],
                                       globalExcavatedCells: 0)
        var simulation: Simulation
        var character: FixtureCharacter
        var rules: CreatureTick.Rules
        let extents: CellRect
        var tick: UInt64 = 0

        init(relations: CreatureRelations = .shipped, maxAlive: Int = 256, width: Int = 192,
             playerX: Int = 180) throws {
            let run = try CaveRun.authored(seed: 5, width: width, height: 48,
                                           cells: CreatureFactionCombatTests.floorCells(width: width),
                                           playerPosition: CellPosition(x: playerX, y: groundY))
            simulation = run.simulation
            character = FixtureCharacter(position: CellPosition(x: playerX, y: groundY))
            rules = CreatureTick.Rules(glassCannon: false, maxAlive: maxAlive, maxGlobalExcavations: 0,
                                       relations: relations)
            extents = CellRect(minX: 0, minY: 0, maxX: width - 1, maxY: 47)
        }

        /// Adds a creature standing on the floor at `x` and returns its index.
        @discardableResult
        mutating func add(_ kind: Creature.Kind, x: Int, y: Int = groundY) -> Int {
            creatures.append(Creature(id: state.nextCreatureId, kind: kind, position: CellPosition(x: x, y: y)))
            state.nextCreatureId += 1
            return creatures.count - 1
        }

        /// Places the player so its body center is `center`.
        mutating func placePlayer(center: CellPosition) {
            character = FixtureCharacter(position: CellPosition(x: center.x - FixtureCharacter.width / 2,
                                                                y: center.y - FixtureCharacter.height / 2))
        }

        /// One creature pass with these projectile paths and blasts as the
        /// tick's damage; neither carries over to the next pass.
        @discardableResult
        mutating func step(projectilePaths: [ProjectilePath] = [],
                           explosions: [ExplosionDamageEvent] = []) -> CreatureTick.Outcome {
            tick += 1
            simulation.lastProjectilePaths = projectilePaths
            simulation.explosionDamageEvents = explosions
            let outcome = CreatureTick.advance(creatures: &creatures, state: &state, simulation: &simulation,
                                               cells: CaveCreatureCells(), rules: rules, character: character,
                                               bounds: Simulation.coordinateBounds, extents: extents, tick: tick)
            simulation.lastProjectilePaths = []
            simulation.explosionDamageEvents = []
            return outcome
        }

        func creature(id: UInt64) -> Creature? {
            creatures.first { $0.id == id }
        }
    }

    // MARK: - AC3 relations drive targets

    func testUnalignedCrawlerTargetsAnotherSpeciesNotItsOwn() throws {
        var pass = try Pass(relations: .unaligned)
        let crawler = pass.add(.crawler, x: 20)
        let nearCrawler = pass.add(.crawler, x: 28)
        let basher = pass.add(.basher, x: 40)
        pass.step()
        // The other crawler is nearer, but the same kind keeps the peace.
        XCTAssertEqual(pass.creatures[crawler].lockedTargetId, pass.creatures[basher].id)
        XCTAssertEqual(pass.creatures[nearCrawler].lockedTargetId, pass.creatures[basher].id)
        XCTAssertEqual(pass.creatures[basher].lockedTargetId, pass.creatures[nearCrawler].id)
    }

    func testShippedCavernSpeciesDoNotTargetEachOther() throws {
        var pass = try Pass()
        let crawler = pass.add(.crawler, x: 20)
        let basher = pass.add(.basher, x: 30)
        let outcome = pass.step()
        XCTAssertNil(pass.creatures[crawler].lockedTargetId)
        XCTAssertNil(pass.creatures[basher].lockedTargetId)
        XCTAssertEqual(outcome.targetCandidateEvaluations, 0)
    }

    // MARK: - AC4 creature melee

    func testCrawlerAndBroodmiteFightToADeathInACaveRun() throws {
        var run = try makeRun()
        XCTAssertNotNil(run.addCreature(kind: .crawler, at: CellPosition(x: 20, y: Self.groundY)))
        XCTAssertNotNil(run.addCreature(kind: .broodmite, at: CellPosition(x: 30, y: Self.groundY)))
        let playerHealth = run.healthThousandths
        var dead: Set<UInt64> = []
        var firstDeathTick: Int?
        for tick in 1...300 {
            try run.advance(horizontal: 0, jump: false)
            for creature in run.creatures where !creature.alive {
                dead.insert(creature.id)
            }
            XCTAssertEqual(run.runKills, dead.count, "tick \(tick): one kill per death")
            if firstDeathTick == nil, !dead.isEmpty { firstDeathTick = tick }
        }
        XCTAssertNotNil(firstDeathTick, "the two factions fight until one of them dies")
        XCTAssertEqual(run.healthThousandths, playerHealth, "creature bites on creatures never reach the player")
    }

    func testArmorAbsorbsABiteAndTheBittenCreatureFlashes() throws {
        var run = try makeRun()
        let basherId = try XCTUnwrap(run.addCreature(kind: .basher, at: CellPosition(x: 20, y: Self.groundY)))
        XCTAssertNotNil(run.addCreature(kind: .broodmite, at: CellPosition(x: 30, y: Self.groundY)))
        // The basher never bites back, so the broodmite keeps biting it.
        run.testMutateCreature(at: 0) { $0.bitePauseRemaining = 10_000 }
        var bites: [(health: Int, armor: Int, flash: Int)] = []
        var lastArmor = 4
        var lastHealth = 6
        for _ in 0..<200 {
            try run.advance(horizontal: 0, jump: false)
            let basher = try XCTUnwrap(run.creatures.first { $0.id == basherId })
            if basher.armor != lastArmor || basher.health != lastHealth {
                bites.append((basher.health, basher.armor, basher.hitFlashTicksRemaining))
                lastArmor = basher.armor
                lastHealth = basher.health
            }
            if bites.count == 2 { break }
        }
        XCTAssertEqual(bites.count, 2)
        guard bites.count == 2 else { return }
        // A bite of 6 halves to 3 on the armored profile: the first is all
        // armor, the second spends the last armor point and 2 health.
        XCTAssertEqual(bites[0].health, 6)
        XCTAssertEqual(bites[0].armor, 1)
        XCTAssertEqual(bites[0].flash, Creature.hitFlashDurationTicks)
        XCTAssertEqual(bites[1].health, 4)
        XCTAssertEqual(bites[1].armor, 0)
        XCTAssertEqual(bites[1].flash, Creature.hitFlashDurationTicks)
    }

    func testStreamedBroodCreatureAndCavernCreatureFight() throws {
        var population = StreamedCreatures()
        // Centers at most one cell apart, so that the bodies touch: a splitwing walks
        // like a ground creature, and a ledge between the two would keep them apart.
        let touching = 0...1
        var (world, member) = try streamedWorld(&population, territorial: false, rings: { _ in [touching] })
        let identity = population.identity(of: member.id)
        let splitwing = population.testAdd(kind: .splitwing,
                                           position: CellPosition(x: member.position.x, y: member.position.y + 40),
                                           character: farCharacter)
        XCTAssertNotEqual(splitwing, 0)
        let place = try XCTUnwrap(openBox(for: .splitwing, around: member.center, distances: touching, in: &world))
        population.testMove(id: splitwing, to: place)

        var bitten = false
        var death: UInt64?
        for tick in 1...120 {
            let before = population.creatures
            let damage = try streamedStep(&world, &population, character: farCharacter)
            XCTAssertEqual(damage.bite, 0, "tick \(tick): creature bites on creatures never reach the player")
            for id in [member.id, splitwing] {
                guard let old = before.first(where: { $0.id == id }),
                      let new = population.creatures.first(where: { $0.id == id }) else { continue }
                // Armor counts: a basher's first bites only wear it down.
                if new.health + new.armor < old.health + old.armor {
                    bitten = true
                    XCTAssertEqual(new.hitFlashTicksRemaining, Creature.hitFlashDurationTicks, "tick \(tick)")
                }
                if old.alive, !new.alive, death == nil { death = id }
            }
            if death != nil { break }
        }
        XCTAssertTrue(bitten)
        let dead = try XCTUnwrap(death, "one of the two dies within the time box")
        for _ in 0..<10 {
            _ = try streamedStep(&world, &population, character: farCharacter)
        }
        if dead == member.id, let identity {
            XCTAssertEqual(population.killed.filter { $0 == identity }.count, 1, "the kill is recorded once")
        }
    }

    // MARK: - AC5 friendly fire

    func testSameFactionCrawlersInContactTakeNoDamage() throws {
        var run = try makeRun()
        XCTAssertNotNil(run.addCreature(kind: .crawler, at: CellPosition(x: 20, y: Self.groundY)))
        XCTAssertNotNil(run.addCreature(kind: .crawler, at: CellPosition(x: 30, y: Self.groundY)))
        run.testMutateCreature(at: 1) { $0.position = CellPosition(x: 22, y: Self.groundY) }
        for tick in 1...120 {
            try run.advance(horizontal: 0, jump: false)
            for creature in run.creatures {
                XCTAssertEqual(creature.health, 3, "tick \(tick): crawler \(creature.id)")
                XCTAssertNil(creature.lockedTargetId, "tick \(tick)")
            }
        }
    }

    /// The health of a crawler and a broodmite after a spitling's shot
    /// crosses each, with creature friendly fire set as given.
    private func healthAfterSpitlingShot(friendlyFire: Bool) throws -> (crawler: Int, broodmite: Int) {
        var run = try makeRun()
        run.creatureFriendlyFire = friendlyFire
        let crawlerId = try XCTUnwrap(run.addCreature(kind: .crawler, at: CellPosition(x: 20, y: Self.groundY)))
        let broodmiteId = try XCTUnwrap(run.addCreature(kind: .broodmite, at: CellPosition(x: 120, y: Self.groundY)))
        let spitlingId = try XCTUnwrap(run.addCreature(kind: .spitling, at: CellPosition(x: 60, y: 30)))
        let owner = ProjectileOwner.creature(id: spitlingId, kind: .spitling)
        let crawler = try XCTUnwrap(run.creatures.first { $0.id == crawlerId })
        let broodmite = try XCTUnwrap(run.creatures.first { $0.id == broodmiteId })
        // The bonus point lands on the broodmite, whose own projectile damage is 0.
        run.testInjectDamage(projectilePaths: [(projectileId: 900, cells: pathThrough(crawler), damageType: .physical,
                                                damageBonus: 1, owner: owner),
                                               (projectileId: 901, cells: pathThrough(broodmite),
                                                damageType: .physical, damageBonus: 1, owner: owner)],
                             explosions: [])
        run.advanceCreatures()
        return (try XCTUnwrap(run.creatures.first { $0.id == crawlerId }).health,
                try XCTUnwrap(run.creatures.first { $0.id == broodmiteId }).health)
    }

    func testSpitlingShotSparesCavernBystandersUnlessFriendlyFire() throws {
        let off = try healthAfterSpitlingShot(friendlyFire: false)
        XCTAssertEqual(off.crawler, 3, "an allied bystander is spared")
        XCTAssertLessThan(off.broodmite, 4, "a hostile brood victim is hit with friendly fire off")
        let on = try healthAfterSpitlingShot(friendlyFire: true)
        XCTAssertLessThan(on.crawler, 3)
        XCTAssertEqual(on.broodmite, off.broodmite)
    }

    /// The health of a crawler and a broodmite after a suicidegrub's blast
    /// reaches each, with creature friendly fire set as given.
    private func healthAfterSuicidegrubBlast(friendlyFire: Bool) throws -> (crawler: Int, broodmite: Int) {
        var run = try makeRun()
        run.creatureFriendlyFire = friendlyFire
        let crawlerId = try XCTUnwrap(run.addCreature(kind: .crawler, at: CellPosition(x: 20, y: Self.groundY)))
        let broodmiteId = try XCTUnwrap(run.addCreature(kind: .broodmite, at: CellPosition(x: 120, y: Self.groundY)))
        let grubId = try XCTUnwrap(run.addCreature(kind: .suicidegrub, at: CellPosition(x: 60, y: Self.groundY)))
        let owner = ProjectileOwner.creature(id: grubId, kind: .suicidegrub)
        let crawler = try XCTUnwrap(run.creatures.first { $0.id == crawlerId })
        let broodmite = try XCTUnwrap(run.creatures.first { $0.id == broodmiteId })
        run.testInjectDamage(projectilePaths: [],
                             explosions: [ExplosionDamageEvent(center: crawler.center, power: 1, radius: 4, tick: 0,
                                                               owner: owner),
                                          ExplosionDamageEvent(center: broodmite.center, power: 1, radius: 4,
                                                               tick: 0, owner: owner)])
        run.advanceCreatures()
        return (try XCTUnwrap(run.creatures.first { $0.id == crawlerId }).health,
                try XCTUnwrap(run.creatures.first { $0.id == broodmiteId }).health)
    }

    func testSuicidegrubBlastSparesCavernBystandersUnlessFriendlyFire() throws {
        let off = try healthAfterSuicidegrubBlast(friendlyFire: false)
        XCTAssertEqual(off.crawler, 3, "an allied bystander is spared")
        XCTAssertEqual(off.broodmite, 3, "a hostile brood victim is hit with friendly fire off")
        let on = try healthAfterSuicidegrubBlast(friendlyFire: true)
        XCTAssertEqual(on.crawler, 2)
        XCTAssertEqual(on.broodmite, 3)
    }

    func testCreatureShotsSpareNonHostileByDefault() throws {
        // Crawler and spitling in factions that are neither allied nor at war.
        let relations = CreatureRelations(factions: [.crawler: .cavern, .spitling: .brood], neutralToPlayer: [],
                                          hostilePairs: [])
        XCTAssertEqual(relations.relation(.spitling, .crawler), .neutral)
        var pass = try Pass(relations: relations)
        let crawler = pass.add(.crawler, x: 20)
        let spitling = pass.add(.spitling, x: 60, y: 30)
        let owner = ProjectileOwner.creature(id: pass.creatures[spitling].id, kind: .spitling)
        let path = pathThrough(pass.creatures[crawler])
        pass.step(projectilePaths: [(projectileId: 900, cells: path, damageType: .physical, damageBonus: 0,
                                     owner: owner)],
                  explosions: [ExplosionDamageEvent(center: pass.creatures[crawler].center, power: 1, radius: 4,
                                                    tick: 1, owner: owner)])
        XCTAssertEqual(pass.creatures[crawler].health, 3)

        pass.rules.creatureFriendlyFire = true
        pass.step(projectilePaths: [(projectileId: 901, cells: pathThrough(pass.creatures[crawler]),
                                     damageType: .physical, damageBonus: 0, owner: owner)])
        XCTAssertLessThan(pass.creatures[crawler].health, 3)
    }

    func testCreatureBlastCarriesItsOwnerIntoTheDamageEvent() throws {
        var pass = try Pass(playerX: 40)
        let grub = pass.add(.suicidegrub, x: 41)
        let grubId = pass.creatures[grub].id
        var queued: [ExplosionInput] = []
        for _ in 0..<120 where queued.isEmpty {
            queued = pass.step().queuedExplosions
        }
        let blast = try XCTUnwrap(queued.first, "the grub next to the player blows up")
        XCTAssertEqual(blast.owner, .creature(id: grubId, kind: .suicidegrub))
        try pass.simulation.advance()
        XCTAssertEqual(pass.simulation.explosionDamageEvents.map(\.owner), [.creature(id: grubId, kind: .suicidegrub)])
    }

    // MARK: - AC6 nearest target, ties, determinism

    func testNearestHostileCreatureIsChosen() throws {
        var pass = try Pass()
        let crawler = pass.add(.crawler, x: 50)
        let near = pass.add(.broodmite, x: 40)
        pass.add(.broodmite, x: 70)
        let outcome = pass.step()
        XCTAssertEqual(pass.creatures[crawler].lockedTargetId, pass.creatures[near].id)
        XCTAssertGreaterThanOrEqual(outcome.targetCandidateEvaluations, 2)
    }

    func testEqualDistancePrefersThePlayerOverACreature() throws {
        var pass = try Pass()
        let crawler = pass.add(.crawler, x: 50)
        let center = pass.creatures[crawler].center
        let broodmite = pass.add(.broodmite, x: center.x - 10 - 1)
        XCTAssertEqual(pass.creatures[broodmite].center.x, center.x - 10)
        pass.placePlayer(center: CellPosition(x: center.x + 10, y: center.y))
        pass.step()
        XCTAssertNil(pass.creatures[crawler].lockedTargetId)
        XCTAssertEqual(pass.creatures[crawler].state, .chase)
    }

    func testEqualDistancePrefersTheLowerId() throws {
        var pass = try Pass()
        let crawler = pass.add(.crawler, x: 50)
        let center = pass.creatures[crawler].center
        let lower = pass.add(.broodmite, x: center.x + 10 - 1)
        let higher = pass.add(.broodmite, x: center.x - 10 - 1)
        XCTAssertEqual(pass.creatures[lower].center.x - center.x, center.x - pass.creatures[higher].center.x)
        pass.step()
        XCTAssertEqual(pass.creatures[crawler].lockedTargetId, pass.creatures[lower].id)
    }

    /// A brawl of both factions with the player far away, one entry per tick.
    private func brawlTrace() throws -> [String] {
        var pass = try Pass()
        for (kind, x) in [(Creature.Kind.crawler, 20), (.broodmite, 30), (.basher, 45), (.broodmaw, 60),
                          (.skitter, 75), (.broodmite, 85), (.scuttler, 95)] {
            pass.add(kind, x: x)
        }
        var trace: [String] = []
        for _ in 0..<200 {
            let outcome = pass.step()
            let digest = CreatureTick.appendCreatures(digestSeed, pass.creatures)
            trace.append("\(digest) \(outcome.biteThousandths) \(outcome.kills) \(outcome.deaths.map(\.id)) "
                         + "\(outcome.targetCandidateEvaluations) \(outcome.queuedExplosions.count)")
        }
        return trace
    }

    func testBrawlRepeatsExactly() throws {
        let first = try brawlTrace()
        XCTAssertEqual(first, try brawlTrace())
        XCTAssertNotEqual(first.first, first.last, "the brawl changes the population")
    }

    func testCaveRunBrawlDigestsRepeat() throws {
        func run() throws -> (digests: [UInt64], kills: Int, creatures: [Creature]) {
            var run = try makeRun()
            for (kind, x) in [(Creature.Kind.crawler, 20), (.broodmite, 30), (.basher, 45), (.broodmaw, 60),
                              (.skitter, 75), (.broodmite, 85)] {
                XCTAssertNotNil(run.addCreature(kind: kind, at: CellPosition(x: x, y: Self.groundY)))
            }
            var digests: [UInt64] = []
            for tick in 1...240 {
                try run.advance(horizontal: 0, jump: false)
                if [30, 60, 120, 240].contains(tick) { digests.append(run.sessionDigest) }
            }
            return (digests, run.runKills, run.creatures)
        }
        let first = try run()
        let second = try run()
        XCTAssertEqual(first.digests, second.digests)
        XCTAssertEqual(first.creatures, second.creatures)
        XCTAssertGreaterThan(first.kills, 0, "the brawl kills")
    }

    // MARK: - Aiming at a creature

    /// Only melee biters get a creature as target in the creature pass, so these
    /// advance the attacker directly.
    private func advance(_ attacker: inout Creature, at target: Creature, in simulation: Simulation) -> Creature.TickResult {
        attacker.advance(bounds: Simulation.coordinateBounds,
                         materialAt: { CaveCreatureCells().material(at: $0, in: simulation) },
                         aim: CreatureAim(creature: target), characterBody: Set(target.bodyCells),
                         territory: nil, targetMode: .creature)
    }

    func testBoltAimsAtTheCreatureTargetsOwnCell() throws {
        let simulation = try Pass().simulation
        let target = Creature(id: 2, kind: .broodmite, position: CellPosition(x: 55, y: Self.groundY))
        XCTAssertEqual(target.width, 3)
        for kind in [Creature.Kind.turretmoth, .spitling] {
            var shooter = Creature(id: 1, kind: kind, position: CellPosition(x: 45, y: Self.groundY))
            var windUpTargets: [CellPosition] = []
            var spawns: [Creature.ProjectileSpawn] = []
            for _ in 0..<60 where spawns.isEmpty {
                spawns = advance(&shooter, at: target, in: simulation).projectileSpawns
                if let windUpTarget = shooter.windUpTarget { windUpTargets.append(windUpTarget) }
            }
            XCTAssertEqual(Set(windUpTargets), [target.position], "\(kind)")
            XCTAssertEqual(spawns.map(\.target), [target.position], "\(kind)")
        }
    }

    func testChargeDashStartsAtACreatureOnTheSameFloor() throws {
        let simulation = try Pass().simulation
        for side in [1, -1] {
            var shade = Creature(id: 1, kind: .chargeshade, position: CellPosition(x: 60, y: Self.groundY))
            let target = Creature(id: 2, kind: .crawler, position: CellPosition(x: 60 + 10 * side, y: Self.groundY))
            var woundUp = false
            var dash: Creature.ChargeDash?
            for _ in 0..<60 where dash == nil {
                dash = advance(&shade, at: target, in: simulation).chargeDash
                if shade.state == .windingUp { woundUp = true }
            }
            XCTAssertTrue(woundUp, "side \(side): the dash winds up")
            XCTAssertEqual(dash?.direction, side, "side \(side): it dashes towards its target")
        }
    }

    // MARK: - AC7 a species neutral to the player

    func testUnprovokedSkitterTouchingThePlayerNeverBites() throws {
        var pass = try Pass(playerX: 100)
        let skitter = pass.add(.skitter, x: 101)
        let touching = CellPosition(x: 101, y: Self.groundY)
        for tick in 1...120 {
            pass.creatures[skitter].position = touching
            let outcome = pass.step()
            XCTAssertEqual(outcome.biteThousandths, 0, "tick \(tick)")
            XCTAssertNotEqual(pass.creatures[skitter].state, .chase, "tick \(tick)")
            XCTAssertNotEqual(pass.creatures[skitter].state, .attack, "tick \(tick)")
            XCTAssertFalse(pass.creatures[skitter].provoked)
        }

        var probe = Creature(id: 50, kind: .skitter, position: touching)
        probe.state = .attack
        let simulation = pass.simulation
        let result = probe.advance(bounds: Simulation.coordinateBounds,
                                   materialAt: { CaveCreatureCells().material(at: $0, in: simulation) },
                                   aim: CreatureAim(characterPosition: pass.character.position),
                                   characterBody: Set(pass.character.bodyCells), territory: nil, targetMode: .none)
        XCTAssertFalse(result.contact)
        XCTAssertEqual(probe.state, .wander)
    }

    func testPlayerHitProvokesSkitterWhichThenBitesAndStaysProvoked() throws {
        var pass = try Pass(playerX: 100)
        let skitter = pass.add(.skitter, x: 101)
        pass.step()
        XCTAssertFalse(pass.creatures[skitter].provoked)

        pass.step(projectilePaths: [(projectileId: 900, cells: pathThrough(pass.creatures[skitter]),
                                     damageType: .physical, damageBonus: 0, owner: .player)])
        XCTAssertTrue(pass.creatures[skitter].alive)
        XCTAssertTrue(pass.creatures[skitter].provoked)

        var biteTick: Int?
        for tick in 1...60 where biteTick == nil {
            if pass.step().biteThousandths > 0 { biteTick = tick }
        }
        XCTAssertNotNil(biteTick, "a provoked skitter bites within 60 ticks")

        // The player walks away; the skitter gives up but stays provoked.
        pass.placePlayer(center: CellPosition(x: 185, y: 20))
        var wandered = false
        for _ in 0..<(Creature.chaseTicksBeforeGivingUp + 60) where !wandered {
            pass.step()
            wandered = pass.creatures[skitter].state == .wander
        }
        XCTAssertTrue(wandered)
        XCTAssertTrue(pass.creatures[skitter].provoked)
    }

    func testUntargetedSkitterPatrolsLikeAHostileSkitterWithThePlayerAway() throws {
        var neutral = try Pass()
        var hostile = try Pass(relations: .unaligned)
        neutral.add(.skitter, x: 40)
        hostile.add(.skitter, x: 40)
        var moved = false
        for tick in 1...200 {
            neutral.step()
            hostile.step()
            XCTAssertEqual(neutral.creatures[0].position, hostile.creatures[0].position, "tick \(tick)")
            XCTAssertEqual(neutral.creatures[0].state, hostile.creatures[0].state, "tick \(tick)")
            moved = moved || neutral.creatures[0].position.x != 40
        }
        XCTAssertTrue(moved, "the skitter wanders within the time box")
    }

    // MARK: - Target locks

    func testLockHoldsBetweenDetectionAndLoseInterest() throws {
        var pass = try Pass()
        let crawler = pass.add(.crawler, x: 50)
        let splitling = pass.add(.splitling, x: 70)
        let splitlingId = pass.creatures[splitling].id
        let detection = species(for: .crawler).detectionRadius
        let loseInterest = species(for: .crawler).loseInterestRadius

        /// Puts the splitling's center `distance` cells right of the crawler's.
        func placeSplitling(_ distance: Int) {
            let center = pass.creatures[crawler].center
            pass.creatures[splitling].position = CellPosition(x: center.x + distance - 1, y: Self.groundY)
        }

        placeSplitling(detection - 5)
        pass.step()
        XCTAssertEqual(pass.creatures[crawler].lockedTargetId, splitlingId)

        placeSplitling(loseInterest - 5)
        pass.step()
        XCTAssertEqual(pass.creatures[crawler].lockedTargetId, splitlingId, "a lock outlasts detection")

        placeSplitling(loseInterest + 5)
        pass.step()
        XCTAssertNil(pass.creatures[crawler].lockedTargetId, "a lock ends past lose interest")

        var fresh = try Pass()
        fresh.add(.crawler, x: 50)
        fresh.add(.splitling, x: 70)
        fresh.creatures[1].position = CellPosition(x: fresh.creatures[0].center.x + loseInterest - 5 - 1,
                                                   y: Self.groundY)
        fresh.step()
        XCTAssertNil(fresh.creatures[0].lockedTargetId, "no new lock beyond detection")
    }

    func testLockWinsOverANearerPlayer() throws {
        var pass = try Pass()
        let crawler = pass.add(.crawler, x: 50)
        let splitling = pass.add(.splitling, x: 70)
        pass.step()
        XCTAssertEqual(pass.creatures[crawler].lockedTargetId, pass.creatures[splitling].id)
        let center = pass.creatures[crawler].center
        pass.placePlayer(center: CellPosition(x: center.x - 3, y: center.y))
        pass.step()
        XCTAssertEqual(pass.creatures[crawler].lockedTargetId, pass.creatures[splitling].id)

        var fresh = try Pass()
        fresh.add(.crawler, x: 50)
        fresh.add(.splitling, x: 70)
        fresh.placePlayer(center: CellPosition(x: fresh.creatures[0].center.x - 3, y: fresh.creatures[0].center.y))
        fresh.step()
        XCTAssertNil(fresh.creatures[0].lockedTargetId, "without a lock the nearer player wins")
    }

    func testLockClearsWhenTheHolderIdles() throws {
        var pass = try Pass()
        let crawler = pass.add(.crawler, x: 50)
        let splitling = pass.add(.splitling, x: 50)
        let loseInterest = species(for: .crawler).loseInterestRadius
        pass.creatures[splitling].position = CellPosition(x: pass.creatures[crawler].center.x + loseInterest - 5 - 1,
                                                          y: Self.groundY)
        // Held within lose interest but beyond detection: an idle holder does
        // not notice it, stays idle and lets go.
        pass.creatures[crawler].lockedTargetId = pass.creatures[splitling].id
        XCTAssertEqual(pass.creatures[crawler].state, .idle)
        pass.step()
        XCTAssertEqual(pass.creatures[crawler].state, .idle)
        XCTAssertNil(pass.creatures[crawler].lockedTargetId)
    }

    func testLockOnACreatureThatDiedIsDropped() throws {
        var pass = try Pass()
        let crawler = pass.add(.crawler, x: 50)
        let splitling = pass.add(.splitling, x: 60)
        pass.step()
        XCTAssertEqual(pass.creatures[crawler].lockedTargetId, pass.creatures[splitling].id)
        pass.creatures[splitling].health = 0
        pass.creatures[splitling].remove()
        pass.step()
        XCTAssertNil(pass.creatures[crawler].lockedTargetId)
    }

    // MARK: - R3 bite deaths

    /// The kinds and offsets from the parent of the creatures a broodmaw's
    /// death adds, killed by a crawler's bite or by a player projectile.
    private func broodmawChildren(byBite: Bool, maxAlive: Int) throws -> [String] {
        var pass = try Pass(maxAlive: maxAlive)
        let crawler = pass.add(.crawler, x: 20)
        let broodmaw = pass.add(.broodmaw, x: 30)
        pass.creatures[broodmaw].health = 1
        // Neither bites the crawler; only the chosen killer lands a hit.
        pass.creatures[broodmaw].bitePauseRemaining = 10_000
        if !byBite { pass.creatures[crawler].bitePauseRemaining = 10_000 }
        let biteTick = try XCTUnwrap(biteKillTick(), "the crawler's bite kills the broodmaw")
        for tick in 1...biteTick {
            let paths: [ProjectilePath] = !byBite && tick == biteTick
                ? [(projectileId: 900, cells: pathThrough(pass.creatures[broodmaw]), damageType: .physical,
                    damageBonus: 1, owner: .player)]
                : []
            let outcome = pass.step(projectilePaths: paths)
            if tick < biteTick { XCTAssertEqual(outcome.kills, 0, "tick \(tick)") }
        }
        let parent = pass.creatures[broodmaw]
        XCTAssertFalse(parent.alive)
        return pass.creatures[2...].map {
            "\($0.kind) \($0.position.x - parent.position.x) \($0.position.y - parent.position.y)"
        }
    }

    /// The tick a crawler's bite kills a one-health broodmaw that never bites.
    private func biteKillTick() throws -> Int? {
        var pass = try Pass()
        pass.add(.crawler, x: 20)
        let broodmaw = pass.add(.broodmaw, x: 30)
        pass.creatures[broodmaw].health = 1
        pass.creatures[broodmaw].bitePauseRemaining = 10_000
        for tick in 1...300 {
            pass.step()
            if !pass.creatures[broodmaw].alive { return tick }
        }
        return nil
    }

    func testBiteKillOfSplittingSpeciesSpawnsSameChildrenAsProjectileKill() throws {
        // The crawler biting from the left fills the left child's cells.
        let bitten = try broodmawChildren(byBite: true, maxAlive: 256)
        XCTAssertEqual(bitten, ["broodmite 5 0"])
        XCTAssertEqual(bitten, try broodmawChildren(byBite: false, maxAlive: 256))
    }

    func testBiteKillOfSplittingSpeciesFitsTheSameChildrenUnderTheCap() throws {
        // The crawler and the dying parent count as alive while the children
        // spawn, so a cap of 2 leaves room for none.
        let bitten = try broodmawChildren(byBite: true, maxAlive: 2)
        XCTAssertEqual(bitten, [])
        XCTAssertEqual(bitten, try broodmawChildren(byBite: false, maxAlive: 2))
    }

    func testBiteKillCountsOnceAndDropsLootOnce() throws {
        var run = try makeRun()
        let crawlerId = try XCTUnwrap(run.addCreature(kind: .crawler, at: CellPosition(x: 20, y: Self.groundY)))
        XCTAssertNotNil(run.addCreature(kind: .broodmaw, at: CellPosition(x: 30, y: Self.groundY)))
        // The crawler never bites, so the broodmaw's bite is the only death:
        // the crawler's remains keep clear of the broodmaw, which lives on.
        run.testMutateCreature(at: 0) { $0.bitePauseRemaining = 10_000 }
        var dead: [UInt64] = []
        var expectedPickups = run.pickups.count
        for tick in 1...120 {
            let before = run.creatures
            try run.advance(horizontal: 0, jump: false)
            for creature in run.creatures where !creature.alive && !dead.contains(creature.id) {
                dead.append(creature.id)
                let carriedFlask = before.first { $0.id == creature.id }?.carriedFlask
                let seed = LootTable.seed(runSeed: run.seed, creatureId: creature.id,
                                          deathTick: run.simulation.snapshot.tick)
                expectedPickups += LootTable.deathDrops(for: species(for: creature.kind),
                                                        partLoot: WandPartDropTable.loot(for: creature.kind),
                                                        carriedFlask: carriedFlask, seed: seed, level: run.level,
                                                        creatureId: creature.id).count
            }
            XCTAssertEqual(run.runKills, dead.count, "tick \(tick): each death counts once")
            XCTAssertEqual(run.pickups.count, expectedPickups, "tick \(tick): each death drops its loot once")
        }
        XCTAssertEqual(dead, [crawlerId], "the broodmaw bites the crawler to death and survives")
        XCTAssertGreaterThan(expectedPickups, 0, "the crawler drops loot")
    }

    func testBroodmawBiteKillSparesTheKillerAtFullHealth() throws {
        var run = try makeRun()
        XCTAssertNotNil(run.addCreature(kind: .crawler, at: CellPosition(x: 20, y: Self.groundY)))
        XCTAssertNotNil(run.addCreature(kind: .broodmaw, at: CellPosition(x: 30, y: Self.groundY)))
        run.testMutateCreature(at: 0) { $0.bitePauseRemaining = 10_000 }
        let maxHealth = species(for: .broodmaw).maxHealth
        var killTick: Int?
        for tick in 1...300 where killTick == nil {
            try run.advance(horizontal: 0, jump: false)
            if !run.creatures[0].alive { killTick = tick }
        }
        XCTAssertNotNil(killTick, "the broodmaw bites the crawler to death")
        // The crawler's corpse and bone land beside the broodmaw; none of it
        // slides or topples into the broodmaw and crushes it.
        for tick in 1...120 {
            try run.advance(horizontal: 0, jump: false)
            XCTAssertTrue(run.creatures[1].alive, "\(tick) ticks after the kill")
            XCTAssertEqual(run.creatures[1].health, maxHealth, "\(tick) ticks after the kill")
        }
    }

    func testProjectileKillBesideALivingCreatureKeepsItsRemains() throws {
        var pass = try Pass()
        pass.add(.crawler, x: 24)
        pass.add(.broodmaw, x: 27)
        pass.creatures[0].bitePauseRemaining = 10_000
        pass.creatures[1].bitePauseRemaining = 10_000
        let path = (11...20).map { CellPosition(x: 25, y: $0) }
        let outcome = pass.step(projectilePaths: [(projectileId: 900, cells: path, damageType: .physical,
                                                   damageBonus: 50, owner: .player)])
        XCTAssertEqual(outcome.deaths.map(\.id), [1])
        // Only the broodmaw's own body cells (x 27 and up) are left out: a
        // projectile death's remains keep no clearance and stack above the
        // crawler's body as before.
        XCTAssertEqual(pass.simulation.pendingCommands.map { "\($0.position.x),\($0.position.y)=\($0.material)" },
                       ["24,11=blood", "25,11=blood", "26,11=blood", "24,12=corpse", "25,12=corpse",
                        "26,12=corpse", "24,13=corpse", "25,13=corpse", "26,13=corpse", "24,14=bone",
                        "25,14=bone"])
    }

    func testNoBiteKillCrushesItsKiller() throws {
        let biters = Creature.Kind.allCases.filter(isMeleeBiter)
        var withoutKill: [String] = []
        for attacker in biters {
            for victim in biters where CreatureRelations.shipped.relation(attacker, victim) == .hostile {
                var run = try makeRun()
                XCTAssertNotNil(run.addCreature(kind: attacker, at: CellPosition(x: 20, y: Self.groundY)))
                XCTAssertNotNil(run.addCreature(kind: victim, at: CellPosition(x: 40, y: Self.groundY)))
                run.testMutateCreature(at: 1) { $0.bitePauseRemaining = 10_000 }
                var killTick: Int?
                for tick in 1...600 {
                    let killerWasAlive = run.creatures[0].alive
                    try run.advance(horizontal: 0, jump: false)
                    if killTick == nil, !run.creatures[1].alive { killTick = tick }
                    // A killer may still die to a bite (a split child's), which
                    // takes its health to zero; the ground death rule leaves it.
                    if killerWasAlive, !run.creatures[0].alive {
                        XCTAssertEqual(run.creatures[0].health, 0, "\(attacker) killing \(victim) dies at tick \(tick)")
                    }
                    if let killTick, tick == killTick + 150 { break }
                }
                if killTick == nil { withoutKill.append("\(attacker) \(victim)") }
            }
        }
        // The skitter outruns these two, so every other pair has a kill.
        XCTAssertEqual(withoutKill, ["broodmaw skitter", "splitwing skitter"])
    }

    func testVictimBittenByTwoAttackersDiesOnce() throws {
        var pass = try Pass()
        pass.add(.crawler, x: 30)
        pass.add(.crawler, x: 32)
        let broodmite = pass.add(.broodmite, x: 31)
        let broodmiteId = pass.creatures[broodmite].id
        pass.creatures[broodmite].bitePauseRemaining = 10_000
        var deathCount = 0
        var deathTick: Int?
        for tick in 1...120 {
            let outcome = pass.step()
            deathCount += outcome.deaths.filter { $0.id == broodmiteId }.count
            XCTAssertEqual(outcome.kills, outcome.deaths.count, "tick \(tick)")
            if deathTick == nil, deathCount > 0 { deathTick = tick }
        }
        XCTAssertNotNil(deathTick)
        XCTAssertEqual(deathCount, 1)
        XCTAssertLessThanOrEqual(pass.creatures.filter { $0.kind == .splitling }.count, 2, "one split")
    }

    // MARK: - R6 stale targets and territories

    func testTargetKilledEarlierInLoopFallsBack() throws {
        var pass = try Pass()
        let broodmite = pass.add(.broodmite, x: 31)
        let crawler = pass.add(.crawler, x: 30)
        // Neither bites while the lock forms.
        pass.creatures[broodmite].bitePauseRemaining = 10_000
        pass.creatures[crawler].bitePauseRemaining = 10_000
        pass.step()
        XCTAssertEqual(pass.creatures[crawler].lockedTargetId, pass.creatures[broodmite].id)
        // Bodies overlapping in column 33; the shot falls down column 35,
        // through the broodmite only.
        pass.creatures[crawler].position = CellPosition(x: 30, y: Self.groundY)
        pass.creatures[broodmite].position = CellPosition(x: 33, y: Self.groundY)
        pass.creatures[crawler].state = .attack
        pass.creatures[crawler].bitePauseRemaining = 0
        let column = (Self.groundY - 1...Self.groundY + 3).map { CellPosition(x: 35, y: $0) }
        // The broodmite dies at its own turn, before the crawler moves: the
        // crawler aims at the far player instead and lands no bite.
        let outcome = pass.step(projectilePaths: [(projectileId: 900, cells: column, damageType: .physical,
                                                   damageBonus: 10, owner: .player)])
        XCTAssertFalse(pass.creatures[broodmite].alive)
        XCTAssertTrue(pass.creatures[crawler].alive)
        XCTAssertEqual(outcome.biteThousandths, 0)
        XCTAssertEqual(pass.creatures[crawler].bitePauseRemaining, 0, "no bite on the dead target")
        XCTAssertNil(pass.creatures[crawler].lockedTargetId)
    }

    func testStreamedTerritoryMemberEngagesOnlyWithinDetectionAndKeepsItsLock() throws {
        var population = StreamedCreatures()
        var (world, member) = try streamedWorld(&population, territorial: true, rings: { detection in
            [(detection + 3)...(detection + 3), (detection / 2)...(detection - 1)]
        })
        let territory = try XCTUnwrap(population.territory(of: member.id))
        let detection = species(for: member.kind).detectionRadius
        let splitwing = population.testAdd(kind: .splitwing,
                                           position: CellPosition(x: member.position.x, y: member.position.y + 40),
                                           character: farCharacter)
        XCTAssertNotEqual(splitwing, 0)

        func current() throws -> Creature {
            try XCTUnwrap(population.creatures.first { $0.id == member.id })
        }

        let far = try XCTUnwrap(openBox(for: .splitwing, around: try current().center,
                                        distances: (detection + 3)...(detection + 3), in: &world))
        population.testMove(id: splitwing, to: far)
        _ = try streamedStep(&world, &population, character: farCharacter)
        XCTAssertEqual(population.creatures.first { $0.id == splitwing }?.alive, true, "the splitwing is still there")
        XCTAssertNil(try current().lockedTargetId, "a brood creature beyond detection is not engaged")

        let near = try XCTUnwrap(openBox(for: .splitwing, around: try current().center,
                                         distances: (detection / 2)...(detection - 1), in: &world))
        population.testMove(id: splitwing, to: near)
        _ = try streamedStep(&world, &population, character: farCharacter)
        XCTAssertEqual(try current().lockedTargetId, splitwing, "a brood creature within detection is engaged")

        // The player in the territory, nearer than the splitwing.
        let center = try current().center
        XCTAssertTrue(territory.cells.contains(center))
        let player = FixtureCharacter(position: CellPosition(x: center.x - FixtureCharacter.width / 2,
                                                             y: center.y - FixtureCharacter.height / 2))
        _ = try streamedStep(&world, &population, character: player)
        XCTAssertEqual(try current().lockedTargetId, splitwing, "the player does not redirect a held lock")
    }

    // MARK: - AC10 target selection bound

    func testTargetSelectionStaysWithinTheBoundAtFullPopulation() throws {
        let cap = StreamedCreatures.maxLiveCreatures
        var pass = try Pass(maxAlive: cap, width: 1024, playerX: 1010)
        let kinds: [Creature.Kind] = [.crawler, .broodmite, .basher, .broodmaw]
        for index in 0..<cap {
            pass.add(kinds[index % kinds.count], x: 4 + 6 * index)
        }
        XCTAssertEqual(pass.creatures.count, cap)
        var maxEvaluations = 0
        let elapsed = ContinuousClock().measure {
            for tick in 1...60 {
                let alive = pass.creatures.filter(\.alive)
                let melee = alive.filter { isMeleeBiter($0.kind) }.count
                let outcome = pass.step()
                XCTAssertLessThanOrEqual(alive.count, cap, "tick \(tick)")
                XCTAssertLessThanOrEqual(outcome.targetCandidateEvaluations, melee * (cap - 1), "tick \(tick)")
                maxEvaluations = max(maxEvaluations, outcome.targetCandidateEvaluations)
            }
        }
        XCTAssertGreaterThan(maxEvaluations, 0)
        print("CreatureFactionCombatTests: 60 ticks of \(cap) mixed creatures took \(elapsed) "
              + "(local wall time, not device evidence); peak \(maxEvaluations) candidate checks per tick")
    }

    // MARK: - R2 / AC11 digest

    func testDigestFoldsProvocationAndLockButNotPack() {
        let plain = Creature(id: 1, kind: .skitter, position: CellPosition(x: 10, y: 11))
        var packed = plain
        packed.packId = 1
        var provoked = plain
        provoked.provoked = true
        var locked = plain
        locked.lockedTargetId = 2
        let base = CreatureTick.appendCreatures(digestSeed, [plain])
        XCTAssertEqual(CreatureTick.appendCreatures(digestSeed, [packed]), base)
        XCTAssertNotEqual(CreatureTick.appendCreatures(digestSeed, [provoked]), base)
        XCTAssertNotEqual(CreatureTick.appendCreatures(digestSeed, [locked]), base)
        XCTAssertNotEqual(CreatureTick.appendCreatures(digestSeed, [provoked]),
                          CreatureTick.appendCreatures(digestSeed, [locked]))
    }

    func testAllDefaultPopulationDigestMatchesPin() throws {
        var crawler = Creature(id: 1, kind: .crawler, position: CellPosition(x: 10, y: 11))
        crawler.health = 2
        crawler.stateTicks = 17
        let broodmite = Creature(id: 2, kind: .broodmite, position: CellPosition(x: 40, y: 11), direction: -1)
        var skitter = Creature(id: 3, kind: .skitter, position: CellPosition(x: -5, y: 30))
        skitter.state = .chase
        skitter.bitePauseRemaining = 4
        let staticDigest = CreatureTick.appendCreatures(digestSeed, [skitter, crawler, broodmite])

        var run = try CaveRun.authored(seed: 5, width: 192, height: 48, cells: Self.floorCells(width: 192),
                                       playerPosition: CellPosition(x: 180, y: 11))
        for (kind, x) in [(Creature.Kind.crawler, 10), (.scuttler, 30), (.skitter, 50), (.turretmoth, 70), (.basher, 90)] {
            XCTAssertNotNil(run.addCreature(kind: kind, at: CellPosition(x: x, y: 11)))
        }
        for tick in 0..<90 {
            if tick == 30 { run.killCreature(id: 2) }
            try run.advance(horizontal: 0, jump: false)
        }
        // Pins recorded from the code before factions: a population with no
        // provoked creature and no target lock hashes exactly as it did. The run
        // pin is re-recorded for rulesVersion 31, where the phased material pass
        // with its keyed draws became the only one.
        XCTAssertEqual(staticDigest, 11_697_219_171_000_693_365)
        // Re-pinned for digest version 23: the session digest folds the snapshot
        // digest, whose first word is the version, and the empty debris state; the
        // population hash above did not move (was 14_640_028_063_993_794_977).
        // Re-pinned for digest version 24, which replaces the cell heat with the
        // thermal fields; the
        // population hash did not move (was 4_471_042_761_593_185_593).
        XCTAssertEqual(run.sessionDigest, 10_973_893_786_257_999_192)
    }

    // MARK: - Streamed helpers

    /// A character far from every chunk the streamed tests simulate.
    private let farCharacter = FixtureCharacter(position: CellPosition(x: 64, y: -200))

    private struct NoBiterWithRoom: Error {}

    /// The first populated world, over focuses spread across bands 1 and 2 and
    /// away from the spawn room, that lists a biting creature (a territory
    /// member when `territorial`) with room for a splitwing in every ring of
    /// distances `rings` gives for its detection radius. The creature is hostile
    /// to splitwings, no other such enemy is near it, and everything within its
    /// lose-interest radius is simulated: a creature outside the simulated region
    /// is removed. Where creatures nest differs per world seed.
    private func streamedWorld(_ population: inout StreamedCreatures, territorial: Bool,
                               rings: (Int) -> [ClosedRange<Int>]) throws -> (StreamedWorld, Creature) {
        let size = SimulationGrid.chunkSize
        for chunkY in [-80, -100, -140, -160] {
            for chunkX in stride(from: 20, through: 236, by: 12) {
                var world = try StreamedWorld(seed: StreamedRunTests.seed)
                var candidate = StreamedCreatures()
                _ = try world.recenter(on: CellPosition(x: chunkX * size + size / 2, y: chunkY * size + size / 2))
                _ = candidate.advance(world: &world, character: farCharacter, stepCreatures: false)
                for member in candidate.creatures
                where member.alive && isMeleeBiter(member.kind)
                    && CreatureRelations.shipped.relation(member.kind, .splitwing) == .hostile
                    && (!territorial || candidate.territory(of: member.id) != nil)
                    && isSimulated(around: member, in: world)
                    && !hasEnemyNear(member, in: candidate.creatures) {
                    let hasRoom = rings(species(for: member.kind).detectionRadius).allSatisfy {
                        openBox(for: .splitwing, around: member.center, distances: $0, in: &world) != nil
                    }
                    if hasRoom {
                        population = candidate
                        return (world, member)
                    }
                }
            }
        }
        throw NoBiterWithRoom()
    }

    /// Whether the simulated region holds every cell within the lose-interest
    /// radius of `creature`.
    private func isSimulated(around creature: Creature, in world: StreamedWorld) -> Bool {
        let radius = species(for: creature.kind).loseInterestRadius
        return [-radius, radius].allSatisfy { dy in
            [-radius, radius].allSatisfy { dx in
                let corner = CellPosition(x: creature.center.x + dx, y: creature.center.y + dy)
                return world.simulatedRegion?.contains(ChunkPosition(cell: corner)) == true
            }
        }
    }

    /// Whether `creatures` holds an enemy `creature` could lock on or keep a lock on.
    private func hasEnemyNear(_ creature: Creature, in creatures: [Creature]) -> Bool {
        let radius = species(for: creature.kind).loseInterestRadius
        return creatures.contains {
            $0.alive && CreatureRelations.shipped.relation(creature.kind, $0.kind) == .hostile
                && max(abs($0.center.x - creature.center.x), abs($0.center.y - creature.center.y)) <= radius
        }
    }

    private func streamedStep(_ world: inout StreamedWorld, _ population: inout StreamedCreatures,
                              character: FixtureCharacter) throws -> StreamedCreatures.Damage {
        _ = try world.advance(focus: try XCTUnwrap(world.focus))
        return population.advance(world: &world, character: character, stepCreatures: true)
    }

    /// The first lower-left cell, scanning rings of these Chebyshev
    /// distances around `center`, where a `kind` body's center lands on the
    /// ring, every body cell is empty and resident, and the body survives its
    /// movement mode's death rule (a walker needs ground under it).
    private func openBox(for kind: Creature.Kind, around center: CellPosition, distances: ClosedRange<Int>,
                         in world: inout StreamedWorld) -> CellPosition? {
        let spec = species(for: kind)
        let width = spec.width
        let height = spec.height
        let stepper = MovementStepperFactory.stepper(for: spec)
        let bounds = StreamedWorld.worldCells.minX...StreamedWorld.worldCells.maxX
        return world.withSimulation { residentSimulation -> CellPosition? in
            let simulation = residentSimulation
            let materialAt = { StreamedCreatureCells().material(at: $0, in: simulation) }
            for distance in distances {
                for dy in -distance...distance {
                    for dx in -distance...distance where max(abs(dx), abs(dy)) == distance {
                        let origin = CellPosition(x: center.x + dx - width / 2, y: center.y + dy - height / 2)
                        let open = (0..<width).allSatisfy { x in
                            (0..<height).allSatisfy { y in
                                materialAt(CellPosition(x: origin.x + x, y: origin.y + y)) == .empty
                            }
                        }
                        if open, !stepper.deathRule(at: origin, bounds: bounds, materialAt: materialAt) {
                            return origin
                        }
                    }
                }
            }
            return nil
        }
    }
}
