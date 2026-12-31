/// Complete serialized state for a Cave Run (run save format).
///
/// Mirrors the run wire format field-by-field. All types are `Equatable` + `Sendable`.
/// Canonical traversal orders are enforced by `SaveCodec.encodeRun`/`decodeRun`.
public struct RunSaveState: Equatable, Sendable {
    /// Validation bounds used by `SaveCodec.decodeRun` and `CaveRun.restore`.
    /// Derived from runtime limits so valid game saves are never rejected.
    public struct ValidationBounds: Sendable {
        public static let minWandCount = 1
        public static let maxWandCount = SaveCodec.maximumWandCount
        public static let minLevel = 1
        
        // Minimum world dimensions where all 8 biome specs produce valid bands
        // (smallest proportion is 0.25; height 3 gives 1 cell in 3 bands, remainder distributes)
        public static let minWorldHeight = 3
        public static let minWorldWidth = 3
        
        // Maximum world dimensions: maximumChunkCount (1024) * chunkSize (64) = 65536
        public static let maxWorldWidth = SaveCodec.maximumChunkCount * SimulationGrid.chunkSize
        public static let maxWorldHeight = SaveCodec.maximumChunkCount * SimulationGrid.chunkSize
        
        public static let minFlaskCount = 0
        public static let maxFlaskCount = 16 // Flask.defaultCapacity
        public static let minNextSlotIndex = 0
        
        // Hazard size capped at chunk size (64) — game only spawns 1x1 hazards
        public static let minHazardSize = 1
        public static let maxHazardSize = SimulationGrid.chunkSize
        
        public static let minChunkEncodingBytes = 8 // minimum bytes per chunk (header only)

        /// Longest saved wand part id, in UTF-8 bytes.
        public static let maxPartIdBytes = 64
    }

    /// Fails closed on a pickup list no live run can hold. Shared by
    /// `SaveCodec.decodeRun`, `SaveCodec.encodeRun` and `CaveRun.restore`;
    /// the first failure throws.
    static func validatePickups(_ pickups: [PickupEntity], nextPickupId: UInt64,
                                extents: CaveWorldExtents) throws {
        guard pickups.count <= CaveRun.maxLivePickups else {
            throw SaveError.oversizedCount(field: .pickups, declared: pickups.count,
                                           limit: CaveRun.maxLivePickups)
        }
        guard nextPickupId >= 1 else {
            throw SaveError.invalidGameplayField(.nextPickupId)
        }
        let amounts = 1...Int(Int32.max)
        for pickup in pickups {
            switch pickup.drop {
            case .gold(let amount):
                guard amounts.contains(amount) else {
                    throw SaveError.invalidPickup(id: pickup.id, field: .goldAmount)
                }
            case .flask(let fill):
                guard Flask.isCollectible(fill.material) else {
                    throw SaveError.invalidPickup(id: pickup.id, field: .flaskMaterial)
                }
                guard amounts.contains(fill.cells) else {
                    throw SaveError.invalidPickup(id: pickup.id, field: .flaskCells)
                }
            case .wandPart(let part):
                guard part.flags.rawValue & ~WandPartFlags.allKnown.rawValue == 0 else {
                    throw SaveError.invalidPickup(id: pickup.id, field: .partFlags)
                }
                guard (1...ValidationBounds.maxPartIdBytes).contains(part.partId.utf8.count) else {
                    throw SaveError.invalidPickup(id: pickup.id, field: .partId)
                }
            }
            guard pickup.position.x >= extents.minX, pickup.position.x <= extents.maxX,
                  pickup.position.y >= extents.minY, pickup.position.y <= extents.maxY else {
                throw SaveError.invalidPickup(id: pickup.id, field: .position)
            }
            guard pickup.remainingTicks >= 1, pickup.remainingTicks <= PickupEntity.lifetimeTicks else {
                throw SaveError.invalidPickup(id: pickup.id, field: .remainingTicks)
            }
        }
        var seen: Set<UInt64> = []
        var duplicates: Set<UInt64> = []
        for pickup in pickups where !seen.insert(pickup.id).inserted {
            duplicates.insert(pickup.id)
        }
        guard duplicates.isEmpty else {
            throw SaveError.duplicatePickupIds(ids: duplicates.sorted())
        }
        for (previous, pickup) in zip(pickups, pickups.dropFirst()) where pickup.id < previous.id {
            throw SaveError.invalidPickup(id: pickup.id, field: .idOrder)
        }
        if let last = pickups.last, last.id >= nextPickupId {
            throw SaveError.invalidPickup(id: last.id, field: .idNotBelowNextPickupId)
        }
    }

