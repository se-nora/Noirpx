/// Versioned, fail-closed in-memory save encoding of a `StreamedRun`
/// ("NRSW"), separate from the Cave formats ("NRSV"): each rejects
/// the other's bytes by magic.
///
/// Little-endian layout, version 12:
/// 1. header (8 B): magic, format version u16, terrain version u16;
/// 2. run (37 B): seed, tick and random state u64, start tag u8 and
///    parameter i32, focus x and y i32;
/// 3. character (35 B): position, grounded, vertical velocity and remainder,
///    landing impact velocity, fall start (flag and y), landed this tick,
///    landing fall distance, levitation energy;
/// 4. vitals (8 B): health in thousandths u32, outcome u8 (0 playing, 1
///    died), cause of death u8 and last damage cause u8 (the causes'
///    `saveCode`, 0 for none), used sanctuary rooms u8 (bit i for room i);
/// 5. wand (18 to `maximumWandSectionByteCount` B): capacity u8, active slot
///    u8, cast delay and recharge ticks i32, mana maximum and regeneration
///    u8, spread i32, slot count u8; per slot a flag u8 and, when 1, the
///    blueprint id (length u16, then 1 to `maximumBlueprintIdByteCount`
///    UTF-8 bytes of a `RecipeRegistry` id), remaining cooldown u16, a
///    reserved 0 byte and a modifier-applied flag u8; then the current mana
///    u8;
/// 6. commands: count u32, then x i32, y i32, material u8, spell flag u8 per
///    queued command (all for the next tick), in queue order;
/// 7. brush (the next tick's brush work): stroke count u32, then from x and
///    y, to x and y i32, radius u8 and material u8 per stroke, in queue
///    order; then a blast flag u8 and, when 1, center x and y i32 and radius
///    u8;
/// 8. resident: count u32, then per resident chunk in ascending (y, x) order
///    x i32, y i32, external-write flag u8 and kind u8 (0: the generated
///    chunk; 1: content follows);
/// 9. store: bound u32, reverted count u64, count u32, then x i32, y i32 and
///    content per stored chunk, oldest first;
/// 10. flows (the completed tick's liquid flow field): count u32, then per
///    resident chunk with an entry in strictly ascending (y, x) order x i32,
///    y i32, dx u16 and dy u16 (two's-complement bit patterns, each within
///    `±FlowVelocity.maximumMagnitudeQ8`);
/// 11. debris: next debris id u64, count u32 (at most `maxLiveDebris` of
///    origin 0 and `maxLiveThrownDebris` of origin 1), then per particle in
///    strictly ascending id order id u64, material u8, position x and y and
///    velocity x and y i32 (raw Q8), gravity factor, flying ticks left and age
///    u16, origin u8 (0 explosion, 1 thrown). A particle's chunk need not be
///    resident. Then the material throws queued for the next tick: count u8
///    (at most `maxQueuedMaterialThrows`), then per throw in queue order the
///    rectangle's minX, minY, maxX and maxY i32 (within
///    `Simulation.coordinateBounds`, also past the world), impulse x and y i32
///    (raw Q8), cell limit u8 and matter u8 (0 water and oil, 1 sand);
/// 12. gold: total u64 (at most `Int64.max`), next pickup id u64 (above every
///     live id), count u32 (at most `CaveRun.maxLivePickups`), then per drop
///     in strictly ascending id order id u64, amount u32 (at least 1), cell x
///     and y i32 (in the world) and ticks left u16 (1 to
///     `PickupEntity.lifetimeTicks`). A dead run may hold both a total and
///     drops;
/// 13. killed (the killed record): count u32 (at most
///     `StreamedCreatures.maxKilledSpawns`), then per killed planned spawn,
///     oldest kill first, chunk x and y i32 (in `StreamedWorld.worldChunks`)
///     and plan index u8 (below
///     `StreamedWorldGenerator.maxCreatureSpawnsPerChunk`), no spawn twice.
///     The order is kept because a full record forgets its oldest kill.
///
/// Living creatures are not saved: a restore lists none, and the population
/// passes rebuild from the plan those the killed record does not hold.
///
/// The wand is the run's one `WandController`, saved beside the run and kept
/// out of it: it never enters the run section, the simulation's random state
/// or the snapshot digest. Its cast state, next slot, modifier queue, pending
/// aim offsets and cast events are not saved: a restore starts idle at slot 0
/// with all of them empty, and reseeds the wand's random stream from the
/// run's seed as wand 0. The encoder refuses perk values other than none and
/// a mana pool whose maximum or regeneration differs from the wand's, which
/// a restore rebuilds from the wand.
///
/// Content: materials[4,096] u8, then the non-zero thermal states (count u16;
/// index u16, burning u8, burn and fire elapsed u16, steam drag phase u16,
/// temperature and latent heat u16 as two's-complement bit patterns, turn
/// count u8; a state the material cannot hold is rejected) and the non-zero
/// motion states (count u16; index u16, velocity i32, remainder i32), each by
/// strictly increasing index.
///
/// Encoding is pure. Every decode limit is at least as wide as a live run
/// reaches, or the encoder applies it too: both run the checks of
/// `StreamedRunSaveLimits`, so whatever encodes decodes to an equal run.
/// Decoding builds nothing until every byte has been read and checked.
/// A stroke's clip and character body and a blast's power are derived again
/// by the run's brush API, which the decoder replays the brush work through;
/// the encoder refuses brush work that API would not rebuild.
/// In-flight projectiles and rigid bodies are not saved, and the encoder
/// refuses a run with a queued explosion; their ids restart at 1 after a
/// restore, debris ids continue. The character's id and perks are not saved: the encoder
/// refuses values other than the defaults a restore gives. Vitals are saved
/// only as the run's damage rules leave them (`StreamedRunSaveLimits`
/// `.validateVitals`), and a dead run holds no queued writes.
public struct StreamedRunCodec: Sendable {
    public static let magic: [UInt8] = [0x4E, 0x52, 0x53, 0x57] // NRSW
    public static let formatVersion: UInt16 = 12
    /// Most queued commands a save holds. Painting has no per-tick cap, so the
    /// encoder refuses a run past it.
    public static let maximumCommandCount = 65_536

