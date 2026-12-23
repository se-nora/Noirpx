@testable import SimulationCore
import XCTest

/// The boss state machine on its own: phases, attack timing, danger areas, hits,
/// movement, and summons, without a world.
final class BossEncounterTests: XCTestCase {
    private typealias Shot = BossEncounter.TickInput.Shot
    private typealias AttackKind = BossEncounter.AttackKind

    private static let arenas = [
        BossArena(originX: 200, originY: 40, mirrored: false),
        BossArena(originX: 200, originY: 40, mirrored: true)
    ]
    private let arena = arenas[0]

    /// A player standing on the main floor, in template columns.
    private func standing(at column: Int = 40, in arena: BossArena? = nil) -> CellPosition {
        (arena ?? self.arena).bodyOrigin(column: column, row: 9, bodyWidth: FixtureCharacter.width)
    }

    /// An engaged encounter one tick before the attack at `patternIndex` winds up.
    private func aboutToAttack(health: Int, patternIndex: Int = 0, addIds: [UInt64] = [],
                               in arena: BossArena? = nil) -> BossEncounter {
        let arena = arena ?? self.arena
        return BossEncounter(arena: arena, status: .engaged, health: health, position: arena.bossHome,
                             stage: .recover, stageTicksRemaining: 1, patternIndex: patternIndex, target: nil,
                             hitFlashTicksRemaining: 0, addIds: addIds, rewardPickupIds: [])
    }

    private func engaged() -> BossEncounter {
        var boss = BossEncounter(arena: arena)
        XCTAssertTrue(boss.advance(.init(bodyOrigin: standing())).didEngage)
        return boss
    }

    /// A player shot through the boss that takes `damage` hit points.
    private func shot(_ boss: BossEncounter, id: UInt64 = 1, damage: Int = BossEncounter.shotDamage,
                      owner: ProjectileOwner = .player) -> Shot {
        Shot(projectileId: id, cells: [boss.position], damageBonus: damage - BossEncounter.shotDamage, owner: owner)
    }

    /// Where each attack sits: (health of a phase that has it, pattern index).
    private static let attackSlots: [(kind: AttackKind, health: Int, index: Int)] = [
        (.shardBurst, 240, 0), (.prismBeam, 160, 0), (.floorEruption, 80, 0), (.summon, 160, 2)
    ]

    // MARK: - Phases

    func testPhaseChangesExactlyAtTwoThirdsAndOneThirdOfTheHealth() {
        for (damage, phase) in [(79, 1), (80, 2), (159, 2), (160, 3), (239, 3)] {
            var boss = engaged()
            _ = boss.advance(.init(bodyOrigin: standing(), shots: [shot(boss, damage: damage)]))
            XCTAssertEqual(boss.health, 240 - damage)
            XCTAssertEqual(boss.phase, phase, "after \(damage) damage")
            XCTAssertEqual(boss.patternIndex, 0)
            XCTAssertEqual(boss.stage, .recover)
            // An unchanged phase keeps counting down; a new one starts over.
            XCTAssertEqual(boss.stageTicksRemaining, phase == 1 ? 59 : 60, "after \(damage) damage")
        }
    }

    func testOneHitAcrossBothThresholdsGoesStraightToTheThirdPhase() {
        var boss = engaged()
        XCTAssertEqual(boss.phase, 1)
        _ = boss.advance(.init(bodyOrigin: standing(), shots: [shot(boss, damage: 170)]))
        XCTAssertEqual(boss.health, 70)
        XCTAssertEqual(boss.phase, 3)
        XCTAssertEqual(boss.status, .engaged)
    }

    func testPhaseChangeCancelsTheAttackAndRestartsThePattern() {
        // One hit from phase 1 to 2, from 2 to 3, and across both thresholds.
        for (health, index, damage, phase) in [(161, 0, 1, 2), (81, 1, 1, 3), (240, 0, 160, 3)] {
            var boss = aboutToAttack(health: health, patternIndex: index)
            _ = boss.advance(.init(bodyOrigin: standing()))
            for _ in 0..<10 { _ = boss.advance(.init(bodyOrigin: standing())) }
            XCTAssertEqual(boss.stage, .windup(.shardBurst))

            let hit = boss.advance(.init(bodyOrigin: standing(), shots: [shot(boss, damage: damage)]))
            XCTAssertEqual(hit, BossEncounter.TickResult())
            XCTAssertEqual(boss.phase, phase)
            XCTAssertEqual(boss.stage, .recover)
            XCTAssertEqual(boss.stageTicksRemaining, 60)
            XCTAssertEqual(boss.patternIndex, 0)
            XCTAssertNil(boss.target)
            XCTAssertTrue(boss.dangerRects.isEmpty)

            for _ in 0..<59 {
                XCTAssertEqual(boss.advance(.init(bodyOrigin: standing())), BossEncounter.TickResult())
                XCTAssertEqual(boss.stage, .recover)
            }
            _ = boss.advance(.init(bodyOrigin: standing()))
            XCTAssertEqual(boss.stage, .windup(BossEncounter.pattern(phase: phase)[0]))
        }
    }

    func testEveryPhaseRepeatsItsOwnPatternAndBringsANewAttack() {
        let expected: [(health: Int, recover: Int, pattern: [AttackKind])] = [
            (240, 60, [.shardBurst]),
            (160, 45, [.prismBeam, .shardBurst, .summon]),
            (80, 30, [.floorEruption, .prismBeam, .summon, .shardBurst])
        ]
        var seen: Set<AttackKind> = []
        for (health, recover, pattern) in expected {
            var boss = aboutToAttack(health: health)
            var attacks: [AttackKind] = []
            var recoverTicks: [Int] = []
            var recovering = 0
            while attacks.count <= pattern.count * 2 {
                let before = boss.stage
                _ = boss.advance(.init(bodyOrigin: standing()))
                if boss.stage == .recover {
                    recovering += 1
                } else if before == .recover, case .windup(let kind) = boss.stage {
                    attacks.append(kind)
                    recoverTicks.append(recovering)
                    recovering = 0
                }
            }
            XCTAssertEqual(attacks, pattern + pattern + [pattern[0]])
            XCTAssertEqual(Set(recoverTicks.dropFirst()), [recover])
            XCTAssertFalse(Set(attacks).isSubset(of: seen), "phase \(boss.phase) has no attack of its own")
            seen.formUnion(attacks)
        }
        XCTAssertEqual(seen, Set(AttackKind.allCases))
    }

    // MARK: - Attack timing

    func testEveryAttackWarnsForItsWindupAndThenHitsAStandingPlayerOnce() {
        XCTAssertEqual(Set(Self.attackSlots.map(\.kind)), Set(AttackKind.allCases))
        let expected: [AttackKind: (windup: Int, strike: Int, damage: Int)] = [
            .shardBurst: (36, 6, 12), .prismBeam: (48, 8, 16), .floorEruption: (60, 10, 20), .summon: (40, 0, 0)
        ]
        for (kind, health, index) in Self.attackSlots {
            guard let timing = expected[kind] else { return XCTFail("no timing for \(kind)") }
            XCTAssertGreaterThanOrEqual(timing.windup, 30)
            var boss = aboutToAttack(health: health, patternIndex: index)
            var damage: [Int] = []
            var windup = 0
            var strike = 0
            repeat {
                let result = boss.advance(.init(bodyOrigin: standing()))
                switch boss.stage {
                case .windup(let current):
                    XCTAssertEqual(current, kind)
                    XCTAssertEqual(result, BossEncounter.TickResult(), "\(kind) acts during its windup")
                    XCTAssertEqual(boss.stageTicksRemaining, timing.windup - windup)
                    XCTAssertFalse(boss.dangerRects.isEmpty)
                    windup += 1
                case .strike(let current):
                    XCTAssertEqual(current, kind)
                    XCTAssertEqual(result.playerDamage, strike == 0 ? timing.damage : 0)
                    XCTAssertFalse(boss.dangerRects.isEmpty)
                    strike += 1
                case .recover:
                    XCTAssertEqual(result.summon != nil, kind == .summon)
                }
                if result.playerDamage != 0 { damage.append(result.playerDamage) }
            } while boss.stage != .recover
            XCTAssertEqual(windup, timing.windup)
            XCTAssertEqual(strike, timing.strike)
            XCTAssertEqual(damage, timing.damage > 0 ? [timing.damage] : [])
        }
    }

    func testOnlyTheBodyOnTheFirstStrikeTickCounts() {
        let away = standing(at: 60)
        for leaves in [true, false] {
            var boss = aboutToAttack(health: 240)
            _ = boss.advance(.init(bodyOrigin: standing()))
            for _ in 1..<36 { _ = boss.advance(.init(bodyOrigin: standing())) }
            XCTAssertEqual(boss.stageTicksRemaining, 1)
            // The danger area stays where the player was when the windup started.
            let landing = boss.advance(.init(bodyOrigin: leaves ? away : standing()))
            XCTAssertEqual(boss.stage, .strike(.shardBurst))
            XCTAssertEqual(boss.target, standing())
            XCTAssertEqual(landing.playerDamage, leaves ? 0 : 12)
            while boss.stage != .recover {
                XCTAssertEqual(boss.advance(.init(bodyOrigin: standing())).playerDamage, 0)
            }
        }
    }

    func testDamageNeedsTheBodyToTouchTheDangerArea() {
        // Target at x 243: the burst covers x 237 to 253, a body is 5 wide.
        for (x, damage) in [(232, 0), (233, 12), (253, 12), (254, 0)] {
            var boss = aboutToAttack(health: 240)
            let target = CellPosition(x: 243, y: 49)
            for _ in 0..<36 { _ = boss.advance(.init(bodyOrigin: target)) }
            XCTAssertEqual(boss.dangerRects, [CellRect(minX: 237, minY: 45, maxX: 253, maxY: 61)])
            XCTAssertEqual(boss.advance(.init(bodyOrigin: CellPosition(x: x, y: 49))).playerDamage, damage, "x \(x)")
        }
    }

    // MARK: - Danger areas

    func testDangerAreasFollowTheTargetAndEndAtTheWalls() {
        // The box inside the wall ring is x 203...300, y 43...92 for both mirrors.
        for arena in Self.arenas {
            func rects(_ slot: Int, target: CellPosition) -> [CellRect] {
                let (_, health, index) = Self.attackSlots[slot]
                var boss = aboutToAttack(health: health, patternIndex: index, in: arena)
                _ = boss.advance(.init(bodyOrigin: target))
                return boss.dangerRects
            }
            let middle = CellPosition(x: 250, y: 49)
            let corner = CellPosition(x: 203, y: 43)
            XCTAssertEqual(rects(0, target: middle), [CellRect(minX: 244, minY: 45, maxX: 260, maxY: 61)])
            XCTAssertEqual(rects(0, target: corner), [CellRect(minX: 203, minY: 43, maxX: 213, maxY: 55)])
            XCTAssertEqual(rects(1, target: middle), [CellRect(minX: 203, minY: 49, maxX: 300, maxY: 55)])
            XCTAssertEqual(rects(1, target: CellPosition(x: 250, y: 84)),
                           [CellRect(minX: 203, minY: 84, maxX: 300, maxY: 90)])
            XCTAssertEqual(rects(2, target: middle), [
                CellRect(minX: 203, minY: 43, maxX: 209, maxY: 62), CellRect(minX: 222, minY: 43, maxX: 233, maxY: 62),
                CellRect(minX: 246, minY: 43, maxX: 257, maxY: 62), CellRect(minX: 270, minY: 43, maxX: 281, maxY: 62),
                CellRect(minX: 294, minY: 43, maxX: 300, maxY: 62)
            ])
            XCTAssertEqual(rects(2, target: corner).first, CellRect(minX: 203, minY: 43, maxX: 210, maxY: 62))
            XCTAssertEqual(rects(3, target: middle), arena.addSpots.map {
                CellRect(minX: $0.x, minY: $0.y, maxX: $0.x + 2, maxY: $0.y + 2)
            })
        }
    }

    // MARK: - Engaging and hits

    func testDormantBossIgnoresEverythingUntilTheWholeBodyIsInside() {
        for arena in Self.arenas {
            var boss = BossEncounter(arena: arena)
            let untouched = boss
            let blast = ExplosionDamageEvent(center: boss.position, power: 1000, radius: 20, tick: 1, owner: .player)
            // Outside, in the door, and with one column still in the door.
            for column in [-20, 0, 2] {
                for _ in 0..<200 {
                    let result = boss.advance(.init(bodyOrigin: standing(at: column, in: arena),
                                                    shots: [shot(boss, damage: 100)], blasts: [blast]))
                    XCTAssertEqual(result, BossEncounter.TickResult())
                }
            }
            XCTAssertEqual(boss, untouched)

            let result = boss.advance(.init(bodyOrigin: standing(at: 3, in: arena)))
            XCTAssertTrue(result.didEngage)
            XCTAssertEqual(boss.status, .engaged)
            XCTAssertEqual(boss.health, BossEncounter.maxHealth)
            XCTAssertEqual(boss.stageTicksRemaining, 60)
            XCTAssertFalse(boss.advance(.init(bodyOrigin: standing(at: 3, in: arena))).didEngage)
        }
    }

    func testAProjectileHitsOnlyOnce() {
        var boss = engaged()
        // Crosses the body for three ticks; the last path is of the tick it ends in.
        for live in [true, true, false] {
            _ = boss.advance(.init(bodyOrigin: standing(), shots: [shot(boss, id: 7), shot(boss, id: 7)],
                                   liveProjectileIds: live ? [7] : []))
            XCTAssertEqual(boss.health, 232)
        }
        XCTAssertEqual(boss.hitProjectileIds, [])

        // Two projectiles in one tick both count, a miss does not.
        let miss = Shot(projectileId: 10, cells: [CellPosition(x: boss.position.x - 1, y: boss.position.y)],
                        damageBonus: 0, owner: .player)
        _ = boss.advance(.init(bodyOrigin: standing(), shots: [shot(boss, id: 8), shot(boss, id: 9), miss],
                               liveProjectileIds: [8, 9, 10]))
        XCTAssertEqual(boss.health, 216)
        XCTAssertEqual(boss.hitProjectileIds, [8, 9])
    }

    func testShotDamageDependsOnBonusOwnerAndGlassCannon() {
        let cases: [(owner: ProjectileOwner, glassCannon: Bool, damage: Int)] = [
            (.player, false, 13), (.player, true, 26), (.world, false, 13), (.world, true, 13),
            (.creature(id: 5, kind: .bounder), true, 0)
        ]
        for (owner, glassCannon, damage) in cases {
            var boss = engaged()
            _ = boss.advance(.init(bodyOrigin: standing(), glassCannon: glassCannon,
                                   shots: [shot(boss, damage: 13, owner: owner)]))
            XCTAssertEqual(boss.health, 240 - damage, "\(owner), glass cannon \(glassCannon)")
            XCTAssertEqual(boss.hitFlashTicksRemaining, damage > 0 ? Creature.hitFlashDurationTicks : 0)
        }
    }

    func testBlastsHurtByTheirPowerWithinReachOfTheBody() {
        for (gap, health) in [(0, 210), (6, 210), (7, 240)] {
            var boss = engaged()
            let center = CellPosition(x: boss.bodyRect.maxX + gap, y: boss.position.y)
            let blast = ExplosionDamageEvent(center: center, power: 30, radius: 6, tick: 1, owner: .world)
            _ = boss.advance(.init(bodyOrigin: standing(), blasts: [blast]))
            XCTAssertEqual(boss.health, health, "\(gap) cells away")
        }
    }

    func testHitFlashRunsOut() {
        var boss = engaged()
        _ = boss.advance(.init(bodyOrigin: standing(), shots: [shot(boss)]))
        var flashes = [boss.hitFlashTicksRemaining]
        while boss.hitFlashTicksRemaining > 0, flashes.count < 20 {
            _ = boss.advance(.init(bodyOrigin: standing()))
            flashes.append(boss.hitFlashTicksRemaining)
        }
        XCTAssertEqual(flashes, [6, 5, 4, 3, 2, 1, 0])
    }

    func testDefeatEndsTheFightForGood() {
        var boss = aboutToAttack(health: 80, addIds: [4, 6, 9])
        _ = boss.advance(.init(bodyOrigin: standing(), livingCreatureIds: [4, 6, 9]))
        // One tick from the strike, the kill comes first; add 6 died as well.
        for _ in 1..<60 { _ = boss.advance(.init(bodyOrigin: standing(), livingCreatureIds: [4, 6, 9])) }
        let result = boss.advance(.init(bodyOrigin: standing(), shots: [shot(boss, damage: 500)],
                                        livingCreatureIds: [4, 9, 20]))
        XCTAssertEqual(result, BossEncounter.TickResult(didDefeat: true, dismissedAddIds: [4, 6, 9]))
        XCTAssertEqual(boss.status, .defeated)
        XCTAssertEqual(boss.health, 0)
        XCTAssertEqual(boss.addIds, [])
        XCTAssertTrue(boss.dangerRects.isEmpty)

        let final = boss
        for _ in 0..<200 {
            XCTAssertEqual(boss.advance(.init(bodyOrigin: standing(), shots: [shot(boss, id: 2)])),
                           BossEncounter.TickResult())
        }
        XCTAssertEqual(boss, final)
    }

    // MARK: - Movement and summons

    func testMovementFollowsThePlayerWhileRecoveringAndStaysInside() {
        for arena in Self.arenas {
            var boss = aboutToAttack(health: 80, in: arena)
            var columns: Set<Int> = []
            // Both ends of the arena in turn, long enough to cross it.
            for (body, end) in [(CellPosition(x: 203, y: 49), 203), (CellPosition(x: 296, y: 49), 284)] {
                var previousMove = -2
                for tick in 0..<3000 {
                    let before = boss
                    _ = boss.advance(.init(bodyOrigin: body, livingCreatureIds: []))
                    XCTAssertEqual(boss.position.y, arena.bossHome.y)
                    if boss.position != before.position {
                        XCTAssertEqual(boss.stage, .recover)
                        XCTAssertEqual(boss.position.x - before.position.x, (end - before.position.x).signum())
                        XCTAssertGreaterThanOrEqual(tick - previousMove, 2)
                        previousMove = tick
                    }
                    columns.insert(boss.position.x)
                }
                XCTAssertEqual(boss.position.x, end)
            }
            XCTAssertEqual(columns.min(), 203)
            XCTAssertEqual(columns.max(), 284)
        }
    }

    func testSummonFillsUpToThreeLivingAdds() {
        let cases: [(living: [UInt64], count: Int?)] = [([], 2), ([3], 2), ([3, 5], 1), ([3, 5, 8], nil)]
        for (living, count) in cases {
            var boss = aboutToAttack(health: 160, patternIndex: 2, addIds: living)
            var requests: [BossEncounter.SummonRequest] = []
            repeat {
                let result = boss.advance(.init(bodyOrigin: standing(), livingCreatureIds: Set(living + [99])))
                XCTAssertEqual(result.dismissedAddIds, [])
                if let summon = result.summon { requests.append(summon) }
            } while boss.stage != .recover
            XCTAssertEqual(requests, count.map { [.init(count: $0, spots: arena.addSpots)] } ?? [])
            XCTAssertEqual(boss.addIds, living)
        }
    }

    func testDeadAddsAreReportedOnce() {
        var boss = aboutToAttack(health: 240, addIds: [3, 5, 8])
        XCTAssertEqual(boss.advance(.init(bodyOrigin: standing(), livingCreatureIds: [3, 8])).dismissedAddIds, [5])
        XCTAssertEqual(boss.addIds, [3, 8])
        XCTAssertEqual(boss.advance(.init(bodyOrigin: standing(), livingCreatureIds: [3, 8])).dismissedAddIds, [])
    }

    // MARK: - Rebuilding

    /// The published values are the whole state: a copy rebuilt from them at any
    /// tick of a fight equals the original.
    func testEncounterRebuiltFromItsPublishedValuesIsEqualThroughoutAFight() {
        var boss = BossEncounter(arena: arena)
        var ticks = 0
        while boss.status != .defeated, ticks < 10_000 {
            // A new shot every 40 ticks, each gone after its own tick.
            let shots = ticks % 40 == 39 ? [shot(boss, id: UInt64(ticks))] : []
            let result = boss.advance(.init(bodyOrigin: standing(at: 10 + ticks / 10 % 60), shots: shots,
                                            livingCreatureIds: Set(boss.addIds)))
            if let summon = result.summon {
                for _ in 0..<summon.count { boss.addIds.append((boss.addIds.last ?? 100) + 1) }
            }
            let rebuilt = BossEncounter(
                arena: boss.arena, status: boss.status, health: boss.health, position: boss.position,
                stage: boss.stage, stageTicksRemaining: boss.stageTicksRemaining, patternIndex: boss.patternIndex,
                target: boss.target, hitFlashTicksRemaining: boss.hitFlashTicksRemaining,
                addIds: boss.addIds, rewardPickupIds: boss.rewardPickupIds)
            XCTAssertEqual(rebuilt, boss)
            ticks += 1
        }
        XCTAssertEqual(boss.status, .defeated)
    }
}