    /// Fails closed on a wand's shape no live wand can have. Shared by the wand
    /// entries of the loadout and of the sanctuary shop's wands, in the order the
    /// reader meets the fields.
    static func validateWandShape(capacity: Int, activeSlotIndex: Int, slotCount: Int) throws {
        guard slotCount == capacity else {
            throw SaveError.invalidGameplayField(.wandSlotCount)
        }
        guard capacity >= 1 && capacity <= SaveCodec.maximumSpellSlots else {
            throw SaveError.invalidGameplayField(.wandCapacity)
        }
        guard activeSlotIndex < capacity else {
            throw SaveError.wandActiveSlotIndexOutOfRange(index: activeSlotIndex, capacity: capacity)
        }
    }

    /// Fails closed on a next slot no live wand can have. While the last slot
    /// casts, and through the recharge after it, the next slot is the capacity;
    /// an idle wand casts from its next slot, so there it must name one.
    /// Shared by `SaveCodec.decodeRun` and `CaveRun.restore`.
    static func validateNextSlotIndex(_ index: Int, castState: WandController.CastState, capacity: Int) throws {
        let limit = castState == .idle ? capacity - 1 : capacity
        guard index >= ValidationBounds.minNextSlotIndex && index <= limit else {
            throw SaveError.wandNextSlotIndexOutOfRange(index: index, capacity: capacity)
        }
    }

    /// Fails closed on wand parts no live run can hold: at most
    /// `CaveRun.maxCarriedParts` carried, every carried or installed part with
    /// a known tier, known flag bits and a bounded id, and each installed part
    /// of its slot's type. Shared by `SaveCodec.decodeRun`,
    /// `SaveCodec.encodeRun` and `CaveRun.restore`.
    static func validateWandParts(carried: [WandPart.SaveState], wands: [WandSaveState]) throws {
        guard carried.count <= CaveRun.maxCarriedParts else {
            throw SaveError.oversizedCount(field: .carriedParts, declared: carried.count,
                                           limit: CaveRun.maxCarriedParts)
        }
        let records = wands.compactMap(\.installedParts)
        for part in carried + records.flatMap(\.inSlotOrder) {
            guard part.tier <= WandPartStats.maximumTier else {
                throw SaveError.invalidGameplayField(.wandPartTier)
            }
            guard part.flags.rawValue & ~WandPartFlags.allKnown.rawValue == 0 else {
                throw SaveError.invalidGameplayField(.wandPartFlags)
            }
            guard (1...ValidationBounds.maxPartIdBytes).contains(part.partId.utf8.count) else {
                throw SaveError.invalidGameplayField(.wandPartId)
            }
        }
        for record in records {
            guard record.core.partType == .core, record.grip.partType == .grip,
                  record.emitter.partType == .emitter else {
                throw SaveError.invalidGameplayField(.installedPartSlot)
            }
        }
    }