    static let headerByteCount = 8
    static let runByteCount = 37
    static let characterByteCount = 35
    static let vitalsByteCount = 8
    /// The wand section without its slots: the 17-byte entry header and the
    /// current mana. An empty slot adds its flag byte.
    static let wandSectionFixedByteCount = 18
    /// A filled slot without its id bytes: flag, id length, cooldown,
    /// reserved byte and modifier flag.
    static let wandSlotFixedByteCount = 7
    /// Longest slot blueprint id in UTF-8 bytes (15, `gunpowder_blast`): the
    /// registry's longest id, and a decode limit. The registry is non-empty
    /// by construction (a test pins the value and that it is positive); the
    /// cap is part of the format, so a build whose registry gains a longer id
    /// bumps `formatVersion`.
    public static let maximumBlueprintIdByteCount = RecipeRegistry.blueprintById.keys.map(\.utf8.count).max() ?? 0
    /// The longest wand section: every slot filled with a longest id (194).
    public static let maximumWandSectionByteCount = wandSectionFixedByteCount
        + SaveCodec.maximumSpellSlots * (wandSlotFixedByteCount + maximumBlueprintIdByteCount)
    static let commandByteCount = 10
    static let strokeByteCount = 18
    static let blastByteCount = 9
    static let residentEntryByteCount = 10
    static let storeHeaderByteCount = 16
    static let storeEntryByteCount = 8
    static let thermalEntryByteCount = 14
    static let motionEntryByteCount = 10
    static let flowEntryByteCount = 12
    static let goldHeaderByteCount = 20
    static let goldEntryByteCount = 22
    static let killedHeaderByteCount = 4
    static let killedEntryByteCount = 9
    /// Content with no thermal or motion entry.
    static let minimumChunkContentBytes = SimulationGrid.cellCount + 4
    /// Content with a thermal and a motion entry for every cell (102,404).
    public static let maximumChunkContentBytes = SimulationGrid.cellCount
        * (1 + thermalEntryByteCount + motionEntryByteCount) + 4
    /// The longest save: every section at its limit (316,483,041).
    public static let maximumEncodedByteCount = headerByteCount + runByteCount + characterByteCount
        + vitalsByteCount
        + maximumWandSectionByteCount
        + (4 + maximumCommandCount * commandByteCount)
        + (4 + StreamedRunSaveLimits.maximumPaintStrokeCount * strokeByteCount + 1 + blastByteCount)
        + (4 + StreamedWorld.maxResidentSimulationChunks * (residentEntryByteCount + maximumChunkContentBytes))
        + (storeHeaderByteCount + ModifiedChunkStore.shippedBound * (storeEntryByteCount + maximumChunkContentBytes))
        + (4 + StreamedWorld.maxResidentSimulationChunks * flowEntryByteCount)
        + SaveCodec.maximumDebrisBlockByteCount
        + (goldHeaderByteCount + CaveRun.maxLivePickups * goldEntryByteCount)
        + (killedHeaderByteCount + StreamedCreatures.maxKilledSpawns * killedEntryByteCount)

