/// Pack ids and pack alerts: a pack creature hurt by a hostile source alerts
/// the living mates of its pack within the alert radius, one hop per tick;
/// generated runs and scenario packs get their pack ids from the leader.
@testable import SimulationCore
import WorldTestSupport
import XCTest

final class CreaturePackAlertTests: XCTestCase {
    private typealias ProjectilePath = (projectileId: UInt64, cells: [CellPosition], damageType: DamageType,
                                        damageBonus: Int, owner: ProjectileOwner)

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

    /// The creature pass driven directly on a flat floor, with the player far
    /// to the right. Ids are handed out in add order, from 1.
    private struct Pass {
        var creatures: [Creature] = []
        var state = CreatureTick.State(nextCreatureId: 1, playerHitProjectileIds: [], wormExcavationTotals: [:],
                                       globalExcavatedCells: 0)
        var simulation: Simulation
        var character: FixtureCharacter
        var rules: CreatureTick.Rules
        let extents: CellRect
        var tick: UInt64 = 0

        init(width: Int = 256, playerX: Int = 240) throws {
            let run = try CaveRun.authored(seed: 5, width: width, height: 48,
                                           cells: CreaturePackAlertTests.floorCells(width: width),
                                           playerPosition: CellPosition(x: playerX, y: groundY))
            simulation = run.simulation
            character = FixtureCharacter(position: CellPosition(x: playerX, y: groundY))
            rules = CreatureTick.Rules(glassCannon: false, maxAlive: 256, maxGlobalExcavations: 0)
            extents = CellRect(minX: 0, minY: 0, maxX: width - 1, maxY: 47)
        }

        /// Adds a creature standing on the floor at `x`, in pack `packId`,
        /// and returns its id.
        @discardableResult
        mutating func add(_ kind: Creature.Kind, x: Int, packId: UInt64? = nil) -> UInt64 {
            var creature = Creature(id: state.nextCreatureId, kind: kind,
                                    position: CellPosition(x: x, y: groundY))
            creature.packId = packId
            creatures.append(creature)
            state.nextCreatureId += 1
            return creature.id
        }

        subscript(id: UInt64) -> Creature {
            creatures.first { $0.id == id }!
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

        /// A player shot through the body of creature `id`.
        mutating func stepWithPlayerShot(through id: UInt64) {
            let target = self[id]
            let cells = (target.position.x - 2...target.position.x + target.width + 1).map {
                CellPosition(x: $0, y: target.center.y)
            }
            step(projectilePaths: [(projectileId: 900 + tick, cells: cells, damageType: .physical,
                                    damageBonus: 0, owner: .player)])
        }

        /// A blast of `shooterId` centered on the body of creature `id`.
        mutating func stepWithBlast(of shooterId: UInt64, on id: UInt64) {
            let owner = ProjectileOwner.creature(id: shooterId, kind: self[shooterId].kind)
            step(explosions: [ExplosionDamageEvent(center: self[id].center, power: 1, radius: 4, tick: tick,
                                                   owner: owner)])
        }
    }

    // MARK: - Radius and pack

    /// A crawler pack of `victim` at x 100 and one mate `mateDistance` cells
    /// to its left (center to center), with a broodmite attacker just right
    /// of the victim.
    private func makeCrawlerPack(mateDistance: Int) throws -> (pass: Pass, victim: UInt64, mate: UInt64,
                                                                 attacker: UInt64) {
        var pass = try Pass()
        let victim = pass.add(.crawler, x: 100, packId: 1)
        let mate = pass.add(.crawler, x: 100 - mateDistance, packId: 1)
        let attacker = pass.add(.broodmite, x: 106)
        XCTAssertEqual(pass[victim].center.x - pass[mate].center.x, mateDistance)
        return (pass, victim, mate, attacker)
    }

