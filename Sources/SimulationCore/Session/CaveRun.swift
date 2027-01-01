/// A seeded, replayable cave session. All game state advances on completed material ticks.
/// Open-ended descent; the run ends when health reaches 0 (material or fall damage)
/// or when the character falls below the fall limit. Health starts at `maxHealth`
/// (`CaveRun.baseMaxHealth` hit points; 1 in hardcore).
public struct CaveRun {
    public typealias Outcome = PlayerVitals.Outcome
    public typealias DamageCause = PlayerVitals.DamageCause

    public var seed: UInt64
    public let size: CaveWorldSize
    public var world: CaveWorld
    public internal(set) var character: FixtureCharacter
    /// Health, outcome and damage causes. Damage and death go through
    /// `changeVitals`, which adds the run's hurt and death sounds.
    var vitals = PlayerVitals()
    public private(set) var outcome: Outcome {
        get { vitals.outcome }
        set { vitals.outcome = newValue }
    }
    public internal(set) var simulation: Simulation

    /// Base player hit-point pool for a new run, before perks.
    public static let baseMaxHealth = PlayerVitals.baseMaxHealth
    /// Hit points the max-health perk adds.
    public static let maxHealthPerkBonus = 30
    /// Hit points of max health the blood money perk takes.
    public static let bloodMoneyMaxHealthPenalty = 30
    /// Highest health a run can legally hold: the base pool plus the max-health
    /// perk bonus. Save decoding rejects anything above it.
    public static let maxHealthCeiling = baseMaxHealth + maxHealthPerkBonus

    // Player damage rules. Bite and shot values are per species (`CreatureSpecies`).
    /// Hit points per point of a falling hazard's damage.
    static let iceHitPointsPerDamageUnit = 10
    /// Hit points a blast reaching the body removes per cell of its radius.
    static let explosionHitPointsPerRadiusCell = 6
    /// Most hit points one blast removes.
    static let maxExplosionHitPoints = 45
    // Contact rates and the fall curve are `PlayerVitals` rules.
    /// Ticks a body touching fire or lava burns the player for.
    static let materialBurningTicks = 180
    /// Burning potency (HP per second) from fire or lava contact.
    static let materialBurningPotency = 5
    /// Ticks a body touching damaging acid poisons the player for.
    static let acidPoisonTicks = 240
    /// Poison potency (HP per second) from acid contact.
    static let acidPoisonPotency = 3
    /// Ticks a wet player standing on ice stays frozen for.
    static let iceFrozenTicks = 120
    /// Ticks a blast reaching the body stuns the player for.
    static let blastStunTicks = 60
    /// Fewest ticks between two player hurt sounds.
    static let hurtAudioSpacingTicks: UInt64 = 20
    /// Material ticks in a second of play; a player status potency is HP per second.
    static let statusTicksPerSecond = 60
    /// Loss per tick of a burning or poisoned status of `potency` HP per second.
    static func statusDamageThousandths(potency: Int) -> Int {
        potency * 1000 / statusTicksPerSecond
    }
    /// Whether `effect` may fill `slot` of `playerStatuses`; the ranges are what a save holds.
    static func isValidPlayerStatus(_ effect: StatusEffect, slot: CreatureStatus) -> Bool {
        effect.status == slot
            && 1...Int(Int32.max) ~= effect.remainingTicks
            && 0...Int(Int32.max) ~= effect.potency
    }

    /// Whether `creature` holds the segments its species can have. A worm, dead
    /// or alive, keeps at least its head; no other creature has a segmented body.
    private static func hasValidSegments(_ creature: CreatureSaveState) -> Bool {
        let spec = species(for: creature.kind)
        guard spec.movementMode == .burrower else { return creature.segmentedBody == nil }
        guard let segments = creature.segmentedBody?.segments, !segments.isEmpty,
              segments.count <= spec.segmentCount else { return false }
        return segments.allSatisfy {
            Simulation.coordinateBounds.contains($0.position.x) && Simulation.coordinateBounds.contains($0.position.y)
        }
    }

    public let maxHealth: Int = CaveRun.baseMaxHealth
    /// Player health in thousandths of a hit point, so damage below 1 HP
    /// accumulates exactly. The run ends exactly when it reaches 0.
    public internal(set) var healthThousandths: Int {
        get { vitals.healthThousandths }
        set { vitals.healthThousandths = newValue }
    }
    /// Status effects on the player. They count down once per tick outside the
    /// sanctuary and do not follow the player to another level.
    public internal(set) var playerStatuses = StatusSlots()
    /// Whether a frozen or stunned status stops the player's movement
    /// (`StatusSlots.blocks(_:)`, the table creatures use).
    public var playerMovementBlocked: Bool { playerStatuses.movementBlocked }
    /// Whether a frozen status stops the player's wand casts and flask throws.
    public var playerAttackBlocked: Bool { playerStatuses.attackBlocked }
    /// Whole hit points shown to the player.
    public var health: Int { vitals.health }
    /// Rounds up, so a living player never shows 0.
    static func displayHealth(thousandths: Int) -> Int { PlayerVitals.displayHealth(thousandths: thousandths) }
    /// Gold collected this run (picked up from gold cells and creature drops).
    public private(set) var runGold: Int = 0
    /// Creatures killed this run (alive → dead transitions).
    public private(set) var runKills: Int = 0
    /// Play-time origin in the current level's tick frame (snapshot.tick after init at level 1).
    /// Every new level and the sanctuary restart the tick, so it is rebased to keep elapsed play
    /// time and may then lie "before" tick 0: compare only with wrapping arithmetic (`playTimeTicks`).
    public private(set) var runStartTick: UInt64 = 0
    /// Cause of death, set when outcome transitions to .died.
    public private(set) var causeOfDeath: DamageCause? {
        get { vitals.causeOfDeath }
        set { vitals.causeOfDeath = newValue }
    }
    /// Most recent damage source applied this run; set at each damage-application site.
    public private(set) var lastDamageCause: DamageCause? {
        get { vitals.lastDamageCause }
        set { vitals.lastDamageCause = newValue }
    }
    /// `DamageType` of the most recent applied player damage
    /// (`lastDamageCause?.damageType`); nil until the first hit. Hits blocked by
    /// an immunity perk never reach the damage sink, so they leave it unchanged.
    /// A fall-limit death records `.physical`. Lava reports `.fire`. Derived, not
    /// stored: saves carry it through `lastDamageCause`; it is not part of
    /// `sessionDigest`.
    public var lastDamageType: DamageType? { lastDamageCause?.damageType }
    /// The player's inventory flask. Session state only (like `runGold`): it is
    /// applied through ordinary enqueued material commands, so it is not part of
    /// the simulation snapshot digest.
    public var flask: Flask = Flask()
    /// Collected cells per material, filled by `collectFluid` and spent by `paintFromPalette`.
    /// Session state: not in the snapshot, its digest, `sessionDigest` or saves; carried across levels.
    public private(set) var materialPalette: [Material: Int] = [:]
    /// Impulse magnitude of a kick along its facing axis, in Q8 (512 = 2 cells/tick).
    public static let kickImpulseMagnitude: Int32 = 512
    /// Ticks after a kick before the next one is accepted.
    public static let kickCooldownTicks: UInt64 = 15
    /// First simulation tick at which `kick(facing:)` is accepted again.
    /// Session state: not in the snapshot, its digest, `sessionDigest` or saves;
    /// reset to 0 whenever the character is replaced.
    var kickReadyTick: UInt64 = 0
    /// The cosmetic witch rig that follows the character. Session state: no tick result reads it,
    /// and it is not in the snapshot, its digest, `sessionDigest` or saves. Placed again whenever
    /// the character is replaced; only its discontinuity count is carried across levels. Collapses
    /// once the character is dead (`advanceCollapse()`).
    public internal(set) var witchBody: WitchBody
    public func paletteCount(for material: Material) -> Int { materialPalette[material] ?? 0 }
    /// Palette keys by ascending `rawValue` (deterministic order for hosts).
    public var paletteMaterials: [Material] { materialPalette.keys.sorted { $0.rawValue < $1.rawValue } }
    /// Player sounds accumulated during the current tick.
    struct PendingPlayerAudio {
        /// Shown health before this tick's first damage; nil when none landed.
        var shownHealthBeforeDamage: Int? = nil
        var goldCells = 0
    }
    /// Presentation-only; not saved, digested or carried.
    var pendingPlayerAudio = PendingPlayerAudio()
    /// Tick of the last hurt sound. Presentation-only, like `pendingPlayerAudio`.
    private var lastHurtAudioTick: UInt64? = nil
    /// Creature shots that have hit the player and are still in flight, so each
    /// hurts once. Not saved or digested.
    private var playerHitProjectileIds: [UInt64] = []

    /// Chebyshev reach, in cells from the character's center cell, for collecting, pouring,
    /// painting and digging: one column beside the body on each side.
    public static let flaskReach = FixtureCharacter.width / 2 + 1
    /// Most distinct materials the palette holds; a new material beyond this is not stored.
    public static let paletteMaxDistinctMaterials = 8
    /// Most cells the palette stores for one material.
    public static let paletteMaxCellsPerMaterial = 99

    /// Current level index (starts at 1). The next level's run, built by `exitSanctuary()` or the
    /// `.noSanctuary` branch of `nextLevel`, carries `level + 1`.
    public private(set) var level: Int = 1
    /// Run modifiers applied at creation (hardcore, noSanctuary, pacifist).
    public let modifiers: RunModifiers
    /// Biome name for the current level (e.g., "surface", "collapsed mine").
    public private(set) var biomeName: String = "surface"

    /// Completion band fraction: body bottom row ≤ extents.minY + height / 16 completes the level.
    public static let completionBandFraction: Int = 16

    /// World generation seed of the run whose seed is `runSeed` at `level`.
    /// Level 1 uses the run seed; level >= 2 mixes it with the level index.
    static func generationSeed(runSeed: UInt64, level: Int) -> UInt64 {
        level == 1 ? runSeed : runSeed &+ 0x9e3779b97f4a7c15 &* UInt64(level)
    }

    /// Run seed of the run for level `nextLevel`, derived from the current run's seed.
    static func nextRunSeed(after runSeed: UInt64, nextLevel: Int) -> UInt64 {
        runSeed &+ 0x9e3779b97f4a7c15 &* UInt64(nextLevel)
    }

    /// Internal: the Y coordinate of the exit band (world bottom + height/16).
    internal var exitBandY: Int {
        world.extents.minY + size.height / Self.completionBandFraction
    }

    /// Cells from the character's body bottom to the exit band (positive = above band, 0 = on band, negative = below).
    public var cellsToExitBand: Int {
        character.position.y - exitBandY
    }

    /// Set to true when the character reaches the exit band.
    /// GameModel polls this via `isLevelComplete` and calls nextLevel() to transition.
    internal var levelComplete: Bool = false
    /// Public getter for levelComplete for cross-module access.
    public var isLevelComplete: Bool { levelComplete }

    /// The exit band's row (`exitBandY`) for hosts that mark the level exit. Nil in a sanctuary,
    /// which has no exit band, while a boss keeps the exit shut, and once completion has latched;
    /// a dead run still publishes the row.
    public var exitBoundaryRow: Int? {
        sanctuaryState == .notInSanctuary && !levelComplete && exitIsOpen ? exitBandY : nil
    }

    /// Current simulation tick (completed tick count).
    public var currentTick: UInt64 {
        simulation.currentTick
    }

    /// Ticks played since `runStartTick`, wrapping so a rebased origin counts forward.
    public static func playTimeTicks(tick: UInt64, runStartTick: UInt64) -> UInt64 {
        tick &- runStartTick
    }

    /// Ticks played this run, across every level and sanctuary.
    public var playTimeTicks: UInt64 {
        CaveRun.playTimeTicks(tick: currentTick, runStartTick: runStartTick)
    }

    /// How this run's simulation runs its material pass. Carried into the next
    /// level and the sanctuary; a host restarting a run passes it to the new
    /// `CaveRun`.
    public var schedule: SimulationSchedule {
        simulation.schedule
    }

    internal private(set) var fallLimit: Int

    /// Creatures spawned deterministically into this cave run. Session state only.
    public internal(set) var creatures: [Creature] = []
    /// Next creature ID to assign. Starts at 1.
    internal var nextCreatureId: UInt64 = 1
    /// Path search for chasing ground creatures. Session-only: a restored run
    /// starts with a new one.
    var creaturePathing: CreaturePathing?

    /// Loot lying in the world, in spawn (id) order. Not in the snapshot, its
    /// digest or `sessionDigest`; run saves carry it in array order.
    public private(set) var pickups: [PickupEntity] = []
    /// Next pickup ID to assign. Starts at 1.
    internal private(set) var nextPickupId: UInt64 = 1
    /// Most pickups alive at once; spawning past it evicts the oldest that is
    /// no boss reward.
    public static let maxLivePickups = 24
    /// Collected wand parts, in collection order. Not in the snapshot, its digest
    /// or `sessionDigest`; kept in run saves and carried across levels.
    public private(set) var carriedParts: [WandPart] = []
    /// Most wand parts carried; a further part pickup stays on the ground.
    public static let maxCarriedParts = 24

    /// Per-level alive creature cap: globalCap (20) scaled by budgetDepthScaling for the current level.
    /// Counts alive creatures only; dead creatures in the array are skipped.
    public var maxAliveCreatures: Int {
        let scaling: Double
        switch level {
        case 1, 2: scaling = 0.5
        case 3, 4: scaling = 0.75
        case 5, 6: scaling = 1.0
        default: scaling = 1.25
        }
        return Int((20.0 * scaling).rounded())
    }

    /// Persistent excavation tracking for burrowing worms (cap enforcement).
    var wormExcavationTotals: [UInt64: Int] = [:]
    var globalExcavatedCells: Int = 0
    /// Maximum cells any worm may excavate this run; guarantees >= 50% of world cells stay non-empty.
    var maxGlobalExcavations: Int
    /// Creature shots and blasts also hurt creatures that are not hostile to
    /// their shooter. Off in every shipped run; tests turn it on. Not saved.
    internal var creatureFriendlyFire = false

    /// The boss fight of this level; nil on a level without a boss arena.
    public internal(set) var boss: BossEncounter?
    /// Test-only: makes the next level's arena placement fail. Passed on to
    /// every following level; not saved or digested.
    internal var forcesArenaPlacementFailureForTesting = false

    /// Biome hazards (e.g., falling ice). Session state only, not in snapshot/digest.
    internal var biomeHazards: [BiomeHazard] = []
    /// Next biome hazard ID to assign.
    internal private(set) var nextHazardId: UInt64 = 1

    /// The player's two starting wands: wands[0] = active wand, wands[1] = secondary.
    public var wands: [Wand] = []

    /// Sanctuary state for the safe zone between levels.
    public var sanctuaryState: SanctuaryState = .notInSanctuary

    // MARK: - Perk fields

    /// Active perks selected this run.
    public internal(set) var activePerks: Set<PerkType> = []

    /// Hit points the max-health perk adds.
    var perkMaxHealthGrant = 0

    /// Hit points the blood money perk takes away.
    var perkMaxHealthPenalty = 0

    /// Net perk change to `maxHealth` in hit points; negative when only a
    /// penalty applies.
    public var perkMaxHealthBonus: Int { perkMaxHealthGrant - perkMaxHealthPenalty }

    /// Highest health the run can have now: `maxHealth` plus the perk change.
    public var effectiveMaxHealth: Int { maxHealth + perkMaxHealthBonus }

    /// What the active perks change about wand casting, for the owner of the
    /// run's `WandController`.
    public var wandPerkValues: WandPerkValues {
        WandPerkValues(activePerks: activePerks)
    }

    /// Perk: faster mana regen multiplier (1.0 or 1.5).
    public internal(set) var perkFasterManaRegenMultiplier: Double = 1.0

    /// Base wand mana regen values captured at first perk apply (for idempotent revert).
    public internal(set) var baseWandManaRegen: [UInt8] = []

    // MARK: - Internal save-state access

    /// Returns worm excavation totals sorted by creature ID (for v4 save serialization).
    /// Internal access only; not part of the public snapshot digest.
    internal func wormExcavationsSnapshot() -> [WormExcavationEntry] {
        wormExcavationTotals.sorted { $0.key < $1.key }.map { WormExcavationEntry(creatureId: $0.key, count: $0.value) }
    }

    /// Creates a new cave run for the given seed and world size.
    /// Verified sizes are 256×128, 512×256, 1024×512, and 128×64. Seeds 1, 2, 3, 4, 42, 64 are tested.
    /// - Parameter biomeConfig: Optional biome configuration. Defaults to
    ///   `CaveBiomeConfig.defaultForHeight(height)`.
    /// - Parameter progressCallback: Optional synchronous progress observer.
    ///   Pure observation: does not consume RNG and does not affect the snapshot
    ///   or session digest. Defaults to `nil`.
    /// - Parameter schedule: How the simulation runs its material pass, from
    ///   the world-stamping tick on. Defaults to `.singleWorker`.
    /// - Throws: `SimulationError.bossArenaPlacementFailed` when the level needs a
    ///   boss arena (`requiresBossArena`) and its world has no place for one.
    ///
    /// `StartingRunCache.Inputs` holds every parameter that affects the new
    /// run: a parameter added here is added there too.
    public init(seed: UInt64, width: Int = 1024, height: Int = 512, level: Int = 1, biomeConfig: CaveBiomeConfig? = nil, modifiers: RunModifiers = .none, progressCallback: (@Sendable (SimulationProgress) -> Void)? = nil, schedule: SimulationSchedule = .singleWorker) throws {
        try self.init(seed: seed, width: width, height: height, level: level, biomeConfig: biomeConfig,
                      modifiers: modifiers, progressCallback: progressCallback, schedule: schedule,
                      forcesArenaPlacementFailure: false)
    }

    /// The public initializer, plus the test seam that makes the arena placement fail.
    init(seed: UInt64, width: Int, height: Int, level: Int, biomeConfig: CaveBiomeConfig?,
         modifiers: RunModifiers, progressCallback: (@Sendable (SimulationProgress) -> Void)?,
         schedule: SimulationSchedule, forcesArenaPlacementFailure: Bool) throws {
        self.seed = seed
        self.size = CaveWorldSize(width: width, height: height)
        self.level = level
        self.modifiers = modifiers
        if modifiers.contains(.hardcore) {
            self.vitals = PlayerVitals(healthThousandths: 1000)
        }

        // Mix seed by level for deterministic per-level generation.
        let generationSeed = Self.generationSeed(runSeed: seed, level: level)

        // Determine biome config and name
        let effectiveBiomeConfig = biomeConfig ?? CaveBiomeRoster.config(forLevel: level, height: height)
        let biomeName = CaveBiomeRoster.biomeName(forLevel: level)
        self.biomeName = biomeName

        progressCallback?(SimulationProgress(stage: .worldGen, current: 0, total: 4, message: "Generating cave structure…"))

        let needsArena = Self.requiresBossArena(level: level, width: width, height: height, modifiers: modifiers)
        let generator = CaveWorldGenerator(seed: generationSeed, width: width, height: height, biomeConfig: effectiveBiomeConfig,
                                           includesBossArena: needsArena)
        progressCallback?(SimulationProgress(stage: .worldGen, current: 1, total: 4, message: "Carving caves…"))
        let (world, prePassGrid) = generator.generateInspected(stampSpawnTemplate: true, capturePrePass: true)
        progressCallback?(SimulationProgress(stage: .worldGen, current: 2, total: 4, message: "Placing spawn template…"))

        guard let prePassGrid = prePassGrid else {
            throw SimulationError.worldGenerationFailed
        }

        guard let layout = CaveSpawnTemplate.layout(width: width, height: height) else {
            throw SimulationError.worldGenerationFailed
        }

        let termination = CaveSpawnTemplate.termination(layout: layout) { gx, gy in
            guard gx >= 0, gx < width, gy >= 0, gy < height else { return false }
            return prePassGrid[gy][gx] == .empty
        }

        self.world = world
        self.forcesArenaPlacementFailureForTesting = forcesArenaPlacementFailure
        if needsArena {
            guard let arena = world.arena, !forcesArenaPlacementFailure else {
                throw SimulationError.bossArenaPlacementFailed
            }
            self.boss = BossEncounter(arena: arena)
        }

        // World integrity: worms may excavate at most enough to leave half the world non-empty.
        // Must compute before any self.* calls since maxGlobalExcavations is a let constant.
        let worldCellCount = width * height
        let initialNonEmptyCount = worldCellCount - world.materialCounts[.empty, default: 0]
        self.maxGlobalExcavations = max(0, initialNonEmptyCount - worldCellCount / 2)

        progressCallback?(SimulationProgress(stage: .worldGen, current: 3, total: 4, message: "Stamping materials…"))
        var simulation = Simulation(seed: seed, schedule: schedule)
        simulation.ambientField = .uniform(CaveBiomeRoster.ambientTemperature(forLevel: level))
        // Enqueue world cells in deterministic order (y then x)
        let sortedCells = world.cells.keys.sorted { $0.y == $1.y ? $0.x < $1.x : $0.y < $1.y }
        for pos in sortedCells {
            try simulation.enqueue(SimulationCommand(tick: 1, position: pos, material: world.cells[pos]!))
        }
        try simulation.advance()
        self.runStartTick = simulation.currentTick

        self.simulation = simulation
        self.character = FixtureCharacter(
            position: world.spawn,
            grounded: false,
            verticalVelocity: 0,
            verticalRemainder: 0
        )
        self.witchBody = WitchBody(at: character.position)

        // Fall limit: 4 cells below the world's bottom extent (actual world boundary)
        // Use world.extents.minY which is the minimum Y of any non-empty cell (includes border walls)
        self.fallLimit = world.extents.minY - 4

        progressCallback?(SimulationProgress(stage: .worldGen, current: 4, total: 4, message: "World generation complete"))

        // Spawn deterministic creatures using the final stamped world for validation.
        progressCallback?(SimulationProgress(stage: .creaturePlacement, current: 0, total: 2, message: "Placing creatures…"))
        if !modifiers.contains(.pacifist) {
            // The arena counts as solid, so no creature of the level starts inside it.
            let arenaRect = world.arena?.outerRect
            spawnCreatures(layout: layout, termination: termination, materialAt: { x, y in
                let position = CellPosition(x: x, y: y)
                if let arenaRect, arenaRect.contains(position) { return .sanctuaryWall }
                return world.cells[position] ?? .empty
            })
        }

        // Spawn biome hazards (falling ice in Frozen Vault).
        progressCallback?(SimulationProgress(stage: .creaturePlacement, current: 1, total: 2, message: "Spawning biome hazards…"))
        spawnBiomeHazards(layout: layout, materialAt: { x, y in
            world.cells[CellPosition(x: x, y: y)] ?? .empty
        })
        progressCallback?(SimulationProgress(stage: .creaturePlacement, current: 2, total: 2, message: "Creature placement complete"))

        // Active wand: seed-derived from run seed (pure, deterministic).
        let wandA = WandFactory.startingWand(seed: seed)
        // Secondary wand: fixed fallback with ice_shard + waterjet.
        let wandB = Wand(
            slots: [Spell(blueprint: RecipeRegistry.blueprintById["ice_shard"]!),
                    Spell(blueprint: RecipeRegistry.blueprintById["waterjet"]!),
                    nil, nil, nil],
            activeSlotIndex: 0,
            capacity: 5,
            castDelayTicks: 4,
            rechargeTimeTicks: 20,
            manaMax: 150,
            manaRegenPerTick: 2,
            spreadDegrees: 0
        )
        self.wands = [wandA, wandB]
        creaturePathing = CreaturePathing(region: worldCells)
    }

    /// A copy that another thread may use while this run stays where it is; a
    /// plain copy shares the simulation's chunks and snapshot cache. Every other
    /// property is a value or a `Sendable` reference: one that is neither must
    /// be detached here too. Call between ticks.
    func detachedCopy() -> CaveRun {
        var copy = self
        copy.simulation.detachStorage()
        return copy
    }

    /// The active wand (index 0). Used by GameModel/HUD.
    public var activeWand: Wand {
        wands[0]
    }

    // MARK: - Active wand edits
    // Checked counterparts of `Wand.setActiveSlot` (which clamps silently),
    // `Wand.cycleActiveSlot` (which traps on `Int` overflow) and
    // `WandController.setSpell` (which ignores an out-of-range slot): they report a
    // typed refusal and change nothing on refusal. Use these from command handlers.

    /// Replaces the active wand's slots with `buffer`. Keeps the selected slot and all wand stats.
    public mutating func commitActiveWandSlots(_ buffer: [Spell?]) -> ActiveWandEditResult {
        guard !wands.isEmpty else { return .noActiveWand }
        guard buffer.count == wands[0].slots.count else {
            return .slotCountMismatch(expected: wands[0].slots.count, actual: buffer.count)
        }
        wands[0].slots = buffer
        return .applied
    }

    /// Selects slot `index` of the active wand. An empty slot may be selected.
    public mutating func selectActiveWandSlot(_ index: Int) -> ActiveWandEditResult {
        guard !wands.isEmpty else { return .noActiveWand }
        let capacity = wands[0].capacity
        guard index >= 0 && index < capacity else {
            return .slotIndexOutOfRange(index: index, capacity: capacity)
        }
        wands[0].activeSlotIndex = index
        return .applied
    }

    /// Moves the selected slot by `delta`, wrapping around capacity. Never overflows, including for `Int.min` and `Int.max`.
    public mutating func cycleActiveWandSlot(by delta: Int) -> ActiveWandEditResult {
        guard !wands.isEmpty else { return .noActiveWand }
        let capacity = wands[0].capacity
        guard capacity > 0 else {
            return .slotIndexOutOfRange(index: wands[0].activeSlotIndex, capacity: capacity)
        }
        let step = delta % capacity
        wands[0].activeSlotIndex = ((wands[0].activeSlotIndex + step) % capacity + capacity) % capacity
        return .applied
    }

    /// Puts `spell` into slot `index` of the active wand, ready to fire (no
    /// cooldown, no modifier applied), as `WandController.setSpell` does.
    /// Keeps the other slots, the selected slot and all wand stats.
    public mutating func placeSpellInActiveWand(_ spell: Spell, at index: Int) -> ActiveWandEditResult {
        guard !wands.isEmpty else { return .noActiveWand }
        let capacity = wands[0].capacity
        guard index >= 0 && index < capacity else {
            return .slotIndexOutOfRange(index: index, capacity: capacity)
        }
        var entry = spell
        entry.cooldownRemaining = 0
        entry.modifierApplied = false
        wands[0].slots[index] = entry
        return .applied
    }

    /// Replaces the active wand with one assembled from three carried parts and
    /// uses those parts up, under the rules of `WandAssembly.plan` seeded with
    /// this run's `seed`. Only in a sanctuary; the other wands are untouched.
    public mutating func assembleWand(coreId: String, gripId: String, emitterId: String) -> WandAssemblyResult {
        guard case .inSanctuary = sanctuaryState else { return .refused(.notInSanctuary) }
        guard !wands.isEmpty else { return .refused(.noActiveWand) }
        switch WandAssembly.plan(carried: carriedParts,
                                 coreId: coreId,
                                 gripId: gripId,
                                 emitterId: emitterId,
                                 currentWand: wands[0],
                                 baseSeed: seed,
                                 fasterManaRegen: activePerks.contains(.fasterManaRegen)) {
        case .failure(let refusal):
            return .refused(refusal)
        case .success(let plan):
            wands[0] = plan.wand
            for id in plan.consumedPartIds {
                if let index = carriedParts.firstIndex(where: { $0.partId == id }) {
                    carriedParts.remove(at: index)
                }
            }
            if !baseWandManaRegen.isEmpty {
                baseWandManaRegen[0] = plan.baseManaRegen
            }
            return .assembled
        }
    }

    /// Spawns deterministic creature spawns into the cave run. Uses the final
    /// stamped world (`world.cells`) for validation so spawns never lose their
    /// floor to the spawn-template carve.
    private mutating func spawnCreatures(layout: CaveSpawnTemplate.Layout,
                                         termination: CaveSpawnTemplate.Termination,
                                         materialAt: (_ x: Int, _ y: Int) -> Material) {
        let biomeConfig = CaveBiomeRoster.config(forLevel: level, height: size.height)
        let biomeName = CaveBiomeRoster.biomeName(forLevel: level)
        let spawns = generateCreatureSpawns(
            seed: seed,
            width: size.width,
            height: size.height,
            layout: layout,
            termination: termination,
            materialAt: materialAt,
            roster: biomeConfig.creatureRoster,
            biomeBands: biomeConfig.bands,
            level: level,
            biomeName: biomeName
        )
        // Ids are handed out in list order, so a pack's id is the id of the
        // creature at its leader's index.
        let firstId = nextCreatureId
        for spawn in spawns {
            var creature = Creature(id: nextCreatureId, kind: spawn.kind, position: spawn.position)
            creature.packId = spawn.packLeader.map { firstId &+ UInt64($0) }
            creatures.append(creature)
            nextCreatureId &+= 1
        }
    }

    /// Spawns biome hazards (falling ice) in supported biomes.
    ///
    /// Hazards spawn only on the ceiling (solid material above) over empty space,
    /// with at least 2 cells of empty body space below, and never within
    /// Chebyshev distance 6 of the spawn pad or goal.
    private mutating func spawnBiomeHazards(layout: CaveSpawnTemplate.Layout,
                                            materialAt: (_ x: Int, _ y: Int) -> Material) {
        guard level == 5 else { return } // Frozen Vault only for now

        let height = size.height
        let width = size.width
        let padFloorRow = layout.padFloorRow
        let padCenterX = (layout.shaftLeftCol + layout.shaftRightCol) / 2
        let padCenterY = padFloorRow

        var spawned: [BiomeHazard] = []

        // Scan ceiling-to-floor for ice blocks with empty space below.
        for gy in 0..<(height - 2) {
            for gx in 1..<(width - 1) {
                let wx = layout.worldX(gx)
                let wy = layout.worldY(gy)

                // Must be ice above empty space.
                guard materialAt(gx, gy) == .ice else { continue }
                guard materialAt(gx, gy + 1) == .empty else { continue }
                guard materialAt(gx, gy + 2) == .empty else { continue }

                // Spawn-pad clearance: Chebyshev distance > 6 from spawn pad center.
                if max(abs(wx - layout.worldX(padCenterX)), abs(wy - layout.worldY(padCenterY))) <= 6 {
                    continue
                }

                // Deterministic spawn decision using seed + position hash.
                let hash = seed &+ UInt64(gx) &* 0x9e3779b97f4a7c15 &+ UInt64(gy) &* 0xbf58476d1ce4e5b9
                guard hash % 13 < 3 else { continue } // ~23% of valid ice ceiling cells

                let hazard = BiomeHazard(
                    id: nextHazardId,
                    kind: .fallingIce,
                    position: CellPosition(x: wx, y: wy + 1),
                    size: CellPosition(x: 1, y: 1),
                    fallSpeed: 1,
                    damage: 1
                )
                spawned.append(hazard)
                nextHazardId &+= 1
            }
        }

        biomeHazards = spawned
    }

    /// Advances all creatures one tick and applies creature↔player interactions.
    /// Called after `character.advance` in `advance`. Bite, blast and creature
    /// shot damage to the player follows the creature pass, which runs with no
    /// creatures too: a blast or a shot can outlive every creature.
    mutating func advanceCreatures() {
        var state = CreatureTick.State(nextCreatureId: nextCreatureId,
                                       playerHitProjectileIds: playerHitProjectileIds,
                                       wormExcavationTotals: wormExcavationTotals,
                                       globalExcavatedCells: globalExcavatedCells,
                                       pathing: creaturePathing)
        // Moved, not copied: a second owner would copy the search arrays every tick.
        creaturePathing = nil
        let rules = CreatureTick.Rules(glassCannon: activePerks.contains(.glassCannon),
                                       maxAlive: maxAliveCreatures,
                                       maxGlobalExcavations: maxGlobalExcavations,
                                       creatureFriendlyFire: creatureFriendlyFire)
        let extents = worldCells
        let tick = simulation.currentTick
        let creatureOutcome = CreatureTick.advance(creatures: &creatures, state: &state, simulation: &simulation,
                                                   cells: CaveCreatureCells(), rules: rules, character: character,
                                                   bounds: Simulation.coordinateBounds, extents: extents, tick: tick)
        nextCreatureId = state.nextCreatureId
        playerHitProjectileIds = state.playerHitProjectileIds
        wormExcavationTotals = state.wormExcavationTotals
        globalExcavatedCells = state.globalExcavatedCells
        creaturePathing = state.pathing
        // No credit and no loot for the boss's adds, which it summons without
        // end, or for a death of age, which nobody caused.
        let summonedIds = boss?.addIds ?? []
        let creditedDeaths = creatureOutcome.deaths.filter { !summonedIds.contains($0.id) && !$0.reachedLifetime }
        runKills += creatureOutcome.kills - (creatureOutcome.deaths.count - creditedDeaths.count)
        spawnDeathLoot(creditedDeaths, deathTick: tick)

        // Player damage, applied after the pass so a creature that died this
        // tick has not bitten. Bites and shots of one tick add up.
        if !activePerks.contains(.meleeImmunity) {
            damagePlayer(thousandths: creatureOutcome.biteThousandths, cause: .contact)
        }

        // Every blast of this tick that reaches the body, sized by its radius.
        var blastReached = false
        if !character.perkExplosionImmunity {
            var blastThousandths = 0
            for event in simulation.explosionDamageEvents
            where CreatureTick.blastReachesBody(center: event.center, radius: event.radius,
                                                characterPosition: character.position) {
                let hitPoints = min(CaveRun.maxExplosionHitPoints,
                                    CaveRun.explosionHitPointsPerRadiusCell * event.radius)
                blastThousandths += hitPoints * 1000
                blastReached = true
            }
            damagePlayer(thousandths: blastThousandths, cause: .explosion)
        }

        damagePlayer(thousandths: creatureOutcome.shotThousandths, cause: .creatureProjectile)

        // A blast that reached the body stuns it, unless the tick's damage ended the run.
        if blastReached {
            applyPlayerStatus(StatusEffect(status: .stunned, remainingTicks: CaveRun.blastStunTicks,
                                           source: .explosion, potency: 0))
        }

        // Consume the blasts and projectile paths so they are not reprocessed on
        // subsequent ticks or by standalone calls to advanceCreatures().
        simulation.explosionDamageEvents.removeAll(keepingCapacity: true)
        simulation.lastProjectilePaths.removeAll(keepingCapacity: true)
    }