    /// Fails closed on a sanctuary block no live run can hold. Shared by
    /// `SaveCodec.decodeRun`, `SaveCodec.encodeRun` and `CaveRun.restore`;
    /// the first failure throws. `nil` (not in the sanctuary) is always valid.
    /// `activePerks` are the run's perks: an untaken offer is never one of them
    /// and the taken perk always is.
    static func validateSanctuary(_ sanctuary: SanctuarySaveState?, seed: UInt64, level: Int,
                                  tick: UInt64, modifiers: RunModifiers,
                                  activePerks: Set<PerkType>) throws {
        guard let sanctuary else { return }
        guard !modifiers.contains(.hardcore), !modifiers.contains(.noSanctuary) else {
            throw SaveError.invalidGameplayField(.sanctuaryModifiers)
        }
        guard sanctuary.level == level + 1 else {
            throw SaveError.invalidGameplayField(.sanctuaryLevel)
        }
        guard sanctuary.enteredAtTick <= tick else {
            throw SaveError.invalidGameplayField(.sanctuaryEnteredAtTick)
        }
        guard sanctuary.generationSeed == seed else {
            throw SaveError.invalidGameplayField(.sanctuaryGenerationSeed)
        }
        guard (0...SanctuaryVisit.maximumRerollIndex).contains(sanctuary.rerollIndex) else {
            throw SaveError.invalidGameplayField(.sanctuaryRerollIndex)
        }
        try validateShopOffers(sanctuary.offers, perkChoice: sanctuary.perkChoice, activePerks: activePerks)
        try validatePerkChoice(sanctuary.perkChoice, activePerks: activePerks)
    }

    /// Fails closed on shop offers no live visit can hold: at most
    /// `SanctuarySaveState.maximumOffers`, grouped in kind order with no kind
    /// above its generator count, distinct ids, 32-bit prices, and payloads the
    /// generator can draw. A shop perk is never this visit's free choice nor
    /// `craftAnywhere`, and never a perk the run already holds.
    private static func validateShopOffers(_ offers: [SanctuaryOfferSaveState], perkChoice: SanctuaryPerkChoice,
                                           activePerks: Set<PerkType>) throws {
        let maximumOffers = SanctuarySaveState.maximumOffers
        guard offers.count <= maximumOffers else {
            throw SaveError.oversizedCount(field: .sanctuaryOffers, declared: offers.count, limit: maximumOffers)
        }
        let kinds = offers.map(\.kind)
        guard zip(kinds, kinds.dropFirst()).allSatisfy({ $0 <= $1 }),
              SanctuaryShopItem.Kind.allCases.allSatisfy({ kind in
                  kinds.filter { $0 == kind }.count <= SanctuaryShopGenerator.maximumCount(of: kind)
              }) else {
            throw SaveError.invalidGameplayField(.sanctuaryOfferKind)
        }
        guard Set(offers.map(\.offerId)).count == offers.count else {
            throw SaveError.invalidGameplayField(.sanctuaryOfferId)
        }
        let prices = 0...Int(Int32.max)
        guard offers.allSatisfy({ prices.contains($0.price) }) else {
            throw SaveError.invalidGameplayField(.sanctuaryOfferPrice)
        }
        for offer in offers {
            switch offer.payload {
            case .spell(let blueprintId):
                guard RecipeRegistry.blueprintById[blueprintId] != nil else {
                    throw SaveError.invalidBlueprintId(blueprintId)
                }
            case .wand(let ordinal, let wand):
                guard (0..<SanctuaryShopGenerator.wandCount).contains(ordinal) else {
                    throw SaveError.invalidGameplayField(.sanctuaryOfferPayload)
                }
                try validateWandShape(capacity: Int(wand.capacity), activeSlotIndex: Int(wand.activeSlotIndex),
                                      slotCount: wand.slots.count)
                for spell in wand.slots.compactMap({ $0 })
                where RecipeRegistry.blueprintById[spell.blueprintId] == nil {
                    throw SaveError.invalidBlueprintId(spell.blueprintId)
                }
                // A shop wand is not assembled, and its entry has no place for a record.
                guard wand.installedParts == nil else {
                    throw SaveError.invalidGameplayField(.sanctuaryOfferPayload)
                }
            case .flaskFill(let ordinal, let fill):
                guard (0..<SanctuaryShopGenerator.flaskFillCount).contains(ordinal),
                      Flask.isCollectible(fill.material),
                      SanctuaryShopGenerator.flaskFillCellRange.contains(fill.cells) else {
                    throw SaveError.invalidGameplayField(.sanctuaryOfferPayload)
                }
            case .perk(let perk):
                guard perk != .craftAnywhere, !perkChoice.offers.contains(perk) else {
                    throw SaveError.invalidGameplayField(.sanctuaryOfferPayload)
                }
                guard !activePerks.contains(perk) else {
                    throw SaveError.invalidGameplayField(.sanctuaryPerkOfferActive)
                }
            }
        }
    }

    /// Fails closed on a perk choice no live visit can hold: at most
    /// `PerkGenerator.offerCount` distinct offers, none of them held before the
    /// take, and a taken perk that is an offer and held. The saved offers
    /// decode through `PerkType.allCases`, so their indices are known to be valid.
    private static func validatePerkChoice(_ choice: SanctuaryPerkChoice, activePerks: Set<PerkType>) throws {
        let maximumOffers = SanctuarySaveState.maximumPerkOffers
        guard choice.offers.count <= maximumOffers else {
            throw SaveError.oversizedCount(field: .sanctuaryPerkOffers,
                                           declared: choice.offers.count, limit: maximumOffers)
        }
        guard Set(choice.offers).count == choice.offers.count else {
            throw SaveError.invalidGameplayField(.sanctuaryPerkOffer)
        }
        guard let taken = choice.taken else {
            guard choice.offers.allSatisfy({ !activePerks.contains($0) }) else {
                throw SaveError.invalidGameplayField(.sanctuaryPerkOfferActive)
            }
            return
        }
        guard choice.offers.contains(taken), activePerks.contains(taken) else {
            throw SaveError.invalidGameplayField(.sanctuaryPerkTaken)
        }
    }

    /// Ids a restored level may still hand out before its allocator would
    /// wrap: `validateCreatureIds` rejects a saved `nextCreatureId` above
    /// `UInt64.max - creatureIdHeadroom`. A live run starts at 1 and resets
    /// on every level change, so no saved run comes near it.
    static let creatureIdHeadroom: UInt64 = 1 << 32

    /// Fails closed on creature ids no live run can hold: every id is unique
    /// and below `nextCreatureId`, and `nextCreatureId` leaves
    /// `creatureIdHeadroom` ids before `UInt64.max`, so no later spawn or split
    /// reuses one or wraps. Checks run in that order, the last one even with
    /// no creatures. Shared by `SaveCodec.decodeRun` and `CaveRun.restore`.
    static func validateCreatureIds(_ ids: [UInt64], nextCreatureId: UInt64) throws {
        var seen: Set<UInt64> = []
        var duplicates: Set<UInt64> = []
        for id in ids where !seen.insert(id).inserted {
            duplicates.insert(id)
        }
        guard duplicates.isEmpty else {
            throw SaveError.duplicateCreatureIds(ids: duplicates.sorted())
        }
        guard ids.allSatisfy({ $0 < nextCreatureId }) else {
            throw SaveError.invalidGameplayField(.nextCreatureId)
        }
        guard nextCreatureId <= UInt64.max - creatureIdHeadroom else {
            throw SaveError.invalidGameplayField(.nextCreatureId)
        }
    }

    /// Fails closed on relation state that refers to no creature: a pack id is
    /// the id of a saved creature (a dead leader stays saved until the level
    /// changes), and a locked target is a living saved creature other than the
    /// holder. Shared by `SaveCodec` encode and decode and `CaveRun.restore`.
    static func validateCreatureRelations(_ creatures: [CreatureSaveState]) throws {
        let ids = Set(creatures.map(\.id))
        let livingIds = Set(creatures.filter { $0.state != .dead && $0.health > 0 }.map(\.id))
        for creature in creatures {
            if let packId = creature.packId, !ids.contains(packId) {
                throw SaveError.invalidGameplayField(.creaturePackId)
            }
            if let lockedId = creature.lockedTargetId, lockedId == creature.id || !livingIds.contains(lockedId) {
                throw SaveError.invalidGameplayField(.creatureLockedTargetId)
            }
        }
    }

    /// Seed used for world generation and global RNG.
    public let seed: UInt64
    /// Completed simulation tick count.
    public let tick: UInt64
    /// Global simulation RNG state (SplitMix64).
    public let randomState: UInt64
    /// Material digest of the completed world state (FNV-1a over chunks).
    public let storedDigest: UInt64

    // MARK: - World
    /// All live chunks in canonical (y, x) order, non-empty cells only with thermal state.
    public let chunks: [ChunkSnapshot]

    // MARK: - Commands
    /// Future commands grouped by tick, enqueue order preserved within each tick.
    public let commands: [UInt64: [SimulationCommand]]

    // MARK: - Liquid Flow Field
    /// The completed tick's per-chunk liquid flow velocities in (chunkY, chunkX)
    /// order; part of the persisted digest.
    public let chunkFlows: [ChunkFlowVelocity]

    // MARK: - Debris
    /// The live debris and the next debris id; not part of the persisted digest.
    public let debris: DebrisState

    // MARK: - Character
    public let characterPosition: CellPosition
    public let characterGrounded: Bool
    public let characterVerticalVelocity: Int
    public let characterVerticalRemainder: Int
    public let characterLastLandingImpactVelocity: Int
    /// Y cell the current fall is measured from (`FixtureCharacter.fallStartY`);
    /// nil while grounded. Saved so a run restored mid-fall charges the whole fall.
    public let characterFallStartY: Int?

    // MARK: - Run Progression
    /// Player health in thousandths of a hit point.
    public let healthThousandths: UInt32
    public let runGold: UInt32
    public let runKills: UInt32
    public let level: Int
    public let biomeName: String
    public let outcome: CaveRun.Outcome
    public let causeOfDeath: CaveRun.DamageCause?
    public let lastDamageCause: CaveRun.DamageCause?
    /// Statuses on the player, one slot per kind.
    public let playerStatuses: StatusSlots
    public let runStartTick: UInt64
    public let fallLimit: Int
    public let nextCreatureId: UInt64
    public let maxGlobalExcavations: Int
    public let globalExcavatedCells: Int
    public let wormExcavations: [WormExcavationEntry]

    // MARK: - Perks
    public let activePerks: [PerkType]

    // MARK: - Flask
    public let flaskCapacity: Int
    public let flaskContents: [FlaskContentEntry]  // sorted by material.rawValue

    // MARK: - Wands (loadout)
    public let wands: [WandSaveState]

    // MARK: - Wand Runtime (parallel to wands)
    public let wandRuntimes: [WandController.WandRuntimeState]

    // MARK: - World Metadata
    public let worldWidth: Int
    public let worldHeight: Int
    public let worldSpawn: CellPosition
    public let worldExtentsMinX: Int
    public let worldExtentsMinY: Int
    public let worldExtentsMaxX: Int
    public let worldExtentsMaxY: Int

    // MARK: - Creatures
    public let creatures: [CreatureSaveState]

    // MARK: - Biome Hazards
    public let biomeHazards: [BiomeHazardSaveState]

    // MARK: - Next Hazard ID
    public let nextHazardId: UInt64

    // MARK: - Run Modifiers
    public let modifiers: RunModifiers

    // MARK: - Pickups
    /// Live pickups in id order.
    public let pickups: [PickupEntity]
    /// Next pickup id the run will assign.
    public let nextPickupId: UInt64

    // MARK: - Sanctuary
    /// The open shop of a run saved in the sanctuary; `nil` on a level.
    public let sanctuary: SanctuarySaveState?

    // MARK: - Boss
    /// The boss fight of the level; `nil` on a level without one.
    public let boss: BossSaveState?

    // MARK: - Wand Parts
    /// Carried wand parts in collection order, unclamped.
    public let carriedParts: [WandPart.SaveState]

    /// Whether a run save needs the wand parts block.
    var hasWandParts: Bool {
        !carriedParts.isEmpty || wands.contains { $0.installedParts != nil }
    }