    func testMateAtRadiusLocksTheAttackerAndMovesTowardItNextTick() throws {
        var (pass, victim, mate, attacker) = try makeCrawlerPack(mateDistance: Creature.packAlertRadius)
        let startX = pass[mate].position.x
        pass.stepWithBlast(of: attacker, on: victim)
        XCTAssertLessThan(pass[victim].health, pass[victim].maxHealth)
        XCTAssertEqual(pass[mate].lockedTargetId, attacker, "the lock is set at the end of the hit tick")
        XCTAssertEqual(pass[mate].state, .chase)
        XCTAssertEqual(pass[mate].position.x, startX, "the mate acts on the alert from the next tick")
        pass.step()
        XCTAssertEqual(pass[mate].lockedTargetId, attacker)
        XCTAssertEqual(pass[mate].state, .chase)
        for _ in 0..<20 { pass.step() }
        XCTAssertGreaterThan(pass[mate].position.x, startX, "the mate walks toward the attacker")
    }

    func testMateBeyondTheRadiusIsNotAlerted() throws {
        var (pass, victim, mate, attacker) = try makeCrawlerPack(mateDistance: Creature.packAlertRadius + 1)
        pass.stepWithBlast(of: attacker, on: victim)
        XCTAssertLessThan(pass[victim].health, pass[victim].maxHealth)
        XCTAssertNil(pass[mate].lockedTargetId)
        XCTAssertNotEqual(pass[mate].state, .chase)
    }

    func testCreatureOfAnotherPackIsNotAlerted() throws {
        var pass = try Pass()
        let victim = pass.add(.crawler, x: 100, packId: 1)
        let otherPack = pass.add(.crawler, x: 72, packId: 2)
        let noPack = pass.add(.crawler, x: 71)
        let attacker = pass.add(.broodmite, x: 106)
        pass.stepWithBlast(of: attacker, on: victim)
        for id in [otherPack, noPack] {
            XCTAssertNil(pass[id].lockedTargetId)
            XCTAssertNotEqual(pass[id].state, .chase)
        }
    }

    func testUnpackedVictimAlertsNobody() throws {
        var pass = try Pass()
        let victim = pass.add(.crawler, x: 100)
        let neighbor = pass.add(.crawler, x: 70)
        let attacker = pass.add(.broodmite, x: 106)
        pass.stepWithBlast(of: attacker, on: victim)
        XCTAssertNil(pass[neighbor].lockedTargetId)
        XCTAssertNotEqual(pass[neighbor].state, .chase)
    }

    func testBiteOnAPackMemberAlertsItsMates() throws {
        var pass = try Pass()
        let victim = pass.add(.crawler, x: 100, packId: 1)
        let mate = pass.add(.crawler, x: 70, packId: 1)
        let attacker = pass.add(.broodmite, x: 104)
        // The crawler bites back; the broodmite must outlive the exchange to be a lock.
        pass.creatures[pass.creatures.firstIndex { $0.id == attacker }!].health = 50
        var biteTick: UInt64?
        for _ in 0..<60 {
            pass.step()
            if pass[victim].health < pass[victim].maxHealth {
                biteTick = pass.tick
                break
            }
            XCTAssertNil(pass[mate].lockedTargetId, "no alert before the victim is hurt")
        }
        XCTAssertNotNil(biteTick, "the broodmite bites the crawler")
        XCTAssertEqual(pass[mate].lockedTargetId, attacker)
        XCTAssertEqual(pass[mate].state, .chase)
    }

    func testLowestIdAttackerIsTheLock() throws {
        var pass = try Pass()
        let victim = pass.add(.crawler, x: 100, packId: 1)
        let mate = pass.add(.crawler, x: 70, packId: 1)
        let first = pass.add(.broodmite, x: 106)
        let second = pass.add(.broodmite, x: 110)
        let center = pass[victim].center
        pass.step(explosions: [
            ExplosionDamageEvent(center: center, power: 1, radius: 4, tick: 1,
                                 owner: .creature(id: second, kind: .broodmite)),
            ExplosionDamageEvent(center: center, power: 1, radius: 4, tick: 1,
                                 owner: .creature(id: first, kind: .broodmite)),
        ])
        XCTAssertEqual(pass[mate].lockedTargetId, first)
    }

    func testLowestIdAttackerThatDiedTheSameTickGivesWayToAHigherIdLivingOne() throws {
        var pass = try Pass()
        let victim = pass.add(.crawler, x: 100, packId: 1)
        let mate = pass.add(.crawler, x: 70, packId: 1)
        let first = pass.add(.broodmite, x: 150)
        let second = pass.add(.broodmite, x: 170)
        pass.creatures[pass.creatures.firstIndex { $0.id == first }!].health = 1
        let center = pass[victim].center
        let firstBody = pass[first]
        let shotCells = (firstBody.position.x - 2...firstBody.position.x + firstBody.width + 1).map {
            CellPosition(x: $0, y: firstBody.center.y)
        }
        pass.step(projectilePaths: [(projectileId: 1, cells: shotCells, damageType: .physical, damageBonus: 5,
                                     owner: .player)],
                  explosions: [
                      ExplosionDamageEvent(center: center, power: 1, radius: 4, tick: 1,
                                           owner: .creature(id: first, kind: .broodmite)),
                      ExplosionDamageEvent(center: center, power: 1, radius: 4, tick: 1,
                                           owner: .creature(id: second, kind: .broodmite)),
                  ])
        XCTAssertLessThan(pass[victim].health, pass[victim].maxHealth)
        XCTAssertFalse(pass[first].alive, "the lowest-id attacker died in the hit tick")
        XCTAssertTrue(pass[second].alive)
        XCTAssertEqual(pass[mate].lockedTargetId, second)
        XCTAssertEqual(pass[mate].state, .chase)
    }

    func testShotOfALivingHigherIdShooterIsTheLockWhenTheLowerIdShooterDied() throws {
        var pass = try Pass()
        let victim = pass.add(.crawler, x: 100, packId: 1)
        let mate = pass.add(.crawler, x: 70, packId: 1)
        let first = pass.add(.splitwing, x: 150)
        let second = pass.add(.splitwing, x: 170)
        pass.creatures[pass.creatures.firstIndex { $0.id == first }!].health = 1
        let victimBody = pass[victim]
        let victimCells = (victimBody.position.x - 2...victimBody.position.x + victimBody.width + 1).map {
            CellPosition(x: $0, y: victimBody.center.y)
        }
        let firstBody = pass[first]
        let firstCells = (firstBody.position.x - 2...firstBody.position.x + firstBody.width + 1).map {
            CellPosition(x: $0, y: firstBody.center.y)
        }
        pass.step(projectilePaths: [
            (projectileId: 1, cells: victimCells, damageType: .physical, damageBonus: 0,
             owner: .creature(id: first, kind: .splitwing)),
            (projectileId: 2, cells: victimCells, damageType: .physical, damageBonus: 0,
             owner: .creature(id: second, kind: .splitwing)),
            (projectileId: 3, cells: firstCells, damageType: .physical, damageBonus: 5, owner: .player),
        ])
        XCTAssertLessThan(pass[victim].health, pass[victim].maxHealth)
        XCTAssertFalse(pass[first].alive)
        XCTAssertEqual(pass[mate].lockedTargetId, second)
    }

    func testNonMeleeMateGetsNoLockAndMovesAsOnAPlayerAlert() throws {
        func run(alertedBy creatureAttacker: Bool) throws -> [CellPosition] {
            var pass = try Pass()
            let victim = pass.add(.cowardmite, x: 100, packId: 1)
            let mate = pass.add(.cowardmite, x: 80, packId: 1)
            let attacker = pass.add(.broodmite, x: 200)
            if creatureAttacker {
                pass.stepWithBlast(of: attacker, on: victim)
            } else {
                pass.step(explosions: [ExplosionDamageEvent(center: pass[victim].center, power: 1, radius: 4,
                                                            tick: pass.tick + 1, owner: .player)])
            }
            var positions = [pass[mate].position]
            XCTAssertNil(pass[mate].lockedTargetId, "a mate that does not bite creatures keeps no lock")
            XCTAssertEqual(pass[mate].state, .chase, "the mate is still alerted")
            for _ in 0..<30 {
                pass.step()
                XCTAssertNil(pass[mate].lockedTargetId)
                positions.append(pass[mate].position)
            }
            return positions
        }
        XCTAssertEqual(try run(alertedBy: true), try run(alertedBy: false))
    }