    /// Drops the path search and every creature's path and held goal: exactly
    /// the state a restore produces.
    mutating func resetCreaturePathing() {
        creaturePathing = CreaturePathing(region: worldCells)
        for index in creatures.indices {
            creatures[index].currentPath = nil
            creatures[index].pathGoal = nil
        }
    }

    /// The world's cells, which bound creature bodies and death remains.
    var worldCells: CellRect {
        let extents = world.extents
        return CellRect(minX: extents.minX, minY: extents.minY, maxX: extents.maxX, maxY: extents.maxY)
    }

    /// Session-level digest for replay verification. `SimulationSnapshot.digest`
    /// covers material/thermal/motion state and the liquid flow field only
    /// (digestVersion 24); creatures are session state owned by `CaveRun`, and
    /// debris is simulation state outside the snapshot digest. This digest folds
    /// both so a golden run can verify identical health/armor/statuses and
    /// matter in flight at every tick.
    ///
    /// Layout (FNV-1a 64, little-endian words; uses fnv1aAppendWord which
    /// hashes one word per call with a single xor/multiply per word, starting
    /// from offset 0):
    ///   - simulation.snapshot.digest (word)
    ///   - healthThousandths (word)
    ///   - the creatures (`CreatureTick.appendCreatures`)
    ///   - only while the player has a status: the player statuses
    ///     (`CreatureTick.appendStatuses`)
    ///   - the live debris, also when there is none (`DebrisState.appendDigest`)
    ///   - only on a level with a boss: the encounter (`appendBoss`)
    ///   - only while a wand has `installedParts`: the word 0xFF, then for each
    ///     such wand in index order its index and its core, grip and emitter,
    ///     each as type, tier, the `WandStatDeltas` fields in declaration order
    ///     (sign-extended), flags, the id's UTF-8 byte count and each id byte.
    ///     `carriedParts` are not folded.
    public var sessionDigest: UInt64 {
        var digest: UInt64 = 0
        digest = fnv1aAppendWord(digest, simulation.snapshot.digest)
        digest = fnv1aAppendWord(digest, UInt64(healthThousandths))
        digest = CreatureTick.appendCreatures(digest, creatures)
        if playerStatuses.count > 0 {
            digest = CreatureTick.appendStatuses(digest, playerStatuses)
        }
        simulation.debrisState.appendDigest(to: &digest)
        if let boss {
            digest = CaveRun.appendBoss(digest, boss)
        }
        if wands.contains(where: { $0.installedParts != nil }) {
            digest = CaveRun.appendInstalledParts(digest, wands)
        }
        return digest
    }

    private static func appendInstalledParts(_ hash: UInt64, _ wands: [Wand]) -> UInt64 {
        var digest = fnv1aAppendWord(hash, 0xFF)
        for (index, wand) in wands.enumerated() {
            guard let installed = wand.installedParts else { continue }
            digest = fnv1aAppendWord(digest, UInt64(index))
            for part in installed.inSlotOrder {
                let deltas = part.statDeltas
                let fields = [Int64(part.partType.rawValue), Int64(part.tier),
                              Int64(deltas.capacityDelta), Int64(deltas.castDelayDelta),
                              Int64(deltas.rechargeDelta), Int64(deltas.manaMaxDelta),
                              Int64(deltas.manaRegenDelta), Int64(deltas.spreadDelta),
                              Int64(part.flags.rawValue), Int64(part.partId.utf8.count)]
                for field in fields {
                    digest = fnv1aAppendWord(digest, UInt64(bitPattern: field))
                }
                for byte in part.partId.utf8 {
                    digest = fnv1aAppendWord(digest, UInt64(byte))
                }
            }
        }
        return digest
    }

    /// Horizontal offsets from the dead creature's center for drop k of a death.
    private static let dropOffsets = [0, 1, -1, 2]

    /// Spawns loot pickups for `deaths`, which `CreatureTick.advance` orders by
    /// ascending creature id.
    private mutating func spawnDeathLoot(_ deaths: [Creature], deathTick: UInt64) {
        guard !deaths.isEmpty else { return }
        let extents = world.extents
        for dead in deaths {
            let deadSpecies = species(for: dead.kind)
            let lootSeed = LootTable.seed(runSeed: seed, creatureId: dead.id, deathTick: deathTick)
            let drops = LootTable.deathDrops(for: deadSpecies, partLoot: WandPartDropTable.loot(for: dead.kind),
                                             carriedFlask: dead.carriedFlask, seed: lootSeed,
                                             level: level, creatureId: dead.id)
            for (k, drop) in drops.enumerated() {
                let x = dead.center.x + CaveRun.dropOffsets[k % CaveRun.dropOffsets.count]
                let y = dead.position.y + dead.height
                let position = CellPosition(x: min(max(x, extents.minX), extents.maxX),
                                            y: min(max(y, extents.minY), extents.maxY))
                appendPickup(drop, at: position)
            }
        }
    }

    /// Appends a pickup and returns its id, evicting the oldest first when
    /// `maxLivePickups` are alive. A boss reward is never evicted.
    @discardableResult
    mutating func appendPickup(_ drop: LootDrop, at position: CellPosition) -> UInt64 {
        if pickups.count >= CaveRun.maxLivePickups,
           let oldest = pickups.firstIndex(where: { !isBossReward($0) }) {
            pickups.remove(at: oldest)
        }
        let id = nextPickupId
        pickups.append(PickupEntity(id: id, drop: drop, position: position))
        nextPickupId &+= 1
        return id
    }

    /// Moves, collects, and ages pickups, in id order. Fall: one cell down when
    /// the cell below is inside the world and does not block the character.
    /// Collect: within Chebyshev `goldCollectRadius` of the character's body
    /// rect; gold credits `runGold`, a flask fills the player's flask (overflow
    /// lost), a wand part joins `carriedParts`; a collected pickup is removed.
    /// A part is not collected while `maxCarriedParts` are carried.
    /// Blood money raises what a gold pickup pays (`goldPayout`).
    /// Age: removed when its lifetime ends; a boss reward does not age.
    mutating func advancePickups() {
        guard !pickups.isEmpty else { return }
        let extents = world.extents
        let radius = goldCollectRadius
        let bodyMinX = character.position.x
        let bodyMaxX = character.position.x + FixtureCharacter.width - 1
        let bodyMinY = character.position.y
        let bodyMaxY = character.position.y + FixtureCharacter.height - 1
        var remaining: [PickupEntity] = []
        remaining.reserveCapacity(pickups.count)
        for var pickup in pickups {
            let below = CellPosition(x: pickup.position.x, y: pickup.position.y - 1)
            if below.y >= extents.minY, below.y <= extents.maxY,
               below.x >= extents.minX, below.x <= extents.maxX,
               !simulation.materialForGameplay(at: below).blocksCharacter {
                pickup.position = below
            }

            let dx = max(bodyMinX - pickup.position.x, 0, pickup.position.x - bodyMaxX)
            let dy = max(bodyMinY - pickup.position.y, 0, pickup.position.y - bodyMaxY)
            if max(dx, dy) <= radius, collect(pickup.drop) {
                boss?.rewardPickupIds.removeAll { $0 == pickup.id }
                continue
            }

            if isBossReward(pickup) {
                remaining.append(pickup)
                continue
            }
            pickup.remainingTicks -= 1
            if pickup.remainingTicks > 0 {
                remaining.append(pickup)
            }
        }
        pickups = remaining
    }

    /// Gives a drop to the player: gold is paid out, a flask fills the player's
    /// flask, a wand part is carried. False for a part while `maxCarriedParts`
    /// are carried.
    mutating func collect(_ drop: LootDrop) -> Bool {
        switch drop {
        case .gold(let amount):
            let payout = goldPayout(max(0, amount))
            runGold += payout
            pendingPlayerAudio.goldCells += payout
        case .flask(let fill):
            _ = flask.collect(material: fill.material, cells: fill.cells)
        case .wandPart(let part):
            guard carriedParts.count < CaveRun.maxCarriedParts else { return false }
            carriedParts.append(part)
        }
        return true
    }

    /// Gold a pickup of `amount` pays: half again with blood money, rounded up,
    /// saturating. Gold mined from cells is not scaled.
    private func goldPayout(_ amount: Int) -> Int {
        guard activePerks.contains(.bloodMoney) else { return amount }
        let (payout, overflowed) = amount.addingReportingOverflow(amount / 2 + amount % 2)
        return overflowed ? Int.max : payout
    }

    /// Chebyshev reach, in cells, for collecting gold cells and pickups; the
    /// gold magnet perk widens it.
    private var goldCollectRadius: Int {
        Int((1.0 * character.perkGoldMagnetMultiplier).rounded())
    }

    /// Collects gold cells touched by the character's body. Gold blocks the
    /// character, so contact means orthogonal adjacency between a character
    /// body cell and a gold cell. With gold magnet perk, radius is doubled.
    /// Collected cells are removed (enqueued as `.empty` for the next tick)
    /// and `runGold` is incremented once per cell.
    private mutating func collectGold() {
        let gold = goldCellsInReach()
        guard !gold.isEmpty else { return }

        runGold += gold.count
        pendingPlayerAudio.goldCells += gold.count

        let (tick, overflow) = simulation.currentTick.addingReportingOverflow(1)
        guard !overflow else { return }
        for cell in gold {
            try? simulation.enqueue(SimulationCommand(tick: tick, position: cell, material: .empty))
        }
    }

    /// The gold cells within Chebyshev distance `goldCollectRadius` of the
    /// character's body, row-major (y, then x ascending).
    private func goldCellsInReach() -> [CellPosition] {
        let radius = goldCollectRadius
        let body = character.bodyRect
        var cells: [CellPosition] = []
        for y in (body.minY - radius)...(body.maxY + radius) where Simulation.coordinateBounds.contains(y) {
            for x in (body.minX - radius)...(body.maxX + radius) where Simulation.coordinateBounds.contains(x) {
                let cell = CellPosition(x: x, y: y)
                if simulation.materialForGameplay(at: cell) == .gold { cells.append(cell) }
            }
        }
        return cells
    }

    /// Advances one tick. Order: collect gold on current snapshot → material tick →
    /// falling-hazard damage → character advance (owns the landing event) →
    /// witch rig step (cosmetic, also in a sanctuary) →
    /// boss encounter (door, hits, reward, attack damage, summons) →
    /// creature pass (death remains and loot, then bite, blast and shot damage) →
    /// pickups → material damage → player statuses → fall damage → fall-limit
    /// check → body splash (queued for the next material tick, also in a
    /// sanctuary) → level completion (band rule). Death ends the tick at once.
    /// Terminal outcomes freeze further input and paint; a call after death only
    /// steps the collapse of the witch rig (`advanceCollapse()`).
    /// When in sanctuary (sanctuaryState == .inSanctuary), biome hazards do not advance,
    /// the boss, the creature pass and pickups are skipped, and the exit-band completion check is not evaluated.
    public mutating func advance(input: CharacterInput, activeChunks: ChunkRegion? = nil) throws {
        guard outcome == .playing else {
            advanceCollapse()
            return
        }

        // Latch: once levelComplete is true, do no further work — no gold, no simulation,
        // no damage, no death — until nextLevel() or exitSanctuary() is called.
        if levelComplete { return }

        // A status present when the call begins blocks the whole call.
        let movementBlocked = playerMovementBlocked

        // Player sounds play once, after every step and on every early return.
        defer {
            flushPlayerAudio()
            simulation.tickPassHook?(.runLogic)
        }

        // 1. Collect gold touched by the character's body on the current snapshot,
        //     before material physics can move gold cells (e.g. falling).
        collectGold()

        // 2. Material tick — set the owner body for friendly fire gating before
        //     the projectile pass runs inside Simulation.advance, which also
        //     applies the throws of the last move.
        let previousSplash = simulation.debrisState.queuedThrows
        simulation.ownerBody = character.bodyRect
        simulation.tickPassHook?(.runLogic)
        try simulation.advance(activeChunks: activeChunks, characterPosition: character.position)

        // 2b. Advance biome hazards (falling ice) on the post-material snapshot — only outside sanctuary.
        //     Hazards fall first, then character moves into their path.
        if sanctuaryState == .notInSanctuary {
            let hazardResult = advanceBiomeHazards(
                hazards: &biomeHazards,
                materialAt: { simulation.materialForGameplay(at: $0) },
                characterBody: character.bodyRect,
                worldBounds: Simulation.coordinateBounds
            )
            biomeHazards.removeAll { hazardResult.landedRemovalIDs.contains($0.id) }

            // 2c. Apply player damage from every hazard that hit this tick.
            let iceDamage = hazardResult.playerDamage.reduce(0) { $0 + $1.damage }
            damagePlayer(thousandths: iceDamage * CaveRun.iceHitPointsPerDamageUnit * 1000, cause: .fallingIce)
            if outcome != .playing { return }
        }

        // 3. Character physics on the completed snapshot. FixtureCharacter.advance
        //    owns the single landing event (landedThisTick, lastLandingFallDistance).
        //    A blocking status zeroes the input and drops any buffered jump press;
        //    gravity and landing still run.
        if movementBlocked { character.clearJumpBuffer() }
        let characterBefore = character
        simulation.tickPassHook?(.runLogic)
        let moveSnapshot = simulation.snapshot
        simulation.tickPassHook?(.snapshotAssembly)
        try character.advance(snapshot: moveSnapshot,
                              horizontal: movementBlocked ? 0 : input.horizontal,
                              jump: movementBlocked ? false : input.jump,
                              heldJump: movementBlocked ? false : input.heldJump)
        stepWitchBody(before: characterBefore, after: character,
                      horizontal: movementBlocked ? 0 : input.horizontal)
        let bodySplash = BodySplash.materialThrows(before: characterBefore, after: character,
                                                   previous: previousSplash) {
            (try? moveSnapshot.material(at: $0)) ?? .empty
        }

        // 3b. Enqueue character contact impulse to rigid bodies (applies next tick)
        let nextTick = simulation.currentTick + 1
        try simulation.enqueueCharacterContactImpulse(
            rectMin: character.position,
            width: FixtureCharacter.width,
            height: FixtureCharacter.height,
            nextTick: nextTick
        )

        // In sanctuary: skip damage, exit-band completion, fall-limit, and creatures.
        if case .inSanctuary = sanctuaryState {
            queueBodySplash(bodySplash)
            return
        }

        // 3c. Boss encounter: before the creature pass, which consumes this tick's
        //     projectile paths and blasts, and after the character's move, so the
        //     door closes behind a body that is wholly inside.
        advanceBoss()
        if outcome != .playing { return }

        // 4. Creature pass: AI, hazards, projectile hits, death remains and loot,
        //    then bite, blast and shot damage to the player.
        advanceCreatures()
        if outcome != .playing { return }

        // 4b. Pickups: fall, collection by the character, expiry.
        advancePickups()

        // 5. Material contact: lava, acid and fire cells in the body hurt, and a
        //    run that survives them is burning or poisoned. The fire immunity
        //    perk blocks all of it. Water puts burning out and makes the player wet,
        //    and a wet player on ice is frozen, whatever the perk.
        if !character.perkFireImmunity {
            let cells = PlayerVitals.hazardCellCounts(origin: character.position) {
                simulation.materialForGameplay(at: $0)
            }
            let damaging = PlayerVitals.contactIsDamaging(cells)
            let scale = damageScale
            changeVitals { $0.applyMaterialContact(cells, scale: scale) }
            if outcome != .playing { return }
            if cells.fire > 0 {
                applyPlayerStatus(StatusEffect(status: .burning, remainingTicks: CaveRun.materialBurningTicks,
                                               source: .materialFire, potency: CaveRun.materialBurningPotency))
            }
            if damaging && cells.lava > 0 {
                applyPlayerStatus(StatusEffect(status: .burning, remainingTicks: CaveRun.materialBurningTicks,
                                               source: .materialLava, potency: CaveRun.materialBurningPotency))
            }
            if damaging && cells.acid > 0 {
                applyPlayerStatus(StatusEffect(status: .poisoned, remainingTicks: CaveRun.acidPoisonTicks,
                                               source: .materialAcid, potency: CaveRun.acidPoisonPotency))
            }
        }
        if CaveRun.bodyTouchesWater(origin: character.position, materialAt: { simulation.materialForGameplay(at: $0) }) {
            playerStatuses.applyWaterContact()
        }
        if playerStatuses[.wet] != nil,
           CaveRun.supportRowHasIce(origin: character.position, materialAt: { simulation.materialForGameplay(at: $0) }) {
            applyPlayerStatus(StatusEffect(status: .frozen, remainingTicks: CaveRun.iceFrozenTicks,
                                           source: .materialIce, potency: 0))
        }

        // 5b. Player statuses: tick durations, then burning/poisoned damage.
        advancePlayerStatuses()
        if outcome != .playing { return }

        // 6. Fall damage on the character's landing event, for the distance
        //    accumulated above the safe landing speed.
        let landedCharacter = character
        let scale = damageScale
        changeVitals { $0.applyLanding(of: landedCharacter, scale: scale) }
        if outcome != .playing { return }

        // 7. Fall-limit breach — instant death
        if character.position.y <= fallLimit {
            killPlayer(cause: .fellBelowLimit)
            return
        }

        // 7b. The body splash of step 3: only a player who survived the tick throws.
        queueBodySplash(bodySplash)

        // 8. Level completion (band rule) — body bottom row at or below extents.minY + height/16.
        //    Only evaluated when playing, not in sanctuary and with the exit open: a boss keeps it
        //    shut until its defeat. Death on same tick takes precedence
        //    because the damage steps (3c to 6) and the fall limit (7) return early on death.
        if outcome == .playing && sanctuaryState == .notInSanctuary && exitIsOpen {
            if character.position.y <= exitBandY {
                levelComplete = true
            }
        }
    }

    /// Queues what the character's move threw up for the next material tick.
    private mutating func queueBodySplash(_ materialThrows: [MaterialThrow]) {
        for materialThrow in materialThrows {
            simulation.queueMaterialThrow(materialThrow)
        }
    }

    /// Steps the witch rig after the character's move, against the cells of the completed material tick,
    /// and then her hat, which that tick's blasts can blow off. Those blasts and the liquid flow then
    /// push her loose parts.
    mutating func stepWitchBody(before: FixtureCharacter, after: FixtureCharacter, horizontal: Int) {
        let simulation = simulation   // one copy a tick; a closure over self copies it for every cell
        witchBody.advance(before: before, after: after, horizontal: horizontal,
                          isBlocked: { simulation.materialForGameplay(at: $0).blocksCharacter })
        let cells = worldCells   // reads self, so it cannot be read in the closure
        witchBody.advanceHat(at: after.position, blasts: simulation.explosionDamageEvents, sample: { cell in
            guard cells.contains(cell) else { return .unavailable }
            return simulation.materialForGameplay(at: cell).blocksCharacter ? .blocked : .open
        })
        witchBody.respond(toBlasts: simulation.explosionDamageEvents,
                          flow: { simulation.liquidVelocity(at: $0) })
    }

    /// Steps the collapse of a dead character's witch rig by one tick, against cells that no longer
    /// change; does nothing before death or once it is finished. `advance` does the same after
    /// death, so a host calls one of the two per tick, not both.
    public mutating func advanceCollapse() {
        guard outcome == .died else { return }
        let floorY = world.extents.minY
        let simulation = simulation   // as in `stepWitchBody`
        witchBody.collapse(floorY: floorY,
                           isBlocked: { simulation.materialForGameplay(at: $0).blocksCharacter })
    }

    /// Whether the witch rig of a dead character has stopped moving.
    public var isCollapseFinished: Bool { witchBody.isCollapseFinished }

    /// Equivalent to advance(input: CharacterInput(horizontal:jump:heldJump:), activeChunks:).
    public mutating func advance(horizontal: Int, jump: Bool, heldJump: Bool = false, activeChunks: ChunkRegion? = nil) throws {
        try advance(input: CharacterInput(horizontal: horizontal, jump: jump, heldJump: heldJump), activeChunks: activeChunks)
    }

    /// Advances to the next level. Requires `levelComplete == true`.
    /// If not currently in a sanctuary, generates the sanctuary world + shop inventory,
    /// applies full heal, and returns the sanctuary run.
    /// If `.noSanctuary` modifier is set, skips sanctuary and directly creates the next level.
    /// If currently in a sanctuary, this should not be called directly; use `exitSanctuary()` instead.
    public mutating func nextLevel(unlockedSpellIds: [String]) -> CaveRun? {
        guard levelComplete else { return nil }

        // If already in sanctuary, this is a programming error — use exitSanctuary instead.
        guard sanctuaryState == .notInSanctuary else { return nil }

        if modifiers.contains(.noSanctuary) {
            // Skip sanctuary: directly create the next level, preserving cross-level state.
            let nextLevelIndex = level &+ 1
            let newConfig = CaveBiomeRoster.config(forLevel: nextLevelIndex, height: size.height)
            let mixedSeed = Self.nextRunSeed(after: seed, nextLevel: nextLevelIndex)
            guard var next = try? CaveRun(seed: mixedSeed, width: size.width, height: size.height,
                                          level: nextLevelIndex, biomeConfig: newConfig,
                                          modifiers: modifiers, progressCallback: nil,
                                          schedule: simulation.schedule,
                                          forcesArenaPlacementFailure: forcesArenaPlacementFailureForTesting)
            else { return nil }

            let carried = captureCarriedState()
            next.applyCarriedState(carried)
            next.sanctuaryState = .notInSanctuary
            // creatures, biomeHazards, excavation, IDs are already fresh from init

            levelComplete = false
            return next
        }

        // Enter sanctuary: generate sanctuary world and shop, apply full heal.
        enterSanctuary(unlockedSpellIds: unlockedSpellIds)
        levelComplete = false

        // Return a copy with sanctuary state.
        var sanctuaryRun = self
        sanctuaryRun.sanctuaryState = sanctuaryState
        return sanctuaryRun
    }

    /// The temperature of a sanctuary's surroundings, whatever its level.
    private static let sanctuaryAmbient = ThermalCellState.temperature(celsius: 20)

    /// `biomeName` of every sanctuary world. A restored sanctuary save must carry it.
    public static let sanctuaryBiomeName = "sanctuary"

    /// `fallLimit` of a sanctuary world: a safety margin below the sanctuary room.
    public static func sanctuaryFallLimit(for world: CaveWorld) -> Int {
        world.extents.minY - 4
    }

    /// Internal: creates the sanctuary CaveWorld, applies full heal, builds shop inventory.
    /// Clears all per-level state (creatures, biome hazards, excavation tracking) from the previous level.
    mutating func enterSanctuary(unlockedSpellIds: [String]) {
        let elapsed = playTimeTicks

        // Stop the current biome ambient bed before swapping the simulation.
        simulation.emitAmbientStopAudio()

        // Generate sanctuary world FIRST.
        let sanctuaryGen = SanctuaryWorldGenerator(seed: seed, level: level, width: size.width, height: size.height)
        let sanctuaryWorld = sanctuaryGen.generate()

        // Clear the previous level's per-level session state.
        boss = nil
        creatures.removeAll(keepingCapacity: false)
        nextCreatureId = 1
        wormExcavationTotals.removeAll(keepingCapacity: false)
        globalExcavatedCells = 0
        // Recompute the excavation cap from the sanctuary world (same rule as init:
        // at least half of the world's cells stay non-empty).
        let worldCellCount = size.width * size.height
        let initialNonEmptyCount = worldCellCount - sanctuaryWorld.materialCounts[.empty, default: 0]
        maxGlobalExcavations = max(0, initialNonEmptyCount - worldCellCount / 2)

        biomeHazards.removeAll(keepingCapacity: false)
        nextHazardId = 1

        // Apply full heal and clear the statuses.
        healthThousandths = effectiveMaxHealth * 1000
        playerStatuses = StatusSlots()

        // Loot left in the cave does not follow the player.
        pickups = []

        // Update world, simulation, character for sanctuary.
        world = sanctuaryWorld
        simulation = Simulation(seed: seed, schedule: simulation.schedule)
        simulation.ambientField = .uniform(Self.sanctuaryAmbient)
        // The tick count restarts, and the path search only runs forwards.
        resetCreaturePathing()
        character = FixtureCharacter(position: sanctuaryWorld.spawn)
        kickReadyTick = 0
        witchBody.place(at: character.position)
        fallLimit = CaveRun.sanctuaryFallLimit(for: sanctuaryWorld)
        biomeName = CaveRun.sanctuaryBiomeName

        // Stamp sanctuary world into simulation (same as normal level generation).
        let sortedCells = sanctuaryWorld.cells.keys.sorted { $0.y == $1.y ? $0.x < $1.x : $0.y < $1.y }
        for pos in sortedCells {
            try? simulation.enqueue(SimulationCommand(tick: 1, position: pos, material: sanctuaryWorld.cells[pos]!))
        }
        _ = try? simulation.advance()
        runStartTick = currentTick &- elapsed

        // Reapply active perks to the new character.
        reapplyActivePerks()
        character.levitationEnergy = character.effectiveMaxLevitationEnergy

        // The free perks come from the same seed and level as the shop and from
        // the perks held now; they are stored, never recomputed.
        let perkChoice = SanctuaryPerkChoice.generate(seed: seed, level: level, activePerks: activePerks)

        // The shop comes from the same seed and level, and never sells a perk the
        // run holds or one of the free perks.
        let shopInventory = SanctuaryShopGenerator.generate(
            seed: seed, level: level, unlockedSpellIds: unlockedSpellIds,
            activePerks: activePerks, freeChoicePerks: perkChoice.offers)

        // Set sanctuary state with entered tick (using CaveRun.currentTick getter).
        sanctuaryState = .inSanctuary(SanctuaryVisit(
            level: level + 1, // sanctuary sits between current level and next
            shopInventory: shopInventory,
            enteredAtTick: currentTick,
            perkChoice: perkChoice
        ))
    }

    /// Exits the sanctuary, generating the actual next level.
    /// Returns the new CaveRun for the next level, or nil if generation fails.
    public mutating func exitSanctuary() -> CaveRun? {
        guard case .inSanctuary(let visit) = sanctuaryState else { return nil }

        // Generate the actual next level.
        let nextLevelIndex = visit.level
        let newConfig = CaveBiomeRoster.config(forLevel: nextLevelIndex, height: size.height)
        let mixedSeed = Self.nextRunSeed(after: seed, nextLevel: nextLevelIndex)
        guard var next = try? CaveRun(seed: mixedSeed, width: size.width, height: size.height,
                                      level: nextLevelIndex, biomeConfig: newConfig,
                                      modifiers: modifiers, progressCallback: nil,
                                      schedule: simulation.schedule,
                                      forcesArenaPlacementFailure: forcesArenaPlacementFailureForTesting)
        else { return nil }

        let carried = captureCarriedState()
        next.applyCarriedState(carried)
        next.sanctuaryState = .notInSanctuary
        // creatures, biomeHazards, excavation, IDs are already fresh from init (and were cleared in enterSanctuary)

        return next
    }

    // MARK: - Cross-level state helper

    /// Run-scoped state that must be carried across level transitions (both sanctuary and .noSanctuary paths).
    /// Per-level state (creatures, biomeHazards, excavation, IDs, player statuses) is NOT included; it resets per level in both paths.
    private struct CarriedRunState {
        var wands: [Wand]
        var runGold: Int
        var flask: Flask
        var materialPalette: [Material: Int]
        var carriedParts: [WandPart]
        var runKills: Int
        var activePerks: Set<PerkType>
        var perkFasterManaRegenMultiplier: Double
        var baseWandManaRegen: [UInt8]
        var healthThousandths: Int
        var playTimeTicks: UInt64
        var causeOfDeath: DamageCause?
        var lastDamageCause: DamageCause?
        var witchDiscontinuityCount: UInt64
    }

    private func captureCarriedState() -> CarriedRunState {
        CarriedRunState(
            wands: wands,
            runGold: runGold,
            flask: flask,
            materialPalette: materialPalette,
            carriedParts: carriedParts,
            runKills: runKills,
            activePerks: activePerks,
            perkFasterManaRegenMultiplier: perkFasterManaRegenMultiplier,
            baseWandManaRegen: baseWandManaRegen,
            healthThousandths: healthThousandths,
            playTimeTicks: playTimeTicks,
            causeOfDeath: causeOfDeath,
            lastDamageCause: lastDamageCause,
            witchDiscontinuityCount: witchBody.discontinuityCount
        )
    }

    private mutating func applyCarriedState(_ state: CarriedRunState) {
        wands = state.wands
        runGold = state.runGold
        flask = state.flask
        materialPalette = state.materialPalette
        carriedParts = state.carriedParts
        runKills = state.runKills
        activePerks = state.activePerks
        perkFasterManaRegenMultiplier = state.perkFasterManaRegenMultiplier
        baseWandManaRegen = state.baseWandManaRegen
        healthThousandths = state.healthThousandths
        runStartTick = currentTick &- state.playTimeTicks
        causeOfDeath = state.causeOfDeath
        lastDamageCause = state.lastDamageCause
        witchBody.continueCounting(after: state.witchDiscontinuityCount)
        reapplyActivePerks()  // caps health at new max, idempotent
        character.levitationEnergy = character.effectiveMaxLevitationEnergy
    }

    // MARK: - Public completion entry point (for host launch-argument hook)

    /// Host trigger: forces level completion when playing and not in sanctuary.
    /// Used by the launch-argument hook in the sibling goal `level-complete-transition-wiring`.
    /// Returns true if completion was latched; false if conditions not met, as while a boss
    /// keeps the exit shut.
    @discardableResult
    public mutating func requestLevelComplete() -> Bool {
        guard outcome == .playing, sanctuaryState == .notInSanctuary, exitIsOpen else { return false }
        levelComplete = true
        return true
    }

    // MARK: - Perk methods

    /// Selects a perk for this run. Returns false if already selected.
    /// Immediately applies the perk effect.
    public mutating func selectPerk(_ type: PerkType) -> Bool {
        guard !activePerks.contains(type) else { return false }
        activePerks.insert(type)

        // Capture base wand mana regen on first perk selection.
        if baseWandManaRegen.isEmpty {
            baseWandManaRegen = wands.map { $0.manaRegenPerTick }
        }

        let effect = PerkEffectFactory.make(for: type)
        effect.apply(to: &self)

        // One-time heal on maxHealth selection.
        if type == .maxHealth {
            healthThousandths = min(healthThousandths + CaveRun.maxHealthPerkBonus * 1000,
                                    effectiveMaxHealth * 1000)
        }
        healthThousandths = min(healthThousandths, effectiveMaxHealth * 1000)
        return true
    }

    /// Grants `.craftAnywhere` outside the perk choice (launch option). It
    /// changes no stat, so it leaves the wand regen baseline alone.
    public mutating func grantCraftAnywhere() {
        activePerks.insert(.craftAnywhere)
    }

    /// The wands as a save writes them: perk-free mana regen. Only faster mana
    /// regen changes a wand's regen, and it boosts just the wands the base
    /// captured; a restore reapplies it from this value. Without that perk the
    /// wands are returned as they are.
    func wandsWithoutPerkRegen() -> [Wand] {
        guard activePerks.contains(.fasterManaRegen) else { return wands }
        var result = wands
        for (index, baseRegen) in baseWandManaRegen.enumerated() where index < result.count {
            result[index].manaRegenPerTick = baseRegen
        }
        return result
    }

    /// Reapplies all active perk effects from scratch (idempotent).
    /// Resets all perk fields to baseline, then reapplies each effect.
    public mutating func reapplyActivePerks() {
        // Reset perk fields to baseline.
        perkMaxHealthGrant = 0
        perkMaxHealthPenalty = 0
        perkFasterManaRegenMultiplier = 1.0
        character.perkFireImmunity = false
        character.perkExplosionImmunity = false
        character.perkExtraLevitationMultiplier = 1.0
        character.perkLevitationMaster = false
        character.perkGoldMagnetMultiplier = 1.0

        // Restore wand mana regen from captured base values.
        for (i, baseRegen) in baseWandManaRegen.enumerated() where i < wands.count {
            wands[i].manaRegenPerTick = baseRegen
        }

        // Reapply each active perk's effect.
        for perkType in activePerks.sorted(by: { $0.description < $1.description }) {
            let effect = PerkEffectFactory.make(for: perkType)
            effect.apply(to: &self)
        }

        // Cap health at new max after reapply.
        healthThousandths = min(healthThousandths, effectiveMaxHealth * 1000)
    }

    /// The only way player health goes down, in thousandths of a hit point.
    /// Records the cause and ends the run at 0; does nothing for a zero amount or
    /// once the run has ended. Glass cannon raises the amount by half. Callers
    /// keep their own immunity checks.
    mutating func damagePlayer(thousandths: Int, cause: DamageCause) {
        guard thousandths > 0, outcome == .playing else { return }
        let scale = damageScale
        changeVitals { $0.damage(thousandths: thousandths, cause: cause, scale: scale) }
    }

    /// Glass cannon raises every damage amount the player takes by half.
    private var damageScale: PlayerVitals.DamageScale {
        activePerks.contains(.glassCannon) ? .halfAgain : .normal
    }

    /// Ends the run with `cause`; the first cause is final.
    mutating func killPlayer(cause: DamageCause) {
        changeVitals { $0.kill(cause: cause) }
    }

    /// The only path by which the player is damaged or killed: applies `change`
    /// to the vitals, then the run's side effects. The tick's first health loss
    /// records the shown health for the hurt sound; a death plays the death sound.
    private mutating func changeVitals(_ change: (inout PlayerVitals) -> Void) {
        let shownBefore = health
        let thousandthsBefore = vitals.healthThousandths
        let wasPlaying = outcome == .playing
        change(&vitals)
        if vitals.healthThousandths < thousandthsBefore, pendingPlayerAudio.shownHealthBeforeDamage == nil {
            pendingPlayerAudio.shownHealthBeforeDamage = shownBefore
        }
        if wasPlaying, outcome == .died {
            simulation.emitPlayerDeathAudio(position: character.cameraCenter)
        }
    }

    /// Applies or refreshes a status on the player (`StatusSlots.apply`); the
    /// potency of burning and poisoned is HP per second.
    /// - Returns: `false`, changing nothing, once the run has ended, while level
    ///   completion is latched, in the sanctuary, or for an effect with
    ///   `remainingTicks` or `potency` outside the saveable range.
    @discardableResult
    public mutating func applyPlayerStatus(_ effect: StatusEffect) -> Bool {
        guard outcome == .playing, !levelComplete, sanctuaryState == .notInSanctuary,
              CaveRun.isValidPlayerStatus(effect, slot: effect.status) else { return false }
        playerStatuses.apply(effect)
        return true
    }

    /// Counts the player's statuses down one tick and applies burning and
    /// poisoned damage. Never applies a status; the fire-immunity perk blocks
    /// burning damage, not its countdown.
    mutating func advancePlayerStatuses() {
        let periodic = playerStatuses.tickDurations()
        if let fire = periodic.fire, !character.perkFireImmunity {
            damagePlayer(thousandths: CaveRun.statusDamageThousandths(potency: fire), cause: .fire)
        }
        if let poison = periodic.poison {
            damagePlayer(thousandths: CaveRun.statusDamageThousandths(potency: poison), cause: .poison)
        }
    }

    /// Plays and clears the tick's accumulated player sounds. A hurt plays when the
    /// shown health dropped, at most once per `hurtAudioSpacingTicks`; a death drops it.
    mutating func flushPlayerAudio() {
        let pending = pendingPlayerAudio
        pendingPlayerAudio = PendingPlayerAudio()
        if let before = pending.shownHealthBeforeDamage, outcome == .playing, health < before {
            let tick = simulation.currentTick
            // Wrapping: the sanctuary restarts the tick within the same run.
            if lastHurtAudioTick.map({ tick &- $0 >= CaveRun.hurtAudioSpacingTicks }) ?? true {
                lastHurtAudioTick = tick
                simulation.emitPlayerHurtAudio(position: character.cameraCenter, damage: before - health)
            }
        }
        if pending.goldCells > 0 {
            simulation.emitGoldPickupAudio(position: character.cameraCenter, cells: pending.goldCells)
        }
    }

    /// Test helper: sets character health directly, in whole hit points.
    mutating func testSetHealth(_ hitPoints: Int) {
        healthThousandths = hitPoints * 1000
    }

    /// Test helper: sets run gold directly.
    mutating func testSetRunGold(_ gold: Int) {
        self.runGold = gold
    }

    /// Test helper: sets one palette count directly; 0 removes the key. Ignores the slot cap.
    mutating func testSetPaletteCount(_ count: Int, for material: Material) {
        precondition((0...Self.paletteMaxCellsPerMaterial).contains(count))
        materialPalette[material] = count == 0 ? nil : count
    }

    /// Adds gold, saturating at `Int.max`. Headless tooling only: no player path grants gold.
    public mutating func grantGold(_ amount: Int) {
        precondition(amount > 0)
        let (total, overflowed) = runGold.addingReportingOverflow(amount)
        runGold = overflowed ? Int.max : total
    }

    /// Two parts of each type, as handed out by `grantHeadlessWandParts`.
    public static let headlessWandPartGrant: [WandPart] = [
        WandPart(partType: .core, tier: 0, partId: "grant-core-a"),
        WandPart(partType: .core, tier: 2, partId: "grant-core-b"),
        WandPart(partType: .grip, tier: 1, partId: "grant-grip-a"),
        WandPart(partType: .grip, tier: 1, partId: "grant-grip-b"),
        WandPart(partType: .emitter, tier: 0, partId: "grant-emitter-a"),
        WandPart(partType: .emitter, tier: 2, partId: "grant-emitter-b"),
    ]

    /// Carries each `headlessWandPartGrant` part whose id is not carried yet, up
    /// to `maxCarriedParts`. Headless tooling only: no player path grants parts.
    public mutating func grantHeadlessWandParts() {
        for part in CaveRun.headlessWandPartGrant where carriedParts.count < CaveRun.maxCarriedParts {
            if !carriedParts.contains(where: { $0.partId == part.partId }) {
                carriedParts.append(part)
            }
        }
    }

    /// Core-owned purchase API for sanctuary shop offers.
    /// Validates the offer and gold, deducts the price, removes the offer (no
    /// restock) and applies it: a spell goes into the first wand's next slot, a
    /// wand replaces the first wand, a flask fill replaces the flask's contents
    /// (capped at its capacity) and a perk is activated.
    /// Returns .success, .insufficientGold, or .invalidOffer (outside the
    /// sanctuary, an unknown id, or a perk the run already holds).
    public mutating func purchaseSanctuaryOffer(_ id: String) -> SanctuaryPurchaseResult {
        guard case .inSanctuary(var visit) = sanctuaryState,
              let offerIndex = visit.shopInventory.offers.firstIndex(where: { $0.id == id }) else {
            return .invalidOffer
        }
        let offer = visit.shopInventory.offers[offerIndex]
        guard runGold >= offer.price else { return .insufficientGold }
        if case .perk(let perk) = offer.item, activePerks.contains(perk) {
            return .invalidOffer
        }

        runGold -= offer.price
        visit.shopInventory.offers.remove(at: offerIndex)
        sanctuaryState = .inSanctuary(visit)

        switch offer.item {
        case .spell(let spell):
            let slot = wands[0].slotIndexForNewSpell
            wands[0].slots[slot] = spell
        case .wand(let wand):
            wands[0] = wand
            // The bought wand's own regen is the new base, as in `assembleWand`.
            if !baseWandManaRegen.isEmpty {
                baseWandManaRegen[0] = wand.manaRegenPerTick
            }
            if activePerks.contains(.fasterManaRegen) {
                wands[0].manaRegenPerTick = FasterManaRegenEffect.boostedRegen(wand.manaRegenPerTick)
            }
        case .flaskFill(let fill):
            flask.contents = [:]
            _ = flask.collect(material: fill.material, cells: fill.cells)
        case .perk(let perk):
            _ = selectPerk(perk)
        }
        return .success(offer: offer)
    }

    /// Takes the free perk of the current sanctuary visit: one of its offers,
    /// once. The perk applies at once through `selectPerk`. Every check runs
    /// before anything changes, so a refused call leaves the run as it was.
    @discardableResult
    public mutating func takeSanctuaryPerk(_ type: PerkType) -> SanctuaryPerkTakeResult {
        guard case .inSanctuary(var visit) = sanctuaryState else { return .notInSanctuary }
        guard visit.perkChoice.taken == nil else { return .alreadyTaken }
        guard visit.perkChoice.offers.contains(type) else { return .notOffered }
        guard !activePerks.contains(type), selectPerk(type) else { return .alreadyActive }
        visit.perkChoice.taken = type
        sanctuaryState = .inSanctuary(visit)
        return .taken(type)
    }

    /// Rerolls the shop of the current sanctuary visit, once per visit, for
    /// `SanctuaryVisit.rerollPrice` gold: every unsold offer is replaced by one
    /// of the same kind, a sold slot is not restocked, and the free perk choice
    /// is untouched. Spell, wand and flask-fill offers depend only on the seed,
    /// the level and the reroll index; perk offers also on the perks held now.
    /// A shop with nothing left to sell is rerolled for the price all the same.
    /// Every check runs before anything changes, so a refused call leaves the
    /// run as it was.
    @discardableResult
    public mutating func rerollSanctuaryShop(unlockedSpellIds: [String]) -> SanctuaryRerollResult {
        guard case .inSanctuary(var visit) = sanctuaryState else { return .notInSanctuary }
        guard !visit.isRerollUsed else { return .alreadyUsed }
        guard runGold >= SanctuaryVisit.rerollPrice else { return .insufficientGold }
        runGold -= SanctuaryVisit.rerollPrice
        visit.shopInventory = SanctuaryShopGenerator.rerolled(
            visit.shopInventory, seed: seed, level: level, rerollIndex: visit.rerollIndex + 1,
            unlockedSpellIds: unlockedSpellIds, activePerks: activePerks,
            freeChoicePerks: visit.perkChoice.offers)
        visit.rerollIndex += 1
        sanctuaryState = .inSanctuary(visit)
        return .rerolled
    }

    /// Longest fall, in cells, that does no damage (`PlayerVitals.safeFallCells`).
    static let safeFallCells = PlayerVitals.safeFallCells

    /// Fall damage in hit points for `fallDistanceCells` accumulated cells
    /// (`PlayerVitals.fallDamage`).
    static func fallDamage(fallDistanceCells: Int) -> Int {
        PlayerVitals.fallDamage(fallDistanceCells: fallDistanceCells)
    }

    /// Counts the lava, acid and fire cells in the body rectangle at `origin`
    /// (`PlayerVitals.hazardCellCounts`).
    static func hazardCellCounts(origin: CellPosition,
                                 materialAt: (CellPosition) -> Material) -> (lava: Int, acid: Int, fire: Int) {
        PlayerVitals.hazardCellCounts(origin: origin, materialAt: materialAt)
    }

    /// Whether any cell of the row just under the body at `origin` is ice.
    static func supportRowHasIce(origin: CellPosition, materialAt: (CellPosition) -> Material) -> Bool {
        let y = origin.y - 1
        guard Simulation.coordinateBounds.contains(y) else { return false }
        for x in origin.x..<(origin.x + FixtureCharacter.width) {
            guard Simulation.coordinateBounds.contains(x) else { continue }
            if materialAt(CellPosition(x: x, y: y)) == .ice { return true }
        }
        return false
    }

    /// Whether any cell of the body rectangle at `origin` is water. Cells outside
    /// `Simulation.coordinateBounds` are skipped.
    static func bodyTouchesWater(origin: CellPosition, materialAt: (CellPosition) -> Material) -> Bool {
        for y in origin.y..<(origin.y + FixtureCharacter.height) {
            guard Simulation.coordinateBounds.contains(y) else { continue }
            for x in origin.x..<(origin.x + FixtureCharacter.width) {
                guard Simulation.coordinateBounds.contains(x) else { continue }
                if materialAt(CellPosition(x: x, y: y)) == .water { return true }
            }
        }
        return false
    }

    /// Paints a material for the next tick. Disabled after terminal outcome.
    /// Blocking material cannot be painted into the character body.
    public mutating func paint(_ material: Material, at position: CellPosition) throws {
        guard outcome == .playing,
              !(material.blocksCharacter && character.contains(position)) else { return }
        let (tick, overflow) = simulation.currentTick.addingReportingOverflow(1)
        guard !overflow else { throw SimulationError.tickOverflow }
        try simulation.enqueue(SimulationCommand(tick: tick, position: position, material: material))
    }

    /// Queues a brush stroke for the next tick, kept inside `clip` when given.
    /// Disabled after terminal outcome and while the level is complete.
    /// Blocking material is not painted into the character body.
    public mutating func enqueuePaintStroke(from start: CellPosition, to end: CellPosition, radius: Int,
                                            material: Material, clip: ChunkRegion? = nil) throws {
        guard outcome == .playing, !levelComplete else { return }
        let (tick, overflow) = simulation.currentTick.addingReportingOverflow(1)
        guard !overflow else { throw SimulationError.tickOverflow }
        try simulation.enqueuePaintStroke(PaintStroke(from: start, to: end, radius: radius, material: material,
                                                      clip: clip, characterBody: character.bodyRect), tick: tick)
    }

    /// Queues a painted blast for the next tick. Returns `false` after a
    /// terminal outcome, while the level is complete, or when one is already
    /// queued for that tick.
    @discardableResult
    public mutating func enqueuePaintedBlast(center: CellPosition, radius: Int) throws -> Bool {
        guard outcome == .playing, !levelComplete else { return false }
        let (tick, overflow) = simulation.currentTick.addingReportingOverflow(1)
        guard !overflow else { throw SimulationError.tickOverflow }
        return try simulation.enqueuePaintedBlast(center: center, radius: radius, tick: tick)
    }

    /// Returns `true` if `position` is within `flaskReach` cells of `character.cameraCenter`.
    private func withinFlaskReach(_ position: CellPosition) -> Bool {
        let center = character.cameraCenter
        let halfX = Self.flaskReach
        let halfY = Self.flaskReach
        return abs(position.x - center.x) <= halfX && abs(position.y - center.y) <= halfY
    }

    /// Attempts to collect a single cell of liquid at `position` into the flask.
    /// - Returns: `true` if a liquid cell was collected.
    /// - Requires: playing outcome, flask not full, position within reach, and target is a collectible liquid.
    /// Also adds the cell to the material palette unless level completion is latched.
    @discardableResult
    public mutating func collectFluid(at position: CellPosition) -> Bool {
        guard outcome == .playing, !flask.isFull else { return false }
        guard withinFlaskReach(position) else { return false }
        guard Simulation.coordinateBounds.contains(position.x),
              Simulation.coordinateBounds.contains(position.y) else { return false }

        let material = simulation.materialForGameplay(at: position)
        guard Flask.isCollectible(material) else { return false }

        let (nextTick, overflow) = simulation.currentTick.addingReportingOverflow(1)
        guard !overflow else { return false }

        let collected = flask.collect(material: material, cells: 1)
        guard collected > 0 else { return false }
        if !levelComplete { addToPalette(material) }

        try? simulation.enqueue(SimulationCommand(tick: nextTick, position: position, material: .empty))
        simulation.emitFlaskCollectAudio(position: position, material: material)
        return true
    }

    /// Attempts to pour one cell of the flask's dominant liquid at `position`.
    /// - Returns: `true` if a liquid cell was poured.
    /// - Requires: playing outcome, flask not empty, position within reach, and target cell empty.
    @discardableResult
    public mutating func pourFluid(at position: CellPosition) -> Bool {
        guard outcome == .playing, !flask.isEmpty else { return false }
        guard withinFlaskReach(position) else { return false }
        guard Simulation.coordinateBounds.contains(position.x),
              Simulation.coordinateBounds.contains(position.y) else { return false }

        // Target must be empty and not occupied by the character body.
        guard simulation.materialForGameplay(at: position) == .empty else { return false }
        guard !character.contains(position) else { return false }

        // Choose the dominant material; tie-break by rawValue for determinism.
        guard let material = flask.dominantMaterial else { return false }

        let (nextTick, overflow) = simulation.currentTick.addingReportingOverflow(1)
        guard !overflow else { return false }

        let poured = flask.pour(material: material, cells: 1)
        guard poured > 0 else { return false }

        try? simulation.enqueue(SimulationCommand(tick: nextTick, position: position, material: material))
        simulation.emitFlaskPourAudio(position: position, material: material)
        return true
    }

    /// Paints one palette cell of `material` at `position` on the next tick and spends it.
    /// Requires: playing, completion not latched, `material` not `.empty` or indestructible,
    /// a palette cell of it, position in flask reach and bounds, target empty, outside the body.
    /// Emits no audio. Limitation: checks the pre-tick snapshot, so repeated same-tick calls
    /// on one target each spend a cell.
    @discardableResult
    public mutating func paintFromPalette(material: Material, at position: CellPosition) -> Bool {
        guard outcome == .playing, !levelComplete else { return false }
        guard material != .empty, !material.isIndestructible else { return false }
        guard let count = materialPalette[material], count > 0 else { return false }
        guard withinFlaskReach(position) else { return false }
        guard Simulation.coordinateBounds.contains(position.x),
              Simulation.coordinateBounds.contains(position.y) else { return false }
        guard simulation.materialForGameplay(at: position) == .empty else { return false }
        guard !character.contains(position) else { return false }
        let (nextTick, overflow) = simulation.currentTick.addingReportingOverflow(1)
        guard !overflow else { return false }
        do {
            try simulation.enqueue(SimulationCommand(tick: nextTick, position: position, material: material))
        } catch { return false }
        materialPalette[material] = count > 1 ? count - 1 : nil
        return true
    }

