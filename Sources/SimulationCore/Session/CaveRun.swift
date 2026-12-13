/// A seeded, replayable cave session. All game state advances on completed material ticks.
/// Open-ended descent; the run ends when health reaches 0 (material or fall damage)
/// or when the character falls below the fall limit. Health starts at `maxHealth`
/// (`CaveRun.baseMaxHealth` hit points; 1 in hardcore).
public struct CaveRun {
    public enum Outcome: Equatable, Sendable, CaseIterable {
        case playing
        case died
    }

    /// Cause of the player's death, set at the tick the outcome transitions to .died.
    public enum DamageCause: String, Equatable, Sendable, CaseIterable {
        case contact        // creature contact damage
        case explosion      // explosion damage
        case fire           // standing in fire
        case lava           // standing in lava
        case acid           // standing in acid
        case fallDamage     // fall damage on landing
        case fellBelowLimit // fell below the fall limit
        case fallingIce     // biome hazard: falling ice
        case creatureProjectile // creature-fired projectile
        case poison         // poisoned status damage

        public var displayName: String {
            switch self {
            case .contact: return "crawler contact"
            case .explosion: return "explosion"
            case .fire: return "fire"
            case .lava: return "lava"
            case .acid: return "acid"
            case .fallDamage: return "fall"
            case .fellBelowLimit: return "fell too far"
            case .fallingIce: return "falling ice"
            case .creatureProjectile: return "creature shot"
            case .poison: return "poison"
            }
        }
    }

    public var seed: UInt64
    public let size: CaveWorldSize
    public var world: CaveWorld
    public internal(set) var character: FixtureCharacter
    public private(set) var outcome: Outcome = .playing
    public private(set) var simulation: Simulation

    /// Base player hit-point pool for a new run, before perks.
    public static let baseMaxHealth = 100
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
    /// Lava, acid and fire cells in the body, together, before lava and acid hurt.
    static let minDamagingCells = 2
    /// Per touching body cell and tick.
    static let lavaThousandthsPerCell = 142
    static let acidThousandthsPerCell = 236
    /// Per tick, however many fire cells touch.
    static let fireThousandthsPerTick = 33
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

    public let maxHealth: Int = CaveRun.baseMaxHealth
    /// Player health in thousandths of a hit point, so damage below 1 HP
    /// accumulates exactly. The run ends exactly when it reaches 0.
    public internal(set) var healthThousandths: Int = CaveRun.baseMaxHealth * 1000
    /// Status effects on the player. They count down once per tick outside the
    /// sanctuary and do not follow the player to another level.
    public internal(set) var playerStatuses = StatusSlots()
    /// Whole hit points shown to the player.
    public var health: Int { CaveRun.displayHealth(thousandths: healthThousandths) }
    /// Rounds up, so a living player never shows 0.
    static func displayHealth(thousandths: Int) -> Int { (thousandths + 999) / 1000 }
    /// Gold collected this run (picked up from gold cells and creature drops).
    public private(set) var runGold: Int = 0
    /// Creatures killed this run (alive → dead transitions).
    public private(set) var runKills: Int = 0
    /// Play-time origin in the current level's tick frame (snapshot.tick after init at level 1).
    /// Every new level and the sanctuary restart the tick, so it is rebased to keep elapsed play
    /// time and may then lie "before" tick 0: compare only with wrapping arithmetic (`playTimeTicks`).
    public private(set) var runStartTick: UInt64 = 0
    /// Cause of death, set when outcome transitions to .died.
    public private(set) var causeOfDeath: DamageCause? = nil
    /// Most recent damage source applied this run; set at each damage-application site.
    public private(set) var lastDamageCause: DamageCause? = nil
    /// The player's inventory flask. Session state only (like `runGold`): it is
    /// applied through ordinary enqueued material commands, so it is not part of
    /// the simulation snapshot digest.
    public var flask: Flask = Flask()
    /// Collected cells per material, filled by `collectFluid` and spent by `paintFromPalette`.
    /// Session state: not in the snapshot, its digest, `sessionDigest` or saves; carried across levels.
    public private(set) var materialPalette: [Material: Int] = [:]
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

    /// Chebyshev reach, in cells from the character center, for fluid interaction.
    public static let flaskReach = 3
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
    /// which has no exit band, and once completion has latched; a dead run still publishes the row.
    public var exitBoundaryRow: Int? {
        sanctuaryState == .notInSanctuary && !levelComplete ? exitBandY : nil
    }