    public init() {}

    // MARK: Encoding

    /// Encodes `run`. Throws the error decoding would throw when the run
    /// breaks a save limit (a command count above `maximumCommandCount`, an
    /// invalid motion state, a store bound other than the shipped one, brush
    /// work above its limits), and `invalidBrush` or `invalidCharacterField`
    /// for state the save does not hold (a queued explosion, brush work the
    /// run's brush API would not rebuild, a character id or perk other than
    /// the default), and `invalidVitals` for vitals the run's rules cannot
    /// reach or a dead run with queued writes. Saves `wands` as the run's
    /// wand: throws `missingWand` without one, `invalidWand` for a wand the
    /// format cannot hold or a restore would not rebuild (perks, a mana pool
    /// out of step with the wand) and `unknownBlueprintId` for a slot spell
    /// missing from `RecipeRegistry`.
    public func encode(_ run: StreamedRun, wands: WandController?) throws -> [UInt8] {
        try encodeWithSectionOffsets(run, wands: wands).bytes
    }

    /// `encode(_:wands:)` with the byte offset where each section starts.
    func encodeWithSectionOffsets(_ run: StreamedRun, wands: WandController?) throws
        -> (bytes: [UInt8], offsets: [StreamedRunSaveSection: Int]) {
        let world = run.world
        let simulation = world.simulation
        let focus = run.focus
        let tick = world.currentTick
        let character = run.character
        let vitals = run.vitals

        try StreamedRunSaveLimits.validateStart(run.start, generator: world.generator)
        try StreamedRunSaveLimits.validateFocusInWorld(focus)
        try StreamedRunSaveLimits.validateCharacter(character)
        try StreamedRunSaveLimits.validateFocus(focus, character: character)
        try StreamedRunSaveLimits.validateVitals(vitals)
        try StreamedRunSaveLimits.validateUsedSanctuaries(run.usedSanctuaries)
        let (wandState, manaCurrent) = try Self.wandState(of: wands)
        let residentPositions = simulation.residentChunks.sorted { ($0.y, $0.x) < ($1.y, $1.x) }
        let resident = try StreamedRunSaveLimits.validateResident(residentPositions, focus: focus)
        let commands = simulation.pendingCommands
        try StreamedRunSaveLimits.validateCommands(commands, tick: tick, resident: resident)
        let brush = try Self.brushWork(of: run)
        try StreamedRunSaveLimits.validateBrush(strokes: brush.strokes, blast: brush.blast, tick: tick,
                                                resident: resident)
        try StreamedRunSaveLimits.validateQueuedWrites(
            outcome: vitals.outcome,
            hasQueuedWrites: !commands.isEmpty || !brush.strokes.isEmpty || brush.blast != nil
                || !simulation.debrisState.queuedThrows.isEmpty)
        var residentEntries: [(position: ChunkPosition, externallyModified: Bool, content: ChunkSnapshot?)] = []
        residentEntries.reserveCapacity(residentPositions.count)
        for position in residentPositions {
            let externallyModified = world.isExternallyModified(position)
            let content = StreamedResidency.normalized(simulation.residentChunkContent(at: position)
                ?? ChunkSnapshot(position: position,
                                 cells: [Material](repeating: .empty, count: SimulationGrid.cellCount)))
            try StreamedRunSaveLimits.validateChunkContent(content)
            let differs = externallyModified || content != world.generator.simulationChunkContent(at: position)
            residentEntries.append((position, externallyModified, differs ? content : nil))
        }
        let store = world.store
        try StreamedRunSaveLimits.validateStore(store.order, bound: store.bound, resident: resident)
        var stored: [ChunkSnapshot] = []
        stored.reserveCapacity(store.order.count)
        for position in store.order {
            guard let content = store.chunk(at: position) else {
                throw StreamedRunSaveError.malformedChunk(position)
            }
            try StreamedRunSaveLimits.validateChunkContent(content)
            stored.append(content)
        }
        let flows = simulation.chunkFlows.map { ChunkFlowVelocity(position: $0.key, velocity: $0.value) }
            .sorted { ($0.position.y, $0.position.x) < ($1.position.y, $1.position.x) }
        try StreamedRunSaveLimits.validateChunkFlows(flows, resident: resident)
        let debris = simulation.debrisState
        try StreamedRunSaveLimits.validateDebris(debris)
        let gold = run.gold
        try StreamedRunSaveLimits.validateGold(gold)
        let killed = run.creaturePopulation.killed
        try StreamedRunSaveLimits.validateKilledSpawns(killed)

        let encoder = SaveCodec.Encoder()
        var offsets: [StreamedRunSaveSection: Int] = [:]

        offsets[.header] = encoder.bytes.count
        encoder.bytes.append(contentsOf: Self.magic)
        encoder.writeU16(Self.formatVersion)
        encoder.writeU16(StreamedWorldGenerator.terrainVersion)

        offsets[.run] = encoder.bytes.count
        encoder.writeU64(run.seed)
        encoder.writeU64(tick)
        encoder.writeU64(simulation.currentRandomState)
        let (startTag, startParameter) = Self.startCode(run.start)
        encoder.writeU8(startTag)
        encoder.writeI32(Int32(startParameter))
        encoder.writeI32(Int32(focus.x))
        encoder.writeI32(Int32(focus.y))

        offsets[.character] = encoder.bytes.count
        encoder.writeI32(Int32(character.position.x))
        encoder.writeI32(Int32(character.position.y))
        encoder.writeU8(character.grounded ? 1 : 0)
        encoder.writeI32(Int32(character.verticalVelocity))
        encoder.writeI32(Int32(character.verticalRemainder))
        encoder.writeI32(Int32(character.lastLandingImpactVelocity))
        encoder.writeU8(character.fallStartY == nil ? 0 : 1)
        encoder.writeI32(Int32(character.fallStartY ?? 0))
        encoder.writeU8(character.landedThisTick ? 1 : 0)
        encoder.writeI32(Int32(character.lastLandingFallDistance))
        encoder.writeI32(Int32(character.levitationEnergy))

        offsets[.vitals] = encoder.bytes.count
        encoder.writeU32(UInt32(vitals.healthThousandths))
        encoder.writeU8(vitals.outcome.saveCode)
        encoder.writeDamageCauseCode(vitals.causeOfDeath)
        encoder.writeDamageCauseCode(vitals.lastDamageCause)
        encoder.writeU8(run.usedSanctuaries)

        offsets[.wand] = encoder.bytes.count
        do {
            try encoder.writeWandEntry(wandState)
        } catch {
            throw StreamedRunSaveError.invalidWand(.capacity)
        }
        encoder.writeU8(manaCurrent)

        offsets[.commands] = encoder.bytes.count
        encoder.writeU32(UInt32(commands.count))
        for command in commands {
            encoder.writeI32(Int32(command.position.x))
            encoder.writeI32(Int32(command.position.y))
            encoder.writeU8(command.material.rawValue)
            encoder.writeU8(command.isSpellCommand ? 1 : 0)
        }

        offsets[.brush] = encoder.bytes.count
        encoder.writeU32(UInt32(brush.strokes.count))
        for stroke in brush.strokes {
            encoder.writeI32(Int32(stroke.from.x))
            encoder.writeI32(Int32(stroke.from.y))
            encoder.writeI32(Int32(stroke.to.x))
            encoder.writeI32(Int32(stroke.to.y))
            encoder.writeU8(UInt8(stroke.radius))
            encoder.writeU8(stroke.material.rawValue)
        }
        if let blast = brush.blast {
            encoder.writeU8(1)
            encoder.writeI32(Int32(blast.center.x))
            encoder.writeI32(Int32(blast.center.y))
            encoder.writeU8(UInt8(blast.radius))
        } else {
            encoder.writeU8(0)
        }

        offsets[.resident] = encoder.bytes.count
        encoder.writeU32(UInt32(residentEntries.count))
        for entry in residentEntries {
            encoder.writeI32(Int32(entry.position.x))
            encoder.writeI32(Int32(entry.position.y))
            encoder.writeU8(entry.externallyModified ? 1 : 0)
            if let content = entry.content {
                encoder.writeU8(1)
                Self.writeContent(content, tileAmbients: world.generator.tileAmbients(of: content.position),
                                  to: encoder)
            } else {
                encoder.writeU8(0)
            }
        }

        offsets[.store] = encoder.bytes.count
        encoder.writeU32(UInt32(store.bound))
        encoder.writeU64(UInt64(store.revertedCount))
        encoder.writeU32(UInt32(stored.count))
        for content in stored {
            encoder.writeI32(Int32(content.position.x))
            encoder.writeI32(Int32(content.position.y))
            Self.writeContent(content, tileAmbients: world.generator.tileAmbients(of: content.position),
                                  to: encoder)
        }

        offsets[.flows] = encoder.bytes.count
        encoder.writeU32(UInt32(flows.count))
        for flow in flows {
            encoder.writeI32(Int32(flow.position.x))
            encoder.writeI32(Int32(flow.position.y))
            encoder.writeU16(UInt16(bitPattern: flow.velocity.dx))
            encoder.writeU16(UInt16(bitPattern: flow.velocity.dy))
        }

        offsets[.debris] = encoder.bytes.count
        encoder.writeDebris(debris)

        offsets[.gold] = encoder.bytes.count
        try Self.writeGold(gold, to: encoder)

        offsets[.killed] = encoder.bytes.count
        Self.writeKilledSpawns(killed, to: encoder)
        return (encoder.bytes, offsets)
    }

