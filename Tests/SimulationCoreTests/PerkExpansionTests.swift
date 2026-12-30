@testable import SimulationCore
import WorldTestSupport
import XCTest

/// Melee immunity, spell efficiency, quick hands, levitation master, blood
/// money and glass cannon, each against a run without it.
final class PerkExpansionTests: XCTestCase {

    private let codec = SaveCodec()
    private let player = CellPosition(x: 40, y: 11)
    private let addedPerks: [PerkType] = [.meleeImmunity, .spellEfficiency, .quickHands,
                                          .levitationMaster, .bloodMoney, .glassCannon]

    // MARK: - Helpers

    /// A flat floor with the player standing on it and nothing else.
    private func flatRun(perks: [PerkType] = [], height: Int = 40,
                         extraCells: [CellPosition: Material] = [:],
                         playerStart: CellPosition? = nil) throws -> CaveRun {
        var cells = extraCells
        for x in 0...95 {
            for y in 0...10 {
                cells[CellPosition(x: x, y: y)] = .solid
            }
        }
        var run = try CaveRun.authored(seed: 1, width: 96, height: height,
                                       cells: cells, playerPosition: playerStart ?? player)
        select(perks, in: &run)
        return run
    }

    private func generatedRun(perks: [PerkType], modifiers: RunModifiers = .none) throws -> CaveRun {
        var run = try CaveRun(seed: DailyWorld.seed, width: 128, height: 64, modifiers: modifiers)
        select(perks, in: &run)
        return run
    }

    private func select(_ perks: [PerkType], in run: inout CaveRun) {
        for perk in perks {
            XCTAssertTrue(run.selectPerk(perk), perk.description)
        }
    }

    private func controller(_ ids: [String], perkValues: WandPerkValues,
                            startingMana: UInt8 = 100, rechargeTicks: Int = 0) -> WandController {
        let wand = Wand(slots: ids.map { Spell(blueprint: RecipeRegistry.blueprintById[$0]!) },
                        capacity: ids.count,
                        castDelayTicks: 0, rechargeTimeTicks: rechargeTicks,
                        manaMax: 255, manaRegenPerTick: 0, spreadDegrees: 0)
        var controller = WandController(wand: wand,
                                        manaPool: ManaPool(maximum: 255, regenerationPerTick: 0,
                                                           startingMana: startingMana),
                                        seed: 1, wandIndex: 0)
        controller.perkValues = perkValues
        return controller
    }

    /// Starts a sequence and ticks until the wand is idle again.
    private func runSequence(_ controller: inout WandController) -> [WandController.PendingCast] {
        XCTAssertEqual(controller.tryStartCast(), .started)
        var casts: [WandController.PendingCast] = []
        for _ in 0..<40 {
            casts.append(contentsOf: controller.tick())
            if controller.isIdle { break }
        }
        XCTAssertTrue(controller.isIdle, "sequence ends")
        return casts
    }

    /// Advances to the sanctuary, or past it under `.noSanctuary`.
    private func completeLevel(_ run: inout CaveRun) throws -> CaveRun {
        run.levelComplete = true
        return try XCTUnwrap(run.nextLevel(unlockedSpellIds: []))
    }

    private func restored(_ run: CaveRun) throws -> CaveRun {
        try CaveRun.restore(from: try codec.decodeRun(try codec.encodeRun(run)))
    }

    // MARK: - Catalog

    func testEveryPerkResolvesThroughTheFactory() {
        XCTAssertEqual(PerkType.allCases.count, 13)
        XCTAssertEqual(Array(PerkType.allCases.suffix(6)), addedPerks)
        for type in PerkType.allCases {
            let effect = PerkEffectFactory.make(for: type)
            XCTAssertEqual(Swift.type(of: effect).perkType, type)
        }
    }

    func testEveryOfferablePerkAppearsInASeedSweep() {
        var seen: Set<PerkType> = []
        for seed in 0..<500 as Range<UInt64> {
            for level in 1...3 {
                let offers = PerkGenerator.generate(seed: seed, level: level,
                                                    unlockedPerkPool: PerkType.allCases)
                XCTAssertEqual(offers, PerkGenerator.generate(seed: seed, level: level,
                                                              unlockedPerkPool: PerkType.allCases))
                let types = offers.map(\.type)
                XCTAssertEqual(Set(types).count, types.count, "seed \(seed) level \(level)")
                seen.formUnion(types)
            }
        }
        XCTAssertEqual(seen, Set(PerkType.allCases).subtracting([.craftAnywhere]))
    }