    /// Current simulation tick (completed tick count).
    public var currentTick: UInt64 {
        simulation.snapshot.tick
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
    public private(set) var creatures: [Creature] = []
    /// Next creature ID to assign. Starts at 1.
    internal private(set) var nextCreatureId: UInt64 = 1

    /// Loot lying in the world, in spawn (id) order. Not in the snapshot, its
    /// digest or `sessionDigest`; run saves carry it in array order.
    public private(set) var pickups: [PickupEntity] = []
    /// Next pickup ID to assign. Starts at 1.
    internal private(set) var nextPickupId: UInt64 = 1
    /// Most pickups alive at once; spawning past it evicts the oldest.
    public static let maxLivePickups = 24
    /// Collected wand parts, in collection order. Session state like `materialPalette`:
    /// not in the snapshot, its digest, `sessionDigest` or saves; carried across levels.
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
    private var wormExcavationTotals: [UInt64: Int] = [:]
    var globalExcavatedCells: Int = 0
    /// Maximum cells any worm may excavate this run; guarantees >= 50% of world cells stay non-empty.
    var maxGlobalExcavations: Int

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
        WandPerkValues(spellEfficiency: activePerks.contains(.spellEfficiency),
                       quickHands: activePerks.contains(.quickHands))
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
    ///   the world-stamping tick on. Defaults to `.scan`.
    public init(seed: UInt64, width: Int = 1024, height: Int = 512, level: Int = 1, biomeConfig: CaveBiomeConfig? = nil, modifiers: RunModifiers = .none, progressCallback: (@Sendable (SimulationProgress) -> Void)? = nil, schedule: SimulationSchedule = .scan) throws {
        self.seed = seed
        self.size = CaveWorldSize(width: width, height: height)
        self.level = level
        self.modifiers = modifiers
        if modifiers.contains(.hardcore) {
            self.healthThousandths = 1000
        }

        // Mix seed by level for deterministic per-level generation.
        // Level 1 uses raw seed; level >= 2 uses seed mixed with level index.
        let generationSeed = level == 1 ? seed : seed &+ 0x9e3779b97f4a7c15 &* UInt64(level)

        // Determine biome config and name
        let effectiveBiomeConfig = biomeConfig ?? CaveBiomeRoster.config(forLevel: level, height: height)
        let biomeName = CaveBiomeRoster.biomeName(forLevel: level)
        self.biomeName = biomeName

        progressCallback?(SimulationProgress(stage: .worldGen, current: 0, total: 4, message: "Generating cave structure…"))

        let generator = CaveWorldGenerator(seed: generationSeed, width: width, height: height, biomeConfig: effectiveBiomeConfig)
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

        // World integrity: worms may excavate at most enough to leave half the world non-empty.
        // Must compute before any self.* calls since maxGlobalExcavations is a let constant.
        let worldCellCount = width * height
        let initialNonEmptyCount = worldCellCount - world.materialCounts[.empty, default: 0]
        self.maxGlobalExcavations = max(0, initialNonEmptyCount - worldCellCount / 2)

        progressCallback?(SimulationProgress(stage: .worldGen, current: 3, total: 4, message: "Stamping materials…"))
        var simulation = Simulation(seed: seed, schedule: schedule)
        // Enqueue world cells in deterministic order (y then x)
        let sortedCells = world.cells.keys.sorted { $0.y == $1.y ? $0.x < $1.x : $0.y < $1.y }
        for pos in sortedCells {
            try simulation.enqueue(SimulationCommand(tick: 1, position: pos, material: world.cells[pos]!))
        }
        try simulation.advance()
        self.runStartTick = simulation.snapshot.tick

        self.simulation = simulation
        self.character = FixtureCharacter(
            position: world.spawn,
            grounded: false,
            verticalVelocity: 0,
            verticalRemainder: 0
        )

        // Fall limit: 4 cells below the world's bottom extent (actual world boundary)
        // Use world.extents.minY which is the minimum Y of any non-empty cell (includes border walls)
        self.fallLimit = world.extents.minY - 4

        progressCallback?(SimulationProgress(stage: .worldGen, current: 4, total: 4, message: "World generation complete"))

        // Spawn deterministic creatures using the final stamped world for validation.
        progressCallback?(SimulationProgress(stage: .creaturePlacement, current: 0, total: 2, message: "Placing creatures…"))
        if !modifiers.contains(.pacifist) {
            spawnCreatures(layout: layout, termination: termination, materialAt: { x, y in
                world.cells[CellPosition(x: x, y: y)] ?? .empty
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
        for spawn in spawns {
            creatures.append(Creature(id: nextCreatureId, kind: spawn.kind, position: spawn.position))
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
        let bounds = Simulation.coordinateBounds
                func materialAt(_ pos: CellPosition) -> Material { simulation.materialForGameplay(at: pos) }
        let characterBody = creatures.isEmpty ? [] : character.bodyCells

        // Projectiles that traversed a creature body this tick. Each projectile
        // contributes one hit; the path includes the origin and impact cells.
        // Hits and damageBonus are accumulated per damage type so a mixed-type
        // volley in one tick cannot make an earlier hit inherit a later hit's type.
        var projectileHitsByType: [UInt64: [DamageType: Int]] = [:]
        var projectileDamageBonusByType: [UInt64: [DamageType: Int]] = [:]
        // Glass cannon: the player's own hits count a second time. Kept apart so
        // creature-owned shots in the same tick are not doubled.
        var playerHitsByType: [UInt64: [DamageType: Int]] = [:]
        var playerDamageBonusByType: [UInt64: [DamageType: Int]] = [:]
        let glassCannon = activePerks.contains(.glassCannon)
        // Player damage from creature shots that newly crossed the character body.
        let playerBody = simulation.ownerBodyCells
        var shotThousandths = 0
        for path in simulation.lastProjectilePaths {
            var shooterId: UInt64? = nil
            if case .creature(let id, let kind) = path.owner {
                shooterId = id
                if !playerHitProjectileIds.contains(path.projectileId),
                   path.cells.contains(where: playerBody.contains) {
                    shotThousandths += species(for: kind).shotHitPoints * 1000
                    playerHitProjectileIds.append(path.projectileId)
                }
            }
            for creature in creatures where creature.alive && creature.id != shooterId {
                if creature.bodyCells.contains(where: path.cells.contains) {
                    projectileHitsByType[creature.id, default: [:]][path.damageType, default: 0] += 1
                    projectileDamageBonusByType[creature.id, default: [:]][path.damageType, default: 0] += path.damageBonus
                    if glassCannon && path.owner == .player {
                        playerHitsByType[creature.id, default: [:]][path.damageType, default: 0] += 1
                        playerDamageBonusByType[creature.id, default: [:]][path.damageType, default: 0] += path.damageBonus
                    }
                }
            }
        }

        // A shot that is gone cannot cross the body again.
        let liveProjectiles = simulation.projectiles
        playerHitProjectileIds.removeAll { id in !liveProjectiles.contains { $0.id == id } }

        let explosion = simulation.lastExplosionDamage
        var biteThousandths = 0
        var deathIndices: [Int] = []
        var pendingProjectiles: [Creature.ProjectileSpawn] = []
        var pendingExplosions: [Creature.ExplosionSpawn] = []
        // Excavation tracking for this tick (per worm) and persistent totals.
        var excavationTrackerThisTick: [UInt64: Int] = [:]
        var allExcavations: [(creatureId: UInt64, cells: [CellPosition])] = []

        // Iterate over all creatures to handle both advancement (for alive)
        // and death/split logic (for creatures that died this tick or were already dead).
        for index in creatures.indices {
            var creature = creatures[index]
            let wasAlive = creature.alive

            if creature.alive {
                let result = creature.advance(
                    bounds: bounds,
                    materialAt: materialAt,
                    characterPosition: character.position,
                    characterBody: characterBody
                )

                // Material-hazard damage (fire, acid, lava, etc.) applied inside creature.advance.
                if result.materialDamage > 0 {
                    let velocity = CellVelocity(dx: Int8(clamping: creature.velocity.x),
                                                dy: Int8(clamping: creature.velocity.y))
                    simulation.emitCreatureHurtAudio(creatureId: creature.id, position: creature.position,
                                                     damage: result.materialDamage, velocity: velocity, kind: creature.kind)
                }

                // Collect attack outputs from the creature.
                pendingProjectiles.append(contentsOf: result.projectileSpawns)
                pendingExplosions.append(contentsOf: result.explosionSpawns)

                // Collect burrower excavations.
                if let excavations = result.excavations, !excavations.isEmpty {
                    allExcavations.append((creature.id, excavations))
                }

                if creature.alive, let hitsByType = projectileHitsByType[creature.id] {
                    var projectileHurt = false
                    for (type, hits) in hitsByType.sorted(by: { $0.key.rawValue < $1.key.rawValue }) {
                        let bonus = projectileDamageBonusByType[creature.id]?[type] ?? 0
                        let playerHits = playerHitsByType[creature.id]?[type] ?? 0
                        let playerBonus = playerDamageBonusByType[creature.id]?[type] ?? 0
                        let damage = (creature.projectileDamage + bonus) * hits
                            + (creature.projectileDamage + playerBonus) * playerHits
                        let result = creature.applyDamage(damage, type: type,
                                                          source: .projectile, statusSource: .projectile)
                        if result.healthDamage > 0 {
                            projectileHurt = true
                            let velocity = CellVelocity(dx: Int8(clamping: creature.velocity.x),
                                                        dy: Int8(clamping: creature.velocity.y))
                            simulation.emitCreatureHurtAudio(creatureId: creature.id, position: creature.position,
                                                             damage: result.healthDamage, velocity: velocity, kind: creature.kind)
                        }
                        if !creature.alive { break }
                    }
                    if projectileHurt {
                        simulation.emitSpellHitAudio(position: creature.position)
                    }
                    creature.hitFlashTicksRemaining = Creature.hitFlashDurationTicks
                }

                if creature.alive, let explosion {
                    if explosionReachesCreature(dx: creature.center.x - explosion.center.x,
                                                dy: creature.center.y - explosion.center.y,
                                                radius: explosion.radius) {
                        let result = creature.applyDamage(explosion.power, type: explosion.damageType,
                                                          source: .explosion, statusSource: .explosion)
                        if result.healthDamage > 0 {
                            let velocity = CellVelocity(dx: Int8(clamping: creature.velocity.x),
                                                        dy: Int8(clamping: creature.velocity.y))
                            simulation.emitCreatureHurtAudio(creatureId: creature.id, position: creature.position,
                                                             damage: result.healthDamage, velocity: velocity, kind: creature.kind)
                        }
                        creature.hitFlashTicksRemaining = Creature.hitFlashDurationTicks
                    }
                }

                // Apply charge dash movement with solid collision (step along path).
                if let dash = result.chargeDash, creature.alive {
                    let dir = dash.direction
                    var dashPos = creature.position
                    let spec = species(for: creature.kind)
                    let dashDistance = max(1, spec.dashDistance)
                    for _ in 0..<dashDistance {
                        let nextPos = CellPosition(x: dashPos.x + dir, y: dashPos.y)
                        // Stop if out of bounds.
                        if nextPos.x < bounds.lowerBound || nextPos.x > bounds.upperBound { break }
                        // Stop if solid material in the way.
                        let mat = materialAt(nextPos)
                        if mat.blocksCharacter { break }
                        dashPos = nextPos
                    }
                    creature.position = dashPos
                    creature.chargeDirection = nil // (already nil in executeAttack, but be safe)
                }

                // Heal requested: apply to nearby allies now.
                if result.healRequested, creature.alive {
                    let spec = species(for: creature.kind)
                    for allyIndex in creatures.indices where creatures[allyIndex].id != creature.id && creatures[allyIndex].alive {
                        var ally = creatures[allyIndex]
                        let distance = max(abs(creature.center.x - ally.center.x),
                                           abs(creature.center.y - ally.center.y))
                        if distance <= 8 {
                            ally.health = min(ally.maxHealth, ally.health + spec.healAmount)
                            creatures[allyIndex] = ally
                        }
                    }
                }

                // One bite, then a pause that runs down whether or not the
                // creature still touches or can attack.
                if creature.bitePauseRemaining > 0 {
                    creature.bitePauseRemaining -= 1
                }
                if creature.alive, result.contact, !result.attackBlocked, creature.bitePauseRemaining == 0 {
                    let spec = species(for: creature.kind)
                    if spec.biteHitPoints > 0 {
                        let multiplier = creature.statuses[.berserk] != nil ? 2 : 1
                        biteThousandths += multiplier * spec.biteHitPoints * 1000
                        creature.bitePauseRemaining = spec.bitePauseTicks
                    }
                }
            }

            // Death handling: runs for creatures that died this tick (wasAlive && !creature.alive)
            // or were already dead at start of tick (!wasAlive && !creature.alive).
            if !creature.alive {
                // Only process death effects once - use diedThisTick for creatures that died this tick,
                // and a separate flag for creatures that were already dead.
                // For manually killed creatures (tests), we process split on first advanceCreatures call.
                let shouldProcessDeath = wasAlive || (creature.diedThisTick == false && creature.health <= 0)
                if shouldProcessDeath {
                    runKills += 1
                    
                    // Death audio for alive->dead transition (wasAlive && !creature.alive)
                    if wasAlive {
                        let velocity = CellVelocity(dx: Int8(clamping: creature.velocity.x),
                                                    dy: Int8(clamping: creature.velocity.y))
                        simulation.emitCreatureDeathAudio(creatureId: creature.id, position: creature.position, velocity: velocity, kind: creature.kind)
                    }
                    
                    deathIndices.append(index)

                    // Split-on-death: spawn children of this species' split profile.
                    let speciesProfile = species(for: creature.kind).splitProfile
                    if let profile = speciesProfile {
                        let parentPos = creature.position
                        var childrenSpawned = 0
                        for offset in profile.childOffsets where childrenSpawned < profile.childCount {
                            let childPos = CellPosition(x: parentPos.x + offset.x, y: parentPos.y + offset.y)
                            if requestCreatureSpawn(kind: profile.childKind, at: childPos) != nil {
                                childrenSpawned += 1
                            }
                        }
                    }
                    // Mark as processed so we don't double-split if advanceCreatures is called again.
                    creature.diedThisTick = true
                }
            }

            creatures[index] = creature
        }

        // Enforce excavation caps (per-tick per worm, per-worm total, global run cap)
        // and enqueue spell commands for each allowed excavation.
        let perWormPerTickCap = 3
        let perWormTotalCap = 5000
        let nextTick = simulation.snapshot.tick.addingReportingOverflow(1).partialValue
        for (creatureId, cells) in allExcavations {
            for cell in cells {
                guard Simulation.coordinateBounds.contains(cell.x),
                      Simulation.coordinateBounds.contains(cell.y) else { continue }
                let mat = simulation.material(at: cell)
                guard !mat.isIndestructible, !Material.isPassThrough(mat) else { continue }
                let wormTickCount = excavationTrackerThisTick[creatureId, default: 0]
                let wormTotal = wormExcavationTotals[creatureId, default: 0]
                guard wormTickCount < perWormPerTickCap,
                      wormTotal < perWormTotalCap,
                      globalExcavatedCells < maxGlobalExcavations else { continue }
                excavationTrackerThisTick[creatureId] = wormTickCount + 1
                wormExcavationTotals[creatureId] = wormTotal + 1
                globalExcavatedCells += 1
                try? enqueueSpellCommand(SimulationCommand(tick: nextTick, position: cell, material: .empty))
            }
        }

        // Spawn collected projectiles.
        for spawn in pendingProjectiles {
            if let blueprint = RecipeRegistry.blueprintById[spawn.blueprintId] {
                _ = simulation.spawnProjectile(blueprint: blueprint, origin: spawn.origin,
                                               target: spawn.target, owner: spawn.owner)
            }
        }

        // Queue collected explosions (applied next simulation tick).
        for explosion in pendingExplosions {
            simulation.pendingExplosions.append(ExplosionInput(center: explosion.center,
                                                               radius: explosion.radius,
                                                               power: explosion.power))
        }

        spawnDeathOutputs(deathIndices.sorted { creatures[$0].id < creatures[$1].id },
                          deathTick: simulation.snapshot.tick)

        // Player damage, applied after the pass so a creature that died this
        // tick has not bitten. Bites and shots of one tick add up.
        if !activePerks.contains(.meleeImmunity) {
            damagePlayer(thousandths: biteThousandths, cause: .contact)
        }

        // Every blast of this tick that reaches the body, sized by its radius.
        var blastReached = false
        if !character.perkExplosionImmunity {
            var blastThousandths = 0
            for event in simulation.explosionDamageEvents
            where blastReachesBody(center: event.center, radius: event.radius) {
                let hitPoints = min(CaveRun.maxExplosionHitPoints,
                                    CaveRun.explosionHitPointsPerRadiusCell * event.radius)
                blastThousandths += hitPoints * 1000
                blastReached = true
            }
            damagePlayer(thousandths: blastThousandths, cause: .explosion)
        }

        damagePlayer(thousandths: shotThousandths, cause: .creatureProjectile)

        // A blast that reached the body stuns it, unless the tick's damage ended the run.
        if blastReached {
            applyPlayerStatus(StatusEffect(status: .stunned, remainingTicks: CaveRun.blastStunTicks,
                                           source: .explosion, potency: 0))
        }

        // Consume the blasts and projectile paths so they are not reprocessed on
        // subsequent ticks or by standalone calls to advanceCreatures().
        simulation.explosionDamageEvents.removeAll(keepingCapacity: true)
        simulation.lastExplosionDamage = nil
        simulation.lastProjectilePaths.removeAll(keepingCapacity: true)
    }

    /// Whether a blast of `radius` cells around `center` reaches any body cell.
    private func blastReachesBody(center: CellPosition, radius: Int) -> Bool {
        let origin = character.position
        let dx = center.x - min(max(center.x, origin.x), origin.x + FixtureCharacter.width - 1)
        let dy = center.y - min(max(center.y, origin.y), origin.y + FixtureCharacter.height - 1)
        return dx * dx + dy * dy <= radius * radius
    }

    /// Session-level digest for replay verification. `SimulationSnapshot.digest`
    /// covers material/thermal/motion state only (digestVersion 20); creatures are
    /// session state owned by `CaveRun`. This digest folds creature state so a
    /// golden run can verify identical health/armor/statuses at every tick.
    ///
    /// Layout (FNV-1a 64, little-endian words; uses fnv1aAppendWord which
    /// hashes one word per call with a single xor/multiply per word, starting
    /// from offset 0):
    ///   - simulation.snapshot.digest (word)
    ///   - healthThousandths (word)
    ///   - creature count (word)
    ///   - per creature, ascending id:
    ///     id (word), kind index (word), state index (word),
    ///     position.x (word, two's-complement Int64 bit pattern),
    ///     position.y (word, two's-complement Int64 bit pattern),
    ///     direction (word, two's-complement Int64 bit pattern),
    ///     health (word), armor (word),
    ///     damageCooldown (word), stateTicks (word), phase (word), movementPhase (word),
    ///     bitePauseRemaining (word), statuses count (word)
    ///   - per active status, rawValue order:
    ///     status rawValue (word), remainingTicks (word, two's-complement),
    ///     source rawValue (word), potency (word, two's-complement)
    ///   - only while the player has a status: player statuses count (word),
    ///     then per active status the same four words
    public var sessionDigest: UInt64 {
        var digest: UInt64 = 0
        digest = fnv1aAppendWord(digest, simulation.snapshot.digest)
        digest = fnv1aAppendWord(digest, UInt64(healthThousandths))
        digest = fnv1aAppendWord(digest, UInt64(creatures.count))
        for creature in creatures.sorted(by: { $0.id < $1.id }) {
            digest = fnv1aAppendWord(digest, creature.id)
            digest = fnv1aAppendWord(digest, UInt64(Creature.Kind.allCases.firstIndex(of: creature.kind) ?? 0))
            digest = fnv1aAppendWord(digest, UInt64(Creature.State.allCases.firstIndex(of: creature.state) ?? 0))
            // Signed fields are hashed via their two's-complement bit pattern so
            // negative coordinates and direction == -1 do not trap.
            digest = fnv1aAppendWord(digest, UInt64(bitPattern: Int64(creature.position.x)))
            digest = fnv1aAppendWord(digest, UInt64(bitPattern: Int64(creature.position.y)))
            digest = fnv1aAppendWord(digest, UInt64(bitPattern: Int64(creature.direction)))
            digest = fnv1aAppendWord(digest, UInt64(bitPattern: Int64(creature.health)))
            digest = fnv1aAppendWord(digest, UInt64(bitPattern: Int64(creature.armor)))
            // Fields that drive future ticks so replay equality cannot hold while
            // movement/damage diverges.
            digest = fnv1aAppendWord(digest, UInt64(bitPattern: Int64(creature.damageCooldown)))
            digest = fnv1aAppendWord(digest, UInt64(bitPattern: Int64(creature.stateTicks)))
            digest = fnv1aAppendWord(digest, UInt64(bitPattern: Int64(creature.phase)))
            digest = fnv1aAppendWord(digest, UInt64(bitPattern: Int64(creature.movementPhase)))
            digest = fnv1aAppendWord(digest, UInt64(bitPattern: Int64(creature.bitePauseRemaining)))
            digest = fnv1aAppendStatuses(digest, creature.statuses)
        }
        if playerStatuses.count > 0 {
            digest = fnv1aAppendStatuses(digest, playerStatuses)
        }
        return digest
    }

    /// The status count, then four words per active status in rawValue order.
    private func fnv1aAppendStatuses(_ hash: UInt64, _ statuses: StatusSlots) -> UInt64 {
        var digest = fnv1aAppendWord(hash, UInt64(statuses.count))
        for status in CreatureStatus.allCases {
            if let effect = statuses[status] {
                digest = fnv1aAppendWord(digest, UInt64(effect.status.rawValue))
                digest = fnv1aAppendWord(digest, UInt64(bitPattern: Int64(effect.remainingTicks)))
                digest = fnv1aAppendWord(digest, UInt64(effect.source.rawValue))
                digest = fnv1aAppendWord(digest, UInt64(bitPattern: Int64(effect.potency)))
            }
        }
        return digest
    }

    /// FNV-1a 64-bit: xor then multiply by prime, modulo 2^64.
    private func fnv1aAppendWord(_ hash: UInt64, _ word: UInt64) -> UInt64 {
        var h = hash ^ word
        h &*= 0x100000001b3
        return h
    }

    /// Horizontal offsets from the dead creature's center for drop k of a death.
    private static let dropOffsets = [0, 1, -1, 2]

    /// Leaves remains and spawns loot pickups for the creatures at
    /// `deathIndices`, which the caller orders by ascending creature id. A
    /// per-call claimed set keeps same-tick deaths from painting the same cell.
    private mutating func spawnDeathOutputs(_ deathIndices: [Int], deathTick: UInt64) {
        guard !deathIndices.isEmpty else { return }
        let extents = world.extents
        let characterCells = character.bodyCells
        var claimed: Set<CellPosition> = []
        for index in deathIndices {
            let dead = creatures[index]
            let deadSpecies = species(for: dead.kind)
            let remains = CreatureRemains.layout(species: deadSpecies, origin: dead.position) { cell in
                guard cell.x >= extents.minX, cell.x <= extents.maxX,
                      cell.y >= extents.minY, cell.y <= extents.maxY else { return false }
                let material = simulation.materialForGameplay(at: cell)
                guard material == .empty || Material.isPassThrough(material) else { return false }
                guard !characterCells.contains(cell), !claimed.contains(cell) else { return false }
                return !creatures.contains { $0.contains(cell) }
            }
            for cell in remains {
                claimed.insert(cell.position)
            }
            enqueueRemains(remains)

            let lootSeed = LootTable.seed(runSeed: seed, creatureId: dead.id, deathTick: deathTick)
            let drops = LootTable.deathDrops(for: deadSpecies, partLoot: WandPartDropTable.loot(for: dead.kind),
                                             carriedFlask: dead.carriedFlask, seed: lootSeed,
                                             level: level, creatureId: dead.id)
            creatures[index].carriedFlask = nil
            for (k, drop) in drops.enumerated() {
                let x = dead.center.x + CaveRun.dropOffsets[k % CaveRun.dropOffsets.count]
                let y = dead.position.y + dead.height
                let position = CellPosition(x: min(max(x, extents.minX), extents.maxX),
                                            y: min(max(y, extents.minY), extents.maxY))
                appendPickup(drop, at: position)
            }
        }
    }

    /// Writes a death's remains through the ordinary material command path
    /// (tick+1 paint commands, subject to the per-tick command truncation).
    private mutating func enqueueRemains(_ cells: [RemainsCell]) {
        guard !cells.isEmpty else { return }
        let (tick, overflow) = simulation.snapshot.tick.addingReportingOverflow(1)
        guard !overflow else { return }
        for cell in cells {
            try? simulation.enqueue(SimulationCommand(tick: tick, position: cell.position, material: cell.material))
        }
    }

    /// Appends a pickup, evicting the oldest first when `maxLivePickups` are alive.
    private mutating func appendPickup(_ drop: LootDrop, at position: CellPosition) {
        if pickups.count >= CaveRun.maxLivePickups {
            pickups.removeFirst()
        }
        pickups.append(PickupEntity(id: nextPickupId, drop: drop, position: position))
        nextPickupId &+= 1
    }

    /// Moves, collects, and ages pickups, in id order. Fall: one cell down when
    /// the cell below is inside the world and does not block the character.
    /// Collect: within Chebyshev `goldCollectRadius` of the character's body
    /// rect; gold credits `runGold`, a flask fills the player's flask (overflow
    /// lost), a wand part joins `carriedParts`; a collected pickup is removed.
    /// A part is not collected while `maxCarriedParts` are carried.
    /// Blood money raises what a gold pickup pays (`goldPayout`).
    /// Age: removed when its lifetime ends.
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
            if max(dx, dy) <= radius {
                let collected: Bool
                switch pickup.drop {
                case .gold(let amount):
                    let payout = goldPayout(max(0, amount))
                    runGold += payout
                    pendingPlayerAudio.goldCells += payout
                    collected = true
                case .flask(let fill):
                    _ = flask.collect(material: fill.material, cells: fill.cells)
                    collected = true
                case .wandPart(let part):
                    collected = carriedParts.count < CaveRun.maxCarriedParts
                    if collected {
                        carriedParts.append(part)
                    }
                }
                if collected { continue }
            }

            pickup.remainingTicks -= 1
            if pickup.remainingTicks > 0 {
                remaining.append(pickup)
            }
        }
        pickups = remaining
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
        func materialAt(_ pos: CellPosition) -> Material {
            simulation.materialForGameplay(at: pos)
        }
        let body = character.bodyCells
        var goldToCollect: [CellPosition] = []

        let magnetRadius = goldCollectRadius
        // Collect within Chebyshev distance `magnetRadius`
        for cell in body {
            for dx in -magnetRadius...magnetRadius {
                for dy in -magnetRadius...magnetRadius {
                    if dx == 0 && dy == 0 { continue }
                    let neighbor = CellPosition(x: cell.x + dx, y: cell.y + dy)
                    guard Simulation.coordinateBounds.contains(neighbor.x),
                          Simulation.coordinateBounds.contains(neighbor.y) else { continue }
                    if materialAt(neighbor) == .gold {
                        goldToCollect.append(neighbor)
                    }
                }
            }
        }

        let uniqueGold = Set(goldToCollect)
        guard !uniqueGold.isEmpty else { return }

        runGold += uniqueGold.count
        pendingPlayerAudio.goldCells += uniqueGold.count

        let (tick, overflow) = simulation.snapshot.tick.addingReportingOverflow(1)
        guard !overflow else { return }
        for cell in uniqueGold {
            try? simulation.enqueue(SimulationCommand(tick: tick, position: cell, material: .empty))
        }
    }

    /// Advances one tick. Order: collect gold on current snapshot → material tick →
    /// falling-hazard damage → character advance (owns the landing event) →
    /// creature pass (death remains and loot, then bite, blast and shot damage) →
    /// pickups → material damage → player statuses → fall damage → fall-limit
    /// check → level completion (band rule). Death ends the tick at once.
    /// Terminal outcomes freeze further input and paint.
    /// When in sanctuary (sanctuaryState == .inSanctuary), biome hazards do not advance,
    /// the creature pass and pickups are skipped, and the exit-band completion check is not evaluated.
    public mutating func advance(horizontal: Int, jump: Bool, heldJump: Bool = false, activeChunks: ChunkRegion? = nil) throws {
        guard outcome == .playing else { return }

        // Latch: once levelComplete is true, do no further work — no gold, no simulation,
        // no damage, no death — until nextLevel() or exitSanctuary() is called.
        if levelComplete { return }

        // Player sounds play once, after every step and on every early return.
        defer { flushPlayerAudio() }

        // 1. Collect gold touched by the character's body on the current snapshot,
        //     before material physics can move gold cells (e.g. falling).
        collectGold()

        // 2. Material tick — set owner body cells for friendly fire gating before
        //     the projectile pass runs inside Simulation.advance.
        simulation.ownerBodyCells = Set(character.bodyCells)
        try simulation.advance(activeChunks: activeChunks, characterPosition: character.position)

        // 2b. Advance biome hazards (falling ice) on the post-material snapshot — only outside sanctuary.
        //     Hazards fall first, then character moves into their path.
        if sanctuaryState == .notInSanctuary {
            let hazardResult = advanceBiomeHazards(
                hazards: &biomeHazards,
                materialAt: { simulation.materialForGameplay(at: $0) },
                characterBody: character.bodyCells,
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
        try character.advance(snapshot: simulation.snapshot, horizontal: horizontal, jump: jump, heldJump: heldJump)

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
            return
        }

        // 4. Creature pass: AI, hazards, projectile hits, death remains and loot,
        //    then bite, blast and shot damage to the player.
        advanceCreatures()
        if outcome != .playing { return }

        // 4b. Pickups: fall, collection by the character, expiry.
        advancePickups()

        // 5. Material contact: lava, acid and fire cells in the body hurt, and a
        //    run that survives them is burning or poisoned. The fire immunity
        //    perk blocks all of it. A wet player on ice is frozen whatever the perk.
        if !character.perkFireImmunity {
            let cells = CaveRun.hazardCellCounts(origin: character.position) {
                simulation.materialForGameplay(at: $0)
            }
            let damaging = cells.lava + cells.acid + cells.fire >= CaveRun.minDamagingCells
            if damaging {
                damagePlayer(thousandths: cells.lava * CaveRun.lavaThousandthsPerCell, cause: .lava)
                damagePlayer(thousandths: cells.acid * CaveRun.acidThousandthsPerCell, cause: .acid)
            }
            if cells.fire > 0 {
                damagePlayer(thousandths: CaveRun.fireThousandthsPerTick, cause: .fire)
            }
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
        if character.landedThisTick {
            let fallDamage = CaveRun.fallDamage(fallDistanceCells: character.lastLandingFallDistance)
            damagePlayer(thousandths: fallDamage * 1000, cause: .fallDamage)
            if outcome != .playing { return }
        }

        // 7. Fall-limit breach — instant death
        if character.position.y <= fallLimit {
            killPlayer(cause: .fellBelowLimit)
            return
        }

        // 8. Level completion (band rule) — body bottom row at or below extents.minY + height/16.
        //    Only evaluated when playing and not in sanctuary. Death on same tick takes precedence
        //    because the damage steps (4 to 6) and the fall limit (7) return early on death.
        if outcome == .playing && sanctuaryState == .notInSanctuary {
            if character.position.y <= exitBandY {
                levelComplete = true
            }
        }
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
            let mixedSeed = seed &+ 0x9e3779b97f4a7c15 &* UInt64(nextLevelIndex)
            guard var next = try? CaveRun(seed: mixedSeed, width: size.width, height: size.height,
                                          level: nextLevelIndex, biomeConfig: newConfig,
                                          modifiers: modifiers,
                                          schedule: simulation.schedule) else { return nil }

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

        // Generate deterministic shop inventory from unlocked spells + seed + level.
        let shopInventory = SanctuaryShopGenerator.generate(seed: seed, level: level, unlockedSpellIds: unlockedSpellIds)

        // Apply full heal and clear the statuses.
        healthThousandths = effectiveMaxHealth * 1000
        playerStatuses = StatusSlots()

        // Loot left in the cave does not follow the player.
        pickups = []

        // Update world, simulation, character for sanctuary.
        world = sanctuaryWorld
        simulation = Simulation(seed: seed, schedule: simulation.schedule)
        character = FixtureCharacter(position: sanctuaryWorld.spawn)
        fallLimit = sanctuaryWorld.extents.minY - 4 // safety margin below sanctuary room
        biomeName = "sanctuary"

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

        // Set sanctuary state with entered tick (using CaveRun.currentTick getter).
        sanctuaryState = .inSanctuary(
            level: level + 1, // sanctuary sits between current level and next
            shopInventory: shopInventory,
            enteredAtTick: currentTick
        )
    }

    /// Exits the sanctuary, generating the actual next level.
    /// Returns the new CaveRun for the next level, or nil if generation fails.
    public mutating func exitSanctuary() -> CaveRun? {
        guard case .inSanctuary(let sanctuaryLevel, _, _) = sanctuaryState else { return nil }

        // Generate the actual next level.
        let nextLevelIndex = sanctuaryLevel
        let newConfig = CaveBiomeRoster.config(forLevel: nextLevelIndex, height: size.height)
        let mixedSeed = seed &+ 0x9e3779b97f4a7c15 &* UInt64(nextLevelIndex)
        guard var next = try? CaveRun(seed: mixedSeed, width: size.width, height: size.height,
                                      level: nextLevelIndex, biomeConfig: newConfig,
                                      modifiers: modifiers,
                                      schedule: simulation.schedule) else { return nil }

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
            lastDamageCause: lastDamageCause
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
        reapplyActivePerks()  // caps health at new max, idempotent
        character.levitationEnergy = character.effectiveMaxLevitationEnergy
    }

    // MARK: - Public completion entry point (for host launch-argument hook)

    /// Host trigger: forces level completion when playing and not in sanctuary.
    /// Used by the launch-argument hook in the sibling goal `level-complete-transition-wiring`.
    /// Returns true if completion was latched; false if conditions not met.
    @discardableResult
    public mutating func requestLevelComplete() -> Bool {
        guard outcome == .playing, sanctuaryState == .notInSanctuary else { return false }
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
        if pendingPlayerAudio.shownHealthBeforeDamage == nil {
            pendingPlayerAudio.shownHealthBeforeDamage = health
        }
        var amount = thousandths
        if activePerks.contains(.glassCannon) {
            let (tripled, overflowed) = thousandths.multipliedReportingOverflow(by: 3)
            amount = overflowed ? Int.max : tripled / 2 + tripled % 2
        }
        healthThousandths = max(healthThousandths - amount, 0)
        lastDamageCause = cause
        if healthThousandths == 0 {
            killPlayer(cause: cause)
        }
    }

    /// Ends the run with `cause`; the first cause is final.
    mutating func killPlayer(cause: DamageCause) {
        guard outcome == .playing else { return }
        lastDamageCause = cause
        causeOfDeath = cause
        outcome = .died
        simulation.emitPlayerDeathAudio(position: character.cameraCenter)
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

    /// Core-owned purchase API for sanctuary shop offers.
    /// Validates gold, deducts, grants spell/wand to first wand, removes offer from inventory.
    /// Returns .success, .insufficientGold, or .invalidOffer.
    public mutating func purchaseSanctuaryOffer(_ id: String) -> SanctuaryPurchaseResult {
        guard case .inSanctuary(let level, var inventory, let enteredAtTick) = sanctuaryState else {
            return .invalidOffer
        }

        // Find the offer by ID.
        if let spellIndex = inventory.spellOffers.firstIndex(where: { $0.id == id }) {
            let offer = inventory.spellOffers[spellIndex]
            guard runGold >= offer.price else { return .insufficientGold }

            // Deduct gold and grant spell.
            runGold -= offer.price
            if let spell = offer.spell {
                let slot = wands[0].slotIndexForNewSpell
                wands[0].slots[slot] = spell
            }

            // Remove offer from inventory (no restock).
            inventory.spellOffers.remove(at: spellIndex)
            sanctuaryState = .inSanctuary(level: level, shopInventory: inventory, enteredAtTick: enteredAtTick)
            return .success(offer: offer)
        }

        if inventory.wandOffer?.id == id {
            let offer = inventory.wandOffer!
            guard runGold >= offer.price else { return .insufficientGold }

            // Deduct gold and grant wand.
            runGold -= offer.price
            if let wand = offer.wand {
                wands[0] = wand
            }

            // Remove wand offer (nil after purchase, no restock).
            inventory.wandOffer = nil
            sanctuaryState = .inSanctuary(level: level, shopInventory: inventory, enteredAtTick: enteredAtTick)
            return .success(offer: offer)
        }

        return .invalidOffer
    }

    /// Longest fall, in cells, that does no damage. A flat jump (velocity 12
    /// quarter-cells/tick, gravity 1/tick) rises sum(12...1) / 4 = 19.5 cells, so
    /// landing from a jump on flat ground stays below this; the margin also
    /// covers short drops off ledges.
    static let safeFallCells = 24
    /// Cells fallen beyond `safeFallCells` per hit point.
    static let fallCellsPerHitPoint = 5
    /// Falls longer than this are very high: every further cell also costs
    /// `veryHighFallHitPointsPerCell`, so a fall that fits in a 512-cell level
    /// can still kill (a full `baseMaxHealth` pool at 254 cells).
    static let veryHighFallCells = 200
    static let veryHighFallHitPointsPerCell = 1

    /// Fall damage in hit points for `fallDistanceCells` accumulated cells
    /// (`FixtureCharacter.lastLandingFallDistance`). Pure so the curve is
    /// unit-testable. Impact velocity is not used.
    static func fallDamage(fallDistanceCells: Int) -> Int {
        max(0, fallDistanceCells - safeFallCells) / fallCellsPerHitPoint
            + max(0, fallDistanceCells - veryHighFallCells) * veryHighFallHitPointsPerCell
    }

    /// Counts the lava, acid and fire cells in the body rectangle at `origin`.
    /// `ChimeWarden.Hazard` has its own shield rule; the two are not unified.
    static func hazardCellCounts(origin: CellPosition,
                                 materialAt: (CellPosition) -> Material) -> (lava: Int, acid: Int, fire: Int) {
        var counts = (lava: 0, acid: 0, fire: 0)
        for y in origin.y..<(origin.y + FixtureCharacter.height) {
            for x in origin.x..<(origin.x + FixtureCharacter.width) {
                guard Simulation.coordinateBounds.contains(x), Simulation.coordinateBounds.contains(y) else { continue }
                switch materialAt(CellPosition(x: x, y: y)) {
                case .lava: counts.lava += 1
                case .acid: counts.acid += 1
                case .fire: counts.fire += 1
                default: break
                }
            }
        }
        return counts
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

    /// Paints a material for the next tick. Disabled after terminal outcome.
    /// Blocking material cannot be painted into the character body.
    public mutating func paint(_ material: Material, at position: CellPosition) throws {
        guard outcome == .playing,
              !(material.blocksCharacter && character.contains(position)) else { return }
        let (tick, overflow) = simulation.snapshot.tick.addingReportingOverflow(1)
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

        let (nextTick, overflow) = simulation.snapshot.tick.addingReportingOverflow(1)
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

        let (nextTick, overflow) = simulation.snapshot.tick.addingReportingOverflow(1)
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
        let (nextTick, overflow) = simulation.snapshot.tick.addingReportingOverflow(1)
        guard !overflow else { return false }
        do {
            try simulation.enqueue(SimulationCommand(tick: nextTick, position: position, material: material))
        } catch { return false }
        materialPalette[material] = count > 1 ? count - 1 : nil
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
    /// - Returns: `true` if the flask was thrown (had contents); `false` if no-op.
    @discardableResult
    public mutating func throwFlask(at impact: CellPosition) -> Bool {
        guard outcome == .playing, !flask.isEmpty else { return false }
        guard Simulation.coordinateBounds.contains(impact.x),
              Simulation.coordinateBounds.contains(impact.y) else { return false }

        let spilled = flask.pourAll()

        let (nextTick, overflow) = simulation.snapshot.tick.addingReportingOverflow(1)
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
    /// or `nil` if position is invalid.
    public mutating func addCreature(kind: Creature.Kind, at position: CellPosition, direction: Int = 1) -> UInt64? {
        let ext = world.extents
        guard position.x >= ext.minX && position.x <= ext.maxX && position.y >= ext.minY && position.y <= ext.maxY else { return nil }
        let id = nextCreatureId
        nextCreatureId &+= 1
        var c = Creature(id: id, kind: kind, position: position, direction: direction)
        // Ensure the species matches the catalog (for segmented body).
        c.movementStepper = MovementStepperFactory.stepper(for: species(for: kind))
        creatures.append(c)
        return id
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
        // Cap check: count alive creatures
        var aliveCount = 0
        for c in creatures where c.alive { aliveCount += 1 }
        guard aliveCount < maxAliveCreatures else { return nil }

        let speciesEntry = species(for: kind)

        // Bounds check per body rect against world extents
        let ext = world.extents
        for dy in 0..<speciesEntry.height {
            for dx in 0..<speciesEntry.width {
                let cell = CellPosition(x: position.x + dx, y: position.y + dy)
                guard cell.x >= ext.minX && cell.x <= ext.maxX &&
                      cell.y >= ext.minY && cell.y <= ext.maxY else { return nil }
            }
        }

        // Exclude character body overlap
        let characterBody = character.bodyCells
        for dy in 0..<speciesEntry.height {
            for dx in 0..<speciesEntry.width {
                let cell = CellPosition(x: position.x + dx, y: position.y + dy)
                if characterBody.contains(cell) { return nil }
            }
        }

        // Exclude overlap with existing alive creatures
        for existing in creatures where existing.alive {
            let existingSpecies = species(for: existing.kind)
            let overlap = position.x < existing.position.x + existingSpecies.width
                && existing.position.x < position.x + speciesEntry.width
                && position.y < existing.position.y + existingSpecies.height
                && existing.position.y < position.y + speciesEntry.height
            if overlap { return nil }
        }

        let id = nextCreatureId
        nextCreatureId &+= 1
        var c = Creature(id: id, kind: kind, position: position, direction: direction)
        c.movementStepper = MovementStepperFactory.stepper(for: speciesEntry)
        creatures.append(c)
        return id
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
        if biomeName != "sanctuary", playback != nil {
            simulation.emitAmbientBedAudio(biome: biomeName)
        }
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

    /// Test-only: injects projectile paths and explosion damage for damage tests.
    mutating func testInjectDamage(projectilePaths: [(projectileId: UInt64, cells: [CellPosition], damageType: DamageType, damageBonus: Int, owner: ProjectileOwner)],
                                   explosion: ExplosionDamageEvent?) {
        testInjectDamage(projectilePaths: projectilePaths, explosions: explosion.map { [$0] } ?? [])
    }

    /// Test-only: the same with several blasts in one tick, in order.
    mutating func testInjectDamage(projectilePaths: [(projectileId: UInt64, cells: [CellPosition], damageType: DamageType, damageBonus: Int, owner: ProjectileOwner)],
                                   explosions: [ExplosionDamageEvent]) {
        simulation.lastProjectilePaths = projectilePaths
        simulation.explosionDamageEvents = explosions
        simulation.lastExplosionDamage = explosions.last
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
        let tick = simulation.snapshot.tick + 1
        try simulation.enqueue(SimulationCommand(tick: tick, position: position, material: material))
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
        self.outcome = outcome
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
    }

    /// Authored world x 0..<width, y 0..<height. Non-empty cells are stamped as
    /// tick-1 commands in y-then-x order (as on the generated path). No creatures
    /// or biome hazards, one empty wand, goal outside the world. Not saveable:
    /// `makeSaveState` encodes it, but `restore(from:)` rejects the result with
    /// `SaveError.worldMetadataMismatch` because no generator produces this world.
    /// - Throws: `SimulationError.worldGenerationFailed` when width or height is
    ///   outside 8...1024 (never clamped); `SimulationError.positionOutOfBounds`
    ///   for a non-empty cell outside the world or a player body (5×9 from
    ///   `playerPosition`) that does not fit inside it.
    public static func authored(seed: UInt64, width: Int, height: Int,
                                cells: [CellPosition: Material],
                                playerPosition: CellPosition) throws -> CaveRun {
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
        run.runStartTick = simulation.snapshot.tick
        return run
    }

    // MARK: - Save / load

    /// Encodes this cave run using the canonical v7 save format, including
    /// per-cell material motion state.
    /// - Returns: Full file bytes (24-byte NRSV header + v7 payload).
    /// - Throws: `SaveError` for invalid state, size-limit violations, or if
    ///   sanctuary state is active (sanctuary is not persisted).
    @available(*, deprecated, message: "Use CaveRun.makeSaveState(wandRuntime:) for full run state")
    public func encodedCaveRun() throws -> [UInt8] {
        guard sanctuaryState == .notInSanctuary else {
            throw SaveError.sanctuaryActive
        }
        return try SaveCodec().encodeRun(self)
    }

    /// Returns save bytes for this run, or `nil` when `.hardcore` is set.
    /// Hardcore runs cannot be saved or resumed.
    /// - Throws: `SaveError` for size-limit violations or if sanctuary
    ///   state is active (sanctuary is not persisted).
    @available(*, deprecated, message: "Use CaveRun.makeSaveState(wandRuntime:) for full run state")
    public func makeSaveState() throws -> [UInt8]? {
        guard !modifiers.contains(.hardcore) else { return nil }
        guard sanctuaryState == .notInSanctuary else { throw SaveError.sanctuaryActive }
        return try encodedCaveRun()
    }

    /// Replaces this cave run's simulation and character state from a v7 save
    /// blob. Other session fields remain at their current values: like health,
    /// the player's statuses are the current ones and the saved ones are ignored.
    /// - Parameter bytes: A v7 save blob from `encodedCaveRun()`.
    /// - Throws: `SaveError` for any format, version, size, or content
    ///   violation.
    /// - Returns: A new `FixtureCharacter` reconstructed from the save
    ///   (caller should assign to `character`).
    @available(*, deprecated, message: "Use CaveRun.makeSaveState(wandRuntime:) and CaveRun.restore(from:) for full run state")
    public mutating func loadCaveRun(from bytes: [UInt8]) throws -> FixtureCharacter {
        let state = try SaveCodec().decodeRun(bytes)
        try simulation.loadRunSaveState(state)
        seed = state.seed
        character = FixtureCharacter(
            position: state.characterPosition,
            grounded: state.characterGrounded,
            verticalVelocity: state.characterVerticalVelocity,
            verticalRemainder: state.characterVerticalRemainder,
            lastLandingImpactVelocity: state.characterLastLandingImpactVelocity,
            fallStartY: state.characterFallStartY
        )
        return character
    }

    // MARK: - Save / load (full run state)

    /// Assembles the full run state (simulation + character + wands + creatures +
    /// hazards + perks + flask + progression) into a `RunSaveState`.
    /// - Parameter wandRuntime: Runtime state for each wand controller (mana,
    ///   cooldowns, cast state, RNG, modifier queue, pending aim offsets).
    ///   Must be provided in the same order as `wands` (index 0 = active wand).
    /// - Returns: A `RunSaveState` containing all authoritative run fields.
    /// - Throws: `SaveError.sanctuaryActive` if the run is currently in a sanctuary.
    public func makeSaveState(wandRuntime: [WandController.WandRuntimeState]) throws -> RunSaveState? {
        guard !modifiers.contains(.hardcore) else { return nil }
        guard case SanctuaryState.notInSanctuary = sanctuaryState else {
            throw SaveError.sanctuaryActive
        }
        let codec = SaveCodec()
        return codec.runSaveState(from: self, wandRuntimes: wandRuntime)
    }

    /// Restores a fully decoded `RunSaveState` into a new `CaveRun`.
    /// Reconstructs simulation, character, creatures, wands, hazards, perks,
    /// flask, progression, and world metadata. Validates world metadata
    /// against `CaveWorldGenerator` output.
    /// - Parameter state: A `RunSaveState` from `SaveCodec.decodeRun`.
    /// - Parameter schedule: How the restored simulation runs its material
    ///   pass. Saves do not store a schedule. Defaults to `.scan`.
    /// - Returns: A fully initialized `CaveRun` ready to advance().
    /// - Throws: `SaveError.worldMetadataMismatch` if world metadata doesn't match
    ///   the generated world. Other `SaveError` cases for decoding failures.
    public static func restore(from state: RunSaveState, schedule: SimulationSchedule = .scan) throws -> CaveRun {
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
        // Each wand's runtime nextSlotIndex must be < capacity
        guard state.wandRuntimes.count == state.wands.count else {
            throw SaveError.wandCountOutOfRange(count: state.wandRuntimes.count, min: bounds.minWandCount, max: bounds.maxWandCount)
        }
        for (wandIndex, wandRuntime) in state.wandRuntimes.enumerated() {
            let capacity = Int(state.wands[wandIndex].capacity)
            guard wandRuntime.nextSlotIndex >= bounds.minNextSlotIndex && wandRuntime.nextSlotIndex < capacity else {
                throw SaveError.wandNextSlotIndexOutOfRange(index: wandRuntime.nextSlotIndex, capacity: capacity)
            }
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
        // negative/zero bounds from trapping in BiomeHazard.bodyCells loops.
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

        // Validate world metadata against generator output.
        // Match `CaveRun.init`'s per-level seed mixing: level 1 uses the raw seed,
        // level >= 2 mixes the seed with the level index. Restoring with the raw
        // seed would regenerate a different world (mismatched goal) for levels > 1.
        let biomeConfig = CaveBiomeRoster.config(forLevel: state.level, height: state.worldHeight)
        let generationSeed = state.level == 1
            ? state.seed
            : state.seed &+ 0x9e3779b97f4a7c15 &* UInt64(state.level)
        let generator = CaveWorldGenerator(
            seed: generationSeed,
            width: state.worldWidth,
            height: state.worldHeight,
            biomeConfig: biomeConfig
        )
        let generatedWorld = generator.generate()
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
        let simulation = Simulation(
            seed: state.seed,
            tick: state.tick,
            randomState: state.randomState,
            worldRect: worldRect,
            chunksWithMotion: chunksDict,
            commands: commandsDict,
            schedule: schedule
        )
        // Verify digest matches stored digest using the persisted-state digest (excludes rigid bodies).
        let codec = SaveCodec()
        let recomputedDigest = codec.computeV4Digest(
            seed: state.seed,
            tick: state.tick,
            randomState: state.randomState,
            chunks: state.chunks
        )
        guard recomputedDigest == state.storedDigest else {
            throw SaveError.digestMismatch(stored: state.storedDigest, recomputed: recomputedDigest)
        }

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

        // Reconstruct wands (loadout).
        result.wands = state.wands.map { wandState in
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
            return Wand(
                slots: slots,
                activeSlotIndex: Int(wandState.activeSlotIndex),
                capacity: Int(wandState.capacity),
                castDelayTicks: wandState.castDelayTicks,
                rechargeTimeTicks: wandState.rechargeTimeTicks,
                manaMax: wandState.manaMax,
                manaRegenPerTick: wandState.manaRegenPerTick,
                spreadDegrees: wandState.spreadDegrees
            )
        }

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

        // Sanctuary state is not persisted; always reset to notInSanctuary.
        result.sanctuaryState = .notInSanctuary

        return result
    }
}