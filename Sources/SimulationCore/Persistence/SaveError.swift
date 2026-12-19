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
    /// Sanctuary spell offer count exceeds the shop's largest stock.
    case sanctuarySpellOffers
    /// Sanctuary perk offer count exceeds the generator's offer count.
    case sanctuaryPerkOffers
}

/// Gameplay block fields whose decoded values can violate the run's invariants.
public enum SaveField: Equatable, Sendable {
    case runSeed, courseRange, coursePosition, characterPosition, characterGrounded, characterMotion
    case wardenPosition, wardenDirection, wardenPhase, outcome, collected
    case health, facing, pulseCooldown, damageCooldown, damageSource
    case ventCooling, pulseFlash
    // Wand loadout validation fields (added for save-decode-hardening)
    case wandCapacity, wandActiveSlotIndex, wandSlotCount, wandCastState, wandNextSlotIndex
    // Perk validation field
    case perkType
    // Creature status validation fields
    case creatureStatus, creatureStatusSource
    case creatureBitePause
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
    /// A spell offer price is negative or does not fit a saved 32-bit price.
    case sanctuaryOfferPrice
    /// Spell offers repeat a blueprint, or a live offer's id does not derive from its content.
    case sanctuaryOfferId
    /// The wand offer flag or index is out of range, or its wand is missing.
    case sanctuaryWandOffer
    /// The run's modifiers never reach a sanctuary (hardcore, no sanctuary).
    case sanctuaryModifiers
    /// The perk offers repeat a perk.
    case sanctuaryPerkOffer
    /// An untaken perk offer is a perk the run already holds.
    case sanctuaryPerkOfferActive
    /// The taken flag is not 0 or 1, or the taken perk is not an offer the run holds.
    case sanctuaryPerkTaken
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
    /// A saved flow entry repeats a chunk or breaks (chunkY, chunkX) order, lies
    /// outside the chunk coordinate range, or has a component beyond
    /// `±FlowVelocity.maximumMagnitudeQ8`.
    case invalidChunkFlow(ChunkPosition)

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
