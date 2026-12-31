/// Creature-shot damage to the player: gating, ownership, ordering against
/// other damage, persistence, and replay.
@testable import SimulationCore
import WorldTestSupport
import XCTest

final class CreatureShotPlayerDamageTests: XCTestCase {
    private typealias ShotPath = (projectileId: UInt64, cells: [CellPosition], damageType: DamageType,
                                  damageBonus: Int, owner: ProjectileOwner)

    private struct HealthChange: Equatable {
        let tick: UInt64
        let amount: Int
        let cause: CaveRun.DamageCause?
    }

    private let turretShot = ProjectileOwner.creature(id: 9, kind: .turretmoth)

    /// The ticks at which the scene's first shot appears and first damages the player.
    private func measureShot() throws -> (fired: UInt64, hit: UInt64) {
        var probe = try CreatureShotScene.make()
        let startHealth = probe.health
        var fired: UInt64?
        for _ in 0..<200 {
            try probe.advance(horizontal: 0, jump: false)
            if fired == nil && !probe.simulation.snapshot.projectiles.isEmpty {
                fired = probe.currentTick
            }
            if probe.health != startHealth { break }
        }
        XCTAssertNotEqual(probe.health, startHealth, "the shot never reached the player")
        let shot = (fired: try XCTUnwrap(fired), hit: probe.currentTick)
        XCTAssertGreaterThan(shot.hit, shot.fired + 5)
        return shot
    }

    @discardableResult
    private func advance(_ run: inout CaveRun, to tick: UInt64) throws -> [HealthChange] {
        var changes: [HealthChange] = []
        while run.currentTick < tick {
            let before = run.health
            try run.advance(horizontal: 0, jump: false)
            if run.health != before {
                changes.append(HealthChange(tick: run.currentTick, amount: run.health - before,
                                            cause: run.lastDamageCause))
            }
        }
        return changes
    }

    /// The scene just after its first shot, with the turret killed so no second shot follows.
    private func singleShotScene(firedAt fired: UInt64) throws -> CaveRun {
        var run = try CreatureShotScene.make()
        try advance(&run, to: fired + 2)
        run.killCreature(id: 1)
        return run
    }

    func testOneShotDamagesThePlayerExactlyOnce() throws {
        let shot = try measureShot()
        var run = try singleShotScene(firedAt: shot.fired)

        let changes = try advance(&run, to: shot.hit + 60)

        XCTAssertEqual(changes, [HealthChange(tick: shot.hit, amount: -14, cause: .creatureProjectile)])
    }

    func testARecentHitDoesNotShieldFromAShot() throws {
        let shot = try measureShot()
        var run = try singleShotScene(firedAt: shot.fired)
        try advance(&run, to: shot.hit - 2)
        run.damagePlayer(thousandths: 6_000, cause: .contact)

        try advance(&run, to: shot.hit + 60)

        XCTAssertEqual(run.health, 80)
        XCTAssertEqual(run.lastDamageCause, .creatureProjectile)
    }

    func testShotStillDamagesAfterItsShooterDies() throws {
        let shot = try measureShot()
        var run = try CreatureShotScene.make()
        try advance(&run, to: shot.hit - 3)
        XCTAssertFalse(run.simulation.snapshot.projectiles.isEmpty)
        run.killCreature(id: 1)

        let changes = try advance(&run, to: shot.hit + 60)

        XCTAssertEqual(changes, [HealthChange(tick: shot.hit, amount: -14, cause: .creatureProjectile)])
    }

    func testOwnedShotsPassThroughTheBodyUnlessFriendlyFire() throws {
        let firebolt = try XCTUnwrap(RecipeRegistry.blueprintById["firebolt"])
        let body = CellPosition(x: 5, y: 0)
        for owner in [ProjectileOwner.player, .creature(id: 1, kind: .turretmoth), .world] {
            for blueprint in [firebolt, friendlyFireCopy(of: firebolt)] {
                var sim = Simulation(seed: 10)
                _ = sim.spawnProjectile(blueprint: blueprint, origin: CellPosition(x: 0, y: 0),
                                        target: CellPosition(x: 10, y: 0), owner: owner)
                sim.ownerBody = CellRect(minX: body.x, minY: body.y, maxX: body.x, maxY: body.y)
                try sim.enqueue(SimulationCommand(tick: 1, position: body, material: .solid))

                for _ in 0..<5 { try sim.advance() }

                let label = "\(owner), friendlyFire \(blueprint.flags.contains(.friendlyFire))"
                if owner != .world && !blueprint.flags.contains(.friendlyFire) {
                    XCTAssertEqual(sim.snapshot.projectiles.count, 1, label)
                    XCTAssertGreaterThanOrEqual(sim.snapshot.projectiles.first?.cell.x ?? 0, 5, label)
                } else {
                    XCTAssertEqual(sim.snapshot.projectiles.count, 0, label)
                    XCTAssertEqual(sim.material(at: body), .fire, label)
                }
            }
        }
    }

