import Foundation

/// Stateless value codec for deterministic run saves.
public struct SaveCodec: Sendable {
    public static let headerByteCount = 24
    /// Beacon Run format version (v1). Kept at 1 for backward compatibility.
    public static let formatVersion: UInt16 = 1
    /// Cave Run v3 format version (v2 with steamDragPhase in thermal state).
    /// Kept at 3 for backward compatibility with existing v3 saves.
    public static let v3FormatVersion: UInt16 = 3
    /// Cave Run v4 format version (v2 with full run-state block).
    /// Distinct from v3 so old and new saves are never misread as one another.
    public static let v4FormatVersion: UInt16 = 4
    /// Canonical run format: the debris block follows the liquid flow field; the
    /// file ends with the live pickups and the next pickup id, the optional
    /// blocks, then the whole-file checksum (`SaveChecksum`).
    public static let runFormatVersion: UInt16 = 11
    /// Rules version for the canonical save format.
    public static let rulesVersion: UInt16 = 40
    /// Rules version used by v3 format saves.
    public static let v3RulesVersion: UInt16 = 11
    public static let digestVersion = UInt16(SimulationSnapshot.digestVersion)
    /// Drop kind bytes of a saved pickup.
    private static let goldDropKindCode: UInt8 = 1
    private static let flaskDropKindCode: UInt8 = 2
    private static let wandPartDropKindCode: UInt8 = 3
    /// Header flag bit 0 of a run save: a sanctuary block follows the next pickup id.
    static let sanctuaryBlockFlag: UInt16 = 0x0001
    /// Header flag bit 1 of a run save: the sanctuary block ends with its perk
    /// block. Only valid with bit 0; a sanctuary save without it is a legacy one.
    static let sanctuaryPerkChoiceFlag: UInt16 = 0x0002
    /// Header flag bit 2 of a run save: the sanctuary block stores its shop as
    /// one typed offer list. Only valid with bits 0 and 1; without it the block
    /// holds the legacy spell list and optional wand.
    static let sanctuaryOfferListFlag: UInt16 = 0x0004
    /// Header flag bit 3 of a run save: a creature-relations block follows the
    /// next pickup id (after the sanctuary block, if any).
    static let creatureRelationsBlockFlag: UInt16 = 0x0008
    /// Header flag bit 4 of a run save: the sanctuary shop was rerolled, and
    /// one reroll-index byte follows the block's perk fields. Only valid with
    /// bits 0, 1 and 2; an unused reroll is not flagged.
    static let sanctuaryRerollFlag: UInt16 = 0x0010
    /// Header flag bit 5 of a run save: a boss encounter block follows the
    /// creature-relations block (if any). Never valid with a sanctuary flag:
    /// the sanctuary has no boss.
    static let bossEncounterBlockFlag: UInt16 = 0x0020
    /// Header flag bit 6 of a run save: a wand parts block (carried parts and
    /// the loadout wands' records) ends the content, after any other block.
    static let wandPartsBlockFlag: UInt16 = 0x0040

    /// Not saved (intentionally excluded from save payload):
    /// - In-flight spell projectiles (SpellProjectileState)
    /// - CraftingSession (discovered materials, unlocked recipes, cooldowns)
    /// - SpellMixRNG state
    /// These reset on load; spell crafting is a per-run session feature.

    public static let maximumPayloadBytes = 16 * 1024 * 1024
    public static let maximumChunkCount = 1_024
    public static let maximumCellEntryCount = 1_048_576
    public static let maximumCommandCount = 65_536
    public static let maximumPulseFlashCellCount = 90

    // v4 size caps (checked before allocation on decode)
    public static let maximumCreatureCount = 2048
    public static let maximumWandCount = 8
    public static let maximumSpellSlots = 8
    public static let maximumHazardCount = 256

    public init() {}

    /// Per-material bounds for persisted motion; non-profile materials carry none.
    static func isValidMotion(_ material: Material, velocity: Int32, remainder: Int32) -> Bool {
        guard MaterialMotionState.travelRemainderRangeQ8.contains(remainder) else { return false }
        guard let profile = material.properties.motion else { return velocity == 0 && remainder == 0 }
        return profile.velocityRangeQ8.contains(velocity)
    }

    /// Whether a cell of `material` can hold this thermal state: the turn count
    /// lies below the material's limit, and its energy gives back the same
    /// material, temperature and latent heat, beside ice or away from it. An
    /// empty cell stores no energy. The burn fields and the steam drag phase use
    /// their full range.
    static func isValidThermalState(_ state: ThermalCellState, of material: Material) -> Bool {
        guard state.turnCount == 0
                || state.turnCount < MaterialBehavior.forMaterial(material).turnCountLimit else { return false }
        if material == .empty { return state.temperature == 0 && state.latentHeat == 0 }
        return holdsEnergy(of: state, material, nucleated: false) || holdsEnergy(of: state, material, nucleated: true)
    }

    private static func holdsEnergy(of state: ThermalCellState, _ material: Material, nucleated: Bool) -> Bool {
        guard let held = ThermalPhase.outcome(adding: 0, to: material, state: state, nucleated: nucleated,
                                              rows: ThermalPropertyTable.rows) else { return false }
        return held.material == material && held.state == state
    }

    /// Writes the thermal fields of one cell entry; refuses a state that
    /// `readThermalState` would reject.
    private static func writeThermalState(_ state: ThermalCellState, of material: Material,
                                          includesSteamDragPhase: Bool = true,
                                          chunk: ChunkPosition, localIndex: UInt32,
                                          to encoder: Encoder) throws {
        guard isValidThermalState(state, of: material) else {
            throw SaveError.invalidCellEntry(chunk: chunk, localIndex: localIndex)
        }
        encoder.writeU8(state.isBurning ? 1 : 0)
        encoder.writeU16(state.burnElapsed)
        encoder.writeU16(state.fireElapsed)
        if includesSteamDragPhase { encoder.writeU16(state.steamDragPhase) }
        encoder.writeU16(UInt16(bitPattern: state.temperature))
        encoder.writeU16(UInt16(bitPattern: state.latentHeat))
        encoder.writeU8(state.turnCount)
    }

    /// Reads and checks the thermal fields that `writeThermalState` writes.
    private static func readThermalState(of material: Material, includesSteamDragPhase: Bool = true,
                                         chunk: ChunkPosition, localIndex: UInt32,
                                         u8: () throws -> UInt8, u16: () throws -> UInt16) throws -> ThermalCellState {
        var state = ThermalCellState()
        let burningRaw = try u8()
        guard burningRaw == 0 || burningRaw == 1 else {
            throw SaveError.invalidCellEntry(chunk: chunk, localIndex: localIndex)
        }
        state.isBurning = burningRaw == 1
        state.burnElapsed = try u16()
        state.fireElapsed = try u16()
        if includesSteamDragPhase { state.steamDragPhase = try u16() }
        state.temperature = Int16(bitPattern: try u16())
        state.latentHeat = Int16(bitPattern: try u16())
        state.turnCount = try u8()
        guard isValidThermalState(state, of: material) else {
            throw SaveError.invalidCellEntry(chunk: chunk, localIndex: localIndex)
        }
        return state
    }

    // MARK: - Save Decode Validation Helpers

    /// Validates wand count is within allowed bounds.
    private func validateWandCount(_ count: Int) throws {
        let min = RunSaveState.ValidationBounds.minWandCount
        let max = RunSaveState.ValidationBounds.maxWandCount
        guard count >= min && count <= max else {
            throw SaveError.wandCountOutOfRange(count: count, min: min, max: max)
        }
    }

    /// Validates level is at least the minimum.
    private func validateLevel(_ level: Int) throws {
        let min = RunSaveState.ValidationBounds.minLevel
        guard level >= min else {
            throw SaveError.levelOutOfRange(level: level, min: min)
        }
    }

    /// Validates world height is within allowed bounds.
    private func validateWorldHeight(_ height: Int) throws {
        let min = RunSaveState.ValidationBounds.minWorldHeight
        let max = RunSaveState.ValidationBounds.maxWorldHeight
        guard height >= min && height <= max else {
            throw SaveError.worldHeightOutOfRange(height: height, min: min, max: max)
        }
    }

    /// Validates world width is within allowed bounds.
    private func validateWorldWidth(_ width: Int) throws {
        let min = RunSaveState.ValidationBounds.minWorldWidth
        let max = RunSaveState.ValidationBounds.maxWorldWidth
        guard width >= min && width <= max else {
            throw SaveError.worldWidthOutOfRange(width: width, min: min, max: max)
        }
    }

    /// Validates flask capacity and content count.
    private func validateFlaskCount(capacity: Int, contentCount: Int) throws {
        let min = RunSaveState.ValidationBounds.minFlaskCount
        let max = RunSaveState.ValidationBounds.maxFlaskCount
        guard capacity >= min && capacity <= max else {
            throw SaveError.flaskCountOutOfRange(count: capacity, min: min, max: max)
        }
        // Flask contents are validated per-entry; here we only bound the entry count
        // to prevent billion-iteration loops. The per-entry count is validated when read.
        // Note: contentCount is UInt32 in wire format, so it can be up to 4B.
        // We cap it at a reasonable limit based on capacity.
        let maxEntries = max * 4 // 4 materials max * capacity (reasonable upper bound)
        guard contentCount <= maxEntries else {
            throw SaveError.flaskEntryCountOutOfRange(count: contentCount, min: 0, max: maxEntries)
        }
    }

    /// Validates a single flask entry count is within [0, capacity].
    private func validateFlaskEntryCount(_ count: Int, capacity: Int) throws {
        guard count >= 0 && count <= capacity else {
            throw SaveError.flaskEntryCountOutOfRange(count: count, min: 0, max: capacity)
        }
    }

    /// Validates biome hazard size is within allowed bounds.
    private func validateHazardSize(_ size: Int) throws {
        let min = RunSaveState.ValidationBounds.minHazardSize
        let max = RunSaveState.ValidationBounds.maxHazardSize
        guard size >= min && size <= max else {
            throw SaveError.biomeHazardSizeOutOfRange(size: size, min: min, max: max)
        }
    }
    
    /// Validates both width and height of a biome hazard independently.
    private func validateHazardSizeXY(_ sizeX: Int, _ sizeY: Int) throws {
        try validateHazardSize(sizeX)
        try validateHazardSize(sizeY)
    }

    /// Validates chunk count against remaining payload bytes to prevent
    /// excessive empty chunk declarations that would allocate tens of MB.
    private func validateChunkCount(_ count: Int, remainingPayloadBytes: Int) throws {
        let minChunkBytes = RunSaveState.ValidationBounds.minChunkEncodingBytes
        let maxAllowed = remainingPayloadBytes / minChunkBytes
        guard count <= maxAllowed else {
            throw SaveError.excessiveEmptyChunks(declared: count, payloadBytes: remainingPayloadBytes)
        }
    }

    // MARK: - Liquid flow field block

    /// Bytes of one saved flow entry: i32 chunk x, i32 chunk y, then dx and dy
    /// as u16 two's-complement bit patterns.
    static let chunkFlowEntryByteCount = 12

    /// Checks a flow field for saving or restoring: entries strictly ascending
    /// by (chunkY, chunkX), chunk coordinates in the save range, and both
    /// components within `±FlowVelocity.maximumMagnitudeQ8`.
    static func validateChunkFlows(_ flows: [ChunkFlowVelocity]) throws {
        let maxChunkCoord = SimulationGrid.coordinateLimit / SimulationGrid.chunkSize
        var previous: ChunkPosition?
        for flow in flows {
            let position = flow.position
            if let previous {
                guard (position.y, position.x) > (previous.y, previous.x) else {
                    throw SaveError.invalidChunkFlow(position)
                }
            }
            guard -maxChunkCoord...maxChunkCoord ~= position.x,
                  -maxChunkCoord...maxChunkCoord ~= position.y,
                  flow.velocity.isWithinBounds else {
                throw SaveError.invalidChunkFlow(position)
            }
            previous = position
        }
    }

    /// The restoring initializer's form of a saved flow field, after the same
    /// checks as `validateChunkFlows`.
    static func restorableChunkFlows(_ flows: [ChunkFlowVelocity]) throws -> [ChunkPosition: FlowVelocity] {
        try validateChunkFlows(flows)
        return Dictionary(uniqueKeysWithValues: flows.map { ($0.position, $0.velocity) })
    }

    /// Writes a flow block: u32 count, then the entries in their (chunkY, chunkX) order.
    private func encodeChunkFlows(_ flows: [ChunkFlowVelocity], into encoder: Encoder) throws {
        try Self.validateChunkFlows(flows)
        encoder.writeU32(UInt32(flows.count))
        for flow in flows {
            encoder.writeI32(Int32(flow.position.x))
            encoder.writeI32(Int32(flow.position.y))
            encoder.writeU16(UInt16(bitPattern: flow.velocity.dx))
            encoder.writeU16(UInt16(bitPattern: flow.velocity.dy))
        }
    }

    /// Reads the `count` entries of a flow block with the caller's payload
    /// readers. `offset` (the first entry byte) and `byteCount` (the end of the
    /// readable content) are in the frame the caller's readers report truncation
    /// in, so a count the remaining bytes cannot hold throws the same error
    /// before anything is read or allocated.
    private func decodeChunkFlows(
        count: Int, offset: Int, byteCount: Int,
        readI32: () throws -> Int32, readU16: () throws -> UInt16
    ) throws -> [ChunkFlowVelocity] {
        guard count <= (byteCount - offset) / Self.chunkFlowEntryByteCount else {
            throw SaveError.truncatedInput(neededBytes: offset + count * Self.chunkFlowEntryByteCount,
                                           availableBytes: byteCount)
        }
        var flows: [ChunkFlowVelocity] = []
        for _ in 0..<count {
            let x = Int(try readI32())
            let y = Int(try readI32())
            let dx = Int16(bitPattern: try readU16())
            let dy = Int16(bitPattern: try readU16())
            flows.append(ChunkFlowVelocity(position: ChunkPosition(x: x, y: y),
                                           velocity: FlowVelocity(dx: dx, dy: dy)))
        }
        try Self.validateChunkFlows(flows)
        return flows
    }

    // MARK: - Debris block

    /// Bytes a debris block starts with: u64 next debris id and u32 particle
    /// count. The particles follow, then the queued throws.
    static let debrisHeaderByteCount = 12
    /// Bytes of one saved debris particle: u64 id, u8 material, i32 position x
    /// and y and i32 velocity x and y (raw Q8), u16 gravity factor, flying
    /// ticks left and age, then u8 origin (`DebrisOrigin`).
    static let debrisEntryByteCount = 32
    /// Bytes of the queued throws' u8 count, which follows the particles.
    static let materialThrowCountByteCount = 1
    /// Bytes of one saved queued throw: i32 rectangle minX, minY, maxX and
    /// maxY, i32 impulse x and y (raw Q8), u8 cell limit and u8 matter
    /// (`ThrownMatter`).
    static let materialThrowByteCount = 26
    /// The longest debris block: every particle and throw limit reached (18,549).
    static let maximumDebrisBlockByteCount = debrisHeaderByteCount
        + maxLiveDebrisOfAllOrigins * debrisEntryByteCount
        + materialThrowCountByteCount + maxQueuedMaterialThrows * materialThrowByteCount

    /// Checks debris for saving or restoring: every particle and queued throw
    /// passes `DebrisState.firstInvalidId`, a particle with its cell in
    /// `Simulation.coordinateBounds`.
    static func validateDebris(_ state: DebrisState) throws {
        let bounds = Simulation.coordinateBounds
        if let id = state.firstInvalidId(isInsideWorld: { bounds ~= $0.x && bounds ~= $0.y }) {
            throw SaveError.invalidDebris(id: id)
        }
    }

    /// Reads a debris block with the caller's payload readers. `offset` (the
    /// first byte after the block's header) and `byteCount` are in the frame
    /// the readers report truncation in, as in `decodeChunkFlows`: a count the
    /// remaining bytes cannot hold, or above `maxLiveDebrisOfAllOrigins`, throws
    /// before any particle is read or allocated. An unknown origin byte is
    /// `invalidDebris` with the particle's id, an unknown matter byte or a throw
    /// count above `maxQueuedMaterialThrows` the same with id 0.
    private func decodeDebris(
        nextId: UInt64, count: Int, offset: Int, byteCount: Int,
        readU64: () throws -> UInt64, readMaterial: () throws -> Material,
        readI32: () throws -> Int32, readU16: () throws -> UInt16, readU8: () throws -> UInt8
    ) throws -> DebrisState {
        guard count <= (byteCount - offset) / Self.debrisEntryByteCount else {
            throw SaveError.truncatedInput(neededBytes: offset + count * Self.debrisEntryByteCount,
                                           availableBytes: byteCount)
        }
        guard count <= maxLiveDebrisOfAllOrigins else { throw SaveError.invalidDebris(id: 0) }
        var state = DebrisState(nextId: nextId)
        state.particles.reserveCapacity(count)
        for _ in 0..<count {
            let id = try readU64()
            let material = try readMaterial()
            let position = FixedPoint(x: try readI32(), y: try readI32())
            let velocity = FixedPoint(x: try readI32(), y: try readI32())
            let gravityFactor = try readU16()
            let lifetimeTicks = try readU16()
            let age = try readU16()
            guard let origin = DebrisOrigin(rawValue: try readU8()) else { throw SaveError.invalidDebris(id: id) }
            var particle = DebrisParticle(id: id, material: material, position: position, velocity: velocity,
                                          gravityFactor: gravityFactor, lifetimeTicks: lifetimeTicks, origin: origin)
            particle.age = age
            state.particles.append(particle)
        }
        let throwCount = Int(try readU8())
        guard throwCount <= maxQueuedMaterialThrows else { throw SaveError.invalidDebris(id: 0) }
        for _ in 0..<throwCount {
            let cells = CellRect(minX: Int(try readI32()), minY: Int(try readI32()),
                                 maxX: Int(try readI32()), maxY: Int(try readI32()))
            let impulse = FixedPoint(x: try readI32(), y: try readI32())
            let cellLimit = Int(try readU8())
            guard let matter = ThrownMatter(rawValue: try readU8()) else { throw SaveError.invalidDebris(id: 0) }
            state.queuedThrows.append(MaterialThrow(cells: cells, impulse: impulse, cellLimit: cellLimit, matter: matter))
        }
        try Self.validateDebris(state)
        return state
    }

    /// Encodes the run's authoritative state. Throws `SaveError` only for the
    /// size limits above.
    public func encode(_ run: BeaconRun) throws -> [UInt8] {
        let encoder = Encoder()

        // World header
        encoder.writeU64(run.seed)
        encoder.writeU64(run.simulation.snapshot.tick)
        encoder.writeU64(run.simulation.snapshot.randomState)

        // Collect chunks with their cell entries
        var chunkEntries: [(position: ChunkPosition, cells: [(index: UInt32, material: Material, thermal: ThermalCellState, velocity: Int32, remainder: Int32)])] = []
        var totalCellEntries = 0

        for chunkSnapshot in run.simulation.snapshot.fullChunks {
            var entries: [(UInt32, Material, ThermalCellState, Int32, Int32)] = []
            let cells = chunkSnapshot.cells
            let thermals = chunkSnapshot.thermalStates
            for (index, material) in cells.enumerated() where material != .empty {
                let localIndex = UInt32(index)
                let velocity = chunkSnapshot.velocityYQ8[index]
                let remainder = chunkSnapshot.travelRemainderQ8[index]
                guard Self.isValidMotion(material, velocity: velocity, remainder: remainder) else {
                    throw SaveError.invalidMotionState(chunk: chunkSnapshot.position, localIndex: localIndex)
                }
                entries.append((localIndex, material, thermals[index], velocity, remainder))
                totalCellEntries += 1
            }
            if !entries.isEmpty {
                chunkEntries.append((chunkSnapshot.position, entries))
            }
        }

        // Sort chunks by (y, x) ascending
        chunkEntries.sort { a, b in
            if a.position.y != b.position.y { return a.position.y < b.position.y }
            return a.position.x < b.position.x
        }

        guard chunkEntries.count <= SaveCodec.maximumChunkCount else {
            throw SaveError.oversizedCount(field: .chunks, declared: chunkEntries.count, limit: SaveCodec.maximumChunkCount)
        }
        guard totalCellEntries <= SaveCodec.maximumCellEntryCount else {
            throw SaveError.oversizedCount(field: .cellEntries, declared: totalCellEntries, limit: SaveCodec.maximumCellEntryCount)
        }

        encoder.writeU32(UInt32(chunkEntries.count))

        for (chunkPos, entries) in chunkEntries {
            encoder.writeI32(Int32(chunkPos.x))
            encoder.writeI32(Int32(chunkPos.y))
            encoder.writeU32(UInt32(entries.count))
            for (localIndex, material, thermal, velocity, remainder) in entries {
                encoder.writeU32(localIndex)
                encoder.writeU8(material.rawValue)
                try Self.writeThermalState(thermal, of: material, includesSteamDragPhase: false,
                                           chunk: chunkPos, localIndex: localIndex, to: encoder)
                encoder.writeI32(velocity)
                encoder.writeI32(remainder)
            }
        }

        // Commands
        let pendingCommands = run.simulation.pendingCommands
        guard pendingCommands.count <= SaveCodec.maximumCommandCount else {
            throw SaveError.oversizedCount(field: .commands, declared: pendingCommands.count, limit: SaveCodec.maximumCommandCount)
        }
        encoder.writeU32(UInt32(pendingCommands.count))
        for cmd in pendingCommands {
            encoder.writeU64(cmd.tick)
            encoder.writeI32(Int32(cmd.position.x))
            encoder.writeI32(Int32(cmd.position.y))
            encoder.writeU8(cmd.material.rawValue)
            encoder.writeU8(cmd.isSpellCommand ? 1 : 0)
        }

        // Liquid flow field
        try encodeChunkFlows(run.simulation.snapshot.chunkFlows, into: encoder)

        // Gameplay block
        encoder.writeU64(run.seed) // runSeed
        // Course ranges
        encoder.writeI32(Int32(run.course.gap.lowerBound))
        encoder.writeI32(Int32(run.course.gap.upperBound))
        encoder.writeI32(Int32(run.course.step.lowerBound))
        encoder.writeI32(Int32(run.course.step.upperBound))
        encoder.writeI32(Int32(run.course.sand.lowerBound))
        encoder.writeI32(Int32(run.course.sand.upperBound))
        encoder.writeI32(Int32(run.course.sandHeight))
        // Beacons (exactly 2)
        encoder.writeI32(Int32(run.course.beacons[0].x))
        encoder.writeI32(Int32(run.course.beacons[0].y))
        encoder.writeI32(Int32(run.course.beacons[1].x))
        encoder.writeI32(Int32(run.course.beacons[1].y))
        // Vent X range
        encoder.writeI32(Int32(run.course.ventX.lowerBound))
        encoder.writeI32(Int32(run.course.ventX.upperBound))
        // Goal
        encoder.writeI32(Int32(run.course.goal.x))
        encoder.writeI32(Int32(run.course.goal.y))
        // Patrol X range
        encoder.writeI32(Int32(run.course.patrolX.lowerBound))
        encoder.writeI32(Int32(run.course.patrolX.upperBound))
        // Patrol spawn
        encoder.writeI32(Int32(run.course.patrolSpawn.x))
        encoder.writeI32(Int32(run.course.patrolSpawn.y))
        // Character
        encoder.writeI32(Int32(run.character.position.x))
        encoder.writeI32(Int32(run.character.position.y))
        encoder.writeU8(run.character.grounded ? 1 : 0)
        encoder.writeI32(Int32(run.character.verticalVelocity))
        encoder.writeI32(Int32(run.character.verticalRemainder))
        encoder.writeI32(Int32(run.character.lastLandingImpactVelocity))
        // Warden
        encoder.writeI32(Int32(run.warden.position.x))
        encoder.writeI32(Int32(run.warden.position.y))
        encoder.writeI32(Int32(run.warden.direction))
        encoder.writeU16(UInt16(run.warden.phase))
        encoder.writeU8(run.warden.alive ? 1 : 0)
        // Collected
        encoder.writeU8(run.collected[0] ? 1 : 0)
        encoder.writeU8(run.collected[1] ? 1 : 0)
        // Outcome
        encoder.writeU8(outcomeCode(run.outcome))
        // Facing
        encoder.writeI32(Int32(run.facing))
        // Pulse cooldown
        encoder.writeU16(UInt16(run.pulseCooldown))
        // Health
        encoder.writeU8(UInt8(run.health))
        // Damage cooldown
        encoder.writeU16(UInt16(run.damageCooldown))
        // Last damage source
        encoder.writeU8(damageSourceCode(run.lastDamageSource))
        // Vent cooling
        encoder.writeU16(UInt16(run.ventCooling))
        // Pulse flash remaining
        encoder.writeU8(UInt8(run.pulseFlashRemaining))
        // Pulse flash cells
        guard run.pulseFlash.count <= SaveCodec.maximumPulseFlashCellCount else {
            throw SaveError.oversizedCount(field: .pulseFlashCells, declared: run.pulseFlash.count, limit: SaveCodec.maximumPulseFlashCellCount)
        }
        encoder.writeU16(UInt16(run.pulseFlash.count))
        for cell in run.pulseFlash {
            encoder.writeI32(Int32(cell.x))
            encoder.writeI32(Int32(cell.y))
        }

        // Build header
        var header = [UInt8](repeating: 0, count: 24)
        let magic: [UInt8] = [0x4E, 0x52, 0x53, 0x56] // NRSV
        header[0] = magic[0]
        header[1] = magic[1]
        header[2] = magic[2]
        header[3] = magic[3]
        writeU16(SaveCodec.formatVersion, into: &header, at: 4)
        writeU16(0, into: &header, at: 6) // flags
        writeU16(SaveCodec.rulesVersion, into: &header, at: 8)
        writeU16(SaveCodec.digestVersion, into: &header, at: 10)
        writeU32(UInt32(encoder.bytes.count), into: &header, at: 12)
        let digest = run.simulation.snapshot.digest
        writeU64(digest, into: &header, at: 16)

        return header + encoder.bytes
    }

    /// Validates and reconstructs a runnable `BeaconRun`, or throws without
    /// returning partial state.
    public func decode(_ bytes: [UInt8]) throws -> BeaconRun {
        guard bytes.count >= 24 else {
            throw SaveError.truncatedInput(neededBytes: 24, availableBytes: bytes.count)
        }

        // Header
        guard bytes[0] == 0x4E, bytes[1] == 0x52, bytes[2] == 0x53, bytes[3] == 0x56 else {
            throw SaveError.badMagic
        }
        let formatVersion = UInt16(bytes[4]) | UInt16(bytes[5]) << 8
        guard formatVersion == SaveCodec.formatVersion else {
            throw SaveError.unknownFormatVersion(formatVersion)
        }
        let flags = UInt16(bytes[6]) | UInt16(bytes[7]) << 8
        guard flags == 0 else {
            throw SaveError.unsupportedFlags(flags)
        }
        let rulesVersion = UInt16(bytes[8]) | UInt16(bytes[9]) << 8
        guard rulesVersion == SaveCodec.rulesVersion else {
            throw SaveError.unsupportedRulesVersion(rulesVersion)
        }
        let digestVersion = UInt16(bytes[10]) | UInt16(bytes[11]) << 8
        guard digestVersion == SaveCodec.digestVersion else {
            throw SaveError.unsupportedDigestVersion(digestVersion)
        }
        let payloadByteCount = Int(UInt32(bytes[12]) | UInt32(bytes[13]) << 8 | UInt32(bytes[14]) << 16 | UInt32(bytes[15]) << 24)
        var storedDigest: UInt64 = 0
        for shift in stride(from: 0, to: 64, by: 8) {
            storedDigest |= UInt64(bytes[16 + shift / 8]) << shift
        }

        guard bytes.count - 24 == payloadByteCount else {
            throw SaveError.payloadSizeMismatch(declaredBytes: payloadByteCount, actualBytes: bytes.count - 24)
        }
        guard payloadByteCount <= SaveCodec.maximumPayloadBytes else {
            throw SaveError.oversizedPayload(declaredBytes: payloadByteCount, limitBytes: SaveCodec.maximumPayloadBytes)
        }

        var offset = 24
        func payloadU8() throws -> UInt8 {
            guard offset < bytes.count else { throw SaveError.truncatedInput(neededBytes: 1, availableBytes: bytes.count - offset) }
            defer { offset += 1 }
            return bytes[offset]
        }
        func payloadU16() throws -> UInt16 {
            let lo = try payloadU8()
            let hi = try payloadU8()
            return UInt16(lo) | UInt16(hi) << 8
        }
        func payloadU32() throws -> UInt32 {
            let b0 = try payloadU8()
            let b1 = try payloadU8()
            let b2 = try payloadU8()
            let b3 = try payloadU8()
            return UInt32(b0) | UInt32(b1) << 8 | UInt32(b2) << 16 | UInt32(b3) << 24
        }
        func payloadU64() throws -> UInt64 {
            var value: UInt64 = 0
            for shift in stride(from: 0, to: 64, by: 8) {
                value |= UInt64(try payloadU8()) << shift
            }
            return value
        }
        func payloadI32() throws -> Int32 {
            let u32 = try payloadU32()
            return Int32(bitPattern: u32)
        }
        func payloadMaterial() throws -> Material {
            let raw = try payloadU8()
            guard let material = Material(rawValue: raw), material != .empty else {
                throw SaveError.unknownMaterial(raw)
            }
            return material
        }

        // World header
        let seed = try payloadU64()
        let tick = try payloadU64()
        let randomState = try payloadU64()

        // Chunks
        let chunkCount = Int(try payloadU32())
        guard chunkCount <= SaveCodec.maximumChunkCount else {
            throw SaveError.oversizedCount(field: .chunks, declared: chunkCount, limit: SaveCodec.maximumChunkCount)
        }

        var chunks: [ChunkPosition: (cells: [Material], thermalStates: [ThermalCellState], velocityYQ8: [Int32], travelRemainderQ8: [Int32])] = [:]
        var previousChunkPos: ChunkPosition?
        var totalCellEntries = 0

        for _ in 0..<chunkCount {
            let chunkX = Int(try payloadI32())
            let chunkY = Int(try payloadI32())
            let chunkPos = ChunkPosition(x: chunkX, y: chunkY)

            // Validate chunk position: chunks must be in [-15_625, 15_625] on each axis
            let maxChunkCoord = SimulationGrid.coordinateLimit / SimulationGrid.chunkSize
            guard -maxChunkCoord...maxChunkCoord ~= chunkX,
                  -maxChunkCoord...maxChunkCoord ~= chunkY else {
                throw SaveError.outOfRangeChunk(chunkPos)
            }

            // Canonical order
            if let prev = previousChunkPos {
                if chunkPos.y < prev.y || (chunkPos.y == prev.y && chunkPos.x <= prev.x) {
                    throw SaveError.nonCanonicalChunkOrder(chunkPos)
                }
            }
            previousChunkPos = chunkPos

            // Duplicate check
            if chunks[chunkPos] != nil {
                throw SaveError.duplicateChunk(chunkPos)
            }

            let cellCount = Int(try payloadU32())
            guard cellCount > 0 else {
                throw SaveError.invalidCellEntry(chunk: chunkPos, localIndex: 0)
            }
            guard cellCount <= SimulationGrid.cellCount else {
                throw SaveError.invalidCellEntry(chunk: chunkPos, localIndex: 0)
            }
            totalCellEntries += cellCount
            guard totalCellEntries <= SaveCodec.maximumCellEntryCount else {
                throw SaveError.oversizedCount(field: .cellEntries, declared: totalCellEntries, limit: SaveCodec.maximumCellEntryCount)
            }

            var cells = [Material](repeating: .empty, count: SimulationGrid.cellCount)
            var thermals = [ThermalCellState](repeating: .zero, count: SimulationGrid.cellCount)
            var velocities = [Int32](repeating: 0, count: SimulationGrid.cellCount)
            var remainders = [Int32](repeating: 0, count: SimulationGrid.cellCount)
            var previousLocalIndex: UInt32 = 0
            var first = true

            for _ in 0..<cellCount {
                let localIndex = try payloadU32()
                guard localIndex < SimulationGrid.cellCount else {
                    throw SaveError.invalidCellEntry(chunk: chunkPos, localIndex: localIndex)
                }
                if !first {
                    guard localIndex > previousLocalIndex else {
                        throw SaveError.invalidCellEntry(chunk: chunkPos, localIndex: localIndex)
                    }
                }
                first = false
                previousLocalIndex = localIndex

                let material = try payloadMaterial()
                let thermal = try Self.readThermalState(of: material, includesSteamDragPhase: false,
                                                        chunk: chunkPos, localIndex: localIndex,
                                                        u8: payloadU8, u16: payloadU16)

                let velocityYQ8 = try payloadI32()
                let travelRemainderQ8 = try payloadI32()
                guard Self.isValidMotion(material, velocity: velocityYQ8, remainder: travelRemainderQ8) else {
                    throw SaveError.invalidMotionState(chunk: chunkPos, localIndex: localIndex)
                }

                cells[Int(localIndex)] = material
                thermals[Int(localIndex)] = thermal
                velocities[Int(localIndex)] = velocityYQ8
                remainders[Int(localIndex)] = travelRemainderQ8

                // Validate cell position is in coordinate bounds
                let localX = Int(localIndex % UInt32(SimulationGrid.chunkSize))
                let localY = Int(localIndex / UInt32(SimulationGrid.chunkSize))
                let worldX = chunkX * SimulationGrid.chunkSize + localX
                let worldY = chunkY * SimulationGrid.chunkSize + localY
                let cellPos = CellPosition(x: worldX, y: worldY)
                guard Simulation.coordinateBounds.contains(cellPos.x),
                      Simulation.coordinateBounds.contains(cellPos.y) else {
                    throw SaveError.outOfRangeCell(cellPos)
                }
            }
            chunks[chunkPos] = (cells, thermals, velocities, remainders)
        }

        // Verify chunk count matches declared count
        guard chunks.count == chunkCount else {
            throw SaveError.chunkCountMismatch(declared: chunkCount, decoded: chunks.count)
        }

        // Commands
        let commandCount = Int(try payloadU32())
        guard commandCount <= SaveCodec.maximumCommandCount else {
            throw SaveError.oversizedCount(field: .commands, declared: commandCount, limit: SaveCodec.maximumCommandCount)
        }

        var commands: [UInt64: [SimulationCommand]] = [:]
        var previousTick: UInt64 = 0

        for _ in 0..<commandCount {
            let cmdTick = try payloadU64()
            let x = Int(try payloadI32())
            let y = Int(try payloadI32())
            let materialRaw = try payloadU8()
            guard let material = Material(rawValue: materialRaw) else {
                throw SaveError.unknownMaterial(materialRaw)
            }
            let isSpellCommandRaw = try payloadU8()
            guard isSpellCommandRaw == 0 || isSpellCommandRaw == 1 else {
                throw SaveError.invalidCommandFlag(isSpellCommandRaw)
            }
            let isSpellCommand = isSpellCommandRaw == 1

            // Validate command tick > completed tick
            guard cmdTick > tick else {
                throw SaveError.commandTickNotInFuture(tick: cmdTick, completedTick: tick)
            }
            // Nondecreasing tick order
            if cmdTick < previousTick {
                throw SaveError.nonCanonicalCommandOrder(previousTick: previousTick, nextTick: cmdTick)
            }
            previousTick = cmdTick

            // Validate position
            let pos = CellPosition(x: x, y: y)
            guard Simulation.coordinateBounds.contains(x), Simulation.coordinateBounds.contains(y) else {
                throw SaveError.outOfRangeCell(pos)
            }

            commands[cmdTick, default: []].append(SimulationCommand(tick: cmdTick, position: pos, material: material, isSpellCommand: isSpellCommand))
        }

        // Liquid flow field (this format reports truncation relative to the read offset)
        let chunkFlowCount = Int(try payloadU32())
        let chunkFlows = try decodeChunkFlows(
            count: chunkFlowCount, offset: 0, byteCount: bytes.count - offset,
            readI32: payloadI32, readU16: payloadU16
        )

        // Gameplay block
        let runSeed = try payloadU64()
        guard runSeed == seed else {
            throw SaveError.invalidGameplayField(.runSeed)
        }

        // Course ranges
        let gapLower = Int(try payloadI32())
        let gapUpper = Int(try payloadI32())
        let stepLower = Int(try payloadI32())
        let stepUpper = Int(try payloadI32())
        let sandLower = Int(try payloadI32())
        let sandUpper = Int(try payloadI32())
        let sandHeight = Int(try payloadI32())

        // Validate ranges
        guard gapLower <= gapUpper, stepLower <= stepUpper, sandLower <= sandUpper else {
            throw SaveError.invalidGameplayField(.courseRange)
        }
        // Positions in bounds
        for pos in [gapLower, gapUpper, stepLower, stepUpper, sandLower, sandUpper] {
            guard Simulation.coordinateBounds.contains(pos) else {
                throw SaveError.invalidGameplayField(.coursePosition)
            }
        }
        // sandHeight >= 0 and in bounds
        guard sandHeight >= 0, Simulation.coordinateBounds.contains(sandHeight) else {
            throw SaveError.invalidGameplayField(.coursePosition)
        }

        // Beacons (exactly 2)
        let beacon1x = Int(try payloadI32())
        let beacon1y = Int(try payloadI32())
        let beacon2x = Int(try payloadI32())
        let beacon2y = Int(try payloadI32())
        let beacon1 = CellPosition(x: beacon1x, y: beacon1y)
        let beacon2 = CellPosition(x: beacon2x, y: beacon2y)
        guard Simulation.coordinateBounds.contains(beacon1x), Simulation.coordinateBounds.contains(beacon1y),
              Simulation.coordinateBounds.contains(beacon2x), Simulation.coordinateBounds.contains(beacon2y) else {
            throw SaveError.invalidGameplayField(.coursePosition)
        }

        // Vent X range
        let ventLower = Int(try payloadI32())
        let ventUpper = Int(try payloadI32())
        guard ventLower <= ventUpper,
              Simulation.coordinateBounds.contains(ventLower), Simulation.coordinateBounds.contains(ventUpper) else {
            throw SaveError.invalidGameplayField(.courseRange)
        }

        // Goal
        let goalX = Int(try payloadI32())
        let goalY = Int(try payloadI32())
        let goal = CellPosition(x: goalX, y: goalY)
        guard Simulation.coordinateBounds.contains(goalX), Simulation.coordinateBounds.contains(goalY) else {
            throw SaveError.invalidGameplayField(.coursePosition)
        }

        // Patrol X range
        let patrolLower = Int(try payloadI32())
        let patrolUpper = Int(try payloadI32())
        guard patrolLower <= patrolUpper,
              Simulation.coordinateBounds.contains(patrolLower), Simulation.coordinateBounds.contains(patrolUpper) else {
            throw SaveError.invalidGameplayField(.courseRange)
        }

        // Patrol spawn
        let patrolSpawnX = Int(try payloadI32())
        let patrolSpawnY = Int(try payloadI32())
        let patrolSpawn = CellPosition(x: patrolSpawnX, y: patrolSpawnY)
        guard Simulation.coordinateBounds.contains(patrolSpawnX), Simulation.coordinateBounds.contains(patrolSpawnY) else {
            throw SaveError.invalidGameplayField(.coursePosition)
        }

        // Character
        let charX = Int(try payloadI32())
        let charY = Int(try payloadI32())
        let grounded = try payloadU8() == 1
        let verticalVelocity = Int(try payloadI32())
        let verticalRemainder = Int(try payloadI32())
        let lastLandingImpactVelocity = Int(try payloadI32())

        guard Simulation.coordinateBounds.contains(charX), Simulation.coordinateBounds.contains(charY) else {
            throw SaveError.invalidGameplayField(.characterPosition)
        }
        guard verticalVelocity >= -12 && verticalVelocity <= 12 else {
            throw SaveError.invalidGameplayField(.characterMotion)
        }
        guard verticalRemainder >= -3 && verticalRemainder <= 3 else {
            throw SaveError.invalidGameplayField(.characterMotion)
        }
        guard lastLandingImpactVelocity >= 0 && lastLandingImpactVelocity <= 12 else {
            throw SaveError.invalidGameplayField(.characterMotion)
        }

        // Warden
        let wardenX = Int(try payloadI32())
        let wardenY = Int(try payloadI32())
        let wardenDirection = Int(try payloadI32())
        let wardenPhase = try payloadU16()
        let wardenAlive = try payloadU8() == 1

        guard Simulation.coordinateBounds.contains(wardenX), Simulation.coordinateBounds.contains(wardenY) else {
            throw SaveError.invalidGameplayField(.wardenPosition)
        }
        guard wardenDirection == -1 || wardenDirection == 1 else {
            throw SaveError.invalidGameplayField(.wardenDirection)
        }
        guard wardenPhase <= 59 else {
            throw SaveError.invalidGameplayField(.wardenPhase)
        }

        // Collected
        let collected0 = try payloadU8() == 1
        let collected1 = try payloadU8() == 1

        // Outcome
        let outcomeRaw = try payloadU8()
        let outcome = try outcomeFromCode(outcomeRaw)

        // Facing
        let facing = Int(try payloadI32())
        guard facing == -1 || facing == 1 else {
            throw SaveError.invalidGameplayField(.facing)
        }

        // Pulse cooldown
        let pulseCooldown = try payloadU16()
        guard pulseCooldown <= 18 else {
            throw SaveError.invalidGameplayField(.pulseCooldown)
        }

        // Health
        let health = try payloadU8()
        guard health <= 3 else {
            throw SaveError.invalidGameplayField(.health)
        }

        // Damage cooldown
        let damageCooldown = try payloadU16()
        guard damageCooldown <= 30 else {
            throw SaveError.invalidGameplayField(.damageCooldown)
        }

        // Last damage source
        let lastDamageSourceRaw = try payloadU8()
        let lastDamageSource = try damageSourceFromCode(lastDamageSourceRaw)
        // lastDamageSource must be none when damageCooldown is zero
        if damageCooldown == 0 && lastDamageSource != nil {
            throw SaveError.invalidGameplayField(.damageSource)
        }

        // Vent cooling
        let ventCooling = try payloadU16()
        guard ventCooling <= 120 else {
            throw SaveError.invalidGameplayField(.ventCooling)
        }

        // Pulse flash remaining
        let pulseFlashRemaining = try payloadU8()
        guard pulseFlashRemaining <= 4 else {
            throw SaveError.invalidGameplayField(.pulseFlash)
        }

        // Pulse flash cells
        let flashCount = Int(try payloadU16())
        guard flashCount <= SaveCodec.maximumPulseFlashCellCount else {
            throw SaveError.oversizedCount(field: .pulseFlashCells, declared: flashCount, limit: SaveCodec.maximumPulseFlashCellCount)
        }
        guard (pulseFlashRemaining == 0 && flashCount == 0) || (pulseFlashRemaining > 0 && flashCount > 0) else {
            throw SaveError.invalidGameplayField(.pulseFlash)
        }

        var pulseFlash: [CellPosition] = []
        for _ in 0..<flashCount {
            let flashX = Int(try payloadI32())
            let flashY = Int(try payloadI32())
            guard Simulation.coordinateBounds.contains(flashX), Simulation.coordinateBounds.contains(flashY) else {
                throw SaveError.invalidGameplayField(.pulseFlash)
            }
            pulseFlash.append(CellPosition(x: flashX, y: flashY))
        }

        // Build course
        let course = BeaconCourse(
            gap: gapLower...gapUpper,
            step: stepLower...stepUpper,
            sand: sandLower...sandUpper,
            sandHeight: sandHeight,
            beacons: [beacon1, beacon2],
            ventX: ventLower...ventUpper,
            goal: goal,
            patrolX: patrolLower...patrolUpper,
            patrolSpawn: patrolSpawn
        )

        // Build simulation
        let worldRect = ChunkRegion(x: -8...7, y: -8...7)
        let restoredChunkFlows = try Self.restorableChunkFlows(chunkFlows)
        let simulation = Simulation(
            seed: seed,
            tick: tick,
            randomState: randomState,
            worldRect: worldRect,
            chunksWithMotion: chunks,
            commands: commands,
            chunkFlows: restoredChunkFlows
        )

        // Verify material digest matches header
        let recomputedDigest = simulation.snapshot.digest
        guard recomputedDigest == storedDigest else {
            throw SaveError.digestMismatch(stored: storedDigest, recomputed: recomputedDigest)
        }

        // Build character
        let character = FixtureCharacter(
            position: CellPosition(x: charX, y: charY),
            grounded: grounded,
            verticalVelocity: verticalVelocity,
            verticalRemainder: verticalRemainder,
            lastLandingImpactVelocity: lastLandingImpactVelocity
        )

        // Build warden
        let warden = ChimeWarden(
            position: CellPosition(x: wardenX, y: wardenY),
            direction: wardenDirection,
            phase: Int(wardenPhase),
            alive: wardenAlive
        )

        // Build run
        let run = BeaconRun(
            seed: seed,
            course: course,
            simulation: simulation,
            character: character,
            collected: [collected0, collected1],
            outcome: outcome,
            facing: facing,
            pulseCooldown: Int(pulseCooldown),
            pulseFlash: pulseFlash,
            pulseFlashRemaining: Int(pulseFlashRemaining),
            health: Int(health),
            damageCooldown: Int(damageCooldown),
            lastDamageSource: lastDamageSource,
            ventCooling: Int(ventCooling),
            warden: warden
        )

        return run
    }

    // MARK: - Cave Run v2

    /// Encodes a Cave Run simulation state to the v2 save format.
    /// Returns the full file bytes (24-byte NRSV header + payload), formatVersion = 3 (v3 with steamDragPhase).
    /// Persists: seed, tick, randomState, character (position/grounded/verticalVelocity/verticalRemainder),
    /// all allocated chunks (position + non-empty cells with thermal state), and queued future commands
    /// (tick-indexed, grouped per tick, enqueue order), then the completed tick's
    /// liquid flow field.
    public func encodeCaveRun(
        seed: UInt64,
        tick: UInt64,
        randomState: UInt64,
        digest: UInt64,
        chunks: [ChunkSnapshot],
        commands: [SimulationCommand],
        chunkFlows: [ChunkFlowVelocity],
        characterPosition: CellPosition,
        characterGrounded: Bool,
        characterVerticalVelocity: Int,
        characterVerticalRemainder: Int
    ) throws -> [UInt8] {
        let encoder = Encoder()

        // Simulation header
        encoder.writeU64(seed)
        encoder.writeU64(tick)
        encoder.writeU64(randomState)

        // Character
        encoder.writeI32(Int32(characterPosition.x))
        encoder.writeI32(Int32(characterPosition.y))
        encoder.writeU8(characterGrounded ? 1 : 0)
        encoder.writeI32(Int32(characterVerticalVelocity))
        encoder.writeI32(Int32(characterVerticalRemainder))

        // Chunks (sorted canonically: y then x)
        let sortedChunks = chunks.sorted {
            if $0.position.y != $1.position.y { return $0.position.y < $1.position.y }
            return $0.position.x < $1.position.x
        }
        guard sortedChunks.count <= SaveCodec.maximumChunkCount else {
            throw SaveError.oversizedCount(field: .chunks, declared: sortedChunks.count, limit: SaveCodec.maximumChunkCount)
        }
        var totalCellEntries = 0
        encoder.writeU32(UInt32(sortedChunks.count))
        for chunk in sortedChunks {
            let chunkPos = chunk.position
            var entries: [(index: UInt32, material: Material, thermal: ThermalCellState)] = []
            for (index, material) in chunk.cells.enumerated() where material != .empty {
                entries.append((UInt32(index), material, chunk.thermalStates[index]))
                totalCellEntries += 1
            }
            encoder.writeI32(Int32(chunkPos.x))
            encoder.writeI32(Int32(chunkPos.y))
            encoder.writeU32(UInt32(entries.count))
            for (localIndex, material, thermal) in entries {
                encoder.writeU32(localIndex)
                encoder.writeU8(material.rawValue)
                try Self.writeThermalState(thermal, of: material, chunk: chunkPos, localIndex: localIndex, to: encoder)
            }
        }
        guard totalCellEntries <= SaveCodec.maximumCellEntryCount else {
            throw SaveError.oversizedCount(field: .cellEntries, declared: totalCellEntries, limit: SaveCodec.maximumCellEntryCount)
        }

        // Commands grouped by tick (enqueue order preserved within each tick)
        let commandsByTick = Dictionary(grouping: commands) { $0.tick }
        let sortedTicks = commandsByTick.keys.sorted()
        var totalCommands = 0
        encoder.writeU32(UInt32(sortedTicks.count))
        for cmdTick in sortedTicks {
            let tickCommands = commandsByTick[cmdTick]!
            totalCommands += tickCommands.count
            encoder.writeU64(cmdTick)
            encoder.writeU32(UInt32(tickCommands.count))
            for cmd in tickCommands {
                encoder.writeI32(Int32(cmd.position.x))
                encoder.writeI32(Int32(cmd.position.y))
                encoder.writeU8(cmd.material.rawValue)
                encoder.writeU8(cmd.isSpellCommand ? 1 : 0)
            }
        }
        guard totalCommands <= SaveCodec.maximumCommandCount else {
            throw SaveError.oversizedCount(field: .commands, declared: totalCommands, limit: SaveCodec.maximumCommandCount)
        }

        // Liquid flow field
        try encodeChunkFlows(chunkFlows, into: encoder)

        let payloadByteCount = encoder.bytes.count
        guard payloadByteCount <= SaveCodec.maximumPayloadBytes else {
            throw SaveError.oversizedPayload(declaredBytes: payloadByteCount, limitBytes: SaveCodec.maximumPayloadBytes)
        }

        // Build header
        var header = [UInt8](repeating: 0, count: 24)
        let magic: [UInt8] = [0x4E, 0x52, 0x53, 0x56] // NRSV
        header[0] = magic[0]; header[1] = magic[1]; header[2] = magic[2]; header[3] = magic[3]
        writeU16(SaveCodec.v3FormatVersion, into: &header, at: 4)
        writeU16(0, into: &header, at: 6) // flags
        writeU16(SaveCodec.v3RulesVersion, into: &header, at: 8)
        writeU16(SaveCodec.digestVersion, into: &header, at: 10)
        writeU32(UInt32(encoder.bytes.count), into: &header, at: 12)
        writeU64(digest, into: &header, at: 16)

        return header + encoder.bytes
    }

    /// Decodes a v3 Cave Run save blob, returning the components needed to
    /// reconstruct a `Simulation` plus the persisted `FixtureCharacter` state.
    /// Throws `SaveError` for any format, version, size, or content violation.
    public func decodeCaveRun(_ bytes: [UInt8]) throws -> (
        seed: UInt64,
        tick: UInt64,
        randomState: UInt64,
        storedDigest: UInt64,
        chunks: [ChunkPosition: (cells: [Material], thermalStates: [ThermalCellState])],
        commands: [UInt64: [SimulationCommand]],
        chunkFlows: [ChunkFlowVelocity],
        character: (position: CellPosition, grounded: Bool, verticalVelocity: Int, verticalRemainder: Int)
    ) {
        guard bytes.count >= SaveCodec.headerByteCount else {
            throw SaveError.truncatedInput(neededBytes: SaveCodec.headerByteCount, availableBytes: bytes.count)
        }

        // ---- Header ----
        guard bytes[0] == 0x4E, bytes[1] == 0x52, bytes[2] == 0x53, bytes[3] == 0x56 else {
            throw SaveError.badMagic
        }
        let formatVersion = readU16(bytes, at: 4)
        guard formatVersion == SaveCodec.v3FormatVersion else {
            throw SaveError.unknownFormatVersion(formatVersion)
        }
        let flags = readU16(bytes, at: 6)
        guard flags == 0 else {
            throw SaveError.unsupportedFlags(flags)
        }
        let rulesVersion = readU16(bytes, at: 8)
        // v3 saves were written with rules version 11; accept 11 or 12 so that
        // v3 blobs produced before the v4 bump (and test fixtures) still decode.
        guard rulesVersion == SaveCodec.v3RulesVersion || rulesVersion == SaveCodec.rulesVersion else {
            throw SaveError.unsupportedRulesVersion(rulesVersion)
        }
        let digestVersion = readU16(bytes, at: 10)
        guard digestVersion == SaveCodec.digestVersion else {
            throw SaveError.unsupportedDigestVersion(digestVersion)
        }
        let payloadByteCount = Int(readU32(bytes, at: 12))
        let storedDigest = readU64(bytes, at: 16)

        guard bytes.count - SaveCodec.headerByteCount == payloadByteCount else {
            throw SaveError.payloadSizeMismatch(declaredBytes: payloadByteCount, actualBytes: bytes.count - SaveCodec.headerByteCount)
        }
        guard payloadByteCount <= SaveCodec.maximumPayloadBytes else {
            throw SaveError.oversizedPayload(declaredBytes: payloadByteCount, limitBytes: SaveCodec.maximumPayloadBytes)
        }

        // ---- Payload reader ----
        var offset = SaveCodec.headerByteCount
        func payloadU8() throws -> UInt8 {
            guard offset + 1 <= bytes.count else {
                throw SaveError.truncatedInput(neededBytes: offset + 1, availableBytes: bytes.count)
            }
            let value = bytes[offset]
            offset += 1
            return value
        }
        func payloadI32() throws -> Int32 {
            let u32: UInt32 = try payloadU32()
            return Int32(bitPattern: u32)
        }
        func payloadU32() throws -> UInt32 {
            guard offset + 4 <= bytes.count else {
                throw SaveError.truncatedInput(neededBytes: offset + 4, availableBytes: bytes.count)
            }
            let value = readU32(bytes, at: offset)
            offset += 4
            return value
        }
        func payloadU16() throws -> UInt16 {
            guard offset + 2 <= bytes.count else {
                throw SaveError.truncatedInput(neededBytes: offset + 2, availableBytes: bytes.count)
            }
            let value = readU16(bytes, at: offset)
            offset += 2
            return value
        }
        func payloadU64() throws -> UInt64 {
            guard offset + 8 <= bytes.count else {
                throw SaveError.truncatedInput(neededBytes: offset + 8, availableBytes: bytes.count)
            }
            let value = readU64(bytes, at: offset)
            offset += 8
            return value
        }
        func payloadMaterial() throws -> Material {
            let raw = try payloadU8()
            guard let material = Material(rawValue: raw) else {
                throw SaveError.unknownMaterial(raw)
            }
            return material
        }

        // ---- Simulation state ----
        let seed = try payloadU64()
        let tick = try payloadU64()
        let randomState = try payloadU64()

        // ---- Character ----
        let charX = Int(try payloadI32())
        let charY = Int(try payloadI32())
        let groundedRaw = try payloadU8()
        guard groundedRaw == 0 || groundedRaw == 1 else {
            throw SaveError.invalidGameplayField(.characterGrounded)
        }
        let grounded = groundedRaw == 1
        let verticalVelocity = Int(try payloadI32())
        let verticalRemainder = Int(try payloadI32())
        guard Simulation.coordinateBounds.contains(charX),
              Simulation.coordinateBounds.contains(charY) else {
            throw SaveError.invalidGameplayField(.characterPosition)
        }
        guard verticalVelocity >= -12 && verticalVelocity <= 12 else {
            throw SaveError.invalidGameplayField(.characterMotion)
        }
        guard verticalRemainder >= -3 && verticalRemainder <= 3 else {
            throw SaveError.invalidGameplayField(.characterMotion)
        }

        // ---- Chunks ----
        let chunkCount = Int(try payloadU32())
        guard chunkCount <= SaveCodec.maximumChunkCount else {
            throw SaveError.oversizedCount(field: .chunks, declared: chunkCount, limit: SaveCodec.maximumChunkCount)
        }
        var chunks: [ChunkPosition: (cells: [Material], thermalStates: [ThermalCellState])] = [:]
        var previousChunkPos: ChunkPosition?
        var totalCellEntries = 0

        for _ in 0..<chunkCount {
            let chunkX = Int(try payloadI32())
            let chunkY = Int(try payloadI32())
            let chunkPos = ChunkPosition(x: chunkX, y: chunkY)

            let maxChunkCoord = SimulationGrid.coordinateLimit / SimulationGrid.chunkSize
            guard -maxChunkCoord...maxChunkCoord ~= chunkX,
                  -maxChunkCoord...maxChunkCoord ~= chunkY else {
                throw SaveError.outOfRangeChunk(chunkPos)
            }
            if let prev = previousChunkPos {
                guard chunkPos.y > prev.y || (chunkPos.y == prev.y && chunkPos.x > prev.x) else {
                    throw SaveError.nonCanonicalChunkOrder(chunkPos)
                }
            }
            previousChunkPos = chunkPos
            guard chunks[chunkPos] == nil else {
                throw SaveError.duplicateChunk(chunkPos)
            }

            let cellCount = Int(try payloadU32())
            guard cellCount <= SimulationGrid.cellCount else {
                throw SaveError.invalidCellEntry(chunk: chunkPos, localIndex: 0)
            }
            totalCellEntries += cellCount
            guard totalCellEntries <= SaveCodec.maximumCellEntryCount else {
                throw SaveError.oversizedCount(field: .cellEntries, declared: totalCellEntries, limit: SaveCodec.maximumCellEntryCount)
            }

            var cells = [Material](repeating: .empty, count: SimulationGrid.cellCount)
            var thermals = [ThermalCellState](repeating: .zero, count: SimulationGrid.cellCount)
            var previousLocalIndex: UInt32 = 0
            var first = true

            for _ in 0..<cellCount {
                let localIndex = try payloadU32()
                guard localIndex < UInt32(SimulationGrid.cellCount) else {
                    throw SaveError.invalidCellEntry(chunk: chunkPos, localIndex: localIndex)
                }
                if !first {
                    guard localIndex > previousLocalIndex else {
                        throw SaveError.invalidCellEntry(chunk: chunkPos, localIndex: localIndex)
                    }
                }
                first = false
                previousLocalIndex = localIndex

                let material = try payloadMaterial()
                guard material != .empty else {
                    throw SaveError.invalidCellEntry(chunk: chunkPos, localIndex: localIndex)
                }
                let thermal = try Self.readThermalState(of: material, chunk: chunkPos, localIndex: localIndex,
                                                        u8: payloadU8, u16: payloadU16)

                cells[Int(localIndex)] = material
                thermals[Int(localIndex)] = thermal

                // Validate cell position is in coordinate bounds
                let localX = Int(localIndex % UInt32(SimulationGrid.chunkSize))
                let localY = Int(localIndex / UInt32(SimulationGrid.chunkSize))
                let worldX = chunkX * SimulationGrid.chunkSize + localX
                let worldY = chunkY * SimulationGrid.chunkSize + localY
                let cellPos = CellPosition(x: worldX, y: worldY)
                guard Simulation.coordinateBounds.contains(cellPos.x),
                      Simulation.coordinateBounds.contains(cellPos.y) else {
                    throw SaveError.outOfRangeCell(cellPos)
                }
            }
            chunks[chunkPos] = (cells, thermals)
        }
        guard chunks.count == chunkCount else {
            throw SaveError.chunkCountMismatch(declared: chunkCount, decoded: chunks.count)
        }

        // ---- Commands ----
        let groupCount = Int(try payloadU32())
        guard groupCount <= SaveCodec.maximumCommandCount else {
            throw SaveError.oversizedCount(field: .commands, declared: groupCount, limit: SaveCodec.maximumCommandCount)
        }
        var commands: [UInt64: [SimulationCommand]] = [:]
        var previousTick: UInt64 = 0
        var totalCommands = 0

        for _ in 0..<groupCount {
            let cmdTick = try payloadU64()
            let commandCount = Int(try payloadU32())
            totalCommands += commandCount
            guard totalCommands <= SaveCodec.maximumCommandCount else {
                throw SaveError.oversizedCount(field: .commands, declared: totalCommands, limit: SaveCodec.maximumCommandCount)
            }

            guard cmdTick > tick else {
                throw SaveError.commandTickNotInFuture(tick: cmdTick, completedTick: tick)
            }
            guard cmdTick > previousTick else {
                throw SaveError.nonCanonicalCommandOrder(previousTick: previousTick, nextTick: cmdTick)
            }
            previousTick = cmdTick

            var tickCommands: [SimulationCommand] = []
            for _ in 0..<commandCount {
                let x = Int(try payloadI32())
                let y = Int(try payloadI32())
                let material = try payloadMaterial()
                let flagRaw = try payloadU8()
                guard flagRaw == 0 || flagRaw == 1 else {
                    throw SaveError.invalidCommandFlag(flagRaw)
                }
                let isSpellCommand = flagRaw == 1

                let pos = CellPosition(x: x, y: y)
                guard Simulation.coordinateBounds.contains(x),
                      Simulation.coordinateBounds.contains(y) else {
                    throw SaveError.outOfRangeCell(pos)
                }

                tickCommands.append(
                    SimulationCommand(tick: cmdTick, position: pos, material: material, isSpellCommand: isSpellCommand)
                )
            }
            commands[cmdTick] = tickCommands
        }

        // ---- Liquid flow field ----
        let chunkFlowCount = Int(try payloadU32())
        let chunkFlows = try decodeChunkFlows(
            count: chunkFlowCount, offset: offset, byteCount: bytes.count,
            readI32: payloadI32, readU16: payloadU16
        )
        guard offset == bytes.count else {
            throw SaveError.payloadSizeMismatch(declaredBytes: bytes.count, actualBytes: offset)
        }

        return (
            seed: seed,
            tick: tick,
            randomState: randomState,
            storedDigest: storedDigest,
            chunks: chunks,
            commands: commands,
            chunkFlows: chunkFlows,
            character: (
                position: CellPosition(x: charX, y: charY),
                grounded: grounded,
                verticalVelocity: verticalVelocity,
                verticalRemainder: verticalRemainder
            )
        )
    }

    /// Computes the persisted simulation digest, excluding transient rigid bodies
    /// and ending with the liquid flow field block the snapshot digest ends with.
    package func computeV4Digest(
        seed: UInt64,
        tick: UInt64,
        randomState: UInt64,
        chunks: [ChunkSnapshot],
        chunkFlows: [ChunkFlowVelocity]
    ) -> UInt64 {
        var hash: UInt64 = 0xcbf29ce484222325
        func appendByte(_ byte: UInt8) {
            hash = (hash ^ UInt64(byte)) &* 0x100000001b3
        }
        func appendWord(_ word: UInt64) {
            for shift in stride(from: 0, to: 64, by: 8) {
                appendByte(UInt8(truncatingIfNeeded: word >> shift))
            }
        }
        appendWord(UInt64(SimulationSnapshot.digestVersion))
        appendWord(seed)
        appendWord(tick)
        appendWord(randomState)
        appendWord(UInt64(chunks.count))
        // chunks from snapshot.fullChunks are already sorted canonically by (y, x)
        for chunk in chunks {
            let pos = chunk.position
            appendWord(UInt64(bitPattern: Int64(pos.x)))
            appendWord(UInt64(bitPattern: Int64(pos.y)))
            for cell in chunk.cells {
                appendByte(cell.rawValue)
            }
            for (index, _) in chunk.cells.enumerated() {
                let state = chunk.thermalStates[index]
                state.forEachDigestedByte(appendByte)
            }
            for index in chunk.cells.indices {
                for value in [chunk.velocityYQ8[index], chunk.travelRemainderQ8[index]] {
                    let bits = UInt32(bitPattern: value)
                    for shift in stride(from: 0, to: 32, by: 8) {
                        appendByte(UInt8(truncatingIfNeeded: bits >> shift))
                    }
                }
            }
        }
        return SimulationSnapshot.appendChunkFlows(chunkFlows, to: hash)
    }

    // MARK: - Run format: encodeRun / decodeRun

    /// Builds a `RunSaveState` from a `CaveRun` with the given wand runtime states.
    /// Internal helper for `CaveRun.makeSaveState(wandRuntime:)`.
    /// - Throws: `SaveError.invalidGameplayField(.sanctuaryOfferId)` for a sanctuary offer
    ///   whose id does not derive from its content, and `.creatureWand` for a
    ///   living creature with a wand.
    internal func runSaveState(from run: CaveRun, wandRuntimes: [WandController.WandRuntimeState]) throws -> RunSaveState {
        if run.creatures.contains(where: { $0.alive && $0.wandController != nil }) {
            throw SaveError.invalidGameplayField(.creatureWand)
        }

        // Chunks
        let chunks = run.simulation.snapshot.fullChunks.sorted { a, b in
            if a.position.y != b.position.y { return a.position.y < b.position.y }
            return a.position.x < b.position.x
        }

        // Commands grouped by tick
        let pending = run.simulation.pendingCommands
        var commands: [UInt64: [SimulationCommand]] = [:]
        for cmd in pending {
            commands[cmd.tick, default: []].append(cmd)
        }

        // Character
        let char = run.character
        let characterPosition = CellPosition(x: char.position.x, y: char.position.y)
        let characterGrounded = char.grounded
        let characterVerticalVelocity = char.verticalVelocity
        let characterVerticalRemainder = char.verticalRemainder
        let characterLastLandingImpactVelocity = char.lastLandingImpactVelocity
        let characterFallStartY = char.fallStartY

        // Progression
        let wormExcavations = run.wormExcavationsSnapshot()
        let sortedPerks = run.activePerks.sorted { $0.description < $1.description }
        let flaskSorted = run.flask.orderedContents

        // Wands loadout
        let wands = run.wandsWithoutPerkRegen().map { WandSaveState(fromWand: $0) }

        // World meta
        let world = run.world
        let worldWidth = world.size.width
        let worldHeight = world.size.height
        let worldSpawn = world.spawn
        let worldExtentsMinX = world.extents.minX
        let worldExtentsMinY = world.extents.minY
        let worldExtentsMaxX = world.extents.maxX
        let worldExtentsMaxY = world.extents.maxY

        // Creatures -> CreatureSaveState
        let sortedCreatures = run.creatures.sorted { $0.id < $1.id }
        let creatures = sortedCreatures.map { creature in
            // Map StatusSlots (7 slots) -> [CreatureStatusEffect?] in allCases order
            var statuses: [CreatureStatusEffect?] = []
            for status in CreatureStatus.allCases {
                if let effect = creature.statuses[status] {
                    statuses.append(CreatureStatusEffect(
                        status: effect.status,
                        remainingTicks: effect.remainingTicks,
                        source: effect.source,
                        potency: effect.potency
                    ))
                } else {
                    statuses.append(nil)
                }
            }
            // SegmentedBody -> SegmentedBodySaveState
            let segmentedBody: SegmentedBodySaveState?
            if let body = creature.segmentedBody {
                let segments = body.segments.map { WormSegmentSaveState(position: $0.position) }
                segmentedBody = SegmentedBodySaveState(segments: segments)
            } else {
                segmentedBody = nil
            }

            return CreatureSaveState(
                id: creature.id,
                kind: creature.kind,
                position: creature.position,
                state: creature.state,
                direction: creature.direction,
                health: creature.health,
                phase: creature.phase,
                stateTicks: creature.stateTicks,
                damageCooldown: creature.damageCooldown,
                armor: creature.armor,
                statuses: statuses,
                lastDamageSource: creature.lastDamageSource,
                hitFlashTicksRemaining: creature.hitFlashTicksRemaining,
                diedThisTick: creature.diedThisTick,
                movementPhase: creature.movementPhase,
                attackCooldownRemaining: creature.attackCooldownRemaining,
                bitePauseRemaining: creature.bitePauseRemaining,
                windUpRemaining: creature.windUpRemaining,
                windUpTarget: creature.windUpTarget,
                chargeDirection: creature.chargeDirection,
                segmentedBody: segmentedBody,
                velocityX: Int(creature.velocity.x),
                velocityY: Int(creature.velocity.y),
                packId: creature.packId,
                provoked: creature.provoked,
                lockedTargetId: creature.lockedTargetId
            )
        }

        // Biome hazards -> BiomeHazardSaveState
        let sortedHazards = run.biomeHazards.sorted { $0.id < $1.id }
        let biomeHazards = sortedHazards.map { hazard in
            BiomeHazardSaveState(
                id: hazard.id,
                kind: hazard.kind,
                position: hazard.position,
                size: hazard.size,
                fallSpeed: hazard.fallSpeed,
                landed: hazard.landed,
                stepAccumulator: hazard.stepAccumulator,
                damage: hazard.damage
            )
        }

        // Compute v4 digest so direct makeSaveState(wandRuntime:) → restore(from:)
        // round-trips without requiring encode/decode.
        let storedDigest = computeV4Digest(
            seed: run.seed,
            tick: run.currentTick,
            randomState: run.simulation.snapshot.randomState,
            chunks: chunks,
            chunkFlows: run.simulation.snapshot.chunkFlows
        )
        return RunSaveState(
            seed: run.seed,
            tick: run.currentTick,
            randomState: run.simulation.snapshot.randomState,
            storedDigest: storedDigest,
            chunks: chunks,
            commands: commands,
            chunkFlows: run.simulation.snapshot.chunkFlows,
            characterPosition: characterPosition,
            characterGrounded: characterGrounded,
            characterVerticalVelocity: characterVerticalVelocity,
            characterVerticalRemainder: characterVerticalRemainder,
            characterLastLandingImpactVelocity: characterLastLandingImpactVelocity,
            characterFallStartY: characterFallStartY,
            healthThousandths: UInt32(run.healthThousandths),
            runGold: UInt32(run.runGold),
            runKills: UInt32(run.runKills),
            level: run.level,
            biomeName: run.biomeName,
            outcome: run.outcome,
            causeOfDeath: run.causeOfDeath,
            lastDamageCause: run.lastDamageCause,
            playerStatuses: run.playerStatuses,
            runStartTick: run.runStartTick,
            fallLimit: run.fallLimit,
            nextCreatureId: run.nextCreatureId,
            maxGlobalExcavations: run.maxGlobalExcavations,
            globalExcavatedCells: run.globalExcavatedCells,
            wormExcavations: wormExcavations,
            activePerks: sortedPerks,
            flaskCapacity: run.flask.capacity,
            flaskContents: flaskSorted.map { FlaskContentEntry(material: $0.0, count: $0.1) },
            wands: wands,
            wandRuntimes: wandRuntimes,
            worldWidth: worldWidth,
            worldHeight: worldHeight,
            worldSpawn: worldSpawn,
            worldExtentsMinX: worldExtentsMinX,
            worldExtentsMinY: worldExtentsMinY,
            worldExtentsMaxX: worldExtentsMaxX,
            worldExtentsMaxY: worldExtentsMaxY,
            creatures: creatures,
            biomeHazards: biomeHazards,
            nextHazardId: run.nextHazardId,
            modifiers: run.modifiers,
            pickups: run.pickups,
            nextPickupId: run.nextPickupId,
            sanctuary: try sanctuarySaveState(of: run.sanctuaryState),
            debris: run.simulation.debrisState,
            boss: run.boss.map { BossSaveState($0) },
            carriedParts: run.carriedParts.map(\.saveState)
        )
    }

    /// Projects the open sanctuary shop into its save form, or `nil` on a level.
    /// Offer ids are derived on load, so an offer whose id does not derive from
    /// its content (`SanctuaryOfferSaveState.offerId`) cannot be saved.
    private func sanctuarySaveState(of state: SanctuaryState) throws -> SanctuarySaveState? {
        guard case .inSanctuary(let visit) = state else { return nil }
        let inventory = visit.shopInventory
        let offers = try inventory.offers.map { offer in
            let payload: SanctuaryOfferSaveState.Payload
            switch offer.item {
            case .spell(let spell):
                payload = .spell(blueprintId: spell.blueprint.id)
            case .wand(let wand):
                let ordinal = try savedOrdinal(of: offer.id, count: SanctuaryShopGenerator.wandCount,
                                               id: SanctuaryShopOffer.wandId(ordinal:))
                payload = .wand(ordinal: ordinal, wand: WandSaveState(fromWand: wand))
            case .flaskFill(let fill):
                let ordinal = try savedOrdinal(of: offer.id, count: SanctuaryShopGenerator.flaskFillCount,
                                               id: SanctuaryShopOffer.flaskFillId(ordinal:))
                payload = .flaskFill(ordinal: ordinal, fill: fill)
            case .perk(let perk):
                payload = .perk(perk)
            }
            let saved = SanctuaryOfferSaveState(price: offer.price, payload: payload)
            guard saved.offerId == offer.id else {
                throw SaveError.invalidGameplayField(.sanctuaryOfferId)
            }
            return saved
        }
        return SanctuarySaveState(level: visit.level, enteredAtTick: visit.enteredAtTick,
                                  generationSeed: inventory.generationSeed,
                                  offers: offers, perkChoice: visit.perkChoice,
                                  rerollIndex: visit.rerollIndex)
    }

    /// The ordinal in `0..<count` whose id is `offerId`.
    /// - Throws: `SaveError.invalidGameplayField(.sanctuaryOfferId)` when none is.
    private func savedOrdinal(of offerId: String, count: Int, id: (Int) -> String) throws -> Int {
        guard let ordinal = (0..<count).first(where: { id($0) == offerId }) else {
            throw SaveError.invalidGameplayField(.sanctuaryOfferId)
        }
        return ordinal
    }

    /// Encodes a full Cave Run state into the run format (simulation header +
    /// character + chunks + commands + run-state block + checksum).
    /// Builds a `RunSaveState` with empty wand runtimes (since CaveRun has no controllers)
    /// and delegates to `encodeRun(_ state: RunSaveState)`.
    /// - Throws: `SaveError` for invalid state, size caps, unsupported values,
    ///   or world metadata mismatch.
    public func encodeRun(_ run: CaveRun) throws -> [UInt8] {
        // Build RunSaveState with empty wand runtimes (one zeroed per wand)
        let emptyWandRuntimes = run.wands.map { wand in
            WandController.WandRuntimeState(
                manaCurrent: 0,
                cooldowns: Array(repeating: 0, count: wand.capacity),
                castState: .idle,
                nextSlotIndex: 0,
                rngState: 0,
                modifierQueue: [],
                pendingAimOffsets: []
            )
        }

        let state = try runSaveState(from: run, wandRuntimes: emptyWandRuntimes)
        return try encodeRun(state)
    }

    /// Encodes a fully-populated `RunSaveState` into the run format.
    /// This is the canonical encoder for pause/resume; `encodeRun(_: CaveRun)` builds a partial state
    /// (with empty wand runtime) and delegates here.
    public func encodeRun(_ state: RunSaveState) throws -> [UInt8] {
        let encoder = Encoder()

        // ---- Simulation header ----
        encoder.writeU64(state.seed)
        encoder.writeU64(state.tick)
        encoder.writeU64(state.randomState)

        // ---- Character ----
        encoder.writeI32(Int32(state.characterPosition.x))
        encoder.writeI32(Int32(state.characterPosition.y))
        encoder.writeU8(state.characterGrounded ? 1 : 0)
        encoder.writeI32(Int32(state.characterVerticalVelocity))
        encoder.writeI32(Int32(state.characterVerticalRemainder))
        encoder.writeI32(Int32(state.characterLastLandingImpactVelocity))
        encoder.writeU8(state.characterFallStartY == nil ? 0 : 1)
        encoder.writeI32(Int32(state.characterFallStartY ?? 0))

        // ---- Chunks (canonical: sort by y then x, cells by localIndex) ----
        let sortedChunks = state.chunks.sorted { a, b in
            if a.position.y != b.position.y { return a.position.y < b.position.y }
            return a.position.x < b.position.x
        }
        guard sortedChunks.count <= SaveCodec.maximumChunkCount else {
            throw SaveError.oversizedCount(field: .chunks, declared: sortedChunks.count, limit: SaveCodec.maximumChunkCount)
        }
        var totalCellEntries = 0
        encoder.writeU32(UInt32(sortedChunks.count))
        for chunk in sortedChunks {
            var entries: [(index: UInt32, material: Material, thermal: ThermalCellState, velocity: Int32, remainder: Int32)] = []
            for (index, material) in chunk.cells.enumerated() {
                let velocity = chunk.velocityYQ8[index]
                let remainder = chunk.travelRemainderQ8[index]
                guard Self.isValidMotion(material, velocity: velocity, remainder: remainder) else {
                    throw SaveError.invalidMotionState(chunk: chunk.position, localIndex: UInt32(index))
                }
                if material != .empty {
                    entries.append((UInt32(index), material, chunk.thermalStates[index], velocity, remainder))
                    totalCellEntries += 1
                }
            }
            encoder.writeI32(Int32(chunk.position.x))
            encoder.writeI32(Int32(chunk.position.y))
            encoder.writeU32(UInt32(entries.count))
            for (localIndex, material, thermal, velocity, remainder) in entries {
                encoder.writeU32(localIndex)
                encoder.writeU8(material.rawValue)
                try Self.writeThermalState(thermal, of: material, chunk: chunk.position, localIndex: localIndex,
                                           to: encoder)
                encoder.writeI32(velocity)
                encoder.writeI32(remainder)
            }
        }
        guard totalCellEntries <= SaveCodec.maximumCellEntryCount else {
            throw SaveError.oversizedCount(field: .cellEntries, declared: totalCellEntries, limit: SaveCodec.maximumCellEntryCount)
        }

        // ---- Commands grouped by tick (canonical: tick asc, then enqueue order) ----
        let sortedTicks = state.commands.keys.sorted()
        var totalCommands = 0
        encoder.writeU32(UInt32(sortedTicks.count))
        for cmdTick in sortedTicks {
            let tickCommands = state.commands[cmdTick]!
            totalCommands += tickCommands.count
            encoder.writeU64(cmdTick)
            encoder.writeU32(UInt32(tickCommands.count))
            for cmd in tickCommands {
                encoder.writeI32(Int32(cmd.position.x))
                encoder.writeI32(Int32(cmd.position.y))
                encoder.writeU8(cmd.material.rawValue)
                encoder.writeU8(cmd.isSpellCommand ? 1 : 0)
            }
        }
        guard totalCommands <= SaveCodec.maximumCommandCount else {
            throw SaveError.oversizedCount(field: .commands, declared: totalCommands, limit: SaveCodec.maximumCommandCount)
        }

        // ---- Liquid flow field ----
        try encodeChunkFlows(state.chunkFlows, into: encoder)

        // ---- Debris ----
        try Self.validateDebris(state.debris)
        encoder.writeDebris(state.debris)

        // ---- Digest ----
        let digest = computeV4Digest(
            seed: state.seed,
            tick: state.tick,
            randomState: state.randomState,
            chunks: sortedChunks,
            chunkFlows: state.chunkFlows
        )

        // ---- Run-state block ----
        try encodeRunStateBlock(encoder, state: state, digest: digest)

        // The declared payload ends with the whole-file checksum.
        let payloadByteCount = encoder.bytes.count + SaveChecksum.byteCount
        guard payloadByteCount <= SaveCodec.maximumPayloadBytes else {
            throw SaveError.oversizedPayload(declaredBytes: payloadByteCount, limitBytes: SaveCodec.maximumPayloadBytes)
        }

        // Build header
        var header = [UInt8](repeating: 0, count: 24)
        let magic: [UInt8] = [0x4E, 0x52, 0x53, 0x56] // NRSV
        header[0] = magic[0]; header[1] = magic[1]; header[2] = magic[2]; header[3] = magic[3]
        writeU16(SaveCodec.runFormatVersion, into: &header, at: 4)
        var flags: UInt16 = 0
        if let sanctuary = state.sanctuary {
            flags |= SaveCodec.sanctuaryBlockFlag | SaveCodec.sanctuaryPerkChoiceFlag | SaveCodec.sanctuaryOfferListFlag
            if sanctuary.rerollIndex > 0 {
                flags |= SaveCodec.sanctuaryRerollFlag
            }
        }
        if state.creatures.contains(where: \.hasRelationState) {
            flags |= SaveCodec.creatureRelationsBlockFlag
        }
        if state.boss != nil {
            flags |= SaveCodec.bossEncounterBlockFlag
        }
        if state.hasWandParts {
            flags |= SaveCodec.wandPartsBlockFlag
        }
        writeU16(flags, into: &header, at: 6)
        writeU16(SaveCodec.rulesVersion, into: &header, at: 8)
        writeU16(SaveCodec.digestVersion, into: &header, at: 10)
        writeU32(UInt32(payloadByteCount), into: &header, at: 12)
        writeU64(digest, into: &header, at: 16)

        var file = header
        file.reserveCapacity(SaveCodec.headerByteCount + payloadByteCount)
        file += encoder.bytes
        file += repeatElement(0, count: SaveChecksum.byteCount)
        SaveChecksum.seal(&file)
        return file
    }

    /// Encodes the run-state block (after chunks + commands) from a `RunSaveState`.
    private func encodeRunStateBlock(_ encoder: Encoder, state: RunSaveState, digest: UInt64) throws {
        // Digest
        encoder.writeU64(digest)

        // ---- Progression ----
        encoder.writeU32(state.healthThousandths)
        encoder.writeU32(state.runGold)
        encoder.writeU32(state.runKills)
        encoder.writeI32(Int32(state.level))
        encoder.writeString(state.biomeName)
        encoder.writeU8(outcomeCodeCaveRun(state.outcome))
        encoder.writeDamageCauseCode(state.causeOfDeath)
        encoder.writeDamageCauseCode(state.lastDamageCause)
        encoder.writeU64(state.runStartTick)
        encoder.writeI32(Int32(state.fallLimit))
        encoder.writeU64(state.nextCreatureId)
        encoder.writeI32(Int32(state.maxGlobalExcavations))
        encoder.writeI32(Int32(state.globalExcavatedCells))
        encoder.writeU32(UInt32(state.wormExcavations.count))
        for entry in state.wormExcavations {
            encoder.writeU64(entry.creatureId)
            encoder.writeI32(Int32(entry.count))
        }

        // ---- Perks (already sorted by description) ----
        encoder.writeU32(UInt32(state.activePerks.count))
        for perk in state.activePerks {
            encoder.writePerkCode(perk)
        }

        // ---- Flask (already sorted by material.rawValue) ----
        encoder.writeI32(Int32(state.flaskCapacity))
        encoder.writeU32(UInt32(state.flaskContents.count))
        for entry in state.flaskContents {
            encoder.writeU8(entry.material.rawValue)
            encoder.writeI32(Int32(entry.count))
        }

        // ---- Wands (loadout) ----
        guard state.wands.count <= SaveCodec.maximumWandCount else {
            throw SaveError.oversizedCount(field: .wands, declared: state.wands.count, limit: SaveCodec.maximumWandCount)
        }
        encoder.writeU32(UInt32(state.wands.count))
        for wand in state.wands {
            try encoder.writeWandEntry(wand)
        }

        // ---- Wand Runtime (parallel to wands) ----
        guard state.wandRuntimes.count == state.wands.count else {
            throw SaveError.unsupportedWandCount(state.wandRuntimes.count)
        }
        encoder.writeU32(UInt32(state.wandRuntimes.count))
        for runtime in state.wandRuntimes {
            encoder.writeU8(runtime.manaCurrent)
            encoder.writeU16(0) // manaMaximum (not part of WandRuntimeState)
            encoder.writeU16(0) // manaRegenPerTick (not part of WandRuntimeState)
            encoder.writeU32(UInt32(runtime.cooldowns.count))
            for cooldown in runtime.cooldowns {
                encoder.writeU16(cooldown)
            }
            switch runtime.castState {
            case .idle:
                encoder.writeU8(0)
            case .casting(let spellIndex, let delayRemaining):
                encoder.writeU8(1)
                encoder.writeU32(UInt32(spellIndex))
                encoder.writeU32(UInt32(delayRemaining))
            case .recharging(let remaining):
                encoder.writeU8(2)
                encoder.writeU32(UInt32(remaining))
            }
            encoder.writeU32(UInt32(runtime.nextSlotIndex))
            encoder.writeU64(runtime.rngState)
            encoder.writeU32(UInt32(runtime.modifierQueue.count))
            for modId in runtime.modifierQueue {
                encoder.writeString(modId)
            }
            encoder.writeU32(UInt32(runtime.pendingAimOffsets.count))
            for offset in runtime.pendingAimOffsets {
                encoder.writeI32(Int32(offset.x))
                encoder.writeI32(Int32(offset.y))
            }
        }

        // ---- World Meta ----
        encoder.writeI32(Int32(state.worldWidth))
        encoder.writeI32(Int32(state.worldHeight))
        encoder.writeI32(Int32(state.worldSpawn.x))
        encoder.writeI32(Int32(state.worldSpawn.y))
        encoder.writeI32(Int32(state.worldExtentsMinX))
        encoder.writeI32(Int32(state.worldExtentsMinY))
        encoder.writeI32(Int32(state.worldExtentsMaxX))
        encoder.writeI32(Int32(state.worldExtentsMaxY))

        // ---- Creatures (already sorted by id) ----
        guard state.creatures.count <= SaveCodec.maximumCreatureCount else {
            throw SaveError.oversizedCount(field: .creatures, declared: state.creatures.count, limit: SaveCodec.maximumCreatureCount)
        }
        encoder.writeU32(UInt32(state.creatures.count))
        for creature in state.creatures {
            encoder.writeU64(creature.id)
            encoder.writeString(creature.kind.rawValue)
            encoder.writeI32(Int32(creature.position.x))
            encoder.writeI32(Int32(creature.position.y))
            encoder.writeString(creature.state.rawValue)
            encoder.writeI32(Int32(creature.direction))
            encoder.writeI32(Int32(creature.health))
            encoder.writeI32(Int32(creature.phase))
            encoder.writeI32(Int32(creature.stateTicks))
            encoder.writeI32(Int32(creature.damageCooldown))
            encoder.writeI32(Int32(creature.armor))
            encoder.writeStatusArray(creature.statuses)
            encoder.writeDamageSourceCode(creature.lastDamageSource)
            encoder.writeI32(Int32(creature.hitFlashTicksRemaining))
            encoder.writeU8(creature.diedThisTick ? 1 : 0)
            encoder.writeI32(Int32(creature.movementPhase))
            encoder.writeI32(Int32(creature.attackCooldownRemaining))
            encoder.writeI32(Int32(creature.bitePauseRemaining))
            encoder.writeI32(Int32(creature.windUpRemaining))
            if let target = creature.windUpTarget {
                encoder.writeU8(1)
                encoder.writeI32(Int32(target.x))
                encoder.writeI32(Int32(target.y))
            } else {
                encoder.writeU8(0)
            }
            if let dir = creature.chargeDirection {
                encoder.writeU8(1)
                encoder.writeI32(Int32(dir))
            } else {
                encoder.writeU8(0)
            }
            if let body = creature.segmentedBody {
                encoder.writeU8(1)
                encoder.writeSegmentedBodySaveState(body)
            } else {
                encoder.writeU8(0)
            }
            encoder.writeI32(Int32(creature.velocityX))
            encoder.writeI32(Int32(creature.velocityY))
        }

        // ---- Biome Hazards (already sorted by id) ----
        guard state.biomeHazards.count <= SaveCodec.maximumHazardCount else {
            throw SaveError.oversizedCount(field: .hazards, declared: state.biomeHazards.count, limit: SaveCodec.maximumHazardCount)
        }
        encoder.writeU32(UInt32(state.biomeHazards.count))
        for hazard in state.biomeHazards {
            encoder.writeU64(hazard.id)
            encoder.writeString(hazard.kind.rawValue)
            encoder.writeI32(Int32(hazard.position.x))
            encoder.writeI32(Int32(hazard.position.y))
            encoder.writeI32(Int32(hazard.size.x))
            encoder.writeI32(Int32(hazard.size.y))
            encoder.writeI32(Int32(hazard.fallSpeed))
            encoder.writeU8(hazard.landed ? 1 : 0)
            encoder.writeI32(Int32(hazard.stepAccumulator))
            encoder.writeI32(Int32(hazard.damage))
        }

        // ---- Next Hazard ID ----
        encoder.writeU64(state.nextHazardId)

        // ---- Run Modifiers ----
        encoder.writeU16(state.modifiers.rawValue)

        // ---- Player Statuses ----
        // Same records as a creature's statuses.
        var playerStatuses: [CreatureStatusEffect?] = []
        for slot in CreatureStatus.allCases {
            guard let effect = state.playerStatuses[slot] else {
                playerStatuses.append(nil)
                continue
            }
            guard CaveRun.isValidPlayerStatus(effect, slot: slot) else {
                throw SaveError.invalidGameplayField(.playerStatus)
            }
            playerStatuses.append(CreatureStatusEffect(
                status: effect.status,
                remainingTicks: effect.remainingTicks,
                source: effect.source,
                potency: effect.potency
            ))
        }
        encoder.writeStatusArray(playerStatuses)

        // ---- Pickups ----
        try RunSaveState.validatePickups(state.pickups, nextPickupId: state.nextPickupId,
                                         extents: CaveWorldExtents(minX: state.worldExtentsMinX,
                                                                   maxX: state.worldExtentsMaxX,
                                                                   minY: state.worldExtentsMinY,
                                                                   maxY: state.worldExtentsMaxY))
        encoder.writeU32(UInt32(state.pickups.count))
        for pickup in state.pickups {
            encoder.writeU64(pickup.id)
            switch pickup.drop {
            case .gold(let amount):
                encoder.writeU8(SaveCodec.goldDropKindCode)
                encoder.writeI32(Int32(amount))
            case .flask(let fill):
                encoder.writeU8(SaveCodec.flaskDropKindCode)
                encoder.writeU8(fill.material.rawValue)
                encoder.writeI32(Int32(fill.cells))
            case .wandPart(let part):
                encoder.writeU8(SaveCodec.wandPartDropKindCode)
                encoder.writeWandPart(part.saveState)
            }
            encoder.writeI32(Int32(pickup.position.x))
            encoder.writeI32(Int32(pickup.position.y))
            encoder.writeI32(Int32(pickup.remainingTicks))
        }
        encoder.writeU64(state.nextPickupId)

        // ---- Sanctuary (header flags bits 0, 1 and 2) ----
        try RunSaveState.validateSanctuary(state.sanctuary, seed: state.seed, level: state.level,
                                           tick: state.tick, modifiers: state.modifiers,
                                           activePerks: Set(state.activePerks))
        if let sanctuary = state.sanctuary {
            encoder.writeI32(Int32(sanctuary.level))
            encoder.writeU64(sanctuary.enteredAtTick)
            encoder.writeU64(sanctuary.generationSeed)
            // Offer list (flag bit 2): kind, price, then the kind's payload.
            encoder.writeU8(UInt8(sanctuary.offers.count))
            for offer in sanctuary.offers {
                encoder.writeU8(offer.kind.rawValue)
                encoder.writeI32(Int32(offer.price))
                switch offer.payload {
                case .spell(let blueprintId):
                    encoder.writeString(blueprintId)
                case .wand(let ordinal, let wand):
                    encoder.writeU8(UInt8(ordinal))
                    try encoder.writeWandEntry(wand)
                case .flaskFill(let ordinal, let fill):
                    encoder.writeU8(UInt8(ordinal))
                    encoder.writeU8(fill.material.rawValue)
                    encoder.writeU8(UInt8(fill.cells))
                case .perk(let perk):
                    encoder.writePerkCode(perk)
                }
            }
            // Perk block (flag bit 1): offers, then the taken perk if any.
            encoder.writeU8(UInt8(sanctuary.perkChoice.offers.count))
            for perk in sanctuary.perkChoice.offers {
                encoder.writePerkCode(perk)
            }
            if let taken = sanctuary.perkChoice.taken {
                encoder.writeU8(1)
                encoder.writePerkCode(taken)
            } else {
                encoder.writeU8(0)
            }
            // Reroll index (flag bit 4), written only once the reroll is used.
            if sanctuary.rerollIndex > 0 {
                encoder.writeU8(UInt8(sanctuary.rerollIndex))
            }
        }

        // ---- Creature relations (header flag bit 3) ----
        try RunSaveState.validateCreatureRelations(state.creatures)
        let related = state.creatures.filter(\.hasRelationState).sorted { $0.id < $1.id }
        if !related.isEmpty {
            encoder.writeU32(UInt32(related.count))
            for creature in related {
                encoder.writeU64(creature.id)
                encoder.writeOptionalU64(creature.packId)
                encoder.writeU8(creature.provoked ? 1 : 0)
                encoder.writeOptionalU64(creature.lockedTargetId)
            }
        }

        // ---- Boss encounter (header flag bit 5) ----
        try state.validateBoss()
        if let boss = state.boss {
            encoder.writeBoss(boss)
        }

        // ---- Wand parts (header flag bit 6) ----
        try RunSaveState.validateWandParts(carried: state.carriedParts, wands: state.wands)
        if state.hasWandParts {
            encoder.writeU32(UInt32(state.carriedParts.count))
            for part in state.carriedParts {
                encoder.writeWandPart(part)
            }
            // One record flag per loadout wand, in saved order.
            for wand in state.wands {
                guard let record = wand.installedParts else {
                    encoder.writeU8(0)
                    continue
                }
                encoder.writeU8(1)
                for part in record.inSlotOrder {
                    encoder.writeWandPart(part)
                }
            }
        }
    }

    /// Decodes a Cave Run save blob into a full `RunSaveState`. The checksum
    /// is verified after the header and size checks and before any payload parse.
    /// - Throws: `SaveError` for any format, version, size, or content violation.
    public func decodeRun(_ bytes: [UInt8]) throws -> RunSaveState {
        guard bytes.count >= SaveCodec.headerByteCount else {
            throw SaveError.truncatedInput(neededBytes: SaveCodec.headerByteCount, availableBytes: bytes.count)
        }

        // ---- Header ----
        guard bytes[0] == 0x4E, bytes[1] == 0x52, bytes[2] == 0x53, bytes[3] == 0x56 else {
            throw SaveError.badMagic
        }
        let formatVersion = readU16(bytes, at: 4)
        guard formatVersion == SaveCodec.runFormatVersion else {
            throw SaveError.unknownFormatVersion(formatVersion)
        }
        let flags = readU16(bytes, at: 6)
        // Each sanctuary flag needs the ones below it: no sanctuary, the legacy
        // block without or with its perk block, the offer-list block, or the
        // offer-list block with a rerolled shop. The creature-relations and
        // wand parts bits are independent of them; the boss bit excludes them all.
        let sanctuaryBlock = SaveCodec.sanctuaryBlockFlag
        let perkChoiceBlock = sanctuaryBlock | SaveCodec.sanctuaryPerkChoiceFlag
        let offerListBlock = perkChoiceBlock | SaveCodec.sanctuaryOfferListFlag
        let hasBossBlock = flags & SaveCodec.bossEncounterBlockFlag != 0
        let sanctuaryFlags = flags & ~(SaveCodec.creatureRelationsBlockFlag | SaveCodec.bossEncounterBlockFlag
                                       | SaveCodec.wandPartsBlockFlag)
        let rerolledBlock = offerListBlock | SaveCodec.sanctuaryRerollFlag
        guard [0, sanctuaryBlock, perkChoiceBlock, offerListBlock, rerolledBlock].contains(sanctuaryFlags),
              !hasBossBlock || sanctuaryFlags == 0 else {
            throw SaveError.unsupportedFlags(flags)
        }
        let rulesVersion = readU16(bytes, at: 8)
        guard rulesVersion == SaveCodec.rulesVersion else {
            throw SaveError.unsupportedRulesVersion(rulesVersion)
        }
        let digestVersion = readU16(bytes, at: 10)
        guard digestVersion == SaveCodec.digestVersion else {
            throw SaveError.unsupportedDigestVersion(digestVersion)
        }
        let payloadByteCount = Int(readU32(bytes, at: 12))
        let storedDigest = readU64(bytes, at: 16)

        guard bytes.count - SaveCodec.headerByteCount == payloadByteCount else {
            throw SaveError.payloadSizeMismatch(declaredBytes: payloadByteCount, actualBytes: bytes.count - SaveCodec.headerByteCount)
        }
        guard payloadByteCount <= SaveCodec.maximumPayloadBytes else {
            throw SaveError.oversizedPayload(declaredBytes: payloadByteCount, limitBytes: SaveCodec.maximumPayloadBytes)
        }

        // ---- Checksum: verified before any payload byte is parsed ----
        guard payloadByteCount >= SaveChecksum.byteCount else {
            throw SaveError.truncatedInput(neededBytes: SaveCodec.headerByteCount + SaveChecksum.byteCount,
                                           availableBytes: bytes.count)
        }
        try SaveChecksum.verify(bytes)
        let contentEnd = bytes.count - SaveChecksum.byteCount

        // ---- Payload reader ----
        var offset = SaveCodec.headerByteCount
        func payloadU8() throws -> UInt8 {
            guard offset + 1 <= contentEnd else {
                throw SaveError.truncatedInput(neededBytes: offset + 1, availableBytes: contentEnd)
            }
            let value = bytes[offset]
            offset += 1
            return value
        }
        func payloadI32() throws -> Int32 {
            let u32: UInt32 = try payloadU32()
            return Int32(bitPattern: u32)
        }
        func payloadU32() throws -> UInt32 {
            guard offset + 4 <= contentEnd else {
                throw SaveError.truncatedInput(neededBytes: offset + 4, availableBytes: contentEnd)
            }
            let value = readU32(bytes, at: offset)
            offset += 4
            return value
        }
        func payloadU16() throws -> UInt16 {
            guard offset + 2 <= contentEnd else {
                throw SaveError.truncatedInput(neededBytes: offset + 2, availableBytes: contentEnd)
            }
            let value = readU16(bytes, at: offset)
            offset += 2
            return value
        }
        func payloadU64() throws -> UInt64 {
            guard offset + 8 <= contentEnd else {
                throw SaveError.truncatedInput(neededBytes: offset + 8, availableBytes: contentEnd)
            }
            let value = readU64(bytes, at: offset)
            offset += 8
            return value
        }
        func payloadString(_ field: SaveField) throws -> String {
            let len = Int(try payloadU16())
            guard offset + len <= contentEnd else {
                throw SaveError.truncatedInput(neededBytes: offset + len, availableBytes: contentEnd)
            }
            guard let str = String(data: Data(bytes[offset..<(offset + len)]), encoding: .utf8) else {
                throw SaveError.invalidGameplayField(field)
            }
            offset += len
            return str
        }
        func readPerkCode() throws -> PerkType {
            let raw = try payloadU8()
            let allCases = PerkType.allCases
            guard Int(raw) < allCases.count else {
                throw SaveError.invalidGameplayField(.perkType)
            }
            return allCases[Int(raw)]
        }
        func payloadMaterial() throws -> Material {
            let raw = try payloadU8()
            guard let material = Material(rawValue: raw) else {
                throw SaveError.unknownMaterial(raw)
            }
            return material
        }
        /// One wand part entry. Type and tier are checked on the raw bytes, before
        /// anything can clamp the tier.
        func readWandPart(typeError: SaveError, tierError: SaveError) throws -> WandPart.SaveState {
            guard let partType = WandPartType(rawValue: try payloadU8()) else { throw typeError }
            let tier = try payloadU8()
            guard tier <= WandPartStats.maximumTier else { throw tierError }
            let statDeltas = WandStatDeltas(
                capacityDelta: Int8(bitPattern: try payloadU8()),
                castDelayDelta: Int16(bitPattern: try payloadU16()),
                rechargeDelta: Int16(bitPattern: try payloadU16()),
                manaMaxDelta: Int8(bitPattern: try payloadU8()),
                manaRegenDelta: Int8(bitPattern: try payloadU8()),
                spreadDelta: Int8(bitPattern: try payloadU8()))
            let partFlags = WandPartFlags(rawValue: try payloadU8())
            return WandPart.SaveState(partType: partType, tier: tier, statDeltas: statDeltas,
                                      flags: partFlags, partId: try payloadString(.wandPartId))
        }

        // ---- Simulation state ----
        let seed = try payloadU64()
        let tick = try payloadU64()
        let randomState = try payloadU64()

        // ---- Character ----
        let charX = Int(try payloadI32())
        let charY = Int(try payloadI32())
        let groundedRaw = try payloadU8()
        guard groundedRaw == 0 || groundedRaw == 1 else {
            throw SaveError.invalidGameplayField(.characterGrounded)
        }
        let grounded = groundedRaw == 1
        let verticalVelocity = Int(try payloadI32())
        let verticalRemainder = Int(try payloadI32())
        let lastLandingImpactVelocity = Int(try payloadI32())
        guard verticalVelocity >= -12 && verticalVelocity <= 12 else {
            throw SaveError.invalidGameplayField(.characterMotion)
        }
        guard verticalRemainder >= -3 && verticalRemainder <= 3 else {
            throw SaveError.invalidGameplayField(.characterMotion)
        }
        guard lastLandingImpactVelocity >= 0 && lastLandingImpactVelocity <= 12 else {
            throw SaveError.invalidGameplayField(.characterMotion)
        }
        let fallStartPresent = try payloadU8()
        let fallStartRaw = Int(try payloadI32())
        guard Simulation.coordinateBounds.contains(charX),
              Simulation.coordinateBounds.contains(charY) else {
            throw SaveError.invalidGameplayField(.characterPosition)
        }
        // Fall origin: presence flag 0/1; when present it is a valid cell Y, and
        // absent while grounded (a grounded character has no fall in progress).
        guard fallStartPresent == 0 || fallStartPresent == 1,
              fallStartPresent == 0 || (!grounded && Simulation.coordinateBounds.contains(fallStartRaw)),
              fallStartPresent == 1 || fallStartRaw == 0 else {
            throw SaveError.invalidGameplayField(.characterPosition)
        }
        let fallStartY: Int? = fallStartPresent == 1 ? fallStartRaw : nil

        // ---- Chunks ----
        let chunkCount = Int(try payloadU32())
        guard chunkCount <= SaveCodec.maximumChunkCount else {
            throw SaveError.oversizedCount(field: .chunks, declared: chunkCount, limit: SaveCodec.maximumChunkCount)
        }
        // Validate chunk count against remaining payload to prevent excessive empty chunks
        try validateChunkCount(chunkCount, remainingPayloadBytes: contentEnd - offset)
        var chunks: [ChunkPosition: (cells: [Material], thermalStates: [ThermalCellState], velocityYQ8: [Int32], travelRemainderQ8: [Int32])] = [:]
        var previousChunkPos: ChunkPosition?
        var totalCellEntries = 0

        for _ in 0..<chunkCount {
            let chunkX = Int(try payloadI32())
            let chunkY = Int(try payloadI32())
            let chunkPos = ChunkPosition(x: chunkX, y: chunkY)

            let maxChunkCoord = SimulationGrid.coordinateLimit / SimulationGrid.chunkSize
            guard -maxChunkCoord...maxChunkCoord ~= chunkX,
                  -maxChunkCoord...maxChunkCoord ~= chunkY else {
                throw SaveError.outOfRangeChunk(chunkPos)
            }
            if let prev = previousChunkPos {
                guard chunkPos.y > prev.y || (chunkPos.y == prev.y && chunkPos.x > prev.x) else {
                    throw SaveError.nonCanonicalChunkOrder(chunkPos)
                }
            }
            previousChunkPos = chunkPos
            guard chunks[chunkPos] == nil else {
                throw SaveError.duplicateChunk(chunkPos)
            }

            let cellCount = Int(try payloadU32())
            guard cellCount <= SimulationGrid.cellCount else {
                throw SaveError.invalidCellEntry(chunk: chunkPos, localIndex: 0)
            }
            totalCellEntries += cellCount
            guard totalCellEntries <= SaveCodec.maximumCellEntryCount else {
                throw SaveError.oversizedCount(field: .cellEntries, declared: totalCellEntries, limit: SaveCodec.maximumCellEntryCount)
            }

            var cells = [Material](repeating: .empty, count: SimulationGrid.cellCount)
            var thermals = [ThermalCellState](repeating: .zero, count: SimulationGrid.cellCount)
            var velocities = [Int32](repeating: 0, count: SimulationGrid.cellCount)
            var remainders = [Int32](repeating: 0, count: SimulationGrid.cellCount)
            var previousLocalIndex: UInt32 = 0
            var first = true

            for _ in 0..<cellCount {
                let localIndex = try payloadU32()
                guard localIndex < UInt32(SimulationGrid.cellCount) else {
                    throw SaveError.invalidCellEntry(chunk: chunkPos, localIndex: localIndex)
                }
                if !first {
                    guard localIndex > previousLocalIndex else {
                        throw SaveError.invalidCellEntry(chunk: chunkPos, localIndex: localIndex)
                    }
                }
                first = false
                previousLocalIndex = localIndex

                let material = try payloadMaterial()
                guard material != .empty else {
                    throw SaveError.invalidCellEntry(chunk: chunkPos, localIndex: localIndex)
                }
                let thermal = try Self.readThermalState(of: material, chunk: chunkPos, localIndex: localIndex,
                                                        u8: payloadU8, u16: payloadU16)
                let velocityYQ8 = try payloadI32()
                let travelRemainderQ8 = try payloadI32()
                guard Self.isValidMotion(material, velocity: velocityYQ8, remainder: travelRemainderQ8) else {
                    throw SaveError.invalidMotionState(chunk: chunkPos, localIndex: localIndex)
                }

                cells[Int(localIndex)] = material
                thermals[Int(localIndex)] = thermal
                velocities[Int(localIndex)] = velocityYQ8
                remainders[Int(localIndex)] = travelRemainderQ8

                let localX = Int(localIndex % UInt32(SimulationGrid.chunkSize))
                let localY = Int(localIndex / UInt32(SimulationGrid.chunkSize))
                let worldX = chunkX * SimulationGrid.chunkSize + localX
                let worldY = chunkY * SimulationGrid.chunkSize + localY
                let cellPos = CellPosition(x: worldX, y: worldY)
                guard Simulation.coordinateBounds.contains(cellPos.x),
                      Simulation.coordinateBounds.contains(cellPos.y) else {
                    throw SaveError.outOfRangeCell(cellPos)
                }
            }
            chunks[chunkPos] = (cells, thermals, velocities, remainders)
        }
        guard chunks.count == chunkCount else {
            throw SaveError.chunkCountMismatch(declared: chunkCount, decoded: chunks.count)
        }

        // ---- Commands ----
        let groupCount = Int(try payloadU32())
        guard groupCount <= SaveCodec.maximumCommandCount else {
            throw SaveError.oversizedCount(field: .commands, declared: groupCount, limit: SaveCodec.maximumCommandCount)
        }
        var commands: [UInt64: [SimulationCommand]] = [:]
        var previousTick: UInt64 = 0
        var totalCommands = 0

        for _ in 0..<groupCount {
            let cmdTick = try payloadU64()
            let commandCount = Int(try payloadU32())
            totalCommands += commandCount
            guard totalCommands <= SaveCodec.maximumCommandCount else {
                throw SaveError.oversizedCount(field: .commands, declared: totalCommands, limit: SaveCodec.maximumCommandCount)
            }

            guard cmdTick > tick else {
                throw SaveError.commandTickNotInFuture(tick: cmdTick, completedTick: tick)
            }
            guard cmdTick > previousTick else {
                throw SaveError.nonCanonicalCommandOrder(previousTick: previousTick, nextTick: cmdTick)
            }
            previousTick = cmdTick

            var tickCommands: [SimulationCommand] = []
            for _ in 0..<commandCount {
                let x = Int(try payloadI32())
                let y = Int(try payloadI32())
                let material = try payloadMaterial()
                let flagRaw = try payloadU8()
                guard flagRaw == 0 || flagRaw == 1 else {
                    throw SaveError.invalidCommandFlag(flagRaw)
                }
                let isSpellCommand = flagRaw == 1

                let pos = CellPosition(x: x, y: y)
                guard Simulation.coordinateBounds.contains(x),
                      Simulation.coordinateBounds.contains(y) else {
                    throw SaveError.outOfRangeCell(pos)
                }

                tickCommands.append(
                    SimulationCommand(tick: cmdTick, position: pos, material: material, isSpellCommand: isSpellCommand)
                )
            }
            commands[cmdTick] = tickCommands
        }

        // ---- Liquid flow field ----
        let chunkFlowCount = Int(try payloadU32())
        let chunkFlows = try decodeChunkFlows(
            count: chunkFlowCount, offset: offset, byteCount: contentEnd,
            readI32: payloadI32, readU16: payloadU16
        )

        // ---- Debris ----
        let nextDebrisId = try payloadU64()
        let debrisCount = Int(try payloadU32())
        let debris = try decodeDebris(
            nextId: nextDebrisId, count: debrisCount, offset: offset, byteCount: contentEnd,
            readU64: payloadU64, readMaterial: payloadMaterial, readI32: payloadI32, readU16: payloadU16,
            readU8: payloadU8
        )

        // ---- Run-state block ----
        let digestFromPayload = try payloadU64()

        // Validate the completed-state digest using the same full chunk layout as snapshots.
        var recomputedDigest: UInt64 = 0xcbf29ce484222325
        func appendByte(_ byte: UInt8) {
            recomputedDigest = (recomputedDigest ^ UInt64(byte)) &* 0x100000001b3
        }
        func appendWord(_ word: UInt64) {
            for shift in stride(from: 0, to: 64, by: 8) {
                appendByte(UInt8(truncatingIfNeeded: word >> shift))
            }
        }
        appendWord(SimulationSnapshot.digestVersion)
        appendWord(seed)
        appendWord(tick)
        appendWord(randomState)
        appendWord(UInt64(chunks.count))
        let sortedPositions = chunks.keys.sorted { posA, posB in
            if posA.y != posB.y { return posA.y < posB.y }
            return posA.x < posB.x
        }
        for pos in sortedPositions {
            guard let entry = chunks[pos] else { continue }
            appendWord(UInt64(bitPattern: Int64(pos.x)))
            appendWord(UInt64(bitPattern: Int64(pos.y)))
            for cell in entry.cells {
                appendByte(cell.rawValue)
            }
            for (index, _) in entry.cells.enumerated() {
                let state = entry.thermalStates[index]
                state.forEachDigestedByte(appendByte)
            }
            for index in entry.cells.indices {
                for value in [entry.velocityYQ8[index], entry.travelRemainderQ8[index]] {
                    let bits = UInt32(bitPattern: value)
                    for shift in stride(from: 0, to: 32, by: 8) {
                        appendByte(UInt8(truncatingIfNeeded: bits >> shift))
                    }
                }
            }
        }
        recomputedDigest = SimulationSnapshot.appendChunkFlows(chunkFlows, to: recomputedDigest)
        guard digestFromPayload == recomputedDigest else {
            throw SaveError.digestMismatch(stored: digestFromPayload, recomputed: recomputedDigest)
        }
        guard storedDigest == recomputedDigest else {
            throw SaveError.digestMismatch(stored: storedDigest, recomputed: recomputedDigest)
        }

        // ---- Progression ----
        let healthThousandths = try payloadU32()
        // Player health is a hit-point pool; above the max-perk ceiling it is corrupt.
        guard Int(healthThousandths) <= CaveRun.maxHealthCeiling * 1000 else {
            throw SaveError.invalidGameplayField(.health)
        }
        let runGold = Int(try payloadU32())
        let runKills = Int(try payloadU32())
        let level = Int(try payloadI32())
        try validateLevel(level)
        let biomeName = try payloadString(.biomeName)
        let outcome = try outcomeFromCodeCaveRun(try payloadU8())
        let causeOfDeath = try damageCauseFromCodeCaveRun(try payloadU8())
        let lastDamageCause = try damageCauseFromCodeCaveRun(try payloadU8())
        let runStartTick = try payloadU64()
        let fallLimit = Int(try payloadI32())
        let nextCreatureId = try payloadU64()
        let maxGlobalExcavations = Int(try payloadI32())
        let globalExcavatedCells = Int(try payloadI32())
        let wormExcavationCount = Int(try payloadU32())
        var wormExcavations: [WormExcavationEntry] = []
        var seenCreatureIds: Set<UInt64> = []
        var duplicateCreatureIds: Set<UInt64> = []
        for _ in 0..<wormExcavationCount {
            let creatureId = try payloadU64()
            if seenCreatureIds.contains(creatureId) {
                duplicateCreatureIds.insert(creatureId)
            }
            seenCreatureIds.insert(creatureId)
            let count = Int(try payloadI32())
            wormExcavations.append(WormExcavationEntry(creatureId: creatureId, count: count))
        }
        if !duplicateCreatureIds.isEmpty {
            throw SaveError.duplicateCreatureIds(ids: Array(duplicateCreatureIds).sorted())
        }

        // ---- Perks ----
        let perkCount = Int(try payloadU32())
        var activePerks: [PerkType] = []
        for _ in 0..<perkCount {
            activePerks.append(try readPerkCode())
        }

        // ---- Flask ----
        let flaskCapacity = Int(try payloadI32())
        let flaskContentCount = Int(try payloadU32())
        try validateFlaskCount(capacity: flaskCapacity, contentCount: flaskContentCount)
        var flaskContents: [FlaskContentEntry] = []
        var totalFlaskCount = 0
        for _ in 0..<flaskContentCount {
            let material = try payloadMaterial()
            let count = Int(try payloadI32())
            try validateFlaskEntryCount(count, capacity: flaskCapacity)
            totalFlaskCount += count
            flaskContents.append(FlaskContentEntry(material: material, count: count))
        }
        // Validate cumulative sum of flask entry counts doesn't exceed capacity
        if totalFlaskCount > flaskCapacity {
            throw SaveError.flaskTotalCountOutOfRange(total: totalFlaskCount, capacity: flaskCapacity)
        }

        // ---- Wands (loadout) ----
        /// One wand entry: a loadout wand, or a wand the sanctuary shop sells. The
        /// shape is checked before the slots are read; a slot's blueprint id is
        /// kept as read (checked against the catalog by the restore).
        func readWandEntry() throws -> Wand {
            let capacity = Int(try payloadU8())
            let activeSlotIndex = Int(try payloadU8())
            let castDelayTicks = Int(try payloadI32())
            let rechargeTimeTicks = Int(try payloadI32())
            let manaMax = try payloadU8()
            let manaRegenPerTick = try payloadU8()
            let spreadDegrees = Int(try payloadI32())
            let slotCount = Int(try payloadU8())
            try RunSaveState.validateWandShape(capacity: capacity, activeSlotIndex: activeSlotIndex,
                                               slotCount: slotCount)

            var slots: [Spell?] = []
            for _ in 0..<capacity {
                let hasSpell = try payloadU8()
                if hasSpell == 1 {
                    let blueprintId = try payloadString(.wandSlotBlueprintId)
                    let cooldownRemaining = try payloadU16()
                    // Reserved byte (formerly refundable mana). Older saves
                    // may hold a nonzero value from mid-sequence; that mana
                    // was spent, so it is read and dropped.
                    _ = try payloadU8()
                    let modifierApplied = try payloadU8() == 1
                    // Blueprint ID validity is checked by catalog lookup in
                    // save-v4-full-roundtrip; here we store the ID string.
                    let footprint = SpellFootprint(id: blueprintId, cells: [])
                    let blueprint = ProjectileBlueprint(
                        id: blueprintId,
                        name: blueprintId,
                        primaryMaterial: .empty,
                        footprint: footprint
                    )
                    var spell = Spell(blueprint: blueprint)
                    spell.cooldownRemaining = cooldownRemaining
                    spell.modifierApplied = modifierApplied
                    slots.append(spell)
                } else {
                    slots.append(nil)
                }
            }
            return Wand(
                slots: slots,
                activeSlotIndex: activeSlotIndex,
                capacity: capacity,
                castDelayTicks: castDelayTicks,
                rechargeTimeTicks: rechargeTimeTicks,
                manaMax: manaMax,
                manaRegenPerTick: manaRegenPerTick,
                spreadDegrees: spreadDegrees
            )
        }

        let wandCount = Int(try payloadU32())
        try validateWandCount(wandCount)
        var wands: [Wand] = []
        var wandRuntimes: [WandController.WandRuntimeState] = []
        for _ in 0..<wandCount {
            wands.append(try readWandEntry())
        }

        // ---- Wand Runtime (parallel to wands) ----
        let wandRuntimeCount = Int(try payloadU32())
        guard wandRuntimeCount == wandCount else {
            throw SaveError.unsupportedWandCount(wandRuntimeCount)
        }
        for wandIndex in 0..<wandRuntimeCount {
            let wandCapacity = wands[wandIndex].capacity
            let manaCurrent = try payloadU8()
            _ = try payloadU16() // manaMaximum (not part of WandRuntimeState)
            _ = try payloadU16() // manaRegenPerTick (not part of WandRuntimeState)
            let cooldownCount = Int(try payloadU32())
            var cooldowns: [UInt16] = []
            for _ in 0..<cooldownCount {
                cooldowns.append(try payloadU16())
            }
            let castStateRaw = try payloadU8()
            let castState: WandController.CastState
            switch castStateRaw {
            case 0:
                castState = .idle
            case 1:
                let spellIndex = Int(try payloadU32())
                let delayRemaining = Int(try payloadU32())
                castState = .casting(spellIndex: spellIndex, delayRemaining: delayRemaining)
            case 2:
                let remaining = Int(try payloadU32())
                castState = .recharging(remaining: remaining)
            default:
                throw SaveError.invalidGameplayField(.wandCastState)
            }
            let nextSlotIndex = Int(try payloadU32())
            try RunSaveState.validateNextSlotIndex(nextSlotIndex, castState: castState, capacity: wandCapacity)
            let rngState = try payloadU64()
            let modifierQueueCount = Int(try payloadU32())
            var modifierQueue: [String] = []
            for _ in 0..<modifierQueueCount {
                modifierQueue.append(try payloadString(.wandModifierQueue))
            }
            let pendingAimOffsetCount = Int(try payloadU32())
            var pendingAimOffsets: [CellPosition] = []
            for _ in 0..<pendingAimOffsetCount {
                let offX = Int(try payloadI32())
                let offY = Int(try payloadI32())
                pendingAimOffsets.append(CellPosition(x: offX, y: offY))
            }
            wandRuntimes.append(WandController.WandRuntimeState(
                manaCurrent: manaCurrent,
                cooldowns: cooldowns,
                castState: castState,
                nextSlotIndex: nextSlotIndex,
                rngState: rngState,
                modifierQueue: modifierQueue,
                pendingAimOffsets: pendingAimOffsets
            ))
        }

        // ---- World Meta ----
        let worldWidth = Int(try payloadI32())
        let worldHeight = Int(try payloadI32())
        try validateWorldWidth(worldWidth)
        try validateWorldHeight(worldHeight)
        // Combined dimension product bound: prevent allocation of excessive
        // world grids (w*h cells) before generator runs. Limit is
        // maximumChunkCount * SimulationGrid.cellCount (~4.2M cells).
        let maxCells = SaveCodec.maximumChunkCount * SimulationGrid.cellCount
        if worldWidth * worldHeight > maxCells {
            throw SaveError.worldDimensionProductOutOfRange(
                product: worldWidth * worldHeight,
                max: maxCells
            )
        }
        let worldSpawnX = Int(try payloadI32())
        let worldSpawnY = Int(try payloadI32())
        let worldExtentsMinX = Int(try payloadI32())
        let worldExtentsMinY = Int(try payloadI32())
        let worldExtentsMaxX = Int(try payloadI32())
        let worldExtentsMaxY = Int(try payloadI32())

        let expectedSpawn = CellPosition(x: worldSpawnX, y: worldSpawnY)

        // ---- Creatures ----
        let creatureCount = Int(try payloadU32())
        guard creatureCount <= SaveCodec.maximumCreatureCount else {
            throw SaveError.oversizedCount(field: .creatures, declared: creatureCount, limit: SaveCodec.maximumCreatureCount)
        }
        var creatures: [CreatureSaveState] = []
        for _ in 0..<creatureCount {
            let id = try payloadU64()
            let kindRaw = try payloadString(.creatureKind)
            guard let kind = Creature.Kind(rawValue: kindRaw) else {
                throw SaveError.creatureKindUnknown(kindRaw)
            }
            let posX = Int(try payloadI32())
            let posY = Int(try payloadI32())
            let stateRaw = try payloadString(.creatureStatus)
            guard let creatureState = Creature.State(rawValue: stateRaw) else {
                throw SaveError.invalidGameplayField(.creatureStatus)
            }
            let direction = Int(try payloadI32())
            let health = Int(try payloadI32())
            let phase = Int(try payloadI32())
            let stateTicks = Int(try payloadI32())
            let damageCooldown = Int(try payloadI32())
            let armor = Int(try payloadI32())
            var statuses: [CreatureStatusEffect?] = []
            for _ in 0..<7 {
                let hasEffect = try payloadU8()
                if hasEffect == 1 {
                    let statusRaw = try payloadU8()
                    guard let status = CreatureStatus(rawValue: statusRaw) else {
                        throw SaveError.invalidGameplayField(.damageSource)
                    }
                    let remainingTicks = Int(try payloadI32())
                    let sourceRaw = try payloadU8()
                    guard let source = StatusSource(rawValue: sourceRaw) else {
                        throw SaveError.invalidGameplayField(.damageSource)
                    }
                    let potency = Int(try payloadI32())
                    statuses.append(CreatureStatusEffect(status: status, remainingTicks: remainingTicks, source: source, potency: potency))
                } else {
                    statuses.append(nil)
                }
            }
            let lastDamageSource = try damageSourceFromCodeCaveRun(try payloadU8())
            let hitFlashTicksRemaining = Int(try payloadI32())
            let diedThisTick = try payloadU8() == 1
            let movementPhase = Int(try payloadI32())
            let attackCooldownRemaining = Int(try payloadI32())
            let bitePauseRemaining = Int(try payloadI32())
            let windUpRemaining = Int(try payloadI32())
            let windUpTargetPresent = try payloadU8()
            let windUpTarget: CellPosition?
            if windUpTargetPresent == 1 {
                windUpTarget = CellPosition(x: Int(try payloadI32()), y: Int(try payloadI32()))
            } else {
                windUpTarget = nil
            }
            let chargeDirectionPresent = try payloadU8()
            let chargeDirection: Int?
            if chargeDirectionPresent == 1 {
                chargeDirection = Int(try payloadI32())
            } else {
                chargeDirection = nil
            }
            let segmentedBodyPresent = try payloadU8()
            let segmentedBody: SegmentedBodySaveState?
            if segmentedBodyPresent == 1 {
                let segCount = Int(try payloadU32())
                var segments: [WormSegmentSaveState] = []
                for _ in 0..<segCount {
                    let segX = Int(try payloadI32())
                    let segY = Int(try payloadI32())
                    segments.append(WormSegmentSaveState(position: CellPosition(x: segX, y: segY)))
                }
                segmentedBody = SegmentedBodySaveState(segments: segments)
            } else {
                segmentedBody = nil
            }
            let velocityX = Int(try payloadI32())
            let velocityY = Int(try payloadI32())

            creatures.append(CreatureSaveState(
                id: id,
                kind: kind,
                position: CellPosition(x: posX, y: posY),
                state: creatureState,
                direction: direction,
                health: health,
                phase: phase,
                stateTicks: stateTicks,
                damageCooldown: damageCooldown,
                armor: armor,
                statuses: statuses,
                lastDamageSource: lastDamageSource,
                hitFlashTicksRemaining: hitFlashTicksRemaining,
                diedThisTick: diedThisTick,
                movementPhase: movementPhase,
                attackCooldownRemaining: attackCooldownRemaining,
                bitePauseRemaining: bitePauseRemaining,
                windUpRemaining: windUpRemaining,
                windUpTarget: windUpTarget,
                chargeDirection: chargeDirection,
                segmentedBody: segmentedBody,
                velocityX: velocityX,
                velocityY: velocityY
            ))
        }
        try RunSaveState.validateCreatureIds(creatures.map(\.id), nextCreatureId: nextCreatureId)

        // ---- Biome Hazards ----
        let hazardCount = Int(try payloadU32())
        guard hazardCount <= SaveCodec.maximumHazardCount else {
            throw SaveError.oversizedCount(field: .hazards, declared: hazardCount, limit: SaveCodec.maximumHazardCount)
        }
        var biomeHazards: [BiomeHazardSaveState] = []
        for _ in 0..<hazardCount {
            let id = try payloadU64()
            let kindRaw = try payloadString(.biomeHazardKind)
            guard let kind = BiomeHazard.Kind(rawValue: kindRaw) else {
                throw SaveError.biomeHazardKindUnknown(kindRaw)
            }
            let posX = Int(try payloadI32())
            let posY = Int(try payloadI32())
            let sizeX = Int(try payloadI32())
            let sizeY = Int(try payloadI32())
            // Validate both dimensions independently (not just max) to prevent
            // a hazard without cells (negative/zero size).
            try validateHazardSizeXY(sizeX, sizeY)
            let fallSpeed = Int(try payloadI32())
            let landed = try payloadU8() == 1
            let stepAccumulator = Int(try payloadI32())
            let damage = Int(try payloadI32())

            biomeHazards.append(BiomeHazardSaveState(
                id: id,
                kind: kind,
                position: CellPosition(x: posX, y: posY),
                size: CellPosition(x: sizeX, y: sizeY),
                fallSpeed: fallSpeed,
                landed: landed,
                stepAccumulator: stepAccumulator,
                damage: damage
            ))
        }

        // ---- Next Hazard ID ----
        let nextHazardId = try payloadU64()

        // ---- Run Modifiers ----
        let modifiersRaw = try payloadU16()
        let modifiers = RunModifiers(rawValue: modifiersRaw)

        // ---- Player Statuses ----
        var playerStatuses = StatusSlots()
        for slot in CreatureStatus.allCases {
            let presence = try payloadU8()
            if presence == 0 { continue }
            guard presence == 1 else {
                throw SaveError.invalidGameplayField(.playerStatus)
            }
            let statusRaw = try payloadU8()
            let remainingTicks = Int(try payloadI32())
            let sourceRaw = try payloadU8()
            let potency = Int(try payloadI32())
            guard let source = StatusSource(rawValue: sourceRaw) else {
                throw SaveError.invalidGameplayField(.playerStatusSource)
            }
            let effect = StatusEffect(status: slot, remainingTicks: remainingTicks, source: source, potency: potency)
            guard statusRaw == slot.rawValue, CaveRun.isValidPlayerStatus(effect, slot: slot) else {
                throw SaveError.invalidGameplayField(.playerStatus)
            }
            playerStatuses[slot] = effect
        }

        // ---- Pickups ----
        let pickupCount = Int(try payloadU32())
        guard pickupCount <= CaveRun.maxLivePickups else {
            throw SaveError.oversizedCount(field: .pickups, declared: pickupCount, limit: CaveRun.maxLivePickups)
        }
        var pickups: [PickupEntity] = []
        for _ in 0..<pickupCount {
            let id = try payloadU64()
            let drop: LootDrop
            switch try payloadU8() {
            case SaveCodec.goldDropKindCode:
                drop = .gold(amount: Int(try payloadI32()))
            case SaveCodec.flaskDropKindCode:
                let material = try payloadMaterial()
                drop = .flask(FlaskFill(material: material, cells: Int(try payloadI32())))
            case SaveCodec.wandPartDropKindCode:
                drop = .wandPart(WandPart(saveState: try readWandPart(
                    typeError: .invalidPickup(id: id, field: .partType),
                    tierError: .invalidPickup(id: id, field: .partTier))))
            default:
                throw SaveError.invalidPickup(id: id, field: .dropKind)
            }
            let x = Int(try payloadI32())
            let y = Int(try payloadI32())
            let remainingTicks = Int(try payloadI32())
            pickups.append(PickupEntity(id: id, drop: drop, position: CellPosition(x: x, y: y),
                                        remainingTicks: remainingTicks))
        }
        let nextPickupId = try payloadU64()
        try RunSaveState.validatePickups(pickups, nextPickupId: nextPickupId,
                                         extents: CaveWorldExtents(minX: worldExtentsMinX,
                                                                   maxX: worldExtentsMaxX,
                                                                   minY: worldExtentsMinY,
                                                                   maxY: worldExtentsMaxY))

        // ---- Sanctuary (header flags bits 0, 1 and 2) ----
        /// The offer list (flag bit 2): kind, price, then the kind's payload.
        func readSanctuaryOffers() throws -> [SanctuaryOfferSaveState] {
            // Checked before any entry is read, so a damaged count allocates nothing.
            let offerCount = Int(try payloadU8())
            guard offerCount <= SanctuarySaveState.maximumOffers else {
                throw SaveError.oversizedCount(field: .sanctuaryOffers, declared: offerCount,
                                               limit: SanctuarySaveState.maximumOffers)
            }
            var offers: [SanctuaryOfferSaveState] = []
            for _ in 0..<offerCount {
                guard let kind = SanctuaryShopItem.Kind(rawValue: try payloadU8()) else {
                    throw SaveError.invalidGameplayField(.sanctuaryOfferKind)
                }
                let price = Int(try payloadI32())
                let payload: SanctuaryOfferSaveState.Payload
                switch kind {
                case .spell:
                    payload = .spell(blueprintId: try payloadString(.sanctuaryOfferPayload))
                case .wand:
                    let ordinal = Int(try payloadU8())
                    payload = .wand(ordinal: ordinal, wand: WandSaveState(fromWand: try readWandEntry()))
                case .flaskFill:
                    let ordinal = Int(try payloadU8())
                    let material = try payloadMaterial()
                    let cells = Int(try payloadU8())
                    payload = .flaskFill(ordinal: ordinal, fill: FlaskFill(material: material, cells: cells))
                case .perk:
                    payload = .perk(try readPerkCode())
                }
                offers.append(SanctuaryOfferSaveState(price: price, payload: payload))
            }
            return offers
        }
        /// The legacy shop (no flag bit 2): the spells, then a wand-present byte
        /// and the wand. The wand's saved index is checked against the range the
        /// legacy layout allowed and then dropped: the wand restores as ordinal 0.
        func readLegacySanctuaryOffers() throws -> [SanctuaryOfferSaveState] {
            // Checked before any entry is read, so a damaged count allocates nothing.
            let spellCount = Int(try payloadU8())
            let maximumSpells = SanctuaryShopGenerator.maximumCount(of: .spell)
            guard spellCount <= maximumSpells else {
                throw SaveError.oversizedCount(field: .sanctuaryOffers, declared: spellCount, limit: maximumSpells)
            }
            var offers: [SanctuaryOfferSaveState] = []
            for _ in 0..<spellCount {
                let blueprintId = try payloadString(.sanctuaryOfferPayload)
                offers.append(SanctuaryOfferSaveState(price: Int(try payloadI32()),
                                                      payload: .spell(blueprintId: blueprintId)))
            }
            switch try payloadU8() {
            case 0:
                break
            case 1:
                let legacyWandIndices = 0...maximumSpells
                guard legacyWandIndices.contains(Int(try payloadU8())) else {
                    throw SaveError.invalidGameplayField(.sanctuaryOfferPayload)
                }
                let price = Int(try payloadI32())
                offers.append(SanctuaryOfferSaveState(
                    price: price, payload: .wand(ordinal: 0, wand: WandSaveState(fromWand: try readWandEntry()))))
            default:
                throw SaveError.invalidGameplayField(.sanctuaryOfferPayload)
            }
            return offers
        }
        var sanctuary: SanctuarySaveState?
        if flags & SaveCodec.sanctuaryBlockFlag != 0 {
            let sanctuaryLevel = Int(try payloadI32())
            let enteredAtTick = try payloadU64()
            let generationSeed = try payloadU64()
            let offers = flags & SaveCodec.sanctuaryOfferListFlag != 0
                ? try readSanctuaryOffers() : try readLegacySanctuaryOffers()
            let perkChoice: SanctuaryPerkChoice
            if flags & SaveCodec.sanctuaryPerkChoiceFlag != 0 {
                // Checked before any entry is read, so a damaged count allocates nothing.
                let perkOfferCount = Int(try payloadU8())
                guard perkOfferCount <= SanctuarySaveState.maximumPerkOffers else {
                    throw SaveError.oversizedCount(field: .sanctuaryPerkOffers, declared: perkOfferCount,
                                                   limit: SanctuarySaveState.maximumPerkOffers)
                }
                var perkOffers: [PerkType] = []
                for _ in 0..<perkOfferCount {
                    perkOffers.append(try readPerkCode())
                }
                var takenPerk: PerkType?
                switch try payloadU8() {
                case 0:
                    break
                case 1:
                    takenPerk = try readPerkCode()
                default:
                    throw SaveError.invalidGameplayField(.sanctuaryPerkTaken)
                }
                perkChoice = SanctuaryPerkChoice(offers: perkOffers, taken: takenPerk)
            } else {
                // A save from before the perk block: the run held its entry perks
                // when it was saved, so the generator returns the visit's offers.
                perkChoice = SanctuaryPerkChoice.generate(seed: seed, level: level,
                                                          activePerks: Set(activePerks))
            }
            var rerollIndex = 0
            if flags & SaveCodec.sanctuaryRerollFlag != 0 {
                // A writer flags only a used reroll, so the byte is exactly 1.
                rerollIndex = Int(try payloadU8())
                guard rerollIndex == SanctuaryVisit.maximumRerollIndex else {
                    throw SaveError.invalidGameplayField(.sanctuaryRerollIndex)
                }
            }
            let block = SanctuarySaveState(level: sanctuaryLevel, enteredAtTick: enteredAtTick,
                                           generationSeed: generationSeed, offers: offers,
                                           perkChoice: perkChoice, rerollIndex: rerollIndex)
            try RunSaveState.validateSanctuary(block, seed: seed, level: level, tick: tick, modifiers: modifiers,
                                               activePerks: Set(activePerks))
            sanctuary = block
        }

        // ---- Creature relations (header flag bit 3) ----
        if flags & SaveCodec.creatureRelationsBlockFlag != 0 {
            let entryCount = Int(try payloadU32())
            guard entryCount > 0 else {
                throw SaveError.invalidGameplayField(.creatureRelationCount)
            }
            // Checked before any entry is read, so a damaged count allocates nothing.
            let entryLimit = min(creatures.count, SaveCodec.maximumCreatureCount)
            guard entryCount <= entryLimit else {
                throw SaveError.oversizedCount(field: .creatureRelations, declared: entryCount, limit: entryLimit)
            }
            func payloadOptionalU64() throws -> UInt64? {
                switch try payloadU8() {
                case 0: return nil
                case 1: return try payloadU64()
                default: throw SaveError.invalidGameplayField(.creatureRelationFlag)
                }
            }
            var relationIndexById: [UInt64: Int] = [:]
            for (index, creature) in creatures.enumerated() {
                relationIndexById[creature.id] = index
            }
            var previousId: UInt64?
            for _ in 0..<entryCount {
                let creatureId = try payloadU64()
                if let previousId, creatureId <= previousId {
                    throw SaveError.invalidGameplayField(.creatureRelationOrder)
                }
                previousId = creatureId
                guard let creatureIndex = relationIndexById[creatureId] else {
                    throw SaveError.invalidGameplayField(.creatureRelationId)
                }
                let packId = try payloadOptionalU64()
                let provoked: Bool
                switch try payloadU8() {
                case 0: provoked = false
                case 1: provoked = true
                default: throw SaveError.invalidGameplayField(.creatureRelationFlag)
                }
                let lockedTargetId = try payloadOptionalU64()
                guard packId != nil || provoked || lockedTargetId != nil else {
                    throw SaveError.invalidGameplayField(.creatureRelationEmpty)
                }
                creatures[creatureIndex].packId = packId
                creatures[creatureIndex].provoked = provoked
                creatures[creatureIndex].lockedTargetId = lockedTargetId
            }
        }

        // ---- Boss encounter (header flag bit 5) ----
        // Only what a value cannot represent is refused here; `validateBoss`
        // checks the values once the state is complete.
        var boss: BossSaveState?
        if hasBossBlock {
            func payloadFlag(_ field: SaveField) throws -> Bool {
                switch try payloadU8() {
                case 0: return false
                case 1: return true
                default: throw SaveError.invalidGameplayField(field)
                }
            }
            func payloadCell() throws -> CellPosition {
                let x = Int(try payloadI32())
                return CellPosition(x: x, y: Int(try payloadI32()))
            }
            func payloadAttackKind() throws -> BossEncounter.AttackKind {
                guard let kind = BossEncounter.AttackKind(rawValue: try payloadU8()) else {
                    throw SaveError.invalidGameplayField(.bossStage)
                }
                return kind
            }
            // The count is checked before any id is read.
            func payloadIds(_ field: SaveCountField, limit: Int) throws -> [UInt64] {
                let count = Int(try payloadU8())
                guard count <= limit else {
                    throw SaveError.oversizedCount(field: field, declared: count, limit: limit)
                }
                return try (0..<count).map { _ in try payloadU64() }
            }
            let origin = try payloadCell()
            let arena = BossArena(originX: origin.x, originY: origin.y, mirrored: try payloadFlag(.bossArena))
            guard let status = BossEncounter.Status(rawValue: try payloadU8()) else {
                throw SaveError.invalidGameplayField(.bossStatus)
            }
            let bossHealth = Int(try payloadU16())
            let position = try payloadCell()
            let stage: BossEncounter.Stage
            switch try payloadU8() {
            case 0: stage = .recover
            case 1: stage = .windup(try payloadAttackKind())
            case 2: stage = .strike(try payloadAttackKind())
            default: throw SaveError.invalidGameplayField(.bossStage)
            }
            let stageTicksRemaining = Int(try payloadU8())
            let patternIndex = Int(try payloadU8())
            let target = try payloadFlag(.bossTarget) ? try payloadCell() : nil
            let hitFlashTicksRemaining = Int(try payloadU8())
            let addIds = try payloadIds(.bossAdds, limit: BossEncounter.maxAdds)
            let rewardPickupIds = try payloadIds(.bossRewards, limit: CaveRun.bossRewardDrops.count)
            boss = BossSaveState(arena: arena, status: status, health: bossHealth, position: position, stage: stage,
                                 stageTicksRemaining: stageTicksRemaining, patternIndex: patternIndex,
                                 target: target, hitFlashTicksRemaining: hitFlashTicksRemaining,
                                 addIds: addIds, rewardPickupIds: rewardPickupIds)
        }

        // ---- Wand parts (header flag bit 6) ----
        var carriedParts: [WandPart.SaveState] = []
        if flags & SaveCodec.wandPartsBlockFlag != 0 {
            // Checked before any entry is read, so a damaged count allocates nothing.
            let partCount = Int(try payloadU32())
            guard partCount <= CaveRun.maxCarriedParts else {
                throw SaveError.oversizedCount(field: .carriedParts, declared: partCount,
                                               limit: CaveRun.maxCarriedParts)
            }
            func readBlockPart() throws -> WandPart.SaveState {
                try readWandPart(typeError: .invalidGameplayField(.wandPartType),
                                 tierError: .invalidGameplayField(.wandPartTier))
            }
            for _ in 0..<partCount {
                carriedParts.append(try readBlockPart())
            }
            for index in wands.indices {
                switch try payloadU8() {
                case 0:
                    break
                case 1:
                    wands[index].installedParts = InstalledWandParts(
                        core: try readBlockPart(), grip: try readBlockPart(), emitter: try readBlockPart())
                default:
                    throw SaveError.invalidGameplayField(.wandPartRecordFlag)
                }
            }
            guard !carriedParts.isEmpty || wands.contains(where: { $0.installedParts != nil }) else {
                throw SaveError.invalidGameplayField(.wandPartsEmpty)
            }
        }
        // Header flags select the optional blocks, so the content ends here.
        guard offset == contentEnd else {
            throw SaveError.payloadSizeMismatch(declaredBytes: bytes.count,
                                                actualBytes: offset + SaveChecksum.byteCount)
        }
        try RunSaveState.validateCreatureRelations(creatures)
        let savedWands = wands.map { WandSaveState(fromWand: $0) }
        try RunSaveState.validateWandParts(carried: carriedParts, wands: savedWands)

        // Build chunks array in canonical (y, x) order for deterministic round-trips.
        let sortedChunkKeys = chunks.keys.sorted { posA, posB in
            if posA.y != posB.y { return posA.y < posB.y }
            return posA.x < posB.x
        }
        let sortedChunks = sortedChunkKeys.map { key in
            let value = chunks[key]!
            return ChunkSnapshot(position: key, cells: value.cells, thermalStates: value.thermalStates,
                                 velocityYQ8: value.velocityYQ8,
                                 travelRemainderQ8: value.travelRemainderQ8)
        }

        let state = RunSaveState(
            seed: seed,
            tick: tick,
            randomState: randomState,
            storedDigest: storedDigest,
            chunks: sortedChunks,
            commands: commands,
            chunkFlows: chunkFlows,
            characterPosition: CellPosition(x: charX, y: charY),
            characterGrounded: grounded,
            characterVerticalVelocity: verticalVelocity,
            characterVerticalRemainder: verticalRemainder,
            characterLastLandingImpactVelocity: lastLandingImpactVelocity,
            characterFallStartY: fallStartY,
            healthThousandths: healthThousandths,
            runGold: UInt32(runGold),
            runKills: UInt32(runKills),
            level: level,
            biomeName: biomeName,
            outcome: outcome,
            causeOfDeath: causeOfDeath,
            lastDamageCause: lastDamageCause,
            playerStatuses: playerStatuses,
            runStartTick: runStartTick,
            fallLimit: fallLimit,
            nextCreatureId: nextCreatureId,
            maxGlobalExcavations: maxGlobalExcavations,
            globalExcavatedCells: globalExcavatedCells,
            wormExcavations: wormExcavations,
            activePerks: activePerks,
            flaskCapacity: flaskCapacity,
            flaskContents: flaskContents,
            wands: savedWands,
            wandRuntimes: wandRuntimes,
            worldWidth: worldWidth,
            worldHeight: worldHeight,
            worldSpawn: expectedSpawn,
            worldExtentsMinX: worldExtentsMinX,
            worldExtentsMinY: worldExtentsMinY,
            worldExtentsMaxX: worldExtentsMaxX,
            worldExtentsMaxY: worldExtentsMaxY,
            creatures: creatures,
            biomeHazards: biomeHazards,
            nextHazardId: nextHazardId,
            modifiers: modifiers,
            pickups: pickups,
            nextPickupId: nextPickupId,
            sanctuary: sanctuary,
            debris: debris,
            boss: boss,
            carriedParts: carriedParts
        )
        try state.validateBoss()
        return state
    }

    // MARK: - Helper functions for CaveRun types

    private func outcomeCodeCaveRun(_ outcome: CaveRun.Outcome) -> UInt8 {
        outcome.saveCode
    }

    private func outcomeFromCodeCaveRun(_ code: UInt8) throws -> CaveRun.Outcome {
        guard let outcome = CaveRun.Outcome(saveCode: code) else {
            throw SaveError.invalidGameplayField(.outcome)
        }
        return outcome
    }

    private func damageCauseFromCodeCaveRun(_ code: UInt8) throws -> CaveRun.DamageCause? {
        guard code != 0 else { return nil }
        guard let cause = CaveRun.DamageCause(saveCode: code) else {
            throw SaveError.invalidGameplayField(.damageSource)
        }
        return cause
    }

    private func damageSourceCodeCreature(_ source: Creature.DamageSource?) -> UInt8 {
        switch source {
        case nil: return 0
        case .material: return 1
        case .projectile: return 2
        case .explosion: return 3
        case .contact: return 4
        }
    }

    private func damageSourceFromCodeCaveRun(_ code: UInt8) throws -> Creature.DamageSource? {
        switch code {
        case 0: return nil
        case 1: return .material
        case 2: return .projectile
        case 3: return .explosion
        case 4: return .contact
        default: throw SaveError.invalidGameplayField(.damageSource)
        }
    }


    // MARK: - Encoder

    internal final class Encoder {
        var bytes: [UInt8] = []

        func writeU8(_ value: UInt8) {
            bytes.append(value)
        }

        func writeU16(_ value: UInt16) {
            bytes.append(UInt8(truncatingIfNeeded: value))
            bytes.append(UInt8(truncatingIfNeeded: value >> 8))
        }

        func writeU32(_ value: UInt32) {
            bytes.append(UInt8(truncatingIfNeeded: value))
            bytes.append(UInt8(truncatingIfNeeded: value >> 8))
            bytes.append(UInt8(truncatingIfNeeded: value >> 16))
            bytes.append(UInt8(truncatingIfNeeded: value >> 24))
        }

        func writeU64(_ value: UInt64) {
            for shift in stride(from: 0, to: 64, by: 8) {
                bytes.append(UInt8(truncatingIfNeeded: value >> shift))
            }
        }

        /// A presence byte (0 or 1), then the value if present.
        func writeOptionalU64(_ value: UInt64?) {
            if let value {
                writeU8(1)
                writeU64(value)
            } else {
                writeU8(0)
            }
        }

        func writeI32(_ value: Int32) {
            let u32 = UInt32(bitPattern: value)
            writeU32(u32)
        }

        /// The boss encounter block; `RunSaveState.validateBoss` has bounded every value.
        func writeBoss(_ boss: BossSaveState) {
            func writeCell(_ cell: CellPosition) {
                writeI32(Int32(cell.x))
                writeI32(Int32(cell.y))
            }
            func writeIds(_ ids: [UInt64]) {
                writeU8(UInt8(ids.count))
                ids.forEach(writeU64)
            }
            writeCell(CellPosition(x: boss.arena.originX, y: boss.arena.originY))
            writeU8(boss.arena.mirrored ? 1 : 0)
            writeU8(boss.status.rawValue)
            writeU16(UInt16(boss.health))
            writeCell(boss.position)
            // The attack kind follows only the stages that have one.
            switch boss.stage {
            case .recover:
                writeU8(0)
            case .windup(let kind):
                writeU8(1)
                writeU8(kind.rawValue)
            case .strike(let kind):
                writeU8(2)
                writeU8(kind.rawValue)
            }
            writeU8(UInt8(boss.stageTicksRemaining))
            writeU8(UInt8(boss.patternIndex))
            writeU8(boss.target == nil ? 0 : 1)
            if let target = boss.target {
                writeCell(target)
            }
            writeU8(UInt8(boss.hitFlashTicksRemaining))
            writeIds(boss.addIds)
            writeIds(boss.rewardPickupIds)
        }

        /// One debris block (`debrisHeaderByteCount`, `debrisEntryByteCount`,
        /// `materialThrowByteCount`); the caller has validated the state.
        func writeDebris(_ state: DebrisState) {
            writeU64(state.nextId)
            writeU32(UInt32(state.particles.count))
            for particle in state.particles {
                writeU64(particle.id)
                writeU8(particle.material.rawValue)
                writeI32(particle.position.x)
                writeI32(particle.position.y)
                writeI32(particle.velocity.x)
                writeI32(particle.velocity.y)
                writeU16(particle.gravityFactor)
                writeU16(particle.lifetimeTicks)
                writeU16(particle.age)
                writeU8(particle.origin.rawValue)
            }
            writeU8(UInt8(state.queuedThrows.count))
            for materialThrow in state.queuedThrows {
                writeI32(Int32(materialThrow.cells.minX))
                writeI32(Int32(materialThrow.cells.minY))
                writeI32(Int32(materialThrow.cells.maxX))
                writeI32(Int32(materialThrow.cells.maxY))
                writeI32(materialThrow.impulse.x)
                writeI32(materialThrow.impulse.y)
                writeU8(UInt8(materialThrow.cellLimit))
                writeU8(materialThrow.matter.rawValue)
            }
        }

        /// One wand part entry: the pickup part layout without its kind byte.
        func writeWandPart(_ part: WandPart.SaveState) {
            writeU8(part.partType.rawValue)
            writeU8(part.tier)
            writeU8(UInt8(bitPattern: part.statDeltas.capacityDelta))
            writeU16(UInt16(bitPattern: part.statDeltas.castDelayDelta))
            writeU16(UInt16(bitPattern: part.statDeltas.rechargeDelta))
            writeU8(UInt8(bitPattern: part.statDeltas.manaMaxDelta))
            writeU8(UInt8(bitPattern: part.statDeltas.manaRegenDelta))
            writeU8(UInt8(bitPattern: part.statDeltas.spreadDelta))
            writeU8(part.flags.rawValue)
            writeString(part.partId)
        }

        /// One wand entry: a loadout wand, or a wand the sanctuary shop sells.
        func writeWandEntry(_ wand: WandSaveState) throws {
            guard Int(wand.capacity) <= SaveCodec.maximumSpellSlots else {
                throw SaveError.oversizedCount(field: .wands, declared: Int(wand.capacity), limit: SaveCodec.maximumSpellSlots)
            }
            writeU8(wand.capacity)
            writeU8(wand.activeSlotIndex)
            writeI32(Int32(wand.castDelayTicks))
            writeI32(Int32(wand.rechargeTimeTicks))
            writeU8(wand.manaMax)
            writeU8(wand.manaRegenPerTick)
            writeI32(Int32(wand.spreadDegrees))
            writeU8(UInt8(wand.slots.count))
            for slot in wand.slots {
                if let spell = slot {
                    writeU8(1)
                    writeString(spell.blueprintId)
                    writeU16(spell.cooldownRemaining)
                    // Reserved byte, always 0: formerly mana held for a
                    // refund on cast release, which no longer exists.
                    writeU8(0)
                    writeU8(spell.modifierApplied ? 1 : 0)
                } else {
                    writeU8(0)
                }
            }
        }

        // v4 helpers
        func writeString(_ str: String) {
            let data = str.data(using: .utf8)!
            writeU16(UInt16(data.count))
            bytes.append(contentsOf: data)
        }

        func writeStatusSlots(_ slots: StatusSlots) {
            for status in CreatureStatus.allCases {
                if let effect = slots[status] {
                    writeU8(1)
                    writeU8(status.rawValue)
                    writeI32(Int32(effect.remainingTicks))
                    writeU8(effect.source.rawValue)
                    writeI32(Int32(effect.potency))
                } else {
                    writeU8(0)
                }
            }
        }

        func writeSegmentedBody(_ body: Creature.SegmentedBody) {
            writeU32(UInt32(body.segments.count))
            for segment in body.segments {
                writeI32(Int32(segment.position.x))
                writeI32(Int32(segment.position.y))
            }
        }

        func writeStatusArray(_ slots: [CreatureStatusEffect?]) {
            // Expects exactly 7 slots in CreatureStatus.allCases order
            for status in slots {
                if let effect = status {
                    writeU8(1)
                    writeU8(effect.status.rawValue)
                    writeI32(Int32(effect.remainingTicks))
                    writeU8(effect.source.rawValue)
                    writeI32(Int32(effect.potency))
                } else {
                    writeU8(0)
                }
            }
        }

        func writeSegmentedBodySaveState(_ body: SegmentedBodySaveState) {
            writeU32(UInt32(body.segments.count))
            for segment in body.segments {
                writeI32(Int32(segment.position.x))
                writeI32(Int32(segment.position.y))
            }
        }

        // MARK: - v4 enum writers

        func writeDamageCauseCode(_ cause: CaveRun.DamageCause?) {
            writeU8(cause?.saveCode ?? 0)
        }

        func writeDamageSourceCode(_ source: Creature.DamageSource?) {
            if let source = source {
                // Map DamageSource string to fixed codes
                let code: UInt8
                switch source.rawValue {
                case "material": code = 1
                case "projectile": code = 2
                case "explosion": code = 3
                case "contact": code = 4
                default: code = 0
                }
                writeU8(code)
            } else {
                writeU8(0)
            }
        }

        func writePerkCode(_ perk: PerkType) {
            // PerkType has no rawValue; use index in allCases (sorted by description)
            if let index = PerkType.allCases.firstIndex(of: perk) {
                writeU8(UInt8(index))
            } else {
                writeU8(255) // invalid, should not happen
            }
        }

        func writeBiomeHazardKindCode(_ kind: BiomeHazard.Kind) {
            if let index = BiomeHazard.Kind.allCases.firstIndex(of: kind) {
                writeU8(UInt8(index))
            } else {
                writeU8(255)
            }
        }

        func writeCreatureKindCode(_ kind: Creature.Kind) {
            if let index = Creature.Kind.allCases.firstIndex(of: kind) {
                writeU8(UInt8(index))
            } else {
                writeU8(255)
            }
        }
    }
}

private func writeU16(_ value: UInt16, into bytes: inout [UInt8], at offset: Int) {
    bytes[offset] = UInt8(truncatingIfNeeded: value)
    bytes[offset + 1] = UInt8(truncatingIfNeeded: value >> 8)
}

private func writeU32(_ value: UInt32, into bytes: inout [UInt8], at offset: Int) {
    bytes[offset] = UInt8(truncatingIfNeeded: value)
    bytes[offset + 1] = UInt8(truncatingIfNeeded: value >> 8)
    bytes[offset + 2] = UInt8(truncatingIfNeeded: value >> 16)
    bytes[offset + 3] = UInt8(truncatingIfNeeded: value >> 24)
}

private func writeU64(_ value: UInt64, into bytes: inout [UInt8], at offset: Int) {
    for shift in stride(from: 0, to: 64, by: 8) {
        bytes[offset + shift / 8] = UInt8(truncatingIfNeeded: value >> shift)
    }
}

private func readU16(_ bytes: [UInt8], at offset: Int) -> UInt16 {
    UInt16(bytes[offset]) | UInt16(bytes[offset + 1]) << 8
}

private func readU32(_ bytes: [UInt8], at offset: Int) -> UInt32 {
    UInt32(bytes[offset]) | UInt32(bytes[offset + 1]) << 8 | UInt32(bytes[offset + 2]) << 16 | UInt32(bytes[offset + 3]) << 24
}

private func readU64(_ bytes: [UInt8], at offset: Int) -> UInt64 {
    var value: UInt64 = 0
    for shift in stride(from: 0, to: 64, by: 8) {
        value |= UInt64(bytes[offset + shift / 8]) << shift
    }
    return value
}

private func outcomeCode(_ outcome: BeaconRun.Outcome) -> UInt8 {
    switch outcome {
    case .playing: return 0
    case .won: return 1
    case .fell: return 2
    case .exhausted: return 3
    }
}

private func outcomeFromCode(_ code: UInt8) throws -> BeaconRun.Outcome {
    switch code {
    case 0: return .playing
    case 1: return .won
    case 2: return .fell
    case 3: return .exhausted
    default: throw SaveError.invalidGameplayField(.outcome)
    }
}

private func damageSourceCode(_ source: BeaconRun.DamageSource?) -> UInt8 {
    switch source {
    case .none: return 0
    case .fire: return 1
    case .vent: return 2
    case .warden: return 3
    }
}

private func damageSourceFromCode(_ code: UInt8) throws -> BeaconRun.DamageSource? {
    switch code {
    case 0: return nil
    case 1: return .fire
    case 2: return .vent
    case 3: return .warden
    default: throw SaveError.invalidGameplayField(.damageSource)
    }
}

/// Save codes of the player's outcome and damage causes, one table for every
/// format that persists them: the canonical run format (`SaveCodec`) and the
/// streamed run format (`StreamedRunCodec`). A cause is written as its code
/// or 0 for none, so an appended cause changes both formats.
extension PlayerVitals.Outcome {
    /// 0 playing, 1 died.
    var saveCode: UInt8 {
        switch self {
        case .playing: return 0
        case .died: return 1
        }
    }

    /// The outcome `saveCode` names; nil for an unknown code.
    init?(saveCode: UInt8) {
        guard let outcome = Self.allCases.first(where: { $0.saveCode == saveCode }) else { return nil }
        self = outcome
    }
}

extension PlayerVitals.DamageCause {
    /// 1...10; 0 is reserved for no cause.
    var saveCode: UInt8 {
        switch self {
        case .contact: return 1
        case .explosion: return 2
        case .fire: return 3
        case .lava: return 4
        case .acid: return 5
        case .fallDamage: return 6
        case .fellBelowLimit: return 7
        case .fallingIce: return 8
        case .creatureProjectile: return 9
        case .poison: return 10
        }
    }

    /// The cause `saveCode` names; nil for 0 (no cause) and for an unknown
    /// code, which callers tell apart.
    init?(saveCode: UInt8) {
        guard let cause = Self.allCases.first(where: { $0.saveCode == saveCode }) else { return nil }
        self = cause
    }
}