    // MARK: - Same-faction fire

    func testSameFactionShotWithFriendlyFireOffDoesNotAlert() throws {
        var pass = try Pass()
        let victim = pass.add(.crawler, x: 100, packId: 1)
        let mate = pass.add(.crawler, x: 90, packId: 1)
        let shooter = pass.add(.turretmoth, x: 130)
        let target = pass[victim]
        let path = (target.position.x - 2...target.position.x + target.width + 1).map {
            CellPosition(x: $0, y: target.center.y)
        }
        pass.step(projectilePaths: [(projectileId: 1, cells: path, damageType: .physical, damageBonus: 0,
                                     owner: .creature(id: shooter, kind: .turretmoth))])
        XCTAssertEqual(pass[victim].health, pass[victim].maxHealth, "friendly fire is off")
        XCTAssertNil(pass[mate].lockedTargetId)
        XCTAssertNotEqual(pass[mate].state, .chase)
    }

    func testSameFactionBlastWithFriendlyFireOnHurtsButDoesNotAlert() throws {
        var pass = try Pass()
        pass.rules.creatureFriendlyFire = true
        let victim = pass.add(.crawler, x: 100, packId: 1)
        let mate = pass.add(.crawler, x: 90, packId: 1)
        let shooter = pass.add(.suicidegrub, x: 130)
        pass.stepWithBlast(of: shooter, on: victim)
        XCTAssertLessThan(pass[victim].health, pass[victim].maxHealth)
        XCTAssertNil(pass[mate].lockedTargetId, "the shooter is not hostile to the pack")
        XCTAssertNotEqual(pass[mate].state, .chase)
    }

    // MARK: - Player attacker

    func testPlayerShotOnASkitterProvokesItsPackMateAndPutsItInChase() throws {
        var pass = try Pass(playerX: 90)
        let victim = pass.add(.skitter, x: 100, packId: 1)
        let mate = pass.add(.skitter, x: 112, packId: 1)
        let outsider = pass.add(.skitter, x: 120)
        XCTAssertFalse(pass[mate].provoked)
        pass.stepWithPlayerShot(through: victim)
        XCTAssertTrue(pass[victim].provoked)
        XCTAssertTrue(pass[mate].provoked, "a neutral pack mate turns on the player")
        XCTAssertEqual(pass[mate].state, .chase)
        XCTAssertNil(pass[mate].lockedTargetId, "the player is never a lock")
        XCTAssertFalse(pass[outsider].provoked)
        for tick in 0..<30 {
            pass.step()
            XCTAssertEqual(pass[mate].state, .chase, "the mate keeps hunting the player, tick \(tick)")
            XCTAssertTrue(pass[mate].provoked)
        }
    }

    func testPlayerShotOnAHostilePackPutsMatesInChaseWithoutProvoking() throws {
        var pass = try Pass()
        let victim = pass.add(.crawler, x: 100, packId: 1)
        let mate = pass.add(.crawler, x: 90, packId: 1)
        pass.stepWithPlayerShot(through: victim)
        XCTAssertEqual(pass[mate].state, .chase)
        XCTAssertFalse(pass[mate].provoked)
        XCTAssertNil(pass[mate].lockedTargetId)
    }

    func testPlayerOutranksCreatureAsTheAttacker() throws {
        var pass = try Pass()
        let victim = pass.add(.skitter, x: 100, packId: 1)
        let mate = pass.add(.skitter, x: 70, packId: 1)
        let attacker = pass.add(.broodmite, x: 106)
        let target = pass[victim]
        let path = (target.position.x - 2...target.position.x + target.width + 1).map {
            CellPosition(x: $0, y: target.center.y)
        }
        pass.step(projectilePaths: [(projectileId: 1, cells: path, damageType: .physical, damageBonus: 0,
                                     owner: .player)],
                  explosions: [ExplosionDamageEvent(center: target.center, power: 1, radius: 4, tick: 1,
                                                    owner: .creature(id: attacker, kind: .broodmite))])
        XCTAssertTrue(pass[mate].provoked)
        XCTAssertNil(pass[mate].lockedTargetId)
    }