    public init(
        seed: UInt64,
        tick: UInt64,
        randomState: UInt64,
        storedDigest: UInt64,
        chunks: [ChunkSnapshot],
        commands: [UInt64: [SimulationCommand]],
        chunkFlows: [ChunkFlowVelocity],
        characterPosition: CellPosition,
        characterGrounded: Bool,
        characterVerticalVelocity: Int,
        characterVerticalRemainder: Int,
        characterLastLandingImpactVelocity: Int,
        characterFallStartY: Int? = nil,
        healthThousandths: UInt32,
        runGold: UInt32,
        runKills: UInt32,
        level: Int,
        biomeName: String,
        outcome: CaveRun.Outcome,
        causeOfDeath: CaveRun.DamageCause?,
        lastDamageCause: CaveRun.DamageCause?,
        playerStatuses: StatusSlots = StatusSlots(),
        runStartTick: UInt64,
        fallLimit: Int,
        nextCreatureId: UInt64,
        maxGlobalExcavations: Int,
        globalExcavatedCells: Int,
        wormExcavations: [WormExcavationEntry],
        activePerks: [PerkType],
        flaskCapacity: Int,
        flaskContents: [FlaskContentEntry],
        wands: [WandSaveState],
        wandRuntimes: [WandController.WandRuntimeState],
        worldWidth: Int,
        worldHeight: Int,
        worldSpawn: CellPosition,
        worldExtentsMinX: Int,
        worldExtentsMinY: Int,
        worldExtentsMaxX: Int,
        worldExtentsMaxY: Int,
        creatures: [CreatureSaveState],
        biomeHazards: [BiomeHazardSaveState],
        nextHazardId: UInt64,
        modifiers: RunModifiers = .none,
        pickups: [PickupEntity] = [],
        nextPickupId: UInt64 = 1,
        sanctuary: SanctuarySaveState? = nil,
        debris: DebrisState = DebrisState(),
        boss: BossSaveState? = nil,
        carriedParts: [WandPart.SaveState] = []
    ) {
        self.seed = seed
        self.tick = tick
        self.randomState = randomState
        self.storedDigest = storedDigest
        self.chunks = chunks
        self.commands = commands
        self.chunkFlows = chunkFlows
        self.characterPosition = characterPosition
        self.characterGrounded = characterGrounded
        self.characterVerticalVelocity = characterVerticalVelocity
        self.characterVerticalRemainder = characterVerticalRemainder
        self.characterLastLandingImpactVelocity = characterLastLandingImpactVelocity
        self.characterFallStartY = characterFallStartY
        self.healthThousandths = healthThousandths
        self.runGold = runGold
        self.runKills = runKills
        self.level = level
        self.biomeName = biomeName
        self.outcome = outcome
        self.causeOfDeath = causeOfDeath
        self.lastDamageCause = lastDamageCause
        self.playerStatuses = playerStatuses
        self.runStartTick = runStartTick
        self.fallLimit = fallLimit
        self.nextCreatureId = nextCreatureId
        self.maxGlobalExcavations = maxGlobalExcavations
        self.globalExcavatedCells = globalExcavatedCells
        self.wormExcavations = wormExcavations
        self.activePerks = activePerks
        self.flaskCapacity = flaskCapacity
        self.flaskContents = flaskContents
        self.wands = wands
        self.wandRuntimes = wandRuntimes
        self.worldWidth = worldWidth
        self.worldHeight = worldHeight
        self.worldSpawn = worldSpawn
        self.worldExtentsMinX = worldExtentsMinX
        self.worldExtentsMinY = worldExtentsMinY
        self.worldExtentsMaxX = worldExtentsMaxX
        self.worldExtentsMaxY = worldExtentsMaxY
        self.creatures = creatures
        self.biomeHazards = biomeHazards
        self.nextHazardId = nextHazardId
        self.modifiers = modifiers
        self.pickups = pickups
        self.nextPickupId = nextPickupId
        self.sanctuary = sanctuary
        self.debris = debris
        self.boss = boss
        self.carriedParts = carriedParts
    }
}
