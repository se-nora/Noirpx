/// Count fields whose declared values can exceed the codec's allocation caps.
public enum SaveCountField: Equatable, Sendable {
    case chunks, cellEntries, commands, pulseFlashCells
    /// Creature count exceeds maximumCreatureCount.
    case creatures
    /// Wand count exceeds maximumWandCount.
    case wands
    /// Biome hazard count exceeds maximumHazardCount.
    case hazards
    /// Pickup count exceeds `CaveRun.maxLivePickups`.
    case pickups
    /// Sanctuary offer count exceeds the shop's largest stock.
    case sanctuaryOffers
    /// Sanctuary perk offer count exceeds the generator's offer count.
    case sanctuaryPerkOffers
    /// Creature-relations entry count exceeds the saved creature count.
    case creatureRelations
    /// Boss add id count exceeds `BossEncounter.maxAdds`.
    case bossAdds
    /// Boss reward id count exceeds the number of reward drops.
    case bossRewards
    /// Carried wand part count exceeds `CaveRun.maxCarriedParts`.
    case carriedParts
}

/// Gameplay block fields whose decoded values can violate the run's invariants.
public enum SaveField: Equatable, Sendable {
    case runSeed, courseRange, coursePosition, characterPosition, characterGrounded, characterMotion
    case wardenPosition, wardenDirection, wardenPhase, outcome, collected
    case health, facing, pulseCooldown, damageCooldown, damageSource
    case ventCooling, pulseFlash
    // Biome validation fields
    /// The saved biome name is not valid UTF-8.
    case biomeName
    /// A saved biome hazard's kind is not valid UTF-8.
    case biomeHazardKind
    // Wand loadout validation fields (added for save-decode-hardening)
    case wandCapacity, wandActiveSlotIndex, wandSlotCount, wandCastState, wandNextSlotIndex
    /// A wand slot's saved blueprint id is not valid UTF-8.
    case wandSlotBlueprintId
    /// A saved entry of a wand's modifier queue is not valid UTF-8.
    case wandModifierQueue
    // Perk validation field
    case perkType
    // Creature status validation fields
    /// The saved creature kind is not valid UTF-8.
    case creatureKind
    /// The saved creature state is unknown or not valid UTF-8.
    case creatureStatus
    case creatureStatusSource
    case creatureBitePause
    /// A worm without a segment, with more than its species has or with one
    /// outside the coordinate range, or a segmented body on any other creature.
    case creatureSegments
    /// A creature's velocity is longer than its longest single move.
    case creatureVelocity
    // A living wand creature: its wand state is not saved.
    case creatureWand
    // Player status validation fields
    case playerStatus, playerStatusSource
    // Pickup allocator validation field
    case nextPickupId
    /// A saved creature id is not below the creature allocator.
    case nextCreatureId
    // Sanctuary block validation fields
    /// The block's level is not the run's level plus one.
    case sanctuaryLevel
    /// The block's entry tick is after the run's tick.
    case sanctuaryEnteredAtTick
    /// The block's shop seed is not the run seed.
    case sanctuaryGenerationSeed
    /// An offer price is negative or does not fit a saved 32-bit price.
    case sanctuaryOfferPrice
    /// Offer ids repeat, or a live offer's id does not derive from its content.
    case sanctuaryOfferId
    /// An offer's kind byte is unknown, the offers are not grouped in kind
    /// order, or a kind holds more offers than the shop generates.
    case sanctuaryOfferKind
    /// An offer's payload is out of range: a wand or flask-fill ordinal, a
    /// flask liquid or cell count, a perk the shop never sells, a legacy
    /// block's wand flag or index, or a spell id that is not valid UTF-8.
    case sanctuaryOfferPayload
    /// The run's modifiers never reach a sanctuary (hardcore, no sanctuary).
    case sanctuaryModifiers
    /// The perk offers repeat a perk.
    case sanctuaryPerkOffer
    /// An untaken free perk offer, or a shop perk offer, is a perk the run already holds.
    case sanctuaryPerkOfferActive
    /// The taken flag is not 0 or 1, or the taken perk is not an offer the run holds.
    case sanctuaryPerkTaken
    /// The reroll index is outside 0...`SanctuaryVisit.maximumRerollIndex`, or a
    /// flagged index byte is not 1.
    case sanctuaryRerollIndex
    // Creature-relations block validation fields
    /// The block declares no entry.
    case creatureRelationCount
    /// Entry creature ids are not strictly ascending (unsorted or repeated).
    case creatureRelationOrder
    /// An entry names a creature the save does not hold.
    case creatureRelationId
    /// A presence or provoked byte is not 0 or 1.
    case creatureRelationFlag
    /// An entry carries only default relation state.
    case creatureRelationEmpty
    /// A pack id is not the id of a saved creature.
    case creaturePackId
    /// A locked target is not a living saved creature, or is the holder itself.
    case creatureLockedTargetId
    // Boss encounter block validation fields
    /// The run is in the sanctuary, which has no boss.
    case bossSanctuary
    /// The level has no boss arena, the arena is not where a level holds one,
    /// or its mirrored byte is not 0 or 1.
    case bossArena
    /// The status code is unknown.
    case bossStatus
    /// The health does not fit the status.
    case bossHealth
    /// The body is outside the interior, off its row, or away from home before the fight.
    case bossPosition
    /// The stage or attack code is unknown, or the attack is not the pattern's current one.
    case bossStage
    /// The ticks left do not fit the stage and status.
    case bossStageTicks
    /// The index is outside the phase's pattern.
    case bossPatternIndex
    /// The target is outside the world, missing in an attack, there without
    /// one, or its presence byte is not 0 or 1.
    case bossTarget
    /// The hit flash is longer than a hit makes it.
    case bossHitFlash
    /// Too many adds, not in ascending order, or not saved creatures.
    case bossAddIds
    /// Too many rewards, not in ascending order, or not saved pickups.
    case bossRewardIds
    /// The door of a started or finished fight is not walled up.
    case bossDoor
    // Wand parts block validation fields
    /// A carried or installed part's type byte is unknown.
    case wandPartType
    /// A carried or installed part's tier is above `WandPartStats.maximumTier`.
    case wandPartTier
    /// A carried or installed part sets an unknown flag bit.
    case wandPartFlags
    /// A carried or installed part's id is not 1 to
    /// `ValidationBounds.maxPartIdBytes` UTF-8 bytes, or a dropped part's id is
    /// not valid UTF-8 (its other failures are `invalidPickup`).
    case wandPartId
    /// An installed part's type does not match its core, grip or emitter slot.
    case installedPartSlot
    /// A wand's record flag byte is not 0 or 1.
    case wandPartRecordFlag
    /// The block declares no carried part and no record.
    case wandPartsEmpty
}

/// Saved pickup fields whose decoded values can violate the run's invariants.
public enum SavePickupField: Equatable, Sendable {
    case dropKind, goldAmount, flaskMaterial, flaskCells, position, remainingTicks
    case partType, partTier, partFlags, partId
    /// Ids are not in ascending order.
    case idOrder
    /// The id is one the allocator has yet to hand out.
    case idNotBelowNextPickupId
}

/// Save decode and encode failures. Payloads are values, not localized strings;
/// hosts map them to their own user-facing text.
public enum SaveError: Error, Equatable, Sendable {
    case truncatedInput(neededBytes: Int, availableBytes: Int)
    case badMagic
    case unknownFormatVersion(UInt16)
    case unsupportedRulesVersion(UInt16)
    case unsupportedDigestVersion(UInt16)
    case unsupportedFlags(UInt16)
    case payloadSizeMismatch(declaredBytes: Int, actualBytes: Int)
    case oversizedPayload(declaredBytes: Int, limitBytes: Int)
    case oversizedCount(field: SaveCountField, declared: Int, limit: Int)
    case chunkCountMismatch(declared: Int, decoded: Int)
    case duplicateChunk(ChunkPosition)
    case nonCanonicalChunkOrder(ChunkPosition)
    case nonCanonicalCommandOrder(previousTick: UInt64, nextTick: UInt64)
    case outOfRangeChunk(ChunkPosition)
    case outOfRangeCell(CellPosition)
    case unknownMaterial(UInt8)
    case invalidCellEntry(chunk: ChunkPosition, localIndex: UInt32)
    case invalidMotionState(chunk: ChunkPosition, localIndex: UInt32)
    case commandTickNotInFuture(tick: UInt64, completedTick: UInt64)
    case invalidCommandFlag(UInt8)
    case invalidGameplayField(SaveField)
    case digestMismatch(stored: UInt64, recomputed: UInt64)
    /// The whole-file checksum does not match the bytes before it.
    case payloadChecksumMismatch(stored: UInt64, recomputed: UInt64)
    /// A saved flow entry repeats a chunk or breaks (chunkY, chunkX) order, lies
    /// outside the chunk coordinate range, or has a component beyond
    /// `±FlowVelocity.maximumMagnitudeQ8`.
    case invalidChunkFlow(ChunkPosition)
    /// Saved debris a simulation cannot hold (`DebrisState.firstInvalidId`):
    /// the first bad particle's id, or 0 for a bad count, next debris id or
    /// queued throw.
    case invalidDebris(id: UInt64)

    // v4 additions
    case unsupportedWandCount(Int)
    case invalidBlueprintId(String)
    case worldMetadataMismatch
    case creatureKindUnknown(String)
    case biomeHazardKindUnknown(String)
    case malformedChunk

    // v5 save-decode-hardening additions
    case wandCountOutOfRange(count: Int, min: Int, max: Int)
    case levelOutOfRange(level: Int, min: Int)
    case worldHeightOutOfRange(height: Int, min: Int, max: Int)
    case worldWidthOutOfRange(width: Int, min: Int, max: Int)
    case worldDimensionProductOutOfRange(product: Int, max: Int)
    case duplicateCreatureIds(ids: [UInt64])
    case flaskCountOutOfRange(count: Int, min: Int, max: Int)
    case flaskEntryCountOutOfRange(count: Int, min: Int, max: Int)
    case flaskTotalCountOutOfRange(total: Int, capacity: Int)
    case wandNextSlotIndexOutOfRange(index: Int, capacity: Int)
    case wandActiveSlotIndexOutOfRange(index: Int, capacity: Int)
    case biomeHazardSizeOutOfRange(size: Int, min: Int, max: Int)
    case excessiveEmptyChunks(declared: Int, payloadBytes: Int)

    // Saved pickups
    case invalidPickup(id: UInt64, field: SavePickupField)
    case duplicatePickupIds(ids: [UInt64])
}