    func testPlayerShotNeverDamagesThePlayer() throws {
        let firebolt = try XCTUnwrap(RecipeRegistry.blueprintById["firebolt"])
        var run = try CreatureShotScene.make()
        run.killCreature(id: 1)
        let startHealth = run.health
        run.castSpell(blueprint: firebolt, origin: run.character.cameraCenter,
                      toward: CellPosition(x: 90, y: 14))

        for _ in 0..<10 { try run.advance(horizontal: 0, jump: false) }

        XCTAssertEqual(run.health, startHealth)
        XCTAssertNil(run.lastDamageCause)
        let projectile = try XCTUnwrap(run.simulation.snapshot.projectiles.first)
        XCTAssertGreaterThanOrEqual(projectile.cell.x, run.character.position.x + FixtureCharacter.width)
    }

    /// A friendly-fire shot bursts on its caster; the harm is the fire it leaves, not a shot hit.
    func testFriendlyFirePlayerShotBurnsRatherThanHits() throws {
        let firebolt = try XCTUnwrap(RecipeRegistry.blueprintById["firebolt"])
        var run = try CreatureShotScene.make()
        run.killCreature(id: 1)
        run.castSpell(blueprint: friendlyFireCopy(of: firebolt), origin: run.character.cameraCenter,
                      toward: CellPosition(x: 90, y: 14))

        for _ in 0..<10 { try run.advance(horizontal: 0, jump: false) }

        XCTAssertTrue(run.simulation.snapshot.projectiles.isEmpty)
        XCTAssertEqual(run.lastDamageCause, .fire)
    }

    func testOnlyCreatureOwnedPathsDamageThePlayer() throws {
        let scene = try CreatureShotScene.make()
        let cells = [scene.character.position]
        let control = resolve([path(cells, owner: turretShot)], in: scene)
        XCTAssertEqual(control.health, scene.health - 14)
        XCTAssertEqual(control.lastDamageCause, .creatureProjectile)

        for owner in [ProjectileOwner.player, .world] {
            let run = resolve([path(cells, owner: owner)], in: scene)
            XCTAssertEqual(run.health, scene.health, "\(owner)")
            XCTAssertNil(run.lastDamageCause, "\(owner)")
        }
    }

    func testSeveralShotsInOneTickEachHurt() throws {
        let scene = try CreatureShotScene.make()
        let cells = [scene.character.position]
        let strong = path(cells, owner: turretShot)
        let weak = path(cells, owner: .creature(id: 10, kind: .burstback), projectileId: 2)

        for paths in [[strong, weak], [weak, strong]] {
            XCTAssertEqual(resolve(paths, in: scene).health, scene.health - 21)
        }
    }

    /// Two of a burst's three shots cross the player together; the shooter's own
    /// paths start inside it. The flyer species walks, so it starts on the floor.
    func testBurstbackVolleyHurtsOncePerShotAndSparesItsShooter() throws {
        var cells: [CellPosition: Material] = [:]
        for x in 0...95 {
            for y in 0...10 {
                cells[CellPosition(x: x, y: y)] = .solid
            }
        }
        var run = try CaveRun.authored(seed: 1, width: 96, height: 40, cells: cells,
                                       playerPosition: CreatureShotScene.player)
        XCTAssertEqual(run.addCreature(kind: .burstback, at: CellPosition(x: 20, y: 11), direction: 1), 1)

        var changes: [HealthChange] = []
        var shotsThatCrossed: Set<UInt64> = []
        var shotsInBodyAtFirstHit = 0
        var volleys = 0
        var shotsBefore = 0
        while run.currentTick < 100 {
            let before = run.health
            try run.advance(horizontal: 0, jump: false)
            let shots = run.simulation.projectiles
            if shots.count >= shotsBefore + 3 { volleys += 1 }
            shotsBefore = shots.count
            let body = Set(run.character.bodyCells)
            let crossing = shots.filter { $0.lastPath.contains(where: body.contains) }
            shotsThatCrossed.formUnion(crossing.map(\.id))
            if run.health != before {
                if changes.isEmpty {
                    shotsInBodyAtFirstHit = crossing.count
                }
                changes.append(HealthChange(tick: run.currentTick, amount: run.health - before,
                                            cause: run.lastDamageCause))
            }
            let shooter = try XCTUnwrap(run.creatures.first { $0.id == 1 })
            XCTAssertTrue(shooter.alive, "tick \(run.currentTick)")
            XCTAssertEqual(shooter.health, shooter.maxHealth, "tick \(run.currentTick)")
        }

        XCTAssertEqual(volleys, 2)
        XCTAssertGreaterThanOrEqual(shotsInBodyAtFirstHit, 2)
        XCTAssertEqual(changes.first?.amount, -7 * shotsInBodyAtFirstHit)
        XCTAssertEqual(run.health, 100 - 7 * shotsThatCrossed.count)
        XCTAssertTrue(changes.allSatisfy { $0.cause == .creatureProjectile })
    }

    func testSaveFromThePreviousRulesVersionIsRejected() throws {
        let codec = SaveCodec()
        var bytes = try codec.encodeRun(try CaveRun(seed: DailyWorld.seed, width: 128, height: 64))
        bytes[8] = 20
        bytes[9] = 0

        XCTAssertThrowsError(try codec.decodeRun(bytes)) {
            XCTAssertEqual($0 as? SaveError, .unsupportedRulesVersion(20))
        }
    }

    func testCreatureTakesNoDamageFromItsOwnPath() throws {
        var scene = try CreatureShotScene.make()
        // Pins shot damage, not faction policy: another turretmoth's shot must
        // hurt this one, which only creature friendly fire allows.
        scene.creatureFriendlyFire = true
        let turret = try XCTUnwrap(scene.creatures.first { $0.id == 1 })
        let cells = [turret.position]
        // The bonus carries the shot past the turret's armor.
        let own = resolve([path(cells, owner: .creature(id: 1, kind: .turretmoth), damageBonus: 10)], in: scene)
        let other = resolve([path(cells, owner: turretShot, damageBonus: 10)], in: scene)

        XCTAssertEqual(own.creatures.first { $0.id == 1 }?.health, turret.maxHealth)
        XCTAssertLessThan(try XCTUnwrap(other.creatures.first { $0.id == 1 }).health, turret.maxHealth)
    }

    func testShotAndBlastInTheSameTickBothHurt() throws {
        let scene = try CreatureShotScene.make()
        let cell = scene.character.position
        let blast = ExplosionDamageEvent(center: cell, power: 2, radius: 3, tick: scene.currentTick)
        let shot = path([cell], owner: turretShot)

        let both = resolve([shot], explosions: [blast], in: scene)
        let blastOnly = resolve([], explosions: [blast], in: scene)
        let shotOnly = resolve([shot], in: scene)

        XCTAssertEqual(blastOnly.health, scene.health - 18)
        XCTAssertEqual(blastOnly.lastDamageCause, .explosion)
        XCTAssertEqual(both.health, scene.health - 32)
        XCTAssertEqual(both.lastDamageCause, .creatureProjectile)
        XCTAssertEqual(shotOnly.health, scene.health - 14)
        XCTAssertEqual(shotOnly.lastDamageCause, .creatureProjectile)
    }

    func testPlayerShotDamagesTheFirstCreature() throws {
        var cells: [CellPosition: Material] = [:]
        for x in 0...95 {
            for y in 0...10 {
                cells[CellPosition(x: x, y: y)] = .solid
            }
        }
        var run = try CaveRun.authored(seed: 1, width: 96, height: 40, cells: cells,
                                       playerPosition: CreatureShotScene.player)
        XCTAssertEqual(run.addCreature(kind: .crawler, at: CellPosition(x: 60, y: 11), direction: 1), 1)
        let crawler = try XCTUnwrap(run.creatures.first)
        let firebolt = try XCTUnwrap(RecipeRegistry.blueprintById["firebolt"])
        run.castSpell(blueprint: firebolt, origin: run.character.cameraCenter, toward: crawler.center)

        for _ in 0..<40 { try run.advance(horizontal: 0, jump: false) }

        XCTAssertLessThan(try XCTUnwrap(run.creatures.first { $0.id == 1 }).health, crawler.maxHealth)
    }

    func testLethalShotRecordsItsCauseOfDeath() throws {
        var run = try CreatureShotScene.make()
        run.testSetHealth(14)

        _ = try CreatureShotScene.advanceUntilHealthDrops(&run, limit: 200)

        XCTAssertEqual(run.outcome, .died)
        XCTAssertEqual(run.causeOfDeath, .creatureProjectile)
    }

