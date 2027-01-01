/// The hexmage: a creature that casts its own wand at the player, telegraphs,
/// keeps its distance and cannot be saved while it lives.
@testable import SimulationCore
import WorldTestSupport
import XCTest

final class CasterTests: XCTestCase {

    private static let home = CellPosition(x: 36, y: 11)
    /// The player whose center is 24 cells right of a hexmage at `home`.
    private static let farPlayer = CellPosition(x: 62 - FixtureCharacter.width / 2, y: 11)
    /// The player whose center is 8 cells right of a hexmage at `home`.
    private static let nearPlayer = CellPosition(x: 46 - FixtureCharacter.width / 2, y: 11)
    private static let wall = Set((11...30).map { CellPosition(x: 50, y: $0) })

    /// A hexmage advanced on its own over a solid floor, so a test can change
    /// the terrain between ticks.
    private struct Stage {
        var creature = Creature(id: 1, kind: .hexmage, position: CasterTests.home, direction: 1)
        var player = CasterTests.farPlayer
        var walls: Set<CellPosition> = []
        var floor: (CellPosition) -> Material = { _ in .solid }

        var distance: Int {
            let center = creature.center
            return max(abs(player.x + FixtureCharacter.width / 2 - center.x),
                       abs(player.y + FixtureCharacter.height / 2 - center.y))
        }

        mutating func tick() -> Creature.TickResult {
            let body = BodyShape.box(FixtureCharacter(position: player).bodyRect)
            return creature.advance(bounds: 0...95, materialAt: { cell in
                if cell.y <= 10 { return floor(cell) }
                return walls.contains(cell) ? .solid : .empty
            }, characterPosition: player, characterBody: body)
        }

        /// The number of bolts released over `ticks` ticks.
        mutating func bolts(over ticks: Int) -> Int {
            (0..<ticks).reduce(0) { total, _ in total + tick().projectileSpawns.count }
        }

        /// Ticks until the next bolt and returns how many ticks showed a wind-up
        /// before it, or nil if no bolt came within `limit` ticks.
        mutating func windUpTicksBeforeNextBolt(limit: Int) -> Int? {
            var windUps = 0
            for _ in 0..<limit {
                if !tick().projectileSpawns.isEmpty { return windUps }
                if creature.state == .windingUp { windUps += 1 }
            }
            return nil
        }
    }

    private func scene(seed: UInt64 = 1, player: CellPosition = CasterTests.farPlayer) throws -> CaveRun {
        var cells: [CellPosition: Material] = [:]
        for x in 0...95 {
            for y in 0...10 {
                cells[CellPosition(x: x, y: y)] = .solid
            }
        }
        var run = try CaveRun.authored(seed: seed, width: 96, height: 40, cells: cells, playerPosition: player)
        XCTAssertEqual(run.addCreature(kind: .hexmage, at: Self.home, direction: 1), 1)
        return run
    }

    private func centerDistance(in run: CaveRun) throws -> Int {
        let center = try XCTUnwrap(run.creatures.first).center
        return max(abs(run.character.cameraCenter.x - center.x), abs(run.character.cameraCenter.y - center.y))
    }

    // MARK: - Catalog

    func testCatalogPinsHexmageWand() throws {
        let hexmage = species(for: .hexmage)

        XCTAssertEqual(hexmage.id, "hexmage")
        XCTAssertEqual([hexmage.width, hexmage.height, hexmage.maxHealth, hexmage.moveInterval], [4, 6, 6, 6])
        XCTAssertEqual([hexmage.detectionRadius, hexmage.loseInterestRadius, hexmage.windUpTicks], [40, 60, 8])
        XCTAssertEqual([hexmage.biteHitPoints, hexmage.bitePauseTicks, hexmage.shotHitPoints], [0, 0, 7])
        XCTAssertEqual(hexmage.attackMode, .caster)
        XCTAssertEqual(hexmage.movementMode, .ground)
        XCTAssertEqual(hexmage.faction, .cavern)
        XCTAssertEqual(hexmage.attackCooldown, 0)
        XCTAssertEqual(hexmage.preferredMinimumDistance, 16)
        XCTAssertNil(hexmage.projectileBlueprintId)
        XCTAssertEqual(hexmage.spawnTags, [])
        XCTAssertFalse(Creature.followsPaths(.hexmage))
        XCTAssertEqual(hexmage.wandConfig, CreatureSpecies.WandConfig(
            slotBlueprintIds: ["firebolt", "firebolt", "firebolt", "firebolt"], manaMax: 100,
            manaRegenPerTick: 1, castDelayTicks: 0, rechargeTimeTicks: 0, spreadDegrees: 0))
        for blueprintId in try XCTUnwrap(hexmage.wandConfig).slotBlueprintIds {
            let blueprint = try XCTUnwrap(RecipeRegistry.blueprintById[blueprintId])
            XCTAssertFalse(blueprint.flags.contains(.isModifier))
            XCTAssertEqual(blueprint.damageBonus, 0)
        }
    }

    // MARK: - Casting

    func testFirstBoltWithinSixtyTicksAimsAtPlayerCenter() throws {
        var stage = Stage()
        var windUps = 0
        var firstBolt: (tick: Int, spawn: Creature.ProjectileSpawn)?
        for tick in 1...60 {
            if let spawn = stage.tick().projectileSpawns.first {
                firstBolt = (tick, spawn)
                break
            }
            if stage.creature.state == .windingUp { windUps += 1 }
        }

        let bolt = try XCTUnwrap(firstBolt)
        XCTAssertEqual(bolt.tick, 9)
        XCTAssertGreaterThanOrEqual(windUps, 3)
        XCTAssertEqual(bolt.spawn, Creature.ProjectileSpawn(
            blueprintId: "firebolt", origin: stage.creature.center,
            target: CellPosition(x: 62, y: 11 + FixtureCharacter.height / 2), owner: .creature(id: 1, kind: .hexmage)))
    }

    func testVolleyLowersPlayerHealth() throws {
        var run = try scene()
        let startHealth = run.health

        for _ in 0..<120 where run.health == startHealth {
            try run.advance(horizontal: 0, jump: false)
        }

        XCTAssertEqual(startHealth - run.health, 7)
        XCTAssertEqual(run.lastDamageCause, .creatureProjectile)
    }

    func testShotCountOverThreeHundredTicks() throws {
        var run = try scene()
        var seen: Set<UInt64> = []
        var fired: [Int] = []
        for tick in 1...300 {
            run.testSetHealth(100)
            try run.advance(horizontal: 0, jump: false)
            XCTAssertEqual(run.outcome, .playing)
            for projectile in run.simulation.snapshot.projectiles where seen.insert(projectile.id).inserted {
                fired.append(tick)
            }
        }

        XCTAssertEqual(fired.count, 32)
        let volleyStarts = stride(from: 0, to: fired.count, by: 4).map { fired[$0] }
        XCTAssertEqual(volleyStarts, Array(stride(from: 9, through: 275, by: 38)))
    }

    // MARK: - Gating

    func testNoShotWithoutLineOfSight() {
        var stage = Stage()
        stage.walls = Self.wall

        XCTAssertNil(stage.windUpTicksBeforeNextBolt(limit: 100))
        XCTAssertNotEqual(stage.creature.state, .windingUp)
        XCTAssertEqual(stage.creature.wandController?.manaPool.current, 100)
    }

    func testNoShotOutOfRange() {
        var stage = Stage()
        stage.creature.position = CellPosition(x: 2, y: 11)
        stage.player = CellPosition(x: 88, y: 11)

        XCTAssertEqual(stage.bolts(over: 100), 0)
        XCTAssertGreaterThan(stage.distance, species(for: .hexmage).detectionRadius)
    }

    func testNoShotWhileFrozen() {
        var stage = Stage()
        stage.creature.statuses.apply(StatusEffect(status: .frozen, remainingTicks: 500,
                                                   source: .projectile, potency: 0))

        XCTAssertEqual(stage.bolts(over: 100), 0)
        XCTAssertNotEqual(stage.creature.state, .windingUp)
    }

    func testStunnedCasterStillCastsAndDoesNotMove() {
        var stage = Stage()
        stage.player = Self.nearPlayer
        stage.creature.statuses.apply(StatusEffect(status: .stunned, remainingTicks: 500,
                                                   source: .explosion, potency: 0))

        XCTAssertEqual(stage.bolts(over: 100), 12)
        XCTAssertEqual(stage.creature.position, Self.home)
        XCTAssertLessThan(stage.distance, species(for: .hexmage).preferredMinimumDistance)
    }

    func testNoShotWhileDead() {
        var stage = Stage()
        XCTAssertEqual(stage.bolts(over: 9), 1)

        stage.creature.remove()

        XCTAssertEqual(stage.bolts(over: 100), 0)
    }

    func testInterruptedVolleyDoesNotResume() throws {
        for freezes in [false, true] {
            var stage = Stage()
            XCTAssertEqual(stage.bolts(over: 10), 2)

            if freezes {
                stage.creature.statuses.apply(StatusEffect(status: .frozen, remainingTicks: 40,
                                                           source: .projectile, potency: 0))
            } else {
                stage.walls = Self.wall
            }
            XCTAssertEqual(stage.bolts(over: 39), 0, "freezes: \(freezes)")

            stage.walls = []
            let windUps = try XCTUnwrap(stage.windUpTicksBeforeNextBolt(limit: 60), "freezes: \(freezes)")
            XCTAssertGreaterThanOrEqual(windUps, species(for: .hexmage).windUpTicks - 1, "freezes: \(freezes)")
        }
    }

    func testManaRegeneratesWhileIdleAndNoTelegraphWithoutMana() throws {
        var hidden = Stage()
        drainMana(&hidden.creature)
        hidden.walls = Self.wall
        for tick in 1...5 {
            _ = hidden.tick()
            XCTAssertEqual(hidden.creature.wandController?.manaPool.current, UInt8(tick))
        }

        var seen = Stage()
        drainMana(&seen.creature)
        for tick in 1...9 {
            _ = seen.tick()
            XCTAssertNotEqual(seen.creature.state, .windingUp, "tick \(tick)")
        }
        _ = seen.tick()
        XCTAssertEqual(seen.creature.state, .windingUp)
    }

    private func drainMana(_ creature: inout Creature) {
        guard let state = creature.wandController?.saveRuntimeState() else {
            return XCTFail("the hexmage has no wand")
        }
        creature.wandController?.restoreRuntimeState(changed(state, manaCurrent: 0))
    }

    private func changed(_ state: WandController.WandRuntimeState, manaCurrent: UInt8? = nil,
                         cooldowns: [UInt16]? = nil,
                         castState: WandController.CastState? = nil) -> WandController.WandRuntimeState {
        WandController.WandRuntimeState(
            manaCurrent: manaCurrent ?? state.manaCurrent, cooldowns: cooldowns ?? state.cooldowns,
            castState: castState ?? state.castState, nextSlotIndex: state.nextSlotIndex,
            rngState: state.rngState, modifierQueue: state.modifierQueue,
            pendingAimOffsets: state.pendingAimOffsets)
    }

    // MARK: - Keeping distance

    func testClosesInFromBeyondDetectionRadiusAndFiresOnlyWithinIt() {
        var stage = Stage()
        let detectionRadius = species(for: .hexmage).detectionRadius
        // Noticed within the detection radius first; a chase then holds out to 60.
        _ = stage.tick()
        XCTAssertEqual(stage.creature.state, .windingUp)
        stage.player = CellPosition(x: 88 - FixtureCharacter.width / 2, y: 11)
        XCTAssertEqual(stage.distance, 50)

        var firstBoltDistance: Int?
        for tick in 1...200 where firstBoltDistance == nil {
            let bolted = !stage.tick().projectileSpawns.isEmpty
            if stage.distance > detectionRadius {
                XCTAssertFalse(bolted, "tick \(tick)")
                XCTAssertEqual(stage.creature.state, .chase, "tick \(tick)")
            }
            if bolted { firstBoltDistance = stage.distance }
        }

        XCTAssertEqual(firstBoltDistance, detectionRadius)
        XCTAssertEqual(stage.creature.position, CellPosition(x: Self.home.x + 10, y: Self.home.y))
    }

    func testStepsTowardPlayerHiddenBehindWall() {
        var stage = Stage()
        stage.walls = Self.wall
        XCTAssertGreaterThan(stage.distance, species(for: .hexmage).preferredMinimumDistance)

        XCTAssertEqual(stage.bolts(over: 100), 0)

        XCTAssertEqual(stage.creature.position, CellPosition(x: Self.home.x + 8, y: Self.home.y))
        XCTAssertEqual(stage.distance, species(for: .hexmage).preferredMinimumDistance)
    }

    func testBacksAwayOnOpenGround() throws {
        var run = try scene(player: Self.nearPlayer)
        XCTAssertEqual(try centerDistance(in: run), 8)

        for _ in 0..<120 {
            run.testSetHealth(100)
            try run.advance(horizontal: 0, jump: false)
        }

        XCTAssertGreaterThanOrEqual(try centerDistance(in: run), 16)
    }

    func testRetreatStopsAtLavaAndLedge() {
        for hazard in [Material.lava, Material.empty] {
            var stage = Stage()
            stage.player = Self.nearPlayer
            stage.floor = { $0.x <= 31 ? hazard : .solid }

            for _ in 0..<200 {
                _ = stage.tick()
                XCTAssertTrue(stage.creature.alive, "\(hazard)")
                XCTAssertEqual(stage.creature.position.y, 11, "\(hazard)")
                if hazard == .lava {
                    XCTAssertGreaterThanOrEqual(stage.creature.position.x, 32)
                } else {
                    XCTAssertGreaterThan(stage.creature.position.x + stage.creature.width, 32)
                }
            }

            XCTAssertLessThan(stage.creature.position.x, Self.home.x, "\(hazard)")
        }
    }

    func testRetreatsFromBodyContact() {
        var stage = Stage()
        stage.player = CellPosition(x: 37, y: 11)
        XCTAssertTrue(stage.tick().contact)

        for _ in 0..<200 {
            _ = stage.tick()
        }

        XCTAssertGreaterThanOrEqual(stage.distance, 16)
    }

    // MARK: - Determinism

    func testSameSeedSameDigest() throws {
        var first = try scene(seed: 7)
        var second = try scene(seed: 7)

        for tick in 1...300 {
            first.testSetHealth(100)
            second.testSetHealth(100)
            try first.advance(horizontal: 0, jump: false)
            try second.advance(horizontal: 0, jump: false)
            XCTAssertEqual(first.outcome, .playing, "tick \(tick)")
            XCTAssertEqual(second.outcome, .playing, "tick \(tick)")
            XCTAssertEqual(first.sessionDigest, second.sessionDigest, "tick \(tick)")
        }
    }

    func testDigestCoversWandState() throws {
        let untouched = try scene()
        let state = try XCTUnwrap(untouched.creatures.first?.wandController).saveRuntimeState()
        let mutations = [
            changed(state, manaCurrent: state.manaCurrent - 1),
            changed(state, cooldowns: [0, 1, 0, 0]),
            changed(state, castState: .recharging(remaining: 1)),
        ]

        for mutation in mutations {
            var run = try scene()
            XCTAssertEqual(run.sessionDigest, untouched.sessionDigest)
            run.testMutateCreature(at: 0) { $0.wandController?.restoreRuntimeState(mutation) }
            XCTAssertNotEqual(run.sessionDigest, untouched.sessionDigest, "\(mutation)")
        }
    }

    // MARK: - Saves

    private func levelRun(with kind: Creature.Kind) throws -> (run: CaveRun, id: UInt64) {
        var run = try CaveRun(seed: DailyWorld.seed, width: 512, height: 256, level: 1)
        let position = CellPosition(x: run.character.position.x + 10, y: run.character.position.y)
        let id = try XCTUnwrap(run.addCreature(kind: kind, at: position, direction: 1))
        return (run, id)
    }

    private func saveState(of run: CaveRun) throws -> RunSaveState {
        let wandRuntimes = run.wands.indices.map { index in
            WandController(wand: run.wands[index], manaPool: ManaPool(), seed: run.seed,
                           wandIndex: index).saveRuntimeState()
        }
        // Outside XCTUnwrap, which would record a thrown refusal as a failure.
        let state = try run.makeSaveState(wandRuntime: wandRuntimes)
        return try XCTUnwrap(state)
    }

    private func assertRefusesCreatureWand<T>(_ expression: @autoclosure () throws -> T,
                                              file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertThrowsError(try expression(), file: file, line: line) { error in
            XCTAssertEqual(error as? SaveError, .invalidGameplayField(.creatureWand), file: file, line: line)
        }
    }

    func testSaveRefusesLivingHexmage() throws {
        let run = try levelRun(with: .hexmage).run

        assertRefusesCreatureWand(try saveState(of: run))
        assertRefusesCreatureWand(try SaveCodec().encodeRun(run))
    }

    @available(*, deprecated)
    func testDeprecatedSavePathsRefuseLivingHexmage() throws {
        let run = try levelRun(with: .hexmage).run

        assertRefusesCreatureWand(try run.makeSaveState())
        assertRefusesCreatureWand(try run.encodedCaveRun())
    }

    func testDeadHexmageSavesAndRestores() throws {
        var (run, id) = try levelRun(with: .hexmage)
        run.killCreature(id: id)

        let restored = try CaveRun.restore(from: saveState(of: run))

        XCTAssertEqual(restored.sessionDigest, run.sessionDigest)
    }

    func testRestoreRefusesLivingHexmage() throws {
        let (run, id) = try levelRun(with: .crawler)
        let state = try saveState(of: run)

        assertRefusesCreatureWand(try CaveRun.restore(from: turning(state, creature: id, into: .hexmage)))
    }

    /// `state` with the record of creature `id` changed to `kind`.
    private func turning(_ state: RunSaveState, creature id: UInt64, into kind: Creature.Kind) -> RunSaveState {
        let creatures = state.creatures.map { record in
            record.id != id ? record : CreatureSaveState(
                id: record.id, kind: kind, position: record.position, state: record.state,
                direction: record.direction, health: record.health, phase: record.phase,
                stateTicks: record.stateTicks, damageCooldown: record.damageCooldown, armor: record.armor,
                statuses: record.statuses, lastDamageSource: record.lastDamageSource,
                hitFlashTicksRemaining: record.hitFlashTicksRemaining, diedThisTick: record.diedThisTick,
                movementPhase: record.movementPhase,
                attackCooldownRemaining: record.attackCooldownRemaining, bitePauseRemaining: 0,
                windUpRemaining: record.windUpRemaining, windUpTarget: record.windUpTarget,
                chargeDirection: record.chargeDirection, segmentedBody: record.segmentedBody,
                velocityX: record.velocityX, velocityY: record.velocityY, packId: record.packId,
                provoked: record.provoked, lockedTargetId: record.lockedTargetId)
        }
        return RunSaveState(
            seed: state.seed, tick: state.tick, randomState: state.randomState,
            storedDigest: state.storedDigest, chunks: state.chunks, commands: state.commands,
            chunkFlows: state.chunkFlows, characterPosition: state.characterPosition,
            characterGrounded: state.characterGrounded,
            characterVerticalVelocity: state.characterVerticalVelocity,
            characterVerticalRemainder: state.characterVerticalRemainder,
            characterLastLandingImpactVelocity: state.characterLastLandingImpactVelocity,
            characterFallStartY: state.characterFallStartY, healthThousandths: state.healthThousandths,
            runGold: state.runGold, runKills: state.runKills, level: state.level,
            biomeName: state.biomeName, outcome: state.outcome, causeOfDeath: state.causeOfDeath,
            lastDamageCause: state.lastDamageCause, playerStatuses: state.playerStatuses,
            runStartTick: state.runStartTick, fallLimit: state.fallLimit,
            nextCreatureId: state.nextCreatureId, maxGlobalExcavations: state.maxGlobalExcavations,
            globalExcavatedCells: state.globalExcavatedCells, wormExcavations: state.wormExcavations,
            activePerks: state.activePerks, flaskCapacity: state.flaskCapacity,
            flaskContents: state.flaskContents, wands: state.wands, wandRuntimes: state.wandRuntimes,
            worldWidth: state.worldWidth, worldHeight: state.worldHeight, worldSpawn: state.worldSpawn,
            worldExtentsMinX: state.worldExtentsMinX, worldExtentsMinY: state.worldExtentsMinY,
            worldExtentsMaxX: state.worldExtentsMaxX, worldExtentsMaxY: state.worldExtentsMaxY,
            creatures: creatures, biomeHazards: state.biomeHazards, nextHazardId: state.nextHazardId,
            modifiers: state.modifiers, pickups: state.pickups, nextPickupId: state.nextPickupId,
            sanctuary: state.sanctuary)
    }

    // MARK: - Spawning

    func testNoRosterOrSpawnPlanNamesHexmage() {
        for level in 1...CaveBiomeRoster.allSpecsCount {
            let roster = CaveBiomeRoster.config(forLevel: level, height: 256).creatureRoster
            XCTAssertFalse(roster.isEmpty, "level \(level)")
            XCTAssertFalse(roster.contains { $0.kind == .hexmage }, "level \(level)")
        }
    }
}