    /// Removes the cell at `position` on the next tick.
    /// Requires: playing, completion not latched, position in coordinate bounds and flask reach,
    /// outside the character body, and a non-empty, destructible cell there.
    /// Touches no flask, palette, gold or audio; a dug gold cell is removed without gold credit.
    /// Repeated same-tick calls on one target each enqueue (all write `.empty`, so it is idempotent).
    /// The command is dropped when a tick after 1 holds more than
    /// `Simulation.maxSpellCommandsPerTick` commands (spell commands are kept first), so
    /// `true` means enqueued, not that the cell is gone.
    @discardableResult
    public mutating func dig(at position: CellPosition) -> Bool {
        guard outcome == .playing, !levelComplete else { return false }
        guard Simulation.coordinateBounds.contains(position.x),
              Simulation.coordinateBounds.contains(position.y) else { return false }
        guard withinFlaskReach(position) else { return false }
        guard !character.contains(position) else { return false }
        let material = simulation.materialForGameplay(at: position)
        guard material != .empty, !material.isIndestructible else { return false }
        let (nextTick, overflow) = simulation.currentTick.addingReportingOverflow(1)
        guard !overflow else { return false }
        do {
            try simulation.enqueue(SimulationCommand(tick: nextTick, position: position, material: .empty))
        } catch { return false }
        return true
    }

    /// Kicks the rigid bodies in the rectangle directly in front of the character, on the next tick.
    /// The rectangle is one character width and height, adjacent to the `facing` side (sign of `facing`).
    /// Each overlapped body, in id order, gets a horizontal impulse of `kickImpulseMagnitude` in the
    /// facing direction, plus a vertical push away from the character center while airborne. It sums
    /// with the contact impulse of a body that also touches the character. Moves no material cells.
    /// Requires: playing, completion not latched, `facing` not 0, no tick overflow, and the
    /// `kickCooldownTicks` cooldown elapsed. A kick that hits nothing still returns `true` and
    /// starts the cooldown; a rejected call starts none.
    /// The command is dropped when the tick already holds `Simulation.maxEntityCommandsPerTick`
    /// entity commands, so `true` means issued, not that a body moved.
    @discardableResult
    public mutating func kick(facing: Int) -> Bool {
        guard outcome == .playing, !levelComplete, facing != 0 else { return false }
        let tick = simulation.currentTick
        let (readyTick, overflow) = tick.addingReportingOverflow(CaveRun.kickCooldownTicks)
        let (nextTick, nextOverflow) = tick.addingReportingOverflow(1)
        guard !overflow, !nextOverflow, tick >= kickReadyTick else { return false }
        do {
            try simulation.enqueueCharacterKickImpulse(
                characterMin: character.position,
                width: FixtureCharacter.width,
                height: FixtureCharacter.height,
                direction: facing > 0 ? 1 : -1,
                grounded: character.grounded,
                magnitude: CaveRun.kickImpulseMagnitude,
                nextTick: nextTick
            )
        } catch { return false }  // Defensive: nextTick is always in the future.
        kickReadyTick = readyTick
        return true
    }

    /// Adds one cell: an existing slot grows up to the per-material cap; a new
    /// material takes a slot only while fewer than 8 are used. Otherwise no-op.
    private mutating func addToPalette(_ material: Material) {
        if let count = materialPalette[material] {
            materialPalette[material] = min(count + 1, Self.paletteMaxCellsPerMaterial)
        } else if materialPalette.count < Self.paletteMaxDistinctMaterials {
            materialPalette[material] = 1
        }
    }

    /// Shatters the flask at `impact`, spilling all contents around the impact cell.
    /// The flask becomes empty. Spills in a 3x3 area centered on impact, deterministic order.
    /// - Returns: `true` if the flask was thrown (had contents); `false` if no-op,
    ///   including while a frozen status blocks the player's attacks.
    @discardableResult
    public mutating func throwFlask(at impact: CellPosition) -> Bool {
        guard outcome == .playing, !flask.isEmpty, !playerAttackBlocked else { return false }
        guard Simulation.coordinateBounds.contains(impact.x),
              Simulation.coordinateBounds.contains(impact.y) else { return false }

        let spilled = flask.pourAll()

        let (nextTick, overflow) = simulation.currentTick.addingReportingOverflow(1)
        guard !overflow else { return false }
        simulation.emitFlaskThrowAudio(impact: impact)

        // Deterministic spill order: materials by rawValue ascending; cells y-then-x.
        let materialKeys = spilled.keys.sorted { $0.rawValue < $1.rawValue }
        var cells: [CellPosition] = []
        for dy in -1...1 {
            for dx in -1...1 {
                cells.append(CellPosition(x: impact.x + dx, y: impact.y + dy))
            }
        }

        var cellIndex = 0
        for material in materialKeys {
            let count = spilled[material] ?? 0
            for _ in 0..<count {
                guard cellIndex < cells.count else { return true }
                let cell = cells[cellIndex]
                cellIndex += 1
                guard Simulation.coordinateBounds.contains(cell.x),
                      Simulation.coordinateBounds.contains(cell.y) else { continue }
                guard simulation.materialForGameplay(at: cell) == .empty else { continue }
                try? simulation.enqueue(SimulationCommand(tick: nextTick, position: cell, material: material))
            }
        }
        return true
    }

    /// Enqueues a spell command (with isSpellCommand=true for precedence).
    /// Public: injects a creature of `kind` at `position` with facing `direction` (-1 left, +1 right).
    /// Validates `position` is within the world rect (world.extents). Returns the assigned creature ID,
    /// or `nil` if position is invalid. `packId` is the id of the creature that leads the
    /// pack it joins; creatures with the same `packId` alert each other when hurt.
    public mutating func addCreature(kind: Creature.Kind, at position: CellPosition, direction: Int = 1,
                                     packId: UInt64? = nil) -> UInt64? {
        let ext = world.extents
        guard position.x >= ext.minX && position.x <= ext.maxX && position.y >= ext.minY && position.y <= ext.maxY else { return nil }
        let id = nextCreatureId
        nextCreatureId &+= 1
        var c = Creature(id: id, kind: kind, position: position, direction: direction)
        c.packId = packId
        // Ensure the species matches the catalog (for segmented body).
        c.movementStepper = MovementStepperFactory.stepper(for: species(for: kind))
        creatures.append(c)
        return id
    }

    /// Public: makes the creature `id` the leader of a pack of its own, so its
    /// `packId` is its own id. Creatures added with that id as their `packId`
    /// join the pack. Returns `false` if no creature has that id.
    @discardableResult
    public mutating func makePackLeader(creatureId id: UInt64) -> Bool {
        guard let index = creatures.firstIndex(where: { $0.id == id }) else { return false }
        creatures[index].packId = id
        return true
    }

    /// Internal test helper: kills the creature with the given ID by setting its health to 0
    /// and calling `remove()`. Called from tests to trigger death without a damage system.
    internal mutating func killCreature(id: UInt64) {
        for i in creatures.indices where creatures[i].id == id {
            creatures[i].health = 0
            creatures[i].remove()
        }
    }

    /// Internal test helper: runs a mutating closure on the internal Simulation.
    /// Allows tests to set up projectile paths, explosions, materials, etc.
    internal mutating func mutateSimulation(_ body: (inout Simulation) throws -> Void) rethrows {
        try body(&simulation)
    }

    /// Internal: attempts to spawn a creature for split-on-death.
    /// Checks per-level alive cap, world bounds, character overlap, and existing creature overlap.
    /// Uses deterministic child IDs from `nextCreatureId`. Does not consume simulation RNG.
    /// Returns the assigned creature ID, or `nil` if cap reached or placement invalid.
    @discardableResult
    mutating func requestCreatureSpawn(kind: Creature.Kind, at position: CellPosition, direction: Int = 1) -> UInt64? {
        let bounds = worldCells
        let maxAlive = maxAliveCreatures
        return CreatureTick.requestSpawn(kind: kind, at: position, direction: direction, creatures: &creatures,
                                         nextCreatureId: &nextCreatureId, character: character,
                                         bounds: bounds, maxAlive: maxAlive)
    }

    /// Public: returns the creature with `id`, or nil if not found.
    public func creature(id: UInt64) -> Creature? {
        creatures.first { $0.id == id }
    }

    public mutating func enqueueSpellCommand(_ command: SimulationCommand) throws {
        var cmd = command
        if !cmd.isSpellCommand {
            cmd = SimulationCommand(tick: cmd.tick, position: cmd.position, material: cmd.material, isSpellCommand: true)
        }
        try simulation.enqueue(cmd)
    }

    /// Sets the audio playback delegate on the inner simulation.
    /// Called by the host when creating a new run or restarting, so that
    /// simulation ticks can emit presentation-only audio events.
    public mutating func setAudioPlayback(_ playback: AudioPlayback?) {
        simulation.audioPlayback = playback
        if biomeName != CaveRun.sanctuaryBiomeName, playback != nil {
            simulation.emitAmbientBedAudio(biome: biomeName)
        }
    }

    /// Sets `Simulation.tickPassHook` on the inner simulation. With a hook,
    /// `advance` also reports `runLogic` and `snapshotAssembly`, so its calls
    /// cover the whole run tick. A call that does no work (the run is over or
    /// the level is complete) reports nothing.
    public mutating func setTickPassHook(_ hook: ((TickPass) -> Void)?) {
        simulation.tickPassHook = hook
    }

    /// Casts a spell projectile from origin toward target.
    /// - Returns: The spawned projectile ID, or 0 if no projectile was spawned (e.g. aim == origin).
    ///   - Parameters:
    ///   - blueprint: The projectile blueprint to cast.
    ///   - origin: The starting cell position (typically character center).
    ///   - toward: The target cell position (aim point).
    @discardableResult
    public mutating func castSpell(blueprint: ProjectileBlueprint, origin: CellPosition, toward: CellPosition) -> UInt64 {
        simulation.spawnProjectile(blueprint: blueprint, origin: origin, target: toward, owner: .player)
    }

    /// Casts a spell projectile from the character position toward the target cell.
    /// Spawns a ProjectileEntity in the simulation; the tick loop handles movement and impact.
    public mutating func castSpell(blueprint: ProjectileBlueprint, target: CellPosition) throws {
        guard outcome == .playing else { return }
        let origin = CellPosition(x: character.position.x + FixtureCharacter.width / 2,
                                  y: character.position.y + FixtureCharacter.height / 2)
        _ = simulation.spawnProjectile(blueprint: blueprint, origin: origin, target: target, owner: .player)
    }

    /// Returns the simulation's current `IncrementalSnapshot` without draining dirty/removed sets.
    /// Must be called after `advance()` and after reading `simulation.snapshot` so the COW cache
    /// is current. Drain dirty/removed sets afterward with `takeDirtyChunks()` / `takeRemovedChunks()`.
    public var incrementalSnapshot: IncrementalSnapshot {
        simulation.incrementalSnapshot
    }

    /// Drains the simulation's dirty-chunk set, returning all chunks touched this tick
    /// and clearing the set. Must be called after `incrementalSnapshot` each tick.
    public mutating func takeDirtyChunks() -> Set<ChunkPosition> {
        simulation.takeDirtyChunks()
    }

    /// Drains the simulation's removed-chunk set, returning all chunks deallocated this tick
    /// and clearing the set. Must be called after `incrementalSnapshot` each tick.
    public mutating func takeRemovedChunks() -> Set<ChunkPosition> {
        simulation.takeRemovedChunks()
    }

    /// Test-only: injects projectile paths and this tick's explosions, in order, for damage tests.
    mutating func testInjectDamage(projectilePaths: [(projectileId: UInt64, cells: [CellPosition], damageType: DamageType, damageBonus: Int, owner: ProjectileOwner)],
                                   explosions: [ExplosionDamageEvent]) {
        simulation.lastProjectilePaths = projectilePaths
        simulation.explosionDamageEvents = explosions
    }

    /// Test-only: spawns a pickup through the same path death loot uses.
    mutating func testAppendPickup(_ drop: LootDrop, at position: CellPosition,
                                   remainingTicks: Int = PickupEntity.lifetimeTicks) {
        appendPickup(drop, at: position)
        pickups[pickups.count - 1].remainingTicks = remainingTicks
    }

    /// Test-only: replaces the carried wand parts.
    mutating func testSetCarriedParts(_ parts: [WandPart]) {
        carriedParts = parts
    }

    /// Test-only: spawns a projectile from a specific origin toward a target.
    mutating func testSpawnProjectile(blueprint: ProjectileBlueprint, origin: CellPosition, target: CellPosition) {
        _ = simulation.spawnProjectile(blueprint: blueprint, origin: origin, target: target)
    }

    /// Test-only: advances the simulation by one tick without advancing the character.
    mutating func testAdvanceSimulation() throws {
        try simulation.advance()
    }

    /// Test-only: enqueues a material at a position for the next simulation tick.
    mutating func testEnqueueMaterial(_ material: Material, at position: CellPosition) throws {
        let tick = simulation.currentTick + 1
        try simulation.enqueue(SimulationCommand(tick: tick, position: position, material: material))
    }

    /// Test-only: inserts a rigid body into the simulation at its sorted-by-id position.
    mutating func testInsertRigidBody(_ body: RigidBodyEntity) {
        precondition(!simulation.rigidBodies.contains { $0.id == body.id }, "duplicate rigid body id")
        let insertIndex = simulation.rigidBodies.firstIndex { $0.id > body.id } ?? simulation.rigidBodies.count
        simulation.rigidBodies.insert(body, at: insertIndex)
    }

    /// Test-only: mutates a creature at `index` via closure.
    mutating func testMutateCreature(at index: Int, _ mutate: (inout Creature) -> Void) {
        mutate(&creatures[index])
    }

    /// Test-only: applies a status effect to a creature at `index`.
    mutating func testApplyStatusToCreature(at index: Int, _ effect: StatusEffect) {
        creatures[index].statuses.apply(effect)
    }

    /// Test-only restoring initializer for mutation/replay tests.
    init(seed: UInt64, size: CaveWorldSize, world: CaveWorld, character: FixtureCharacter,
         outcome: Outcome, simulation: Simulation, fallLimit: Int,
         creatures: [Creature] = [], nextCreatureId: UInt64 = 1,
         wands: [Wand] = [], flask: Flask = Flask(),
         level: Int = 1, biomeName: String = "surface", levelComplete: Bool = false,
         modifiers: RunModifiers = .none) {
        self.seed = seed
        self.size = size
        self.world = world
        self.character = character
        self.witchBody = WitchBody(at: character.position)
        self.vitals.outcome = outcome
        self.simulation = simulation
        self.fallLimit = fallLimit
        self.creatures = creatures
        self.nextCreatureId = nextCreatureId
        self.wands = wands
        self.flask = flask
        self.level = level
        self.modifiers = modifiers
        self.biomeName = biomeName
        self.levelComplete = levelComplete
        // Compute same global cap as main init (world already generated).
        let worldCellCount = size.width * size.height
        let initialNonEmptyCount = worldCellCount - world.materialCounts[.empty, default: 0]
        self.maxGlobalExcavations = max(0, initialNonEmptyCount - worldCellCount / 2)
        creaturePathing = CreaturePathing(region: worldCells)
    }

    /// Authored world x 0..<width, y 0..<height. Non-empty cells are stamped as
    /// tick-1 commands in y-then-x order (as on the generated path). No creatures
    /// or biome hazards, one empty wand, goal outside the world. Not saveable:
    /// `makeSaveState` encodes it, but `restore(from:)` rejects the result with
    /// `SaveError.worldMetadataMismatch` because no generator produces this world.
    /// Its surroundings have the temperature `ambientCelsius` everywhere.
    /// - Throws: `SimulationError.worldGenerationFailed` when width or height is
    ///   outside 8...1024 (never clamped); `SimulationError.positionOutOfBounds`
    ///   for a non-empty cell outside the world or a player body (7×16 from
    ///   `playerPosition`) that does not fit inside it.
    public static func authored(seed: UInt64, width: Int, height: Int,
                                cells: [CellPosition: Material],
                                playerPosition: CellPosition,
                                biomeName: String = "surface",
                                ambientCelsius: Int = 20) throws -> CaveRun {
        guard (8...1024).contains(width), (8...1024).contains(height) else {
            throw SimulationError.worldGenerationFailed
        }
        func inside(_ position: CellPosition) -> Bool {
            position.x >= 0 && position.x < width && position.y >= 0 && position.y < height
        }
        let sortedCells = cells.keys
            .filter { cells[$0] != .empty }
            .sorted { $0.y == $1.y ? $0.x < $1.x : $0.y < $1.y }
        for position in sortedCells where !inside(position) {
            throw SimulationError.positionOutOfBounds(position)
        }
        guard playerPosition.x >= 0, playerPosition.x <= width - FixtureCharacter.width,
              playerPosition.y >= 0, playerPosition.y <= height - FixtureCharacter.height else {
            throw SimulationError.positionOutOfBounds(playerPosition)
        }
        var nonEmpty: [CellPosition: Material] = [:]
        for position in sortedCells {
            nonEmpty[position] = cells[position]
        }
        let world = CaveWorld(
            seed: seed,
            size: CaveWorldSize(width: width, height: height),
            extents: CaveWorldExtents(minX: 0, maxX: width - 1, minY: 0, maxY: height - 1),
            spawn: playerPosition,
            goal: CellPosition(x: -1, y: -1),
            cells: nonEmpty,
            vaults: []
        )
        var simulation = Simulation(seed: seed)
        simulation.ambientField = .uniform(ThermalCellState.temperature(celsius: ambientCelsius))
        for position in sortedCells {
            try simulation.enqueue(SimulationCommand(tick: 1, position: position, material: nonEmpty[position]!))
        }
        try simulation.advance()
        var run = CaveRun(
            seed: seed,
            size: world.size,
            world: world,
            character: FixtureCharacter(position: playerPosition, grounded: false,
                                        verticalVelocity: 0, verticalRemainder: 0),
            outcome: .playing,
            simulation: simulation,
            fallLimit: world.extents.minY - 4,
            wands: [Wand()]
        )
        run.biomeName = biomeName
        run.runStartTick = simulation.currentTick
        return run
    }

    // MARK: - Save / load

    /// Encodes this cave run using the canonical run save format, including
    /// per-cell material motion state.
    /// - Returns: Full file bytes (24-byte NRSV header + payload).
    /// - Throws: `SaveError` for invalid state or size-limit violations.
    @available(*, deprecated, message: "Use CaveRun.makeSaveState(wandRuntime:) for full run state")
    public func encodedCaveRun() throws -> [UInt8] {
        return try SaveCodec().encodeRun(self)
    }

    /// Returns save bytes for this run, or `nil` when `.hardcore` is set.
    /// Hardcore runs cannot be saved or resumed.
    /// - Throws: `SaveError` for size-limit violations.
    @available(*, deprecated, message: "Use CaveRun.makeSaveState(wandRuntime:) for full run state")
    public func makeSaveState() throws -> [UInt8]? {
        guard !modifiers.contains(.hardcore) else { return nil }
        return try encodedCaveRun()
    }

    /// Replaces this cave run's simulation and character state from a run save
    /// blob. Other session fields remain at their current values: like health,
    /// the player's statuses are the current ones and the saved ones are ignored.
    /// - Parameter bytes: A run save blob from `encodedCaveRun()`.
    /// - Throws: `SaveError` for any format, version, size, or content
    ///   violation.
    /// - Returns: A new `FixtureCharacter` reconstructed from the save
    ///   (caller should assign to `character`).
    @available(*, deprecated, message: "Use CaveRun.makeSaveState(wandRuntime:) and CaveRun.restore(from:) for full run state")
    public mutating func loadCaveRun(from bytes: [UInt8]) throws -> FixtureCharacter {
        let state = try SaveCodec().decodeRun(bytes)
        try simulation.loadRunSaveState(state)
        // The tick may move backwards, and paths belong to the replaced cells.
        resetCreaturePathing()
        seed = state.seed
        character = FixtureCharacter(
            position: state.characterPosition,
            grounded: state.characterGrounded,
            verticalVelocity: state.characterVerticalVelocity,
            verticalRemainder: state.characterVerticalRemainder,
            lastLandingImpactVelocity: state.characterLastLandingImpactVelocity,
            fallStartY: state.characterFallStartY
        )
        kickReadyTick = 0
        witchBody.place(at: character.position)
        return character
    }

    // MARK: - Save / load (full run state)

    /// Assembles the full run state (simulation + character + wands + creatures +
    /// hazards + perks + flask + progression) into a `RunSaveState`.
    /// - Parameter wandRuntime: Runtime state for each wand controller (mana,
    ///   cooldowns, cast state, RNG, modifier queue, pending aim offsets).
    ///   Must be provided in the same order as `wands` (index 0 = active wand).
    /// - Returns: A `RunSaveState` containing all authoritative run fields.
    /// - Throws: `SaveError.invalidGameplayField(.sanctuaryOfferId)` for a sanctuary offer
    ///   whose id does not derive from its content.
    public func makeSaveState(wandRuntime: [WandController.WandRuntimeState]) throws -> RunSaveState? {
        guard !modifiers.contains(.hardcore) else { return nil }
        let codec = SaveCodec()
        return try codec.runSaveState(from: self, wandRuntimes: wandRuntime)
    }

    /// Restores a fully decoded `RunSaveState` into a new `CaveRun`.
    /// Reconstructs simulation, character, creatures, wands, hazards, perks,
    /// flask, progression, and world metadata. Validates world metadata
    /// against `CaveWorldGenerator` output.
    /// - Parameter state: A `RunSaveState` from `SaveCodec.decodeRun`.
    /// - Parameter schedule: How the restored simulation runs its material
    ///   pass. Saves do not store a schedule. Defaults to `.singleWorker`.
    /// - Returns: A fully initialized `CaveRun` ready to advance().
    /// - Throws: `SaveError.worldMetadataMismatch` if world metadata doesn't match
    ///   the generated world. Other `SaveError` cases for decoding failures.
    public static func restore(from state: RunSaveState, schedule: SimulationSchedule = .singleWorker) throws -> CaveRun {
        // Validate RunSaveState fields before reconstruction (defense in depth for
        // direct RunSaveState callers; SaveCodec.decodeRun validates on decode path).
        let bounds = RunSaveState.ValidationBounds.self
        // Level must be >= 1 (level 0 traps in UInt64(level))
        guard state.level >= bounds.minLevel else {
            throw SaveError.levelOutOfRange(level: state.level, min: bounds.minLevel)
        }
        // World height must be >= minWorldHeight (biome config needs >= 3 rows) and within bounds
        guard state.worldHeight >= bounds.minWorldHeight && state.worldHeight <= bounds.maxWorldHeight else {
            throw SaveError.worldHeightOutOfRange(height: state.worldHeight, min: bounds.minWorldHeight, max: bounds.maxWorldHeight)
        }
        // World width must be >= minWorldWidth and within bounds
        guard state.worldWidth >= bounds.minWorldWidth && state.worldWidth <= bounds.maxWorldWidth else {
            throw SaveError.worldWidthOutOfRange(width: state.worldWidth, min: bounds.minWorldWidth, max: bounds.maxWorldWidth)
        }
        // Combined dimension product bound: prevent allocation of excessive
        // world grids (w*h cells) before generator runs. Limit is
        // maximumChunkCount * SimulationGrid.cellCount (~4.2M cells).
        let maxCells = SaveCodec.maximumChunkCount * SimulationGrid.cellCount
        if state.worldWidth * state.worldHeight > maxCells {
            throw SaveError.worldDimensionProductOutOfRange(product: state.worldWidth * state.worldHeight, max: maxCells)
        }
        // Health must fit the hit-point pool (base + max-health perk bonus).
        guard Int(state.healthThousandths) <= CaveRun.maxHealthCeiling * 1000 else {
            throw SaveError.invalidGameplayField(.health)
        }
        guard CreatureStatus.allCases.allSatisfy({ slot in
            state.playerStatuses[slot].map { CaveRun.isValidPlayerStatus($0, slot: slot) } ?? true
        }) else {
            throw SaveError.invalidGameplayField(.playerStatus)
        }
        // A bite pause never exceeds its species' pause.
        guard state.creatures.allSatisfy({
            (0...species(for: $0.kind).bitePauseTicks).contains($0.bitePauseRemaining)
        }) else {
            throw SaveError.invalidGameplayField(.creatureBitePause)
        }
        guard state.creatures.allSatisfy(CaveRun.hasValidSegments) else {
            throw SaveError.invalidGameplayField(.creatureSegments)
        }
        // A velocity is the difference of one move.
        guard state.creatures.allSatisfy({
            let longest = Creature.longestMove(of: $0.kind)
            return $0.velocityX.magnitude <= longest.columns.magnitude
                && $0.velocityY.magnitude <= longest.rows.magnitude
        }) else {
            throw SaveError.invalidGameplayField(.creatureVelocity)
        }
        // A creature wand is not saved, so no save holds a living caster.
        guard state.creatures.allSatisfy({
            species(for: $0.kind).wandConfig == nil || $0.state == .dead
        }) else {
            throw SaveError.invalidGameplayField(.creatureWand)
        }
        // Wand count must be >= 1 (worker indexes wands[0])
        guard state.wands.count >= bounds.minWandCount && state.wands.count <= bounds.maxWandCount else {
            throw SaveError.wandCountOutOfRange(count: state.wands.count, min: bounds.minWandCount, max: bounds.maxWandCount)
        }
        // Each wand's activeSlotIndex must be < capacity
        for wandState in state.wands {
            guard wandState.activeSlotIndex >= bounds.minNextSlotIndex && wandState.activeSlotIndex < wandState.capacity else {
                throw SaveError.wandActiveSlotIndexOutOfRange(index: Int(wandState.activeSlotIndex), capacity: Int(wandState.capacity))
            }
        }
        try RunSaveState.validateWandParts(carried: state.carriedParts, wands: state.wands)
        // Each wand's runtime nextSlotIndex must fit its capacity and cast state
        guard state.wandRuntimes.count == state.wands.count else {
            throw SaveError.wandCountOutOfRange(count: state.wandRuntimes.count, min: bounds.minWandCount, max: bounds.maxWandCount)
        }
        for (wandIndex, wandRuntime) in state.wandRuntimes.enumerated() {
            try RunSaveState.validateNextSlotIndex(wandRuntime.nextSlotIndex, castState: wandRuntime.castState,
                                                   capacity: Int(state.wands[wandIndex].capacity))
        }
        // Flask capacity and contents
        guard state.flaskCapacity >= bounds.minFlaskCount && state.flaskCapacity <= bounds.maxFlaskCount else {
            throw SaveError.flaskCountOutOfRange(count: state.flaskCapacity, min: bounds.minFlaskCount, max: bounds.maxFlaskCount)
        }
        var totalFlaskCount = 0
        for entry in state.flaskContents {
            guard entry.count >= 0 && entry.count <= state.flaskCapacity else {
                throw SaveError.flaskEntryCountOutOfRange(count: entry.count, min: 0, max: state.flaskCapacity)
            }
            totalFlaskCount += entry.count
        }
        if totalFlaskCount > state.flaskCapacity {
            throw SaveError.flaskTotalCountOutOfRange(total: totalFlaskCount, capacity: state.flaskCapacity)
        }
        // Biome hazard sizes: validate both dimensions independently to prevent
        // a hazard without cells (negative/zero size).
        for hazardState in state.biomeHazards {
            let sizeX = hazardState.size.x
            let sizeY = hazardState.size.y
            guard sizeX >= bounds.minHazardSize && sizeX <= bounds.maxHazardSize &&
                  sizeY >= bounds.minHazardSize && sizeY <= bounds.maxHazardSize else {
                let reportedSize = max(sizeX, sizeY)
                throw SaveError.biomeHazardSizeOutOfRange(size: reportedSize, min: bounds.minHazardSize, max: bounds.maxHazardSize)
            }
        }
        // Worm excavation duplicate creature IDs
        let creatureIds = state.wormExcavations.map { $0.creatureId }
        let uniqueIds = Set(creatureIds)
        if uniqueIds.count != creatureIds.count {
            let duplicates = creatureIds.filter { id in
                creatureIds.filter { $0 == id }.count > 1
            }
            throw SaveError.duplicateCreatureIds(ids: Array(Set(duplicates)).sorted())
        }
        // Creature ids: the path search needs them unique.
        try RunSaveState.validateCreatureIds(state.creatures.map(\.id), nextCreatureId: state.nextCreatureId)
        try RunSaveState.validateCreatureRelations(state.creatures)
        try SaveCodec.validateDebris(state.debris)

        // Validate world metadata against generator output.
        // Match `CaveRun.init`'s per-level seed mixing: level 1 uses the raw seed,
        // level >= 2 mixes the seed with the level index. Restoring with the raw
        // seed would regenerate a different world (mismatched goal) for levels > 1.
        try RunSaveState.validateSanctuary(state.sanctuary, seed: state.seed, level: state.level,
                                           tick: state.tick, modifiers: state.modifiers,
                                           activePerks: Set(state.activePerks))
        try state.validateBoss()
        let generatedWorld: CaveWorld
        if state.sanctuary != nil {
            // The sanctuary world is generated exactly as `enterSanctuary` does.
            generatedWorld = SanctuaryWorldGenerator(seed: state.seed, level: state.level,
                                                     width: state.worldWidth,
                                                     height: state.worldHeight).generate()
            guard state.biomeName == sanctuaryBiomeName,
                  state.fallLimit == sanctuaryFallLimit(for: generatedWorld) else {
                throw SaveError.worldMetadataMismatch
            }
        } else {
            // No cave level carries the sanctuary's name.
            guard state.biomeName != sanctuaryBiomeName else {
                throw SaveError.worldMetadataMismatch
            }
            let biomeConfig = CaveBiomeRoster.config(forLevel: state.level, height: state.worldHeight)
            let generationSeed = CaveRun.generationSeed(runSeed: state.seed, level: state.level)
            let generator = CaveWorldGenerator(
                seed: generationSeed,
                width: state.worldWidth,
                height: state.worldHeight,
                biomeConfig: biomeConfig,
                includesBossArena: state.boss != nil
            )
            generatedWorld = generator.generate()
        }
        guard generatedWorld.spawn == state.worldSpawn else {
            throw SaveError.worldMetadataMismatch
        }
        guard generatedWorld.extents.minX == state.worldExtentsMinX &&
              generatedWorld.extents.minY == state.worldExtentsMinY &&
              generatedWorld.extents.maxX == state.worldExtentsMaxX &&
              generatedWorld.extents.maxY == state.worldExtentsMaxY else {
            throw SaveError.worldMetadataMismatch
        }
        try RunSaveState.validatePickups(state.pickups, nextPickupId: state.nextPickupId,
                                         extents: generatedWorld.extents)

        // Reconstruct simulation from chunks and commands.
        let worldRect = ChunkRegion(x: -8...7, y: -8...7) // matches default in Simulation.init
        var chunksDict: [ChunkPosition: (cells: [Material], thermalStates: [ThermalCellState],
                                         velocityYQ8: [Int32], travelRemainderQ8: [Int32])] = [:]
        for chunkSnap in state.chunks {
            guard chunkSnap.cells.count == SimulationGrid.cellCount,
                  chunkSnap.thermalStates.count == SimulationGrid.cellCount,
                  chunkSnap.velocityYQ8.count == SimulationGrid.cellCount,
                  chunkSnap.travelRemainderQ8.count == SimulationGrid.cellCount else {
                throw SaveError.malformedChunk
            }
            var cells = [Material](repeating: .empty, count: SimulationGrid.cellCount)
            var thermalStates = [ThermalCellState](repeating: ThermalCellState(), count: SimulationGrid.cellCount)
            for (localIndex, material) in chunkSnap.cells.enumerated() {
                cells[localIndex] = material
                thermalStates[localIndex] = chunkSnap.thermalStates[localIndex]
            }
            chunksDict[chunkSnap.position] = (
                cells, thermalStates, chunkSnap.velocityYQ8, chunkSnap.travelRemainderQ8
            )
        }
        var commandsDict: [UInt64: [SimulationCommand]] = [:]
        for (tick, cmds) in state.commands {
            commandsDict[tick] = cmds
        }
        var simulation = Simulation(
            seed: state.seed,
            tick: state.tick,
            randomState: state.randomState,
            worldRect: worldRect,
            chunksWithMotion: chunksDict,
            commands: commandsDict,
            schedule: schedule,
            chunkFlows: try SaveCodec.restorableChunkFlows(state.chunkFlows)
        )
        simulation.restoreDebris(state.debris)
        simulation.ambientField = .uniform(state.sanctuary == nil
            ? CaveBiomeRoster.ambientTemperature(forLevel: state.level) : sanctuaryAmbient)
        // Verify digest matches stored digest using the persisted-state digest (excludes rigid bodies).
        let codec = SaveCodec()
        let recomputedDigest = codec.computeV4Digest(
            seed: state.seed,
            tick: state.tick,
            randomState: state.randomState,
            chunks: state.chunks,
            chunkFlows: state.chunkFlows
        )
        guard recomputedDigest == state.storedDigest else {
            throw SaveError.digestMismatch(stored: state.storedDigest, recomputed: recomputedDigest)
        }
        try state.validateBossDoor(material: simulation.materialForGameplay(at:))

        // Reconstruct character using internal restoring initializer.
        let character = FixtureCharacter(
            position: state.characterPosition,
            grounded: state.characterGrounded,
            verticalVelocity: state.characterVerticalVelocity,
            verticalRemainder: state.characterVerticalRemainder,
            lastLandingImpactVelocity: state.characterLastLandingImpactVelocity,
            fallStartY: state.characterFallStartY
        )

        // Build run progression fields.
        let worldSize = CaveWorldSize(width: state.worldWidth, height: state.worldHeight)
        var result = CaveRun(
            seed: state.seed,
            size: worldSize,
            world: generatedWorld,
            character: character,
            outcome: state.outcome,
            simulation: simulation,
            fallLimit: state.fallLimit,
            creatures: [],
            nextCreatureId: state.nextCreatureId,
            wands: [],
            flask: Flask(),
            level: state.level,
            biomeName: state.biomeName,
            levelComplete: false,
            modifiers: state.modifiers
        )
        result.maxGlobalExcavations = state.maxGlobalExcavations
        result.globalExcavatedCells = state.globalExcavatedCells
        result.wormExcavationTotals = Dictionary(uniqueKeysWithValues: state.wormExcavations.map { ($0.creatureId, $0.count) })

        // Reconstruct wands (loadout) before the perks: the saved regen is
        // perk-free, and the faster mana regen effect captures it as its base.
        result.wands = state.wands.map { CaveRun.wand(from: $0) }

        // Reconstruct perks.
        result.activePerks = Set(state.activePerks)
        result.perkMaxHealthGrant = 0
        result.perkMaxHealthPenalty = 0
        result.perkFasterManaRegenMultiplier = 1.0
        // Reapply perks to capture base wand mana regen and apply effects.
        result.reapplyActivePerks()
        // Levitation energy is not saved: a restored character starts full.
        result.character.levitationEnergy = result.character.effectiveMaxLevitationEnergy

        // Reconstruct flask.
        result.flask = Flask(capacity: state.flaskCapacity)
        for entry in state.flaskContents {
            for _ in 0..<entry.count {
                _ = result.flask.collect(material: entry.material, cells: 1)
            }
        }

        // Reconstruct health, gold, kills, runStartTick, damage cause, etc.
        result.healthThousandths = Int(state.healthThousandths)
        result.playerStatuses = state.playerStatuses
        result.runGold = Int(state.runGold)
        result.runKills = Int(state.runKills)
        result.runStartTick = state.runStartTick
        result.causeOfDeath = state.causeOfDeath
        result.lastDamageCause = state.lastDamageCause

        // Note: wand runtimes are not restored here; caller must restore them
        // on WandController instances separately after this method returns.

        // Reconstruct creatures.
        result.creatures = state.creatures.map { creatureState in
            var creature = Creature(id: creatureState.id, kind: creatureState.kind, position: creatureState.position, direction: creatureState.direction)
            creature.state = creatureState.state
            creature.health = creatureState.health
            creature.phase = creatureState.phase
            creature.stateTicks = creatureState.stateTicks
            creature.damageCooldown = creatureState.damageCooldown
            creature.armor = creatureState.armor
            var statusSlots = StatusSlots()
            for (index, effect) in creatureState.statuses.enumerated() {
                if let effect = effect {
                    let status = CreatureStatus.allCases[index]
                    statusSlots[status] = StatusEffect(
                        status: effect.status,
                        remainingTicks: effect.remainingTicks,
                        source: effect.source,
                        potency: effect.potency
                    )
                }
            }
            creature.statuses = statusSlots
            creature.lastDamageSource = creatureState.lastDamageSource
            creature.hitFlashTicksRemaining = creatureState.hitFlashTicksRemaining
            creature.diedThisTick = creatureState.diedThisTick
            creature.movementPhase = creatureState.movementPhase
            creature.attackCooldownRemaining = creatureState.attackCooldownRemaining
            creature.bitePauseRemaining = creatureState.bitePauseRemaining
            creature.windUpRemaining = creatureState.windUpRemaining
            creature.windUpTarget = creatureState.windUpTarget
            creature.chargeDirection = creatureState.chargeDirection
            creature.packId = creatureState.packId
            creature.provoked = creatureState.provoked
            creature.lockedTargetId = creatureState.lockedTargetId
            if let segmentedBodyState = creatureState.segmentedBody {
                let segments = segmentedBodyState.segments.map { Creature.WormSegment(position: $0.position) }
                creature.segmentedBody = Creature.SegmentedBody(segments: segments)
            }
            creature.velocity = SIMD2<Int32>(Int32(creatureState.velocityX), Int32(creatureState.velocityY))
            // Not saved: a living creature carries its species flask again; a dead one already dropped it.
            creature.carriedFlask = creatureState.state == .dead ? nil : species(for: creatureState.kind).carriedFlask
            return creature
        }

        // Reconstruct biome hazards.
        result.biomeHazards = state.biomeHazards.map { hazardState in
            BiomeHazard(
                id: hazardState.id,
                kind: hazardState.kind,
                position: hazardState.position,
                size: hazardState.size,
                fallSpeed: hazardState.fallSpeed,
                damage: hazardState.damage
            )
        }
        // Restore mutable hazard fields
        for (index, hazardState) in state.biomeHazards.enumerated() {
            result.biomeHazards[index].landed = hazardState.landed
            result.biomeHazards[index].stepAccumulator = hazardState.stepAccumulator
        }
        result.nextHazardId = state.nextHazardId

        result.pickups = state.pickups
        result.nextPickupId = state.nextPickupId
        result.carriedParts = state.carriedParts.map(WandPart.init(saveState:))

        result.boss = state.boss?.encounter

        if let block = state.sanctuary {
            result.sanctuaryState = .inSanctuary(SanctuaryVisit(
                level: block.level,
                shopInventory: CaveRun.shopInventory(from: block),
                enteredAtTick: block.enteredAtTick,
                perkChoice: block.perkChoice,
                rerollIndex: block.rerollIndex
            ))
        } else {
            result.sanctuaryState = .notInSanctuary
        }

        return result
    }