    func testCreatureShotDeathSurvivesSaveAndRestore() throws {
        var run = try CaveRun(seed: DailyWorld.seed, width: 128, height: 64)
        run.damagePlayer(thousandths: 120_000, cause: .creatureProjectile)
        let codec = SaveCodec()

        let decoded = try codec.decodeRun(try codec.encodeRun(run))
        let restored = try CaveRun.restore(from: decoded)

        XCTAssertEqual(decoded.causeOfDeath, .creatureProjectile)
        XCTAssertEqual(decoded.lastDamageCause, .creatureProjectile)
        XCTAssertEqual(restored.causeOfDeath, .creatureProjectile)
        XCTAssertEqual(restored.lastDamageCause, .creatureProjectile)
    }

    func testDamageCauseCodesAreStableAndRoundTrip() throws {
        let table: [(cause: CaveRun.DamageCause?, code: UInt8)] = [
            (nil, 0), (.contact, 1), (.explosion, 2), (.fire, 3), (.lava, 4), (.acid, 5),
            (.fallDamage, 6), (.fellBelowLimit, 7), (.fallingIce, 8), (.creatureProjectile, 9), (.poison, 10)
        ]
        XCTAssertEqual(CaveRun.DamageCause.allCases.count, 10)
        XCTAssertEqual(table.compactMap(\.cause), CaveRun.DamageCause.allCases)
        for entry in table {
            let encoder = SaveCodec.Encoder()
            encoder.writeDamageCauseCode(entry.cause)
            XCTAssertEqual(encoder.bytes, [entry.code], "\(String(describing: entry.cause))")
        }

        let codec = SaveCodec()
        let base = try CaveRun(seed: DailyWorld.seed, width: 128, height: 64)
        for cause in CaveRun.DamageCause.allCases {
            var run = base
            run.damagePlayer(thousandths: 30_000, cause: cause)
            XCTAssertEqual(try codec.decodeRun(try codec.encodeRun(run)).lastDamageCause, cause)
        }

        let names = CaveRun.DamageCause.allCases.map(\.displayName)
        XCTAssertFalse(names.contains(""))
        XCTAssertEqual(Set(names).count, names.count)
    }

    func testCreatureShotReplaysIdentically() throws {
        let shot = try measureShot()
        var first = try singleShotScene(firedAt: shot.fired)
        var second = try singleShotScene(firedAt: shot.fired)

        while first.currentTick < shot.hit + 60 {
            try first.advance(horizontal: 0, jump: false)
            try second.advance(horizontal: 0, jump: false)
            XCTAssertEqual(first.health, second.health, "tick \(first.currentTick)")
            XCTAssertEqual(first.lastDamageCause, second.lastDamageCause, "tick \(first.currentTick)")
            XCTAssertEqual(first.sessionDigest, second.sessionDigest, "tick \(first.currentTick)")
        }
        XCTAssertEqual(first.lastDamageCause, .creatureProjectile)
    }

    private func path(_ cells: [CellPosition], owner: ProjectileOwner, damageBonus: Int = 0,
                      projectileId: UInt64 = 1) -> ShotPath {
        (projectileId: projectileId, cells: cells, damageType: .physical, damageBonus: damageBonus, owner: owner)
    }

    /// A copy of `scene` after one creature pass over the injected damage.
    private func resolve(_ paths: [ShotPath], explosions: [ExplosionDamageEvent] = [],
                         in scene: CaveRun) -> CaveRun {
        var run = scene
        let body = run.character.bodyRect
        run.mutateSimulation { $0.ownerBody = body }
        run.testInjectDamage(projectilePaths: paths, explosions: explosions)
        run.advanceCreatures()
        return run
    }

    private func friendlyFireCopy(of blueprint: ProjectileBlueprint) -> ProjectileBlueprint {
        ProjectileBlueprint(
            id: blueprint.id,
            name: blueprint.name,
            primaryMaterial: blueprint.primaryMaterial,
            secondaryMaterial: blueprint.secondaryMaterial,
            maxRange: blueprint.maxRange,
            budgetPerTick: blueprint.budgetPerTick,
            cooldownTicks: blueprint.cooldownTicks,
            manaCost: blueprint.manaCost,
            flags: blueprint.flags.union(.friendlyFire),
            footprint: blueprint.footprint,
            gravityFactor: blueprint.gravityFactor,
            speed: blueprint.speed,
            explosionRadius: blueprint.explosionRadius,
            explosionPower: blueprint.explosionPower,
            damageType: blueprint.damageType,
            damageBonus: blueprint.damageBonus,
            recoil: blueprint.recoil
        )
    }
}