    // MARK: - Melee immunity

    func testMeleeImmunityStopsBiteDamageButNotTheBite() throws {
        var control = try flatRun()
        var immune = try flatRun(perks: [.meleeImmunity])
        let start = CellPosition(x: 46, y: 11)
        XCTAssertNotNil(control.addCreature(kind: .crawler, at: start, direction: -1))
        XCTAssertNotNil(immune.addCreature(kind: .crawler, at: start, direction: -1))

        var immuneWasBitten = false
        for _ in 0..<100 {
            try control.advance(horizontal: 0, jump: false)
            try immune.advance(horizontal: 0, jump: false)
            if immune.creatures.contains(where: { $0.bitePauseRemaining > 0 }) {
                immuneWasBitten = true
            }
        }

        XCTAssertLessThan(control.health, 100)
        XCTAssertTrue(immuneWasBitten)
        XCTAssertEqual(immune.health, 100)
        XCTAssertNil(immune.lastDamageCause)
    }

    // MARK: - Spell efficiency and quick hands

    func testPerkValuesRoundTheDiscountDown() {
        let both = WandPerkValues(spellEfficiency: true, quickHands: true)
        XCTAssertEqual([10, 1, 0, 20].map { both.manaCost($0) }, [8, 1, 0, 15])
        XCTAssertEqual([20, 1, 0].map { both.rechargeTicks($0) }, [15, 1, 0])
        XCTAssertEqual(WandPerkValues.none.manaCost(10), 10)
        XCTAssertEqual(WandPerkValues.none.rechargeTicks(20), 20)
    }

    func testPerkValuesInitMapsEveryPerk() {
        XCTAssertEqual(WandPerkValues(activePerks: []), .none)
        for perk in PerkType.allCases {
            let values = WandPerkValues(activePerks: [perk])
            XCTAssertEqual(values.manaCost(15), perk == .spellEfficiency ? 12 : 15, "\(perk)")
            XCTAssertEqual(values.rechargeTicks(20), perk == .quickHands ? 15 : 20, "\(perk)")
        }
        let all = WandPerkValues(activePerks: Set(PerkType.allCases))
        XCTAssertEqual(all, WandPerkValues(spellEfficiency: true, quickHands: true))
        XCTAssertEqual(all.manaCost(15), 12)
        XCTAssertEqual(all.rechargeTicks(20), 15)
    }

    func testRunReportsItsWandPerkValues() throws {
        XCTAssertEqual(try flatRun().wandPerkValues, .none)
        XCTAssertEqual(try flatRun(perks: [.spellEfficiency]).wandPerkValues,
                       WandPerkValues(spellEfficiency: true, quickHands: false))
        XCTAssertEqual(try flatRun(perks: [.quickHands]).wandPerkValues,
                       WandPerkValues(spellEfficiency: false, quickHands: true))
    }

    func testSpellEfficiencyChecksSpendsAndReportsTheReducedCost() throws {
        let values = try flatRun(perks: [.spellEfficiency]).wandPerkValues

        var exact = controller(["firebolt"], perkValues: values, startingMana: 8)
        XCTAssertEqual(exact.tryStartCast(), .started)
        XCTAssertEqual(exact.tick().count, 1)
        XCTAssertEqual(exact.manaPool.current, 0)
        XCTAssertEqual(exact.drainCastEvents().map(\.manaCost), [8])

        var short = controller(["firebolt"], perkValues: values, startingMana: 7)
        XCTAssertEqual(short.tryStartCast(), .insufficientMana(required: 8, available: 7))

        var control = controller(["firebolt"], perkValues: .none, startingMana: 8)
        XCTAssertEqual(control.tryStartCast(), .insufficientMana(required: 10, available: 8))
    }

    func testSpellEfficiencyReducesThePayloadCost() throws {
        let values = try flatRun(perks: [.spellEfficiency]).wandPerkValues
        let slots = ["trigger", "firebolt", "ice_shard"]

        var reduced = controller(slots, perkValues: values)
        var control = controller(slots, perkValues: .none)
        _ = runSequence(&reduced)
        _ = runSequence(&control)
        XCTAssertEqual(reduced.manaPool.current, 84)
        XCTAssertEqual(control.manaPool.current, 80)

        var tight = controller(slots, perkValues: values, startingMana: 16)
        XCTAssertEqual(runSequence(&tight).map(\.blueprint.payloadBlueprintId), ["ice_shard"])
        XCTAssertEqual(tight.manaPool.current, 0)

        var tightControl = controller(slots, perkValues: .none, startingMana: 16)
        XCTAssertEqual(runSequence(&tightControl).map(\.blueprint.payloadBlueprintId), [nil])
        XCTAssertEqual(tightControl.manaPool.current, 6)
    }

    func testQuickHandsShortensTheRecharge() throws {
        let values = try flatRun(perks: [.quickHands]).wandPerkValues

        func rechargeAfterCast(_ values: WandPerkValues) -> (state: WandController.CastState, ticks: Int) {
            var wand = controller(["firebolt"], perkValues: values, rechargeTicks: 20)
            XCTAssertEqual(wand.tryStartCast(), .started)
            XCTAssertEqual(wand.tick().count, 1)
            let state = wand.castState
            var ticks = 0
            while !wand.isIdle && ticks < 40 {
                _ = wand.tick()
                ticks += 1
            }
            return (state, ticks)
        }

        let quick = rechargeAfterCast(values)
        let control = rechargeAfterCast(.none)
        XCTAssertEqual(quick.state, .recharging(remaining: 15))
        XCTAssertEqual(control.state, .recharging(remaining: 20))
        XCTAssertEqual(control.ticks - quick.ticks, 5)
    }

    // MARK: - Levitation

    func testGroundedRechargeFillsThePerkCapacity() throws {
        let cases: [(perks: [PerkType], capacity: Int)] = [
            ([], 180),
            ([.extraLevitation], 270),
            ([.levitationMaster], 270),
            ([.extraLevitation, .levitationMaster], 405),
        ]
        for (perks, capacity) in cases {
            var run = try flatRun(perks: perks)
            for _ in 0..<600 {
                try run.advance(horizontal: 0, jump: false)
            }
            XCTAssertEqual(run.character.effectiveMaxLevitationEnergy, capacity, "\(perks)")
            XCTAssertEqual(run.character.levitationEnergy, capacity, "\(perks)")
        }
    }

    func testRevertingALevitationPerkClampsTheEnergy() throws {
        var run = try flatRun(perks: [.extraLevitation, .levitationMaster])
        run.character.levitationEnergy = 405

        PerkEffectFactory.make(for: .levitationMaster).revert(from: &run)
        XCTAssertEqual(run.character.levitationEnergy, 270)
        PerkEffectFactory.make(for: .extraLevitation).revert(from: &run)
        XCTAssertEqual(run.character.levitationEnergy, 180)
    }

    func testReapplyDoesNotDrainOrRefillLevitation() throws {
        var run = try flatRun(perks: [.extraLevitation, .levitationMaster])
        for energy in [405, 100] {
            run.character.levitationEnergy = energy
            for _ in 0..<3 {
                run.reapplyActivePerks()
            }
            XCTAssertEqual(run.character.levitationEnergy, energy)
        }
    }

    func testEveryLevelTransitionAndRestoreStartsWithFullLevitation() throws {
        let cases: [(perks: [PerkType], capacity: Int)] = [
            ([], 180),
            ([.levitationMaster], 270),
            ([.extraLevitation, .levitationMaster], 405),
        ]
        for (perks, capacity) in cases {
            var run = try generatedRun(perks: perks)
            run.character.levitationEnergy = 100
            var sanctuary = try completeLevel(&run)
            XCTAssertEqual(sanctuary.character.levitationEnergy, capacity, "sanctuary \(perks)")

            sanctuary.character.levitationEnergy = 100
            var next = try XCTUnwrap(sanctuary.exitSanctuary())
            XCTAssertEqual(next.character.levitationEnergy, capacity, "exit \(perks)")

            next.character.levitationEnergy = 100
            XCTAssertEqual(try restored(next).character.levitationEnergy, capacity, "restore \(perks)")

            var direct = try generatedRun(perks: perks, modifiers: .noSanctuary)
            direct.character.levitationEnergy = 100
            XCTAssertEqual(try completeLevel(&direct).character.levitationEnergy, capacity,
                           "no sanctuary \(perks)")
        }
    }

    // MARK: - Blood money

    func testBloodMoneyPaysHalfAgainForPickupsOnly() throws {
        let gold: [CellPosition: Material] = [CellPosition(x: 39, y: 11): .gold]
        var control = try flatRun(extraCells: gold)
        var paid = try flatRun(perks: [.bloodMoney], extraCells: gold)

        try control.advance(horizontal: 0, jump: false)
        try paid.advance(horizontal: 0, jump: false)
        XCTAssertEqual(control.runGold, 1)
        XCTAssertEqual(paid.runGold, 1, "mined gold is not scaled")

        control.testAppendPickup(.gold(amount: 5), at: player)
        paid.testAppendPickup(.gold(amount: 5), at: player)
        control.advancePickups()
        paid.advancePickups()
        XCTAssertEqual(control.runGold, 6)
        XCTAssertEqual(paid.runGold, 9)
    }

    func testBloodMoneyPayoutKeepsZeroAndSaturates() throws {
        var run = try flatRun(perks: [.bloodMoney])
        run.testAppendPickup(.gold(amount: 0), at: player)
        run.advancePickups()
        XCTAssertEqual(run.runGold, 0)

        run.testAppendPickup(.gold(amount: .max), at: player)
        run.advancePickups()
        XCTAssertEqual(run.runGold, .max)
    }

    func testBloodMoneyAndMaxHealthCombineInEitherOrder() throws {
        for perks: [PerkType] in [[.bloodMoney, .maxHealth], [.maxHealth, .bloodMoney]] {
            var run = try flatRun(perks: perks)
            XCTAssertEqual(run.perkMaxHealthBonus, 0, "\(perks)")
            XCTAssertEqual(run.effectiveMaxHealth, 100, "\(perks)")
            XCTAssertEqual(run.health, 100, "\(perks)")
            run.reapplyActivePerks()
            XCTAssertEqual(run.effectiveMaxHealth, 100, "\(perks)")
            XCTAssertEqual(run.health, 100, "\(perks)")
        }
    }

    func testBloodMoneyCapsHealthAndRevertDoesNotHeal() throws {
        var run = try flatRun(perks: [.bloodMoney])
        XCTAssertEqual(run.perkMaxHealthBonus, -30)
        XCTAssertEqual(run.effectiveMaxHealth, 70)
        XCTAssertEqual(run.health, 70)

        PerkEffectFactory.make(for: .bloodMoney).revert(from: &run)
        XCTAssertEqual(run.effectiveMaxHealth, 100)
        XCTAssertEqual(run.health, 70)
    }

    func testSanctuaryHealsBloodMoneyOnlyToTheReducedMaximum() throws {
        var run = try generatedRun(perks: [.bloodMoney])
        run.testSetHealth(40)
        var sanctuary = try completeLevel(&run)
        XCTAssertEqual(sanctuary.healthThousandths, 70_000)
        let next = try XCTUnwrap(sanctuary.exitSanctuary())
        XCTAssertEqual(next.healthThousandths, 70_000)
        XCTAssertEqual(next.effectiveMaxHealth, 70)
    }

    // MARK: - Glass cannon

    func testGlassCannonRaisesPlayerDamageByHalfRoundedUp() throws {
        var control = try flatRun()
        control.damagePlayer(thousandths: 1000, cause: .fire)
        XCTAssertEqual(control.healthThousandths, 99_000)

        var run = try flatRun(perks: [.glassCannon])
        run.damagePlayer(thousandths: 0, cause: .fire)
        XCTAssertEqual(run.healthThousandths, 100_000)
        XCTAssertNil(run.lastDamageCause)

        run.damagePlayer(thousandths: 1000, cause: .fire)
        XCTAssertEqual(run.healthThousandths, 98_500)
        run.damagePlayer(thousandths: 1, cause: .fire)
        XCTAssertEqual(run.healthThousandths, 98_498)

        run.damagePlayer(thousandths: .max, cause: .fire)
        XCTAssertEqual(run.healthThousandths, 0)
        XCTAssertEqual(run.outcome, .died)
    }

    /// One tick standing in `material` at `positions`, without and with glass
    /// cannon. Asserts the body holds exactly `cells` after the simulation step
    /// and returns the health lost to contact and the same tick's status damage.
    private func contactLoss(_ material: Material, at positions: [CellPosition], walls: [CellPosition] = [],
                             cells: (lava: Int, acid: Int, fire: Int)) throws -> (control: Int, glass: Int) {
        var painted = Dictionary(uniqueKeysWithValues: positions.map { ($0, material) })
        for wall in walls {
            painted[wall] = .solid
        }
        var losses: [Int] = []
        for perks in [[PerkType](), [.glassCannon]] {
            var run = try flatRun(perks: perks, extraCells: painted)
            try run.advance(horizontal: 0, jump: false)
            let found = PlayerVitals.hazardCellCounts(origin: run.character.position) {
                run.simulation.materialForGameplay(at: $0)
            }
            XCTAssertEqual(found.lava, cells.lava)
            XCTAssertEqual(found.acid, cells.acid)
            XCTAssertEqual(found.fire, cells.fire)
            losses.append(100_000 - run.healthThousandths)
        }
        return (losses[0], losses[1])
    }

    /// Two cells on the floor inside the body, shut in so a liquid cannot leave
    /// it or throw fire. Neither x is a multiple of four, so acid corrodes nothing.
    private var pocketCells: [CellPosition] {
        [1, 2].map { CellPosition(x: player.x + $0, y: player.y) }
    }

    private var pocketWalls: [CellPosition] {
        [CellPosition(x: player.x, y: player.y), CellPosition(x: player.x + 3, y: player.y)]
            + (0...3).map { CellPosition(x: player.x + $0, y: player.y + 1) }
    }

    func testGlassCannonRaisesTwoLavaCellsFrom284To426() throws {
        let loss = try contactLoss(.lava, at: pocketCells, walls: pocketWalls,
                                   cells: (lava: 2, acid: 0, fire: 0))
        // Contact 284 and burning 83; with the perk 426 and 125.
        XCTAssertEqual(loss.control, 284 + 83)
        XCTAssertEqual(loss.glass, 426 + 125)
    }

    func testGlassCannonScalesAcidContactAndPoisonSeparately() throws {
        let loss = try contactLoss(.acid, at: pocketCells, walls: pocketWalls,
                                   cells: (lava: 0, acid: 2, fire: 0))
        XCTAssertEqual(loss.control, 472 + 50)
        XCTAssertEqual(loss.glass, 708 + 75)
    }

    func testGlassCannonScalesFireContactAndBurningSeparately() throws {
        let body = (0..<FixtureCharacter.height).flatMap { dy in
            (0..<FixtureCharacter.width).map { CellPosition(x: player.x + $0, y: player.y + dy) }
        }
        let loss = try contactLoss(.fire, at: body, cells: (lava: 0, acid: 0, fire: body.count))
        XCTAssertEqual(loss.control, 33 + 83)
        // Each amount rounds up on its own: 50 + 125, not half again of 116 (174).
        XCTAssertEqual(loss.glass, 50 + 125)
    }

    func testGlassCannonRaisesA34CellLandingFrom2000To3000() throws {
        for (perks, cost) in [([PerkType](), 2_000), ([.glassCannon], 3_000)] {
            var run = try flatRun(perks: perks, height: 64, playerStart: CellPosition(x: 40, y: 47))
            for _ in 0..<200 where !run.character.landedThisTick {
                try run.advance(horizontal: 0, jump: false)
            }
            XCTAssertEqual(run.character.lastLandingFallDistance, 34)
            XCTAssertEqual(run.healthThousandths, 100_000 - cost)
            XCTAssertEqual(run.lastDamageCause, .fallDamage)
        }
    }

    func testFellBelowLimitIgnoresGlassCannon() throws {
        let generator = CaveWorldGenerator(seed: DailyWorld.seed, width: 128, height: 64)
        let world = generator.generate()
        var simulation = Simulation(seed: 42)
        try generator.stamp(into: &simulation, tick: 1)
        try simulation.advance()
        let fallLimit = world.extents.minY - 4
        var run = CaveRun(seed: DailyWorld.seed, size: CaveWorldSize(width: 128, height: 64), world: world,
                          character: FixtureCharacter(position: CellPosition(x: world.spawn.x, y: fallLimit)),
                          outcome: .playing, simulation: simulation, fallLimit: fallLimit)
        select([.glassCannon], in: &run)

        try run.advance(horizontal: 0, jump: false)

        XCTAssertEqual(run.outcome, .died)
        XCTAssertEqual(run.causeOfDeath, .fellBelowLimit)
        XCTAssertEqual(run.healthThousandths, 100_000)
    }

    private typealias ShotPath = (projectileId: UInt64, cells: [CellPosition], damageType: DamageType,
                                  damageBonus: Int, owner: ProjectileOwner)

    private func shot(at target: Creature, owner: ProjectileOwner, damageBonus: Int = 0,
                      projectileId: UInt64 = 1) -> ShotPath {
        (projectileId: projectileId, cells: [target.bodyCells[0]], damageType: .physical,
         damageBonus: damageBonus, owner: owner)
    }

    /// Runs one creature pass over the injected damage against a lone creature
    /// and returns it with what was played.
    private func resolve(kind: Creature.Kind, perks: [PerkType], explosionPower: Int? = nil,
                         creatureFriendlyFire: Bool = false,
                         paths: (Creature) -> [ShotPath]) throws -> (before: Creature, after: Creature, played: [AudioEvent]) {
        var run = try flatRun(perks: perks)
        run.creatureFriendlyFire = creatureFriendlyFire
        XCTAssertNotNil(run.addCreature(kind: kind, at: CellPosition(x: 60, y: 11), direction: 1))
        let target = try XCTUnwrap(run.creatures.first)
        let audio = MockAudioPlayback()
        run.setAudioPlayback(audio)
        let body = Set(run.character.bodyCells)
        run.mutateSimulation { $0.ownerBodyCells = body }
        let explosion = explosionPower.map {
            ExplosionDamageEvent(center: target.center, power: $0, radius: 3, tick: run.currentTick)
        }
        run.testInjectDamage(projectilePaths: paths(target), explosions: explosion.map { [$0] } ?? [])
        run.advanceCreatures()
        return (target, try XCTUnwrap(run.creatures.first), audio.recordedCalls())
    }

    private func health(of creature: Creature, after damage: Int, type: DamageType = .physical,
                        source: Creature.DamageSource = .projectile) -> Int {
        var copy = creature
        _ = copy.applyDamage(damage, type: type, source: source,
                             statusSource: source == .explosion ? .explosion : .projectile)
        return copy.health
    }

    private func hurtCount(_ events: [AudioEvent]) -> Int {
        events.filter {
            if case .creatureHurt = $0 { return true }
            return false
        }.count
    }

    func testGlassCannonDoublesPlayerProjectiles() throws {
        for (perks, hits) in [([PerkType](), 1), ([.glassCannon], 2)] {
            let result = try resolve(kind: .crawler, perks: perks) { [self.shot(at: $0, owner: .player)] }
            let damage = result.before.projectileDamage * hits
            XCTAssertEqual(result.after.health, health(of: result.before, after: damage), "\(perks)")
            XCTAssertLessThan(result.after.health, result.before.health, "\(perks)")
        }
    }

    func testGlassCannonDoesNotDoubleCreatureShotsOrExplosions() throws {
        for perks in [[PerkType](), [.glassCannon]] {
            // Pins shot damage, not faction policy: a turretmoth shot hurts a
            // crawler only with creature friendly fire on.
            let creatureShot = try resolve(kind: .crawler, perks: perks, creatureFriendlyFire: true) {
                [self.shot(at: $0, owner: .creature(id: 999, kind: .turretmoth))]
            }
            XCTAssertEqual(creatureShot.after.health,
                           health(of: creatureShot.before, after: creatureShot.before.projectileDamage),
                           "\(perks)")

            let blast = try resolve(kind: .crawler, perks: perks, explosionPower: 2) { _ in [] }
            XCTAssertEqual(blast.after.health,
                           health(of: blast.before, after: 2, type: .explosive, source: .explosion),
                           "\(perks)")
            XCTAssertLessThan(blast.after.health, blast.before.health, "\(perks)")
        }
    }

    func testGlassCannonDoublesOnlyThePlayerShareOfAMixedTick() throws {
        for (perks, playerShare) in [([PerkType](), 0), ([.glassCannon], 1)] {
            // Pins shot damage, not faction policy: the turretmoth share hurts
            // a large worm only with creature friendly fire on.
            let result = try resolve(kind: .largeWorm, perks: perks, creatureFriendlyFire: true) {
                [self.shot(at: $0, owner: .player, damageBonus: 2),
                 self.shot(at: $0, owner: .creature(id: 999, kind: .turretmoth), projectileId: 2)]
            }
            let base = result.before.projectileDamage + 2
            let damage = base * 2 + base * playerShare
            XCTAssertEqual(result.after.health, health(of: result.before, after: damage), "\(perks)")
            XCTAssertLessThan(result.after.health, result.before.health, "\(perks)")
            XCTAssertTrue(result.after.alive, "\(perks)")
            XCTAssertEqual(hurtCount(result.played), 1, "\(perks)")
        }
    }

    // MARK: - All perks together

    func testAllPerksSurviveLevelTransitionsAndReapply() throws {
        var run = try generatedRun(perks: PerkType.allCases)
        let regen = run.wands.map(\.manaRegenPerTick)

        func assertUnchanged(_ run: CaveRun, _ step: String) {
            XCTAssertEqual(run.activePerks, Set(PerkType.allCases), step)
            XCTAssertEqual(run.perkMaxHealthBonus, 0, step)
            XCTAssertEqual(run.effectiveMaxHealth, 100, step)
            XCTAssertEqual(run.character.effectiveMaxLevitationEnergy, 405, step)
            XCTAssertEqual(run.wandPerkValues,
                           WandPerkValues(spellEfficiency: true, quickHands: true), step)
            XCTAssertEqual(run.wands.map(\.manaRegenPerTick), regen, step)
        }

        for cycle in 1...2 {
            run.testSetHealth(40)
            var sanctuary = try completeLevel(&run)
            assertUnchanged(sanctuary, "sanctuary \(cycle)")
            XCTAssertEqual(sanctuary.healthThousandths, 100_000)
            run = try XCTUnwrap(sanctuary.exitSanctuary())
            assertUnchanged(run, "level \(cycle)")
            XCTAssertEqual(run.healthThousandths, 100_000)
        }
        for _ in 0..<3 {
            run.reapplyActivePerks()
        }
        assertUnchanged(run, "reapply")

        var direct = try generatedRun(perks: PerkType.allCases, modifiers: .noSanctuary)
        direct.testSetHealth(40)
        let next = try completeLevel(&direct)
        assertUnchanged(next, "no sanctuary")
        XCTAssertEqual(next.health, 40, "without a sanctuary health carries over")
    }

    func testPerksRoundTripThroughASave() throws {
        for perks in [PerkType.allCases, [.bloodMoney]] {
            var run = try generatedRun(perks: perks)
            run.testSetHealth(55)
            let loaded = try restored(run)
            XCTAssertEqual(loaded.activePerks, Set(perks))
            XCTAssertEqual(loaded.effectiveMaxHealth, run.effectiveMaxHealth)
            XCTAssertEqual(loaded.perkMaxHealthBonus, run.perkMaxHealthBonus)
            XCTAssertEqual(loaded.health, 55)
        }
    }

    // MARK: - Determinism

    /// A run driven the way `SandboxRunner.step` drives one.
    private struct Driven {
        var run: CaveRun
        var wand: WandController

        mutating func step(jump: Bool, heldJump: Bool, castAt aim: CellPosition?) throws {
            if aim != nil {
                XCTAssertEqual(wand.tryStartCast(), .started)
            }
            let target = aim ?? run.creatures.first?.center ?? run.character.cameraCenter
            for cast in wand.tick() {
                let aimed = CellPosition(x: target.x + cast.aimOffset.x, y: target.y + cast.aimOffset.y)
                XCTAssertNotEqual(run.castSpell(blueprint: cast.blueprint,
                                                origin: run.character.cameraCenter, toward: aimed), 0)
            }
            try run.advance(horizontal: 0, jump: jump, heldJump: heldJump)
        }
    }

    private func driven() throws -> Driven {
        var run = try flatRun(height: 128)
        let firebolt = try XCTUnwrap(RecipeRegistry.blueprintById["firebolt"])
        run.wands = [Wand(slots: [Spell(blueprint: firebolt)], capacity: 1,
                          castDelayTicks: 0, rechargeTimeTicks: 20,
                          manaMax: 255, manaRegenPerTick: 1, spreadDegrees: 6)]
        select(PerkType.allCases, in: &run)
        XCTAssertNotNil(run.addCreature(kind: .crawler, at: CellPosition(x: 70, y: 11), direction: -1))
        var wand = WandController(wand: run.wands[0],
                                  manaPool: ManaPool(maximum: 255, regenerationPerTick: 1,
                                                     startingMana: 100),
                                  seed: run.seed, wandIndex: 0)
        wand.perkValues = run.wandPerkValues
        return Driven(run: run, wand: wand)
    }

    private func assertSameState(_ first: Driven, _ second: Driven, tick: Int) {
        let (a, b) = (first.run, second.run)
        XCTAssertEqual(a.sessionDigest, b.sessionDigest, "tick \(tick)")
        XCTAssertEqual(a.healthThousandths, b.healthThousandths, "tick \(tick)")
        XCTAssertEqual(a.perkMaxHealthBonus, b.perkMaxHealthBonus, "tick \(tick)")
        XCTAssertEqual(a.effectiveMaxHealth, b.effectiveMaxHealth, "tick \(tick)")
        XCTAssertEqual(a.runGold, b.runGold, "tick \(tick)")
        XCTAssertEqual(a.runKills, b.runKills, "tick \(tick)")
        XCTAssertEqual(a.activePerks, b.activePerks, "tick \(tick)")
        XCTAssertEqual(a.wands, b.wands, "tick \(tick)")
        XCTAssertEqual(a.character.position, b.character.position, "tick \(tick)")
        XCTAssertEqual(a.character.verticalVelocity, b.character.verticalVelocity, "tick \(tick)")
        XCTAssertEqual(a.character.levitationEnergy, b.character.levitationEnergy, "tick \(tick)")
        XCTAssertEqual(a.pickups, b.pickups, "tick \(tick)")
        XCTAssertEqual(a.outcome, b.outcome, "tick \(tick)")
        XCTAssertEqual(a.currentTick, b.currentTick, "tick \(tick)")
        XCTAssertEqual(first.wand, second.wand, "tick \(tick)")
    }

    func testAllPerksStayDeterministic() throws {
        var first = try driven()
        var second = try driven()
        let creatureHealth = try XCTUnwrap(first.run.creatures.first).health
        var manaFellAfterACast = false
        var creatureWasHurt = false
        var energyBeforeLevitation = 0
        var lowestEnergy = Int.max

        for tick in 0..<300 {
            // Stationary throughout, so the creature's own drop stays out of reach.
            if tick == 100 {
                first.run.testAppendPickup(.gold(amount: 5), at: first.run.character.position)
                second.run.testAppendPickup(.gold(amount: 5), at: second.run.character.position)
            }
            let casts = [5, 45, 85].contains(tick)
            let aim = casts ? first.run.creatures.first?.center ?? CellPosition(x: 70, y: 11) : nil
            let manaBefore = first.wand.manaPool.current
            if tick == 150 {
                energyBeforeLevitation = first.run.character.levitationEnergy
            }
            let levitating = (150..<180).contains(tick)

            try first.step(jump: tick == 150, heldJump: levitating, castAt: aim)
            try second.step(jump: tick == 150, heldJump: levitating, castAt: aim)

            if casts && first.wand.manaPool.current < manaBefore {
                manaFellAfterACast = true
            }
            if first.run.runKills > 0 || first.run.creatures.contains(where: { $0.health < creatureHealth }) {
                creatureWasHurt = true
            }
            if tick >= 150 {
                lowestEnergy = min(lowestEnergy, first.run.character.levitationEnergy)
            }
            if tick % 30 == 0 {
                assertSameState(first, second, tick: tick)
            }
        }
        assertSameState(first, second, tick: 300)

        XCTAssertEqual(first.run.outcome, .playing)
        XCTAssertEqual(first.run.runGold, 8)
        XCTAssertTrue(manaFellAfterACast)
        XCTAssertTrue(creatureWasHurt)
        XCTAssertLessThan(lowestEnergy, energyBeforeLevitation)
        XCTAssertGreaterThan(first.run.character.levitationEnergy, lowestEnergy)
        XCTAssertGreaterThan(first.run.character.levitationEnergy, 180)
    }
}