    /// Rebuilds a wand from its save form. A slot whose blueprint is unknown
    /// stays empty.
    static func wand(from wandState: WandSaveState) -> Wand {
        var slots: [Spell?] = []
        for spellState in wandState.slots {
            if let spellState = spellState,
               let blueprint = RecipeRegistry.blueprintById[spellState.blueprintId] {
                var spell = Spell(blueprint: blueprint)
                spell.cooldownRemaining = spellState.cooldownRemaining
                spell.modifierApplied = spellState.modifierApplied
                slots.append(spell)
            } else {
                slots.append(nil)
            }
        }
        var wand = Wand(
            slots: slots,
            activeSlotIndex: Int(wandState.activeSlotIndex),
            capacity: Int(wandState.capacity),
            castDelayTicks: wandState.castDelayTicks,
            rechargeTimeTicks: wandState.rechargeTimeTicks,
            manaMax: wandState.manaMax,
            manaRegenPerTick: wandState.manaRegenPerTick,
            spreadDegrees: wandState.spreadDegrees
        )
        wand.installedParts = wandState.installedParts
        return wand
    }

    /// Rebuilds the open shop from a validated sanctuary block in saved order,
    /// deriving the offer ids the way `SanctuaryShopGenerator` builds them.
    private static func shopInventory(from block: SanctuarySaveState) -> SanctuaryShopInventory {
        let offers = block.offers.compactMap { offer -> SanctuaryShopOffer? in
            let item: SanctuaryShopItem
            switch offer.payload {
            case .spell(let blueprintId):
                // Validation refuses an unknown blueprint; this is the last-line defense.
                guard let blueprint = RecipeRegistry.blueprintById[blueprintId] else { return nil }
                item = .spell(Spell(blueprint: blueprint))
            case .wand(_, let wand):
                item = .wand(CaveRun.wand(from: wand))
            case .flaskFill(_, let fill):
                item = .flaskFill(fill)
            case .perk(let perk):
                item = .perk(perk)
            }
            return SanctuaryShopOffer(id: offer.offerId, item: item, price: offer.price)
        }
        return SanctuaryShopInventory(offers: offers, generationSeed: block.generationSeed)
    }
}

/// The boss encounter in the world: `BossEncounter` decides, this carries it
/// out on the run's cells, creatures, pickups and player.
extension CaveRun {
    /// The level whose exit a boss guards.
    public static let bossLevel = 8
    /// What the boss leaves behind. The pickups neither expire nor get evicted.
    static let bossRewardDrops: [LootDrop] = [
        .gold(amount: 150),
        .wandPart(WandPart(partType: .core, tier: 2, partId: "facet-core"))
    ]

    /// Whether the level can be completed: true without a boss, else once it is defeated.
    public var exitIsOpen: Bool {
        guard let boss else { return true }
        return boss.status == .defeated
    }

    /// Whether a generated level must have a boss arena.
    static func requiresBossArena(level: Int, width: Int, height: Int, modifiers: RunModifiers) -> Bool {
        level == bossLevel && !modifiers.contains(.pacifist)
            && width >= BossArena.minimumWorldWidth && height >= BossArena.minimumWorldHeight
    }

    /// Whether an authored `width` x `height` world can hold `arena`: all of it
    /// inside, with its exit well's feet row on the exit band.
    public static func canAttachBoss(arena: BossArena, width: Int, height: Int) -> Bool {
        canAttachBoss(arena: arena,
                      extents: CaveWorldExtents(minX: 0, maxX: width - 1, minY: 0, maxY: height - 1))
    }

    private static func canAttachBoss(arena: BossArena, extents: CaveWorldExtents) -> Bool {
        arena.originX >= extents.minX && arena.originX <= extents.maxX + 1 - BossArena.width
            && arena.originY >= extents.minY && arena.originY <= extents.maxY + 1 - BossArena.height
            && arena.originY == extents.minY + extents.height / completionBandFraction - BossArena.wallThickness
    }

    /// Puts a waiting boss into a run whose cells already hold the arena.
    /// - Throws: `SimulationError.bossArenaPlacementFailed` unless the arena
    ///   lies inside the world's extents, with its exit well's feet row on the
    ///   exit band.
    public mutating func attachBoss(arena: BossArena) throws {
        guard Self.canAttachBoss(arena: arena, extents: world.extents) else {
            throw SimulationError.bossArenaPlacementFailed
        }
        boss = BossEncounter(arena: arena)
    }

    /// Headless tooling only: puts the player on the arena's main floor, two
    /// cells inside the door. False on a level without a boss.
    @discardableResult
    public mutating func placeCharacterInBossArena() -> Bool {
        guard let boss else { return false }
        character = FixtureCharacter(position: boss.arena.bodyOrigin(column: BossArena.wallThickness + 2,
                                                                     row: BossArena.mainFloorRow,
                                                                     bodyWidth: FixtureCharacter.width))
        kickReadyTick = 0
        witchBody.place(at: character.position)
        reapplyActivePerks()
        character.levitationEnergy = character.effectiveMaxLevitationEnergy
        return true
    }

    /// Whether `pickup` is a boss reward the player has not collected yet.
    func isBossReward(_ pickup: PickupEntity) -> Bool {
        boss?.rewardPickupIds.contains(pickup.id) ?? false
    }

    /// Runs the encounter for one tick and carries out its results.
    mutating func advanceBoss() {
        guard var encounter = boss else { return }
        let result = encounter.advance(BossEncounter.TickInput(
            bodyOrigin: character.position,
            glassCannon: activePerks.contains(.glassCannon),
            shots: simulation.lastProjectilePaths.map {
                .init(projectileId: $0.projectileId, cells: $0.cells, damageBonus: $0.damageBonus, owner: $0.owner)
            },
            blasts: simulation.explosionDamageEvents,
            liveProjectileIds: Set(simulation.projectiles.map(\.id)),
            livingCreatureIds: Set(creatures.lazy.filter(\.alive).map(\.id))
        ))
        boss = encounter

        if result.didEngage {
            closeBossDoor(of: encounter.arena)
        }
        dismissCreatures(ids: result.dismissedAddIds)
        if result.didDefeat {
            // A player on the exit band completes the level on this tick and could
            // never fetch the reward, so what they can carry goes to them at once.
            let playerIsLeaving = character.position.y <= exitBandY
            var rewardIds: [UInt64] = []
            for drop in CaveRun.bossRewardDrops {
                if playerIsLeaving, collect(drop) { continue }
                rewardIds.append(appendPickup(drop, at: encounter.arena.rewardPosition))
            }
            boss?.rewardPickupIds = rewardIds
        }
        if let summon = result.summon {
            spawnBossAdds(summon)
        }
        damagePlayer(thousandths: result.playerDamage * 1000, cause: .creatureProjectile)
    }

    /// Walls the door up for good. The write is direct, so no command budget can
    /// drop it, and what stood in the door is gone.
    private mutating func closeBossDoor(of arena: BossArena) {
        let doorCells = arena.doorCells
        let door = Set(doorCells)
        dismissCreatures(ids: Set(creatures.lazy.filter { CaveRun.body(of: $0, touches: door) }.map(\.id)))
        simulation.sealCells(doorCells, with: .sanctuaryWall)
    }

    /// Whether a creature's body, dead or alive, covers one of `cells`.
    private static func body(of creature: Creature, touches cells: Set<CellPosition>) -> Bool {
        if let segments = creature.segmentedBody {
            return segments.allCells.contains(where: cells.contains)
        }
        let rect = CellRect(minX: creature.position.x, minY: creature.position.y,
                            maxX: creature.position.x + creature.width - 1,
                            maxY: creature.position.y + creature.height - 1)
        return cells.contains(where: rect.contains)
    }

    /// Takes creatures out of the run without loot, credit or remains, and
    /// clears every reference to them: a pack id and a locked target must name a
    /// creature that is there.
    mutating func dismissCreatures(ids: Set<UInt64>) {
        guard !ids.isEmpty else { return }
        creatures.removeAll { ids.contains($0.id) }
        for index in creatures.indices {
            if let packId = creatures[index].packId, ids.contains(packId) {
                creatures[index].packId = nil
            }
            if let targetId = creatures[index].lockedTargetId, ids.contains(targetId) {
                creatures[index].lockedTargetId = nil
            }
        }
        for id in ids {
            wormExcavationTotals[id] = nil
        }
    }

    /// Spawns the adds of a summon on the first free spots, facing the player.
    /// They come on top of the level's own creatures, so a full roster cannot
    /// keep them out.
    private mutating func spawnBossAdds(_ summon: BossEncounter.SummonRequest) {
        var spawnedIds: [UInt64] = []
        for spot in summon.spots where spawnedIds.count < summon.count && bossAddFits(at: spot) {
            if let id = CreatureTick.requestSpawn(kind: .bounder, at: spot,
                                                  direction: character.position.x < spot.x ? -1 : 1,
                                                  creatures: &creatures, nextCreatureId: &nextCreatureId,
                                                  character: character, bounds: worldCells,
                                                  maxAlive: maxAliveCreatures + BossEncounter.maxAdds) {
                spawnedIds.append(id)
            }
        }
        boss?.addIds += spawnedIds
    }

    /// Whether no cell under an add's body at `spot` blocks it.
    private func bossAddFits(at spot: CellPosition) -> Bool {
        (0..<BossArena.addBodySide).allSatisfy { dy in
            (0..<BossArena.addBodySide).allSatisfy { dx in
                !simulation.materialForGameplay(at: CellPosition(x: spot.x + dx, y: spot.y + dy)).blocksCharacter
            }
        }
    }

    /// Folds every saved value of the encounter into a session digest: a tag,
    /// the arena, status, health, position, stage (tag, then attack kind),
    /// stage ticks, pattern index, target (presence, then cell), flash ticks,
    /// add ids and reward pickup ids (count, then ids). Remembered projectile
    /// ids are not saved and stay out.
    static func appendBoss(_ initial: UInt64, _ boss: BossEncounter) -> UInt64 {
        var digest = fnv1aAppendWord(initial, 0x424F_5353) // "BOSS"
        func append(_ value: Int) {
            digest = fnv1aAppendWord(digest, UInt64(bitPattern: Int64(value)))
        }
        append(boss.arena.originX)
        append(boss.arena.originY)
        append(boss.arena.mirrored ? 1 : 0)
        append(Int(boss.status.rawValue))
        append(boss.health)
        append(boss.position.x)
        append(boss.position.y)
        switch boss.stage {
        case .recover:
            append(0)
        case .windup(let kind):
            append(1)
            append(Int(kind.rawValue))
        case .strike(let kind):
            append(2)
            append(Int(kind.rawValue))
        }
        append(boss.stageTicksRemaining)
        append(boss.patternIndex)
        append(boss.target == nil ? 0 : 1)
        if let target = boss.target {
            append(target.x)
            append(target.y)
        }
        append(boss.hitFlashTicksRemaining)
        for ids in [boss.addIds, boss.rewardPickupIds] {
            append(ids.count)
            for id in ids {
                digest = fnv1aAppendWord(digest, id)
            }
        }
        return digest
    }
}