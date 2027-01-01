/// Little-endian reader over the input of one `StreamedRunCodec` decode.
/// Every read throws `truncated(section)` when the bytes end first.
struct StreamedRunSaveReader {
    let input: [UInt8]
    private(set) var offset = 0
    var section: StreamedRunSaveSection = .header

    init(bytes: [UInt8]) {
        input = bytes
    }

    var remaining: Int { input.count - offset }

    /// Throws unless `count` entries of at least `byteCount` bytes each fit
    /// in the remaining input; called before allocating for them.
    func require(count: Int, byteCount: Int) throws {
        let (total, overflow) = count.multipliedReportingOverflow(by: byteCount)
        guard !overflow, total <= remaining else { throw StreamedRunSaveError.truncated(section) }
    }

    mutating func bytes(count: Int) throws -> ArraySlice<UInt8> {
        try require(count: count, byteCount: 1)
        defer { offset += count }
        return input[offset..<offset + count]
    }

    mutating func u8() throws -> UInt8 {
        try require(count: 1, byteCount: 1)
        defer { offset += 1 }
        return input[offset]
    }

    mutating func u16() throws -> UInt16 {
        try require(count: 2, byteCount: 1)
        defer { offset += 2 }
        return UInt16(input[offset]) | UInt16(input[offset + 1]) << 8
    }

    mutating func u32() throws -> UInt32 {
        try require(count: 4, byteCount: 1)
        defer { offset += 4 }
        var value: UInt32 = 0
        for byte in 0..<4 {
            value |= UInt32(input[offset + byte]) << (8 * byte)
        }
        return value
    }

    mutating func u64() throws -> UInt64 {
        try require(count: 8, byteCount: 1)
        defer { offset += 8 }
        var value: UInt64 = 0
        for byte in 0..<8 {
            value |= UInt64(input[offset + byte]) << (8 * byte)
        }
        return value
    }

    mutating func i32() throws -> Int {
        Int(Int32(bitPattern: try u32()))
    }

    /// A 0/1 byte; any other value throws `error`.
    mutating func bool(orThrow error: StreamedRunSaveError) throws -> Bool {
        switch try u8() {
        case 0: return false
        case 1: return true
        default: throw error
        }
    }

    /// The vitals section: health u32 (thousandths), outcome u8, cause of
    /// death u8 and last damage cause u8, causes by `saveCode` with 0 for
    /// none. Throws `invalidVitals` for an unknown outcome or cause code;
    /// `StreamedRunSaveLimits.validateVitals` checks the values.
    mutating func readVitals() throws -> PlayerVitals {
        let health = try u32()
        let outcomeCode = try u8()
        let causeOfDeathCode = try u8()
        let lastDamageCauseCode = try u8()
        guard let outcome = PlayerVitals.Outcome(saveCode: outcomeCode) else {
            throw StreamedRunSaveError.invalidVitals(.outcome)
        }
        func cause(_ code: UInt8, _ field: StreamedRunVitalsField) throws -> PlayerVitals.DamageCause? {
            guard code != 0 else { return nil }
            guard let cause = PlayerVitals.DamageCause(saveCode: code) else {
                throw StreamedRunSaveError.invalidVitals(field)
            }
            return cause
        }
        var vitals = PlayerVitals(healthThousandths: Int(health))
        vitals.outcome = outcome
        vitals.causeOfDeath = try cause(causeOfDeathCode, .causeOfDeath)
        vitals.lastDamageCause = try cause(lastDamageCauseCode, .lastDamageCause)
        return vitals
    }

    /// The wand section: capacity u8, active slot u8, cast delay and recharge
    /// i32, mana maximum and regeneration u8, spread i32, slot count u8; per
    /// slot a 0/1 flag and, when 1, blueprint id (length u16, UTF-8 bytes),
    /// cooldown u16, a reserved 0 byte and a 0/1 modifier flag; then the
    /// current mana u8. Shape and stats are checked before any slot is read,
    /// an id's length before its bytes; `StreamedRunSaveLimits` checks the
    /// slots against the registry and the mana against the maximum.
    mutating func wand() throws -> (wand: WandSaveState, manaCurrent: UInt8) {
        let capacity = try u8()
        let activeSlotIndex = try u8()
        let castDelayTicks = try i32()
        let rechargeTimeTicks = try i32()
        let manaMax = try u8()
        let manaRegenPerTick = try u8()
        let spreadDegrees = try i32()
        let slotCount = try u8()
        try StreamedRunSaveLimits.validateWandShape(capacity: Int(capacity), activeSlotIndex: Int(activeSlotIndex),
                                                    slotCount: Int(slotCount))
        try StreamedRunSaveLimits.validateWandStats(castDelayTicks: castDelayTicks,
                                                    rechargeTimeTicks: rechargeTimeTicks,
                                                    spreadDegrees: spreadDegrees)
        var slots: [SpellSaveState?] = []
        slots.reserveCapacity(Int(capacity))
        for _ in 0..<capacity {
            guard try bool(orThrow: .invalidWand(.slotFlag)) else {
                slots.append(nil)
                continue
            }
            let idByteCount = Int(try u16())
            guard (1...StreamedRunCodec.maximumBlueprintIdByteCount).contains(idByteCount) else {
                throw StreamedRunSaveError.invalidWand(.blueprintId)
            }
            let idBytes = try bytes(count: idByteCount)
            let blueprintId = String(decoding: idBytes, as: UTF8.self)
            guard blueprintId.utf8.elementsEqual(idBytes) else { throw StreamedRunSaveError.invalidWand(.blueprintId) }
            let cooldownRemaining = try u16()
            guard try u8() == 0 else { throw StreamedRunSaveError.invalidWand(.reservedByte) }
            let modifierApplied = try bool(orThrow: .invalidWand(.modifierFlag))
            slots.append(SpellSaveState(blueprintId: blueprintId, cooldownRemaining: cooldownRemaining,
                                        modifierApplied: modifierApplied))
        }
        let manaCurrent = try u8()
        try StreamedRunSaveLimits.validateWandSlots(slots)
        try StreamedRunSaveLimits.validateWandMana(current: manaCurrent, maximum: manaMax)
        let wand = WandSaveState(capacity: capacity, activeSlotIndex: activeSlotIndex,
                                 castDelayTicks: castDelayTicks, rechargeTimeTicks: rechargeTimeTicks,
                                 manaMax: manaMax, manaRegenPerTick: manaRegenPerTick,
                                 spreadDegrees: spreadDegrees, slots: slots)
        return (wand, manaCurrent)
    }

    mutating func material() throws -> Material {
        let raw = try u8()
        guard let material = Material(rawValue: raw) else { throw StreamedRunSaveError.unknownMaterial(raw) }
        return material
    }

    /// The debris section: next debris id u64, count u32, then per particle
    /// its id, material, position, velocity, gravity factor, flying ticks left,
    /// age and origin (`SaveCodec.debrisEntryByteCount`), then the queued
    /// throws: count u8 and per throw its rectangle, impulse, cell limit and
    /// matter (`SaveCodec.materialThrowByteCount`).
    mutating func debris() throws -> DebrisState {
        var state = DebrisState(nextId: try u64())
        let count = Int(try u32())
        try require(count: count, byteCount: SaveCodec.debrisEntryByteCount)
        guard count <= maxLiveDebrisOfAllOrigins else { throw StreamedRunSaveError.invalidDebris(id: 0) }
        state.particles.reserveCapacity(count)
        for _ in 0..<count {
            let id = try u64()
            let carried = try material()
            let position = FixedPoint(x: Int32(try i32()), y: Int32(try i32()))
            let velocity = FixedPoint(x: Int32(try i32()), y: Int32(try i32()))
            let gravityFactor = try u16()
            let lifetimeTicks = try u16()
            let age = try u16()
            guard let origin = DebrisOrigin(rawValue: try u8()) else {
                throw StreamedRunSaveError.invalidDebris(id: id)
            }
            var particle = DebrisParticle(id: id, material: carried, position: position, velocity: velocity,
                                          gravityFactor: gravityFactor, lifetimeTicks: lifetimeTicks, origin: origin)
            particle.age = age
            state.particles.append(particle)
        }
        let throwCount = Int(try u8())
        guard throwCount <= maxQueuedMaterialThrows else { throw StreamedRunSaveError.invalidDebris(id: 0) }
        for _ in 0..<throwCount {
            let cells = CellRect(minX: try i32(), minY: try i32(), maxX: try i32(), maxY: try i32())
            let impulse = FixedPoint(x: Int32(try i32()), y: Int32(try i32()))
            let cellLimit = Int(try u8())
            guard let matter = ThrownMatter(rawValue: try u8()) else {
                throw StreamedRunSaveError.invalidDebris(id: 0)
            }
            state.queuedThrows.append(MaterialThrow(cells: cells, impulse: impulse, cellLimit: cellLimit, matter: matter))
        }
        try StreamedRunSaveLimits.validateDebris(state)
        return state
    }