    /// The run's queued brush work, all for the next tick and as the run's
    /// brush API queues it: strokes clipped to the simulated region with the
    /// character's body, a blast at the painted power. Throws `invalidBrush`
    /// for anything else and for a queued explosion.
    private static func brushWork(of run: StreamedRun) throws
        -> (strokes: [PaintStroke], blast: (center: CellPosition, radius: Int)?) {
        let world = run.world
        let simulation = world.simulation
        guard simulation.pendingExplosions.isEmpty else { throw StreamedRunSaveError.invalidBrush }
        guard simulation.hasPendingBrushWork else { return ([], nil) }
        let (nextTick, overflow) = world.currentTick.addingReportingOverflow(1)
        guard !overflow, let region = world.simulatedRegion,
              simulation.paintStrokes.keys.allSatisfy({ $0 == nextTick }),
              simulation.paintedBlasts.keys.allSatisfy({ $0 == nextTick }) else {
            throw StreamedRunSaveError.invalidBrush
        }
        let strokes = simulation.paintStrokes[nextTick] ?? []
        let body = run.character.bodyRect
        guard simulation.paintStrokes[nextTick]?.isEmpty != true,
              strokes.allSatisfy({ $0.clip == region && $0.characterBody == body }) else {
            throw StreamedRunSaveError.invalidBrush
        }
        guard let blast = simulation.paintedBlasts[nextTick] else { return (strokes, nil) }
        guard blast.blastOrigin == blast.center, blast.power == paintedBlastPower(radius: blast.radius) else {
            throw StreamedRunSaveError.invalidBrush
        }
        return (strokes, (blast.center, blast.radius))
    }

    /// The save form of the run's wand and its current mana, after the checks
    /// decoding applies and those of state a restore rebuilds: no perks, no
    /// installed-part record, and a mana pool whose maximum and regeneration
    /// are the wand's. The Int fields are checked before
    /// `WandSaveState(fromWand:)` narrows them.
    private static func wandState(of controller: WandController?) throws
        -> (wand: WandSaveState, manaCurrent: UInt8) {
        guard let controller else { throw StreamedRunSaveError.missingWand }
        let wand = controller.wand
        let pool = controller.manaPool
        guard controller.perkValues == .none else { throw StreamedRunSaveError.invalidWand(.perks) }
        guard wand.installedParts == nil else { throw StreamedRunSaveError.invalidWand(.installedParts) }
        guard pool.maximum == wand.manaMax, pool.regenerationPerTick == wand.manaRegenPerTick else {
            throw StreamedRunSaveError.invalidWand(.manaPool)
        }
        try StreamedRunSaveLimits.validateWandShape(capacity: wand.capacity, activeSlotIndex: wand.activeSlotIndex,
                                                    slotCount: wand.slots.count)
        try StreamedRunSaveLimits.validateWandStats(castDelayTicks: wand.castDelayTicks,
                                                    rechargeTimeTicks: wand.rechargeTimeTicks,
                                                    spreadDegrees: wand.spreadDegrees)
        let state = WandSaveState(fromWand: wand)
        try StreamedRunSaveLimits.validateWandSlots(state.slots)
        try StreamedRunSaveLimits.validateWandMana(current: pool.current, maximum: wand.manaMax)
        return (state, pool.current)
    }

    private static func startCode(_ start: StreamedRun.Start) -> (tag: UInt8, parameter: Int) {
        switch start {
        case .spawnPad: return (0, 0)
        case .corridor(let depth): return (1, depth)
        case .gallery(let band): return (2, band)
        }
    }

    /// Writes validated gold.
    private static func writeGold(_ gold: StreamedGold, to encoder: SaveCodec.Encoder) throws {
        encoder.writeU64(UInt64(gold.total))
        encoder.writeU64(gold.nextPickupId)
        encoder.writeU32(UInt32(gold.pickups.count))
        for pickup in gold.pickups {
            guard case .gold(let amount) = pickup.drop else { throw StreamedRunSaveError.invalidGold(.amount) }
            encoder.writeU64(pickup.id)
            encoder.writeU32(UInt32(amount))
            encoder.writeI32(Int32(pickup.position.x))
            encoder.writeI32(Int32(pickup.position.y))
            encoder.writeU16(UInt16(pickup.remainingTicks))
        }
    }

    /// Writes a validated killed record, oldest kill first.
    private static func writeKilledSpawns(_ killed: [StreamedCreatures.SpawnIdentity], to encoder: SaveCodec.Encoder) {
        encoder.writeU32(UInt32(killed.count))
        for identity in killed {
            encoder.writeI32(Int32(identity.chunk.x))
            encoder.writeI32(Int32(identity.chunk.y))
            encoder.writeU8(UInt8(identity.index))
        }
    }

    /// Writes validated, normalized content of a chunk whose tiles have
    /// `tileAmbients`. A cell in its start state there has no thermal entry.
    private static func writeContent(_ content: ChunkSnapshot, tileAmbients: TileAmbients,
                                     to encoder: SaveCodec.Encoder) {
        let cells = content.cells
        let thermalStates = content.thermalStates
        let velocities = content.velocityYQ8
        let remainders = content.travelRemainderQ8
        encoder.bytes.append(contentsOf: cells.map(\.rawValue))
        let thermalIndices = thermalStates.indices.filter {
            thermalStates[$0] != tileAmbients.startState(of: cells[$0], atIndex: $0)
        }
        encoder.writeU16(UInt16(thermalIndices.count))
        for index in thermalIndices {
            let state = thermalStates[index]
            encoder.writeU16(UInt16(index))
            encoder.writeU8(state.isBurning ? 1 : 0)
            encoder.writeU16(state.burnElapsed)
            encoder.writeU16(state.fireElapsed)
            encoder.writeU16(state.steamDragPhase)
            encoder.writeU16(UInt16(bitPattern: state.temperature))
            encoder.writeU16(UInt16(bitPattern: state.latentHeat))
            encoder.writeU8(state.turnCount)
        }
        let motionIndices = velocities.indices.filter { velocities[$0] != 0 || remainders[$0] != 0 }
        encoder.writeU16(UInt16(motionIndices.count))
        for index in motionIndices {
            encoder.writeU16(UInt16(index))
            encoder.writeI32(velocities[index])
            encoder.writeI32(remainders[index])
        }
    }

    // MARK: Decoding

    /// Decodes a run and its wand saved by `encode(_:wands:)`, the run's
    /// material pass running on `workers` workers; results do not depend on
    /// it. Throws `SimulationError.invalidWorkerCount` unless
    /// `1...SimulationSchedule.maximumWorkerCount` contains `workers`, before
    /// reading anything, and a `StreamedRunSaveError` for any malformed
    /// input, before anything is built. The wand's slots resolve to
    /// `RecipeRegistry` blueprints; its unsaved state starts as the codec's
    /// header describes.
    public func decode(_ bytes: [UInt8], workers: Int = 1) throws -> (run: StreamedRun, wand: WandController) {
        try decode(bytes, maximumByteCount: Self.maximumEncodedByteCount, workers: workers)
    }

    /// `decode(_:workers:)` refusing input longer than `maximumByteCount`.
    func decode(_ bytes: [UInt8], maximumByteCount: Int, workers: Int) throws
        -> (run: StreamedRun, wand: WandController) {
        _ = try SimulationSchedule.phased(workers: workers)
        guard bytes.count <= maximumByteCount else {
            throw StreamedRunSaveError.oversizedInput(bytes.count)
        }
        var reader = StreamedRunSaveReader(bytes: bytes)

        reader.section = .header
        guard try reader.bytes(count: Self.magic.count).elementsEqual(Self.magic) else {
            throw StreamedRunSaveError.badMagic
        }
        let formatVersion = try reader.u16()
        guard formatVersion == Self.formatVersion else {
            throw StreamedRunSaveError.unknownFormatVersion(formatVersion)
        }
        let terrainVersion = try reader.u16()
        guard terrainVersion == StreamedWorldGenerator.terrainVersion else {
            throw StreamedRunSaveError.terrainVersionMismatch(terrainVersion)
        }

        reader.section = .run
        let seed = try reader.u64()
        let tick = try reader.u64()
        let randomState = try reader.u64()
        let startTag = try reader.u8()
        let startParameter = try reader.i32()
        let start: StreamedRun.Start
        switch startTag {
        case 0:
            guard startParameter == 0 else { throw StreamedRunSaveError.invalidStart }
            start = .spawnPad
        case 1: start = .corridor(depth: startParameter)
        case 2: start = .gallery(band: startParameter)
        default: throw StreamedRunSaveError.invalidStart
        }
        let generator = StreamedWorldGenerator(seed: seed)
        try StreamedRunSaveLimits.validateStart(start, generator: generator)
        let focus = CellPosition(x: try reader.i32(), y: try reader.i32())
        try StreamedRunSaveLimits.validateFocusInWorld(focus)

        reader.section = .character
        let position = CellPosition(x: try reader.i32(), y: try reader.i32())
        let grounded = try reader.bool(orThrow: .invalidCharacterField(.grounded))
        let verticalVelocity = try reader.i32()
        let verticalRemainder = try reader.i32()
        let landingImpactVelocity = try reader.i32()
        let hasFallStart = try reader.bool(orThrow: .invalidCharacterField(.fallStart))
        let fallStartY = try reader.i32()
        guard hasFallStart || fallStartY == 0 else {
            throw StreamedRunSaveError.invalidCharacterField(.fallStart)
        }
        let landedThisTick = try reader.bool(orThrow: .invalidCharacterField(.landedThisTick))
        let landingFallDistance = try reader.i32()
        let levitationEnergy = try reader.i32()
        let character = FixtureCharacter(position: position, grounded: grounded,
                                         verticalVelocity: verticalVelocity, verticalRemainder: verticalRemainder,
                                         lastLandingImpactVelocity: landingImpactVelocity,
                                         levitationEnergy: levitationEnergy,
                                         fallStartY: hasFallStart ? fallStartY : nil,
                                         landedThisTick: landedThisTick,
                                         lastLandingFallDistance: landingFallDistance)
        try StreamedRunSaveLimits.validateCharacter(character)
        try StreamedRunSaveLimits.validateFocus(focus, character: character)

        reader.section = .vitals
        let vitals = try reader.readVitals()
        try StreamedRunSaveLimits.validateVitals(vitals)
        let usedSanctuaries = try reader.u8()
        try StreamedRunSaveLimits.validateUsedSanctuaries(usedSanctuaries)

        reader.section = .wand
        let (wandState, manaCurrent) = try reader.wand()

        reader.section = .commands
        let commandCount = Int(try reader.u32())
        try StreamedRunSaveLimits.validateCommandCount(commandCount)
        try reader.require(count: commandCount, byteCount: Self.commandByteCount)
        var commands: [SimulationCommand] = []
        commands.reserveCapacity(commandCount)
        for _ in 0..<commandCount {
            let position = CellPosition(x: try reader.i32(), y: try reader.i32())
            let material = try reader.material()
            let isSpellCommand = try reader.bool(orThrow: .invalidCommand)
            commands.append(SimulationCommand(tick: tick &+ 1, position: position, material: material,
                                              isSpellCommand: isSpellCommand))
        }

        reader.section = .brush
        let strokeCount = Int(try reader.u32())
        try StreamedRunSaveLimits.validateBrushCount(strokeCount)
        try reader.require(count: strokeCount, byteCount: Self.strokeByteCount)
        var strokes: [PaintStroke] = []
        strokes.reserveCapacity(strokeCount)
        var brushCost = 0
        for _ in 0..<strokeCount {
            let from = CellPosition(x: try reader.i32(), y: try reader.i32())
            let to = CellPosition(x: try reader.i32(), y: try reader.i32())
            let radius = Int(try reader.u8())
            let stroke = PaintStroke(from: from, to: to, radius: radius, material: try reader.material())
            try StreamedRunSaveLimits.validateStroke(stroke, cost: &brushCost)
            strokes.append(stroke)
        }
        var blast: (center: CellPosition, radius: Int)?
        if try reader.bool(orThrow: .invalidBrush) {
            let center = CellPosition(x: try reader.i32(), y: try reader.i32())
            let radius = Int(try reader.u8())
            try StreamedRunSaveLimits.validateBlast(center: center, radius: radius)
            blast = (center, radius)
        }
        try StreamedRunSaveLimits.validateBrushTick(tick, hasBrushWork: !strokes.isEmpty || blast != nil)
        try StreamedRunSaveLimits.validateQueuedWrites(
            outcome: vitals.outcome,
            hasQueuedWrites: !commands.isEmpty || !strokes.isEmpty || blast != nil)

        reader.section = .resident
        let residentCount = Int(try reader.u32())
        try StreamedRunSaveLimits.validateResidentCount(residentCount)
        try reader.require(count: residentCount, byteCount: Self.residentEntryByteCount)
        var residentEntries: [(position: ChunkPosition, externallyModified: Bool, content: ChunkSnapshot?)] = []
        residentEntries.reserveCapacity(residentCount)
        for _ in 0..<residentCount {
            let position = ChunkPosition(x: try reader.i32(), y: try reader.i32())
            let externallyModified = try reader.bool(orThrow: .malformedChunk(position))
            switch try reader.u8() {
            case 0:
                // Flagged chunks are always written with their content.
                guard !externallyModified else { throw StreamedRunSaveError.malformedChunk(position) }
                residentEntries.append((position, false, nil))
            case 1:
                let content = try reader.content(at: position, tileAmbients: generator.tileAmbients(of: position))
                residentEntries.append((position, externallyModified, content))
            default:
                throw StreamedRunSaveError.malformedChunk(position)
            }
        }
        let resident = try StreamedRunSaveLimits.validateResident(residentEntries.map(\.position), focus: focus)
        try StreamedRunSaveLimits.validateCommands(commands, tick: tick, resident: resident)
        if let blast {
            try StreamedRunSaveLimits.validateBlastResident(blast.center, resident: resident)
        }

        reader.section = .store
        let bound = Int(try reader.u32())
        try StreamedRunSaveLimits.validateStoreBound(bound)
        let revertedCountBits = try reader.u64()
        guard revertedCountBits <= UInt64(Int64.max) else { throw StreamedRunSaveError.invalidRevertedCount }
        let storedCount = Int(try reader.u32())
        try StreamedRunSaveLimits.validateStoredCount(storedCount, bound: bound)
        try reader.require(count: storedCount, byteCount: Self.storeEntryByteCount + Self.minimumChunkContentBytes)
        var stored: [ChunkSnapshot] = []
        stored.reserveCapacity(storedCount)
        for _ in 0..<storedCount {
            let position = ChunkPosition(x: try reader.i32(), y: try reader.i32())
            stored.append(try reader.content(at: position, tileAmbients: generator.tileAmbients(of: position)))
        }
        try StreamedRunSaveLimits.validateStore(stored.map(\.position), bound: bound, resident: resident)

        reader.section = .flows
        let flowCount = Int(try reader.u32())
        try reader.require(count: flowCount, byteCount: Self.flowEntryByteCount)
        // Entries are strictly ascending resident chunks, so at most `resident.count` are valid.
        var flows: [ChunkPosition: FlowVelocity] = [:]
        flows.reserveCapacity(min(flowCount, resident.count))
        var previousFlow: ChunkPosition?
        for _ in 0..<flowCount {
            let flow = ChunkFlowVelocity(
                position: ChunkPosition(x: try reader.i32(), y: try reader.i32()),
                velocity: FlowVelocity(dx: Int16(bitPattern: try reader.u16()),
                                       dy: Int16(bitPattern: try reader.u16())))
            try StreamedRunSaveLimits.validateChunkFlow(flow, after: previousFlow, resident: resident)
            flows[flow.position] = flow.velocity
            previousFlow = flow.position
        }

        reader.section = .debris
        let debris = try reader.debris()
        try StreamedRunSaveLimits.validateQueuedWrites(outcome: vitals.outcome,
                                                       hasQueuedWrites: !debris.queuedThrows.isEmpty)

        reader.section = .gold
        let gold = try reader.gold()

        reader.section = .killed
        let killed = try reader.killedSpawns()

        guard reader.remaining == 0 else { throw StreamedRunSaveError.trailingBytes(reader.remaining) }

        // Validated: every slot id is in the registry, so none is emptied.
        let wand = CaveRun.wand(from: wandState)
        let controller = WandController(
            wand: wand,
            manaPool: ManaPool(maximum: wand.manaMax, regenerationPerTick: wand.manaRegenPerTick,
                               startingMana: manaCurrent),
            seed: seed,
            wandIndex: 0)
        let store = ModifiedChunkStore(bound: bound, ordered: stored, revertedCount: Int(revertedCountBits))
        do {
            let world = try StreamedWorld(restoringSeed: seed, workers: workers, tick: tick, randomState: randomState,
                                          resident: residentEntries, commands: commands, store: store, focus: focus,
                                          chunkFlows: flows, debris: debris)
            var run = try StreamedRun(restoring: start, world: world, character: character, vitals: vitals,
                                      usedSanctuaries: usedSanctuaries, gold: gold, killed: killed)
            for stroke in strokes {
                try run.enqueuePaintStroke(from: stroke.from, to: stroke.to, radius: stroke.radius,
                                           material: stroke.material)
            }
            if let blast {
                guard try run.enqueuePaintedBlast(center: blast.center, radius: blast.radius) else {
                    throw StreamedRunSaveError.invalidBrush
                }
            }
            return (run, controller)
        } catch {
            throw StreamedRunSaveError.restoreFailed(String(describing: error))
        }
    }
}