    // MARK: - One hop per tick

    func testChainOnlyDamagedCreaturesAlert() throws {
        var pass = try Pass()
        let first = pass.add(.crawler, x: 40, packId: 1)
        let second = pass.add(.crawler, x: 60, packId: 1)
        let third = pass.add(.crawler, x: 80, packId: 1)
        XCTAssertGreaterThan(pass[third].center.x - pass[first].center.x, Creature.packAlertRadius)
        pass.stepWithPlayerShot(through: first)
        XCTAssertEqual(pass[second].state, .chase, "the neighbor of the hurt creature is alerted")
        XCTAssertNotEqual(pass[third].state, .chase, "an alerted creature does not pass the alert on")
        pass.stepWithPlayerShot(through: second)
        XCTAssertEqual(pass[third].state, .chase, "the alert goes on once the second creature is hurt")
    }

    func testChainWithCreatureAttackerAlertsTheNextMateOnlyAfterDamage() throws {
        var pass = try Pass()
        let first = pass.add(.crawler, x: 40, packId: 1)
        let second = pass.add(.crawler, x: 60, packId: 1)
        let third = pass.add(.crawler, x: 80, packId: 1)
        let attacker = pass.add(.broodmite, x: 150)
        pass.stepWithBlast(of: attacker, on: first)
        XCTAssertEqual(pass[second].lockedTargetId, attacker)
        XCTAssertNil(pass[third].lockedTargetId)
        pass.stepWithBlast(of: attacker, on: second)
        XCTAssertEqual(pass[third].lockedTargetId, attacker)
    }

    // MARK: - Dead and missing creatures

    func testLockClearsWhenItsTargetDies() throws {
        var (pass, victim, mate, attacker) = try makeCrawlerPack(mateDistance: 20)
        pass.stepWithBlast(of: attacker, on: victim)
        XCTAssertEqual(pass[mate].lockedTargetId, attacker)
        let index = pass.creatures.firstIndex { $0.id == attacker }!
        pass.creatures[index].health = 0
        pass.creatures[index].remove()
        pass.step()
        XCTAssertNil(pass[mate].lockedTargetId)
    }

    func testDeadAttackerIsNeverLocked() throws {
        var (pass, victim, mate, attacker) = try makeCrawlerPack(mateDistance: 20)
        let index = pass.creatures.firstIndex { $0.id == attacker }!
        pass.creatures[index].health = 0
        pass.creatures[index].remove()
        pass.stepWithBlast(of: attacker, on: victim)
        XCTAssertNil(pass[mate].lockedTargetId)
        XCTAssertNotEqual(pass[mate].state, .chase)
    }

    func testDeadMateIsNotAlerted() throws {
        var (pass, victim, mate, attacker) = try makeCrawlerPack(mateDistance: 20)
        let index = pass.creatures.firstIndex { $0.id == mate }!
        pass.creatures[index].health = 0
        pass.creatures[index].remove()
        pass.stepWithBlast(of: attacker, on: victim)
        XCTAssertNil(pass[mate].lockedTargetId)
        XCTAssertEqual(pass[mate].state, .dead)
    }

    func testVictimThatDiesFromTheHitStillAlerts() throws {
        var (pass, victim, mate, attacker) = try makeCrawlerPack(mateDistance: 20)
        let index = pass.creatures.firstIndex { $0.id == victim }!
        pass.creatures[index].health = 1
        pass.stepWithBlast(of: attacker, on: victim)
        XCTAssertFalse(pass[victim].alive)
        XCTAssertEqual(pass[mate].lockedTargetId, attacker)
    }

    // MARK: - Spawn API

    func testAddCreatureAssignsPackId() throws {
        var run = try CaveRun.authored(seed: 5, width: 64, height: 48, cells: Self.floorCells(width: 64),
                                       playerPosition: CellPosition(x: 50, y: Self.groundY))
        let leader = try XCTUnwrap(run.addCreature(kind: .crawler, at: CellPosition(x: 10, y: Self.groundY)))
        let member = try XCTUnwrap(run.addCreature(kind: .crawler, at: CellPosition(x: 20, y: Self.groundY),
                                                   packId: leader))
        let alone = try XCTUnwrap(run.addCreature(kind: .crawler, at: CellPosition(x: 30, y: Self.groundY)))
        XCTAssertNil(run.creature(id: alone)?.packId)
        XCTAssertEqual(run.creature(id: member)?.packId, leader)
    }

    func testMakePackLeaderNamesTheCreatureItself() throws {
        var run = try CaveRun.authored(seed: 5, width: 64, height: 48, cells: Self.floorCells(width: 64),
                                       playerPosition: CellPosition(x: 50, y: Self.groundY))
        let leader = try XCTUnwrap(run.addCreature(kind: .crawler, at: CellPosition(x: 10, y: Self.groundY)))
        XCTAssertTrue(run.makePackLeader(creatureId: leader))
        XCTAssertEqual(run.creature(id: leader)?.packId, leader)
        XCTAssertFalse(run.makePackLeader(creatureId: leader + 100))
    }

    func testStreamedTestAddAssignsPackId() {
        var streamed = StreamedCreatures()
        let character = FixtureCharacter(position: CellPosition(x: 8000, y: -20000))
        let leader = streamed.testAdd(kind: .crawler, position: CellPosition(x: 100, y: -100), character: character)
        let member = streamed.testAdd(kind: .crawler, position: CellPosition(x: 120, y: -100), character: character,
                                      packId: leader)
        XCTAssertNotEqual(leader, 0)
        XCTAssertNotEqual(member, 0)
        XCTAssertNil(streamed.creatures.first { $0.id == leader }?.packId)
        XCTAssertEqual(streamed.creatures.first { $0.id == member }?.packId, leader)
    }

    // MARK: - Generated run

    /// On levels 1 to 8 the flyers and swimmers form packs (emberwing,
    /// slimeskimmer, spitling and burstback; up to 2 members). About one world
    /// in five has none on level 7, so the five daily worlds count together.
    func testGeneratedPackNamesItsLeader() throws {
        var packs = 0
        for seed in DailyWorld.seeds {
            let run = try CaveRun(seed: seed, width: 512, height: 256, level: 7)
            var membersByPack: [UInt64: [Creature]] = [:]
            for creature in run.creatures {
                if let packId = creature.packId { membersByPack[packId, default: []].append(creature) }
            }
            packs += membersByPack.count
            for (packId, members) in membersByPack {
                XCTAssertGreaterThanOrEqual(members.count, 2, "seed \(seed): pack \(packId) has a leader and a member")
                let leader = try XCTUnwrap(run.creature(id: packId), "seed \(seed): pack \(packId) names a creature")
                XCTAssertEqual(leader.packId, packId, "seed \(seed): the leader names itself")
                XCTAssertTrue(members.allSatisfy { $0.kind == leader.kind }, "seed \(seed): a pack is one species")
            }
        }
        XCTAssertGreaterThanOrEqual(packs, 1, "no daily world has a pack on level 7")
    }

    func testGeneratedRunRepeatsToEqualDigests() throws {
        var digests: [[UInt64]] = []
        for _ in 0..<2 {
            var run = try CaveRun(seed: DailyWorld.seed, width: 512, height: 256, level: 7)
            var trace = [run.sessionDigest]
            for _ in 0..<120 {
                try run.advance(horizontal: 0, jump: false)
                trace.append(run.sessionDigest)
            }
            digests.append(trace)
        }
        XCTAssertEqual(digests[0], digests[1])
    }
}