    /// The gold section: total u64, next pickup id u64, count u32, then per
    /// drop its id u64, amount u32, cell x and y i32 and ticks left u16
    /// (`StreamedRunCodec.goldEntryByteCount`).
    mutating func gold() throws -> StreamedGold {
        let total = Int(truncatingIfNeeded: try u64())
        let nextPickupId = try u64()
        let count = Int(try u32())
        try require(count: count, byteCount: StreamedRunCodec.goldEntryByteCount)
        try StreamedRunSaveLimits.validateGoldPickupCount(count)
        var pickups: [PickupEntity] = []
        pickups.reserveCapacity(count)
        for _ in 0..<count {
            let id = try u64()
            let amount = Int(try u32())
            let position = CellPosition(x: try i32(), y: try i32())
            pickups.append(PickupEntity(id: id, drop: .gold(amount: amount), position: position,
                                        remainingTicks: Int(try u16())))
        }
        let state = StreamedGold(total: total, pickups: pickups, nextPickupId: nextPickupId)
        try StreamedRunSaveLimits.validateGold(state)
        return state
    }

    mutating func killedSpawns() throws -> [StreamedCreatures.SpawnIdentity] {
        let count = Int(try u32())
        try StreamedRunSaveLimits.validateKilledSpawnCount(count)
        try require(count: count, byteCount: StreamedRunCodec.killedEntryByteCount)
        var killed: [StreamedCreatures.SpawnIdentity] = []
        killed.reserveCapacity(count)
        for _ in 0..<count {
            let chunk = ChunkPosition(x: try i32(), y: try i32())
            killed.append(StreamedCreatures.SpawnIdentity(chunk: chunk, index: Int(try u8())))
        }
        try StreamedRunSaveLimits.validateKilledSpawns(killed)
        return killed
    }

    /// The content of one chunk whose tiles have `tileAmbients`: dense
    /// materials, then the sparse thermal and motion entries, on occupied cells
    /// and in strictly increasing index order. A cell without a thermal entry is
    /// in its start state there, so an entry must differ from that; a motion
    /// entry must be non-zero.
    mutating func content(at position: ChunkPosition, tileAmbients: TileAmbients) throws -> ChunkSnapshot {
        let cellCount = SimulationGrid.cellCount
        try require(count: StreamedRunCodec.minimumChunkContentBytes, byteCount: 1)
        var cells = [Material](repeating: .empty, count: cellCount)
        for index in 0..<cellCount {
            let raw = input[offset + index]
            guard let material = Material(rawValue: raw) else { throw StreamedRunSaveError.unknownMaterial(raw) }
            cells[index] = material
        }
        offset += cellCount

        let thermalCount = Int(try u16())
        guard thermalCount <= cellCount else { throw StreamedRunSaveError.malformedChunk(position) }
        try require(count: thermalCount, byteCount: StreamedRunCodec.thermalEntryByteCount)
        var thermalStates = tileAmbients.startStates(of: cells)
        var previous = -1
        for _ in 0..<thermalCount {
            let index = Int(try u16())
            guard index > previous, index < cellCount else { throw StreamedRunSaveError.malformedChunk(position) }
            previous = index
            var state = ThermalCellState()
            state.isBurning = try bool(orThrow: .invalidThermalState(position))
            state.burnElapsed = try u16()
            state.fireElapsed = try u16()
            state.steamDragPhase = try u16()
            state.temperature = Int16(bitPattern: try u16())
            state.latentHeat = Int16(bitPattern: try u16())
            state.turnCount = try u8()
            guard state != thermalStates[index], cells[index] != .empty else {
                throw StreamedRunSaveError.invalidThermalState(position)
            }
            thermalStates[index] = state
        }

        let motionCount = Int(try u16())
        guard motionCount <= cellCount else { throw StreamedRunSaveError.malformedChunk(position) }
        try require(count: motionCount, byteCount: StreamedRunCodec.motionEntryByteCount)
        var velocities = [Int32](repeating: 0, count: cellCount)
        var remainders = [Int32](repeating: 0, count: cellCount)
        previous = -1
        for _ in 0..<motionCount {
            let index = Int(try u16())
            guard index > previous, index < cellCount else { throw StreamedRunSaveError.malformedChunk(position) }
            previous = index
            let velocity = Int32(bitPattern: try u32())
            let remainder = Int32(bitPattern: try u32())
            guard velocity != 0 || remainder != 0, cells[index] != .empty else {
                throw StreamedRunSaveError.invalidMotionState(position)
            }
            velocities[index] = velocity
            remainders[index] = remainder
        }

        let content = ChunkSnapshot(position: position, cells: cells, thermalStates: thermalStates,
                                    velocityYQ8: velocities, travelRemainderQ8: remainders)
        try StreamedRunSaveLimits.validateChunkContent(content)
        return content
    }
}
