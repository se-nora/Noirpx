import Darwin

private func ordered(_ left: ChunkPosition, _ right: ChunkPosition) -> Bool {
    left.y == right.y ? left.x < right.x : left.y < right.y
}

/// The single owner of authoritative simulation state.
public struct Simulation {
    private struct SimulationChunk {
        var cells = [Material](repeating: .empty, count: SimulationGrid.cellCount)
        var thermalStates = [ThermalCellState](repeating: .zero, count: SimulationGrid.cellCount)
        var occupiedCount = 0
        /// Number of occupied cells whose material `acts` (consumes RNG draws even when resting).
        /// Chunks with actingCellCount > 0 cannot sleep because resting acting cells
        /// still draw SplitMix64 each tick, which would diverge the digest.
        var actingCellCount = 0
        /// Dirty rectangle in local cell coordinates (inclusive, clamped to [0, 63]).
        /// nil = chunk is asleep; skip it when collecting positions.
        var dirtyRect: ChunkRect? = nil
    }

    /// Axis-aligned rectangle of dirty cells within a chunk, in local coordinates.
    /// All ranges are inclusive and clamped to [0, chunkWidth - 1].
    private struct ChunkRect {
        var minX: Int, maxX: Int, minY: Int, maxY: Int
    }
    public static let chunkWidth = SimulationGrid.chunkSize
    public static let coordinateBounds = -SimulationGrid.coordinateLimit...SimulationGrid.coordinateLimit
    /// Maximum number of spell commands applied per tick. Spell commands (isSpellCommand=true) take precedence over paint commands.
    public static let maxSpellCommandsPerTick: Int = 148

    private let seed: UInt64
    private var tick: UInt64 = 0
    private var randomState: UInt64
    private var chunks: [ChunkPosition: SimulationChunk] = [:]
    private var commands: [UInt64: [SimulationCommand]] = [:]
    /// Chunks touched (material or thermal change) this tick — used to preserve dirty rects for next tick.
    private var touchedChunksThisTick: Set<ChunkPosition> = []

    /// Pending explosions queued from material behaviors, processed FIFO after the material pass.
    var pendingExplosions: [ExplosionInput] = []
    /// Explosion damage event from the completed tick; read by CaveRun for health application (deferred to player-health goal).
    var lastExplosionDamage: ExplosionDamageEvent?
    /// Presentation-only blast flash cells from the completed tick; excluded from digest.
    var lastBlastFlash: BlastFlash = BlastFlash(cells: [], tick: 0)
    /// Projectile paths recorded during the projectile pass; (projectileId, cells).
    /// Reset each tick; session-only data for creature hit detection.
    var lastProjectilePaths: [(projectileId: UInt64, cells: [CellPosition])] = []
    /// Optional audio playback delegate. Nil by default; set by the host to receive
    /// presentation-only audio events during the tick. Must be non-blocking.
    var audioPlayback: AudioPlayback? = nil
    /// Active projectiles in the simulation. Advanced after material/explosion pass each tick.
    private var projectiles: [ProjectileEntity] = []
    /// Monotonically increasing ID for new projectiles.
    private var nextProjectileId: UInt64 = 1
    /// Active debris particles in the simulation. Advanced after projectiles each tick.
    /// Not saved (transient session state, like pendingExplosions/lastBlastFlash).
    private var debris: [DebrisParticle] = []
    /// Monotonically increasing ID for new debris particles.
    private var nextDebrisId: UInt64 = 1

    public init(seed: UInt64) {
        self.seed = seed
        self.randomState = seed
    }

    /// Internal restoring initializer for save decoding.
    /// - Parameters:
    ///   - seed: The world seed.
    ///   - tick: The completed tick count.
    ///   - randomState: The SplitMix64 RNG state.
    ///   - chunks: Dictionary of chunk positions to their cell and thermal arrays.
    ///   - commands: Grouped pending commands keyed by tick, already in enqueue order per tick.
    init(seed: UInt64, tick: UInt64, randomState: UInt64,
         chunks: [ChunkPosition: (cells: [Material], thermalStates: [ThermalCellState])],
         commands: [UInt64: [SimulationCommand]]) {
        self.seed = seed
        self.tick = tick
        self.randomState = randomState
        self.chunks = [:]
        self.commands = commands

        for (position, (cells, thermalStates)) in chunks {
            // Decoder guarantees cells/thermalStates are exactly SimulationGrid.cellCount
            // by validating cellCount <= 4096 per chunk and materializing fixed-size arrays.
            var chunk = SimulationChunk()
            var occupied = 0
            var acting = 0
            for (index, material) in cells.enumerated() where material != .empty {
                chunk.cells[index] = material
                chunk.thermalStates[index] = thermalStates[index]
                occupied += 1
                if MaterialBehavior.acts(for: material) {
                    acting += 1
                }
            }
            chunk.occupiedCount = occupied
            chunk.actingCellCount = acting
            if occupied > 0 {
                // Restored chunks must be awake to simulate — mark the full chunk dirty
                // and track acting cells so sleep eligibility is correct.
                chunk.dirtyRect = ChunkRect(minX: 0, maxX: Self.chunkWidth - 1,
                                            minY: 0, maxY: Self.chunkWidth - 1)
                self.chunks[position] = chunk
            }
        }
    }

    /// Internal accessor returning all pending commands in (tick, enqueue order) order.
    var pendingCommands: [SimulationCommand] {
        commands.keys.sorted().flatMap { tick in
            commands[tick] ?? []
        }
    }

    public var snapshot: SimulationSnapshot {
        let published = chunks.keys.sorted(by: ordered).map {
            ChunkSnapshot(position: $0, cells: chunks[$0]!.cells, thermalStates: chunks[$0]!.thermalStates)
        }
        return SimulationSnapshot(tick: tick, seed: seed, randomState: randomState, chunks: published, blastFlash: lastBlastFlash, projectiles: projectiles.map { $0.snapshot() }, debris: debris.map { $0.snapshot() })
    }

    // MARK: - Save / load (Cave Run v2)

    /// Encodes this simulation's current state to the Cave Run v2 save format.
    /// - Parameters:
    ///   - digest: The header digest (typically `snapshot.digest`) to embed so
    ///     decoders can verify material-state integrity.
    ///   - character: The persisted character state (position, grounded,
    ///     verticalVelocity, verticalRemainder).
    /// - Returns: Full file bytes (24-byte NRSV header + v2 payload).
    /// - Throws: `SaveError` for size-limit violations (oversized chunks,
    ///   cell entries, commands, or payload).
    public func encodedCaveRun(
        digest: UInt64,
        characterPosition: CellPosition,
        characterGrounded: Bool,
        characterVerticalVelocity: Int,
        characterVerticalRemainder: Int
    ) throws -> [UInt8] {
        try SaveCodec().encodeCaveRun(
            seed: seed,
            tick: tick,
            randomState: randomState,
            digest: digest,
            chunks: snapshot.chunks,
            commands: pendingCommands,
            characterPosition: characterPosition,
            characterGrounded: characterGrounded,
            characterVerticalVelocity: characterVerticalVelocity,
            characterVerticalRemainder: characterVerticalRemainder
        )
    }

    /// Replaces this simulation's state with the contents of a v2 Cave Run save
    /// blob, preserving enqueue order of queued commands.
    /// - Parameters:
    ///   - bytes: Full file bytes (24-byte NRSV header + v2 payload).
    ///   - expectedDigest: Optional digest to verify integrity. If provided,
    ///     throws `SaveError.digestMismatch` when the restored snapshot's
    ///     digest does not match.
    /// - Throws: `SaveError` for any format, version, size, or content
    ///   violation.
    public mutating func loadCaveRun(from bytes: [UInt8], expectedDigest: UInt64? = nil) throws {
        let decoded = try SaveCodec().decodeCaveRun(bytes)
        if let expectedDigest {
            guard decoded.storedDigest == expectedDigest else {
                throw SaveError.digestMismatch(stored: decoded.storedDigest, recomputed: expectedDigest)
            }
        }
        // Build the restored value first, verify its digest against the
        // stored digest, and only then assign `self`. A corrupt save
        // must not leave partial state behind.
        let restored = Simulation(
            seed: decoded.seed,
            tick: decoded.tick,
            randomState: decoded.randomState,
            chunks: decoded.chunks,
            commands: decoded.commands
        )
        let recomputedDigest = restored.snapshot.digest
        guard recomputedDigest == decoded.storedDigest else {
            throw SaveError.digestMismatch(stored: decoded.storedDigest, recomputed: recomputedDigest)
        }
        self = restored
    }

    public mutating func enqueue(_ command: SimulationCommand) throws {
        guard command.tick > tick else {
            throw SimulationError.commandTickNotInFuture
        }
        try SimulationGrid.validate(command.position)
        commands[command.tick, default: []].append(command)
    }

    /// Game rules may remove sand after physics, before publishing the completed game tick.
    mutating func excavateSand(at position: CellPosition) {
        guard isInBounds(position), material(at: position) == .sand else { return }
        set(.empty, at: position)
    }

    public func materialForGameplay(at position: CellPosition) -> Material {
        material(at: position)
    }

    /// Advances one tick, restricting physics to the optional chunk region.
    public mutating func advance(activeChunks: ChunkRegion? = nil) throws {
        let (nextTick, overflow) = tick.addingReportingOverflow(1)
        guard !overflow else {
            throw SimulationError.tickOverflow
        }
        var tickCommands = commands.removeValue(forKey: nextTick) ?? []

        // Apply command budget: sort spell commands first, then truncate to maxSpellCommandsPerTick.
        // Exempt tick 1 (world initialization) from budget — all init commands must apply.
        if nextTick > 1 && tickCommands.count > Simulation.maxSpellCommandsPerTick {
            tickCommands.sort { lhs, rhs in
                if lhs.isSpellCommand != rhs.isSpellCommand {
                    return lhs.isSpellCommand // spell commands (true) come before paint commands (false)
                }
                return false // stable order within same type
            }
            tickCommands = Array(tickCommands.prefix(Simulation.maxSpellCommandsPerTick))
        }

        touchedChunksThisTick.removeAll(keepingCapacity: true)
        for command in tickCommands {
            set(command.material, at: command.position)
        }

        // Snapshot occupied cells at start of tick in global y-then-x order.
        // This matches the legacy positions.sort() order exactly, preserving the
        // settle cascade and moved-set semantics. One allocation per tick, not
        // per cell.
        var positions: [CellPosition] = []
        positions.reserveCapacity(chunks.reduce(0) { $0 + $1.value.occupiedCount })
        for (chunk, contents) in chunks where activeChunks?.contains(chunk) ?? true {
            if contents.actingCellCount > 0 {
                // Acting chunk: every acting cell consumes RNG every tick.
                // Must scan full chunk to preserve draw order and digest.
                for y in 0..<Self.chunkWidth {
                    let rowBase = y * Self.chunkWidth
                    for x in 0..<Self.chunkWidth {
                        let index = rowBase + x
                        guard contents.cells[index] != .empty else { continue }
                        positions.append(CellPosition(
                            x: chunk.x * Self.chunkWidth + x,
                            y: chunk.y * Self.chunkWidth + y
                        ))
                    }
                }
            } else if let rect = contents.dirtyRect {
                // Inert chunk with dirty rect: scan only dirty region.
                for y in rect.minY...rect.maxY {
                    let rowBase = y * Self.chunkWidth
                    for x in rect.minX...rect.maxX {
                        let index = rowBase + x
                        guard contents.cells[index] != .empty else { continue }
                        positions.append(CellPosition(
                            x: chunk.x * Self.chunkWidth + x,
                            y: chunk.y * Self.chunkWidth + y
                        ))
                    }
                }
            }
            // Inert chunk with dirtyRect == nil → asleep, skip.
        }
        positions.sort { $0.y == $1.y ? $0.x < $1.x : $0.y < $1.y }

        var moved: Set<CellPosition> = []
        moved.reserveCapacity(positions.count)

        // Reset explosion damage for this tick.
        lastExplosionDamage = nil
        // Reset projectile paths for this tick.
        lastProjectilePaths.removeAll(keepingCapacity: true)

        // Per-tick closures (created once, reused for all cells). These capture
        // only tick-invariant values (self, activeChunks), so no per-cell allocation.
        let canVisit: (CellPosition) -> Bool = { pos in
            Self.coordinateBounds.contains(pos.x) && Self.coordinateBounds.contains(pos.y)
                && (activeChunks?.contains(SimulationGrid.locate(pos).0) ?? true)
        }

        for position in positions where !moved.contains(position) {
            let cellMaterial = material(at: position)
            guard cellMaterial != .empty else { continue }

            guard MaterialBehavior.acts(for: cellMaterial) else { continue }
            let usesDir = MaterialBehavior.usesDirection(for: cellMaterial)
            let direction = usesDir ? (nextRandom() & 1 == 0 ? -1 : 1) : 0

            // Per-cell closures capturing live self (struct value) so material reads
            // reflect mutations from earlier cells this tick. canVisit is hoisted
            // above since it has no state dependency.
            let materialAt = { material(at: $0) }
            let thermalAt = { thermalUnchecked(at: $0) }

            let destinations = MaterialBehavior.destinations(
                for: cellMaterial,
                source: position,
                direction: direction,
                canVisit: canVisit,
                materialAt: materialAt
            )

            let secondary = MaterialBehavior.secondaryDestinations(
                for: cellMaterial,
                source: position,
                direction: direction,
                canVisit: canVisit,
                materialAt: materialAt
            )

            let action = MaterialBehavior.resolve(
                for: cellMaterial,
                source: position,
                current: cellMaterial,
                destinations: destinations,
                direction: direction,
                maximumY: Self.coordinateBounds.upperBound,
                canVisit: canVisit,
                materialAt: materialAt,
                moved: moved,
                secondary: secondary,
                thermal: thermalAt
            )

            let transfers = Dictionary(uniqueKeysWithValues: action.thermalTransfers.map {
                ($0.destination, thermalUnchecked(at: $0.source))
            })
            for (writePos, writeMat) in action.writes {
                let state = transfers[writePos] ?? thermalUnchecked(at: writePos)
                set(writeMat, at: writePos, thermal: state)
            }
            for (writePos, state) in action.thermalWrites {
                set(material(at: writePos), at: writePos, thermal: state)
            }
            moved.formUnion(action.moved)
            pendingExplosions.append(contentsOf: action.explosions)
        }

        // Process pending explosions FIFO after material pass, before tick publish.
        // Bounded by maxChainDepth: requests beyond the depth cap are dropped,
        // not carried over — the queue is not part of saved state and must not
        // leak across ticks (save/restore would silently lose them).
        var explodedCells: Set<CellPosition> = []
        var blastCellCount = 0
        var allFlashCells: [CellPosition] = []
        let blastFlashCells = processPendingExplosions(tick: nextTick, explodedCells: &explodedCells, blastCellCount: &blastCellCount, activeChunks: activeChunks)
        allFlashCells.append(contentsOf: blastFlashCells)
        pendingExplosions.removeAll()

        // Union blast-affected cells into moved to prevent double-update in this tick.
        moved.formUnion(explodedCells)

        // PROJECTILE PASS: advance projectiles after explosions, before tick publish.
        // Returns projectile-triggered flash cells for accumulation into allFlashCells.
        let projectileFlashCells = advanceProjectiles(tick: nextTick, moved: &moved, activeChunks: activeChunks)
        allFlashCells.append(contentsOf: projectileFlashCells)

        // DEBRIS PASS: advance debris particles after projectiles, before tick publish
        advanceDebris(tick: nextTick, moved: &moved, activeChunks: activeChunks)

        tick = nextTick

        // Flash retention rule: replace lastBlastFlash only when new flash cells
        // exist this tick; otherwise keep previous flash and its original tick;
        // clear when expired (nextTick - tick >= maxLifetimeTicks).
        if !allFlashCells.isEmpty {
            lastBlastFlash = BlastFlash(cells: allFlashCells.sorted { ($0.y, $0.x) < ($1.y, $1.x) }, tick: nextTick)
        } else if nextTick - lastBlastFlash.tick >= BlastFlash.maxLifetimeTicks {
            lastBlastFlash = BlastFlash(cells: [], tick: nextTick)
        }
        // else: keep previous lastBlastFlash and its original tick

        // End of tick: chunks that were not touched this tick go to sleep,
        // unless they contain acting cells (which consume RNG draws even when resting).
        // Chunks touched by commands or physics keep their dirty rect so their
        // effects propagate next tick.
        // Also wake any acting chunks that are currently asleep (dirtyRect == nil)
        // — they must run to consume their RNG draws and not diverge the digest.
        for chunk in chunks.keys {
            let contents = chunks[chunk]!
            if !touchedChunksThisTick.contains(chunk) {
                if contents.actingCellCount == 0 {
                    chunks[chunk]?.dirtyRect = nil
                } else if contents.dirtyRect == nil {
                    // Acting chunk was asleep — wake it with a full rect so all
                    // its occupied cells are scanned and RNG draws consumed.
                    chunks[chunk]?.dirtyRect = ChunkRect(minX: 0, maxX: Self.chunkWidth - 1,
                                                         minY: 0, maxY: Self.chunkWidth - 1)
                }
            }
        }
    }

    func isInBounds(_ position: CellPosition) -> Bool {
        Self.coordinateBounds.contains(position.x) && Self.coordinateBounds.contains(position.y)
    }

    public func material(at position: CellPosition) -> Material {
        let (chunk, index) = SimulationGrid.locate(position)
        return chunks[chunk]?.cells[index] ?? .empty
    }

    func thermalState(at position: CellPosition) throws -> ThermalCellState {
        try SimulationGrid.validate(position)
        return thermalUnchecked(at: position)
    }

    @discardableResult
    mutating func setThermalState(_ state: ThermalCellState, at position: CellPosition) throws -> Bool {
        try SimulationGrid.validate(position)
        guard material(at: position) != .empty else { return false }
        let (chunk, index) = SimulationGrid.locate(position)
        chunks[chunk]!.thermalStates[index] = state
        markDirty(at: position)
        return true
    }

    func thermalUnchecked(at position: CellPosition) -> ThermalCellState {
        let (chunk, index) = SimulationGrid.locate(position)
        return chunks[chunk]?.thermalStates[index] ?? .zero
    }

    mutating func set(_ material: Material, at position: CellPosition,
                      thermal: ThermalCellState = .zero) {
        let (chunk, index) = SimulationGrid.locate(position)
        if chunks[chunk] == nil {
            guard material != .empty else { return }
            chunks[chunk] = SimulationChunk()
        }
        let previous = chunks[chunk]!.cells[index]

        // Indestructible guard: no-op if trying to overwrite an indestructible material.
        if previous.isIndestructible {
            return
        }
        touchedChunksThisTick.insert(chunk)

        var newThermal = material == .empty ? .zero : thermal
        if material == .steam && thermal == .zero {
            newThermal = ThermalCellState(heat: 1000)
        }
        if material == .lava && thermal == .zero {
            newThermal = ThermalCellState(heat: 30000)
        }
        chunks[chunk]!.thermalStates[index] = newThermal
        guard previous != material else {
            // Thermal-only write: no material change, but thermal changes wake the chunk.
            markDirty(at: position)
            return
        }
        chunks[chunk]!.cells[index] = material
        markDirty(at: position)
        if previous == .empty {
            chunks[chunk]!.occupiedCount += 1
        } else if material == .empty {
            chunks[chunk]!.occupiedCount -= 1
        }
        // Track acting cell count for sleep eligibility.
        if MaterialBehavior.acts(for: previous) {
            chunks[chunk]!.actingCellCount -= 1
        }
        if MaterialBehavior.acts(for: material) {
            chunks[chunk]!.actingCellCount += 1
        }
        if chunks[chunk]!.occupiedCount == 0 {
            chunks.removeValue(forKey: chunk)
        }
    }

    /// Marks `position`'s cell dirty (changed or may change next tick), expanding
    /// by one cell in all directions and clamping to chunk bounds. If the expanded
    /// rect touches a chunk edge, the neighbor chunk across that edge is also
    /// marked dirty so boundary-crossing activity is simulated next tick. Chunks
    /// created here are lazy — same allocation discipline as `set()`.
    private mutating func markDirty(at position: CellPosition) {
        let (chunk, index) = SimulationGrid.locate(position)
        let localX = index % Self.chunkWidth
        let localY = index / Self.chunkWidth
        var rect = chunks[chunk]?.dirtyRect ?? ChunkRect(
            minX: localX, maxX: localX, minY: localY, maxY: localY)
        rect.minX = min(rect.minX, localX - 1)
        rect.maxX = max(rect.maxX, localX + 1)
        rect.minY = min(rect.minY, localY - 1)
        rect.maxY = max(rect.maxY, localY + 1)
        rect.minX = max(rect.minX, 0)
        rect.maxX = min(rect.maxX, Self.chunkWidth - 1)
        rect.minY = max(rect.minY, 0)
        rect.maxY = min(rect.maxY, Self.chunkWidth - 1)
        chunks[chunk]?.dirtyRect = rect

        // Edge wake: if rect touches a chunk boundary, mark the neighbor dirty too.
        if rect.minX == 0 {
            markDirtyEdgeNeighbor(chunk: ChunkPosition(x: chunk.x - 1, y: chunk.y), localX: Self.chunkWidth - 1, localY: localY)
        }
        if rect.maxX == Self.chunkWidth - 1 {
            markDirtyEdgeNeighbor(chunk: ChunkPosition(x: chunk.x + 1, y: chunk.y), localX: 0, localY: localY)
        }
        if rect.minY == 0 {
            markDirtyEdgeNeighbor(chunk: ChunkPosition(x: chunk.x, y: chunk.y - 1), localX: localX, localY: Self.chunkWidth - 1)
        }
        if rect.maxY == Self.chunkWidth - 1 {
            markDirtyEdgeNeighbor(chunk: ChunkPosition(x: chunk.x, y: chunk.y + 1), localX: localX, localY: 0)
        }
        // Diagonal neighbors: wake corner cells of diagonal chunks when the
        // rect touches a corner of this chunk.
        if rect.minX == 0 && rect.minY == 0 {
            markDirtyEdgeNeighbor(chunk: ChunkPosition(x: chunk.x - 1, y: chunk.y - 1), localX: Self.chunkWidth - 1, localY: Self.chunkWidth - 1)
        }
        if rect.maxX == Self.chunkWidth - 1 && rect.minY == 0 {
            markDirtyEdgeNeighbor(chunk: ChunkPosition(x: chunk.x + 1, y: chunk.y - 1), localX: 0, localY: Self.chunkWidth - 1)
        }
        if rect.minX == 0 && rect.maxY == Self.chunkWidth - 1 {
            markDirtyEdgeNeighbor(chunk: ChunkPosition(x: chunk.x - 1, y: chunk.y + 1), localX: Self.chunkWidth - 1, localY: 0)
        }
        if rect.maxX == Self.chunkWidth - 1 && rect.maxY == Self.chunkWidth - 1 {
            markDirtyEdgeNeighbor(chunk: ChunkPosition(x: chunk.x + 1, y: chunk.y + 1), localX: 0, localY: 0)
        }
    }

    /// Marks a single cell in a neighbor chunk dirty (used for edge wake).
    /// Does NOT recursively wake further neighbors.
    private mutating func markDirtyEdgeNeighbor(chunk: ChunkPosition, localX: Int, localY: Int) {
        var rect = chunks[chunk]?.dirtyRect ?? ChunkRect(
            minX: localX, maxX: localX, minY: localY, maxY: localY)
        rect.minX = min(rect.minX, localX - 1)
        rect.maxX = max(rect.maxX, localX + 1)
        rect.minY = min(rect.minY, localY - 1)
        rect.maxY = max(rect.maxY, localY + 1)
        rect.minX = max(rect.minX, 0)
        rect.maxX = min(rect.maxX, Self.chunkWidth - 1)
        rect.minY = max(rect.minY, 0)
        rect.maxY = min(rect.maxY, Self.chunkWidth - 1)
        chunks[chunk]?.dirtyRect = rect
    }

    /// Spawns a new projectile from the given blueprint at the origin toward the target.
    /// Returns the projectile ID if successful.
    public mutating func spawnProjectile(blueprint: ProjectileBlueprint, origin: CellPosition, target: CellPosition) -> UInt64 {
        let dx = target.x - origin.x
        let dy = target.y - origin.y
        let distance = max(abs(dx), abs(dy))
        guard distance > 0 else { return 0 }

        // Initial velocity direction normalized to Q8, scaled by speed
        let speedQ8 = Int32(blueprint.speed)
        let vx = Int32((Int64(dx) * Int64(speedQ8) + Int64(distance / 2)) / Int64(distance))
        let vy = Int32((Int64(dy) * Int64(speedQ8) + Int64(distance / 2)) / Int64(distance))

        let lifetime = UInt16(min(65535, blueprint.maxRange * 4))
        let entity = ProjectileEntity(
            id: nextProjectileId,
            blueprintId: blueprint.id,
            position: FixedPoint.fromCells(x: origin.x, y: origin.y),
            velocity: FixedPoint(x: vx, y: vy),
            gravityFactor: blueprint.gravityFactor,
            maxSpeed: blueprint.speed,
            lifetimeTicks: lifetime
        )
        nextProjectileId &+= 1
        projectiles.append(entity)

        // Emit audio event for spell cast (non-blocking, host handles playback).
        audioPlayback?.play(.spellCast(origin: origin, spellId: blueprint.id, tick: self.tick))

        return entity.id
    }

    /// Placeholder hook: emits a creature hurt audio event.
    /// Will be called from CaveRun when creature damage is applied (wired by `audio-creature`).
    public mutating func emitCreatureHurtAudio(creatureId: UInt64, position: CellPosition, damage: Int) {
        audioPlayback?.play(.creatureHurt(creatureId: creatureId, position: position, damage: damage, tick: self.tick))
    }

    /// Placeholder hook: emits a creature death audio event.
    /// Will be called from CaveRun when a creature dies (wired by `audio-creature`).
    public mutating func emitCreatureDeathAudio(creatureId: UInt64, position: CellPosition) {
        audioPlayback?.play(.creatureDeath(creatureId: creatureId, position: position, tick: self.tick))
    }

    /// Placeholder hook: emits a material contact audio event.
    /// Will be called from material behavior resolution (wired by `audio-material-contact`).
    public mutating func emitMaterialContactAudio(material: Material, position: CellPosition, intensity: UInt8) {
        audioPlayback?.play(.materialContact(material: material, position: position, intensity: intensity, tick: self.tick))
    }

    /// Placeholder hook: emits an ambient biome bed audio event.
    /// Will be called from CaveRun.enterSanctuary() / exitSanctuary() / level transition
    /// (wired by `audio-ambient`).
    public mutating func emitAmbientBedAudio(biome: String) {
        audioPlayback?.play(.ambientBed(biome: biome, tick: self.tick))
    }

    /// Advances all projectiles for the current tick.
    /// Handles standard projectiles, digging projectiles, and explosive projectiles.
    /// Explosions from projectiles are enqueued to `pendingExplosions` and drained
    /// within the same tick (bounded by maxChainDepth) so gunpowder chains process immediately.
    mutating func advanceProjectiles(tick: UInt64, moved: inout Set<CellPosition>, activeChunks: ChunkRegion?) -> [CellPosition] {
        guard !projectiles.isEmpty else { return [] }

        // Material lookup closure
        let materialAt: (CellPosition) -> Material = { pos in
            self.material(at: pos)
        }

        // Bounds check closure for standard projectiles (isInBounds only).
        // Digging projectiles also use isInBounds (world edge = stop).
        let canVisit: (CellPosition) -> Bool = { pos in
            self.isInBounds(pos)
        }

        var impactedEntities: [(projectile: ProjectileEntity, impactCell: CellPosition, blueprint: ProjectileBlueprint)] = []
        var stillActive: [ProjectileEntity] = []
        stillActive.reserveCapacity(projectiles.count)

        for var entity in projectiles {
            guard let blueprint = RecipeRegistry.blueprintById[entity.blueprintId] else {
                stillActive.append(entity)
                continue
            }

            if blueprint.flags.contains(.digging) {
                // Digging projectile: custom Bresenham path that removes soft materials.
                let (impact, _) = entity.advanceDigging(
                    canVisit: canVisit,
                    materialAt: materialAt,
                    blueprint: blueprint,
                    moved: &moved
                )
                // Record the path this tick for creature hit detection.
                if !entity.lastPath.isEmpty {
                    lastProjectilePaths.append((projectileId: entity.id, cells: entity.lastPath))
                }
                if let impactCell = impact {
                    impactedEntities.append((entity, impactCell, blueprint))
                } else if entity.lifetimeTicks > 0 && !entity.hasImpacted {
                    stillActive.append(entity)
                }
            } else {
                // Standard projectile (may be explosive, piercing, homing, etc.).
                if let impactCell = entity.advance(canVisit: canVisit, materialAt: materialAt) {
                    impactedEntities.append((entity, impactCell, blueprint))
                } else if entity.lifetimeTicks > 0 && !entity.hasImpacted {
                    stillActive.append(entity)
                }
                // Record the path this tick for creature hit detection.
                if !entity.lastPath.isEmpty {
                    lastProjectilePaths.append((projectileId: entity.id, cells: entity.lastPath))
                }
            }

            // Fuse expiry detonation for explosive projectiles.
            // Triggers when lifetime expires WITHOUT prior impact.
            if blueprint.flags.contains(.explosive) &&
               blueprint.explosionRadius > 0 &&
               entity.lifetimeTicks == 0 && !entity.hasImpacted {
                pendingExplosions.append(ExplosionInput(
                    center: entity.position.cell(),
                    radius: blueprint.explosionRadius,
                    power: blueprint.explosionPower
                ))
            }
        }

        projectiles = stillActive

        // Impact handling: explosive projectiles enqueue to pendingExplosions;
        // non-explosive projectiles apply their footprint (if in bounds).
        for (_, impactCell, blueprint) in impactedEntities {
            if blueprint.flags.contains(.explosive) && blueprint.explosionRadius > 0 {
                pendingExplosions.append(ExplosionInput(
                    center: impactCell,
                    radius: blueprint.explosionRadius,
                    power: blueprint.explosionPower
                ))
            } else if self.isInBounds(impactCell) {
                let characterBody: Set<CellPosition> = [] // Simulation doesn't know character; CaveRun will handle body rejection
                let resolved = blueprint.footprint.resolve(impact: impactCell, characterBody: characterBody)
                for cell in resolved where self.isInBounds(cell.cell) {
                    set(cell.material, at: cell.cell)
                    moved.insert(cell.cell)
                }
            }
        }

        // Process projectile-triggered explosions from pendingExplosions (same tick, chained).
        var localExplodedCells: Set<CellPosition> = []
        var localBlastCellCount = 0
        var depth = 0
        var allProjectileFlashCells: [CellPosition] = []
        while !pendingExplosions.isEmpty && depth < maxChainDepth {
            let input = pendingExplosions.removeFirst()
            let result = applyExplosion(
                input: input, tick: tick,
                explodedCells: &localExplodedCells,
                blastCellCount: &localBlastCellCount,
                activeChunks: activeChunks
            )
            allProjectileFlashCells.append(contentsOf: result.blastFlash)
            depth += 1
        }
        moved.formUnion(localExplodedCells)
        return allProjectileFlashCells.sorted { ($0.y, $0.x) < ($1.y, $1.x) }
    }

    /// Advances all debris particles for the current tick.
    /// Runs after projectiles, before tick publish.
    /// Deposits material on collision or lifetime expiry (conservation invariant:
    /// every spawned particle deposits exactly once, unless all 9 neighborhood
    /// cells are occupied).
    mutating func advanceDebris(tick: UInt64, moved: inout Set<CellPosition>, activeChunks: ChunkRegion?) {
        guard !debris.isEmpty else { return }

        // Per-tick cap: keep lowest IDs for determinism.
        if debris.count > maxDebrisPerTick {
            debris = Array(debris.prefix(maxDebrisPerTick))
        }

        // Material lookup and bounds check closures — avoid capturing self in mutating context
        // by using local copies of the methods.
        // Note: We can't use closures capturing self while also mutating self, so we inline deposit.

        var stillActive: [DebrisParticle] = []
        stillActive.reserveCapacity(debris.count)

        for var particle in debris {
            // Decrement lifetime; if it reaches 0 this tick, particle deposits and dies.
            particle.lifetimeTicks -= 1
            particle.age += 1

            let fromCell = particle.position.cell()

            let newPosition = FixedPoint(
                x: particle.position.x &+ particle.velocity.x,
                y: particle.position.y &+ particle.velocity.y
            )

            if particle.gravityFactor > 0 {
                particle.velocity.y = particle.velocity.y &- Int32(particle.gravityFactor)
            }

            let toCell = newPosition.cell()

            if particle.lifetimeTicks == 0 {
                // Lifetime expiry: deposit at current cell (no movement this tick for deposit target).
                let depositCell = fromCell == toCell ? fromCell : toCell
                // Inline deposit logic
                if isInBounds(depositCell) && material(at: depositCell) == .empty {
                    set(particle.material, at: depositCell)
                    moved.insert(depositCell)
                } else {
                    let neighborOffsets: [(dx: Int, dy: Int)] = [
                        (-1, -1), (0, -1), (1, -1),
                        (-1, 0), (1, 0),
                        (-1, 1), (0, 1), (1, 1)
                    ]
                    for offset in neighborOffsets {
                        let candidate = CellPosition(x: depositCell.x + offset.dx, y: depositCell.y + offset.dy)
                        if isInBounds(candidate) && material(at: candidate) == .empty {
                            set(particle.material, at: candidate)
                            moved.insert(candidate)
                            break
                        }
                    }
                    // Lost if no empty neighbor
                }
                continue
            }

            // Normal movement (lifetime > 0).
            if fromCell == toCell {
                particle.position = newPosition
                stillActive.append(particle)
                continue
            }

            // Bresenham traversal from fromCell (exclusive) to toCell (inclusive),
            // checking each stepped cell for collision. Same algorithm as ProjectileEntity.
            var x = fromCell.x
            var y = fromCell.y
            let dx = abs(toCell.x - fromCell.x)
            let dy = abs(toCell.y - fromCell.y)
            let sx = fromCell.x < toCell.x ? 1 : -1
            let sy = fromCell.y < toCell.y ? 1 : -1
            var err = dx - dy

            var collided = false
            var impactCell = CellPosition(x: 0, y: 0)
            /// Bresenham step cap: `max(dx, dy)` plus a small guard. Beyond this,
            /// the tick must stop rather than spin forever on a pathological trace.
            let stepCap = max(dx, dy) + 4
            var steps = 0

            while true {
                let cell = CellPosition(x: x, y: y)

                steps += 1
                guard steps <= stepCap else {
                    collided = true
                    impactCell = CellPosition(x: x - sx, y: y - sy)
                    break
                }

                if cell != fromCell {
                    if !isInBounds(cell) {
                        collided = true
                        impactCell = CellPosition(x: x - sx, y: y - sy)
                        break
                    }

                    let material = material(at: cell)
                    if material.blocksCharacter {
                        collided = true
                        impactCell = cell
                        break
                    }
                }

                if x == toCell.x && y == toCell.y { break }

                let e2 = 2 * err
                if e2 > -dy { err -= dy; x += sx }
                if e2 < dx  { err += dx; y += sy }
            }

            if collided {
                // Inline deposit logic
                if isInBounds(impactCell) && material(at: impactCell) == .empty {
                    set(particle.material, at: impactCell)
                    moved.insert(impactCell)
                } else {
                    let neighborOffsets: [(dx: Int, dy: Int)] = [
                        (-1, -1), (0, -1), (1, -1),
                        (-1, 0), (1, 0),
                        (-1, 1), (0, 1), (1, 1)
                    ]
                    for offset in neighborOffsets {
                        let candidate = CellPosition(x: impactCell.x + offset.dx, y: impactCell.y + offset.dy)
                        if isInBounds(candidate) && material(at: candidate) == .empty {
                            set(particle.material, at: candidate)
                            moved.insert(candidate)
                            break
                        }
                    }
                    // Lost if no empty neighbor
                }
            } else {
                particle.position = newPosition
                stillActive.append(particle)
            }
        }

        debris = stillActive
    }

    private mutating func nextRandom() -> UInt64 {
        randomState = randomState &+ 0x9e3779b97f4a7c15
        var value = randomState
        value = (value ^ (value >> 30)) &* 0xbf58476d1ce4e5b9
        value = (value ^ (value >> 27)) &* 0x94d049bb133111eb
        return value ^ (value >> 31)
    }
}

// MARK: - Explosion processing

extension Simulation {
    /// Hash-derived deterministic roll for blast conversion.
    /// Uses position, tick, and a salt to avoid consuming the seeded random stream.
    private func blastRoll(at position: CellPosition, tick: UInt64, salt: UInt64) -> UInt64 {
        var value = UInt64(bitPattern: Int64(position.x))
        value = value &* 0x9e3779b97f4a7c15 &+ UInt64(bitPattern: Int64(position.y))
        value = value &* 0x9e3779b97f4a7c15 &+ tick
        value = value &* 0x9e3779b97f4a7c15 &+ salt
        value ^= value >> 30
        value = value &* 0xbf58476d1ce4e5b9
        value ^= value >> 27
        value = value &* 0x94d049bb133111eb
        value ^= value >> 31
        return value
    }

    /// Applies an explosion to the simulation grid.
    ///
    /// Cells within `radius` (Chebyshev distance) of `center` are considered
    /// for destruction in global y-then-x order. Each non-empty cell consumes
    /// one hash-derived RNG draw; it is destroyed when the roll is below the
    /// destruction chance derived from `power` versus the material's hardness.
    /// Destroyed cells become empty; some convert to fire or steam (hot gas).
    /// Flammable neighbors receive heat. Destroyed gunpowder enqueues a chained
    /// explosion (radius 3, power 100) processed after this pass.
    ///
    /// - Parameter input: The explosion parameters.
    /// - Parameter tick: Current tick for deterministic hash.
    /// - Returns: An `ExplosionResult` describing destroyed cells and flash.
    mutating func applyExplosion(input: ExplosionInput, tick: UInt64, explodedCells: inout Set<CellPosition>, blastCellCount: inout Int, activeChunks: ChunkRegion? = nil) -> ExplosionResult {
        var destroyed: [CellPosition] = []
        var blastFlash: Set<CellPosition> = []

        let center = input.center
        let radius = input.radius
        let power = input.power

        // Record damage event for this explosion regardless of destruction.
        // Character-proximity health application is deferred to player-health goal.
        lastExplosionDamage = ExplosionDamageEvent(center: input.center, power: input.power, tick: tick)

        // Emit audio event for explosion (non-blocking, host handles playback).
        audioPlayback?.play(.explosion(center: input.center, power: input.power, tick: tick))

        // Cells outside the world bounds, or outside the active region when one is
        // given, are never mutated by an explosion. Presentation-only flash may
        // still mark them, but writes are skipped.
        func canVisit(_ position: CellPosition) -> Bool {
            guard isInBounds(position) else { return false }
            guard let activeChunks else { return true }
            let (chunk, _) = SimulationGrid.locate(position)
            return activeChunks.contains(chunk)
        }

        // The blast always flashes at its origin, even when the center cell was
        // already consumed (e.g. gunpowder) before this pass runs.
        if canVisit(center) {
            blastFlash.insert(center)
        }

        // Global y-then-x iteration over the blast bounding box.
        for dy in -radius...radius {
            for dx in -radius...radius {
                let distance = max(abs(dx), abs(dy))
                guard distance <= radius else { continue }

                let pos = CellPosition(x: center.x + dx, y: center.y + dy)
                guard canVisit(pos) else { continue }
                guard explodedCells.insert(pos).inserted else { continue } // Each cell detonates at most once per tick
                guard blastCellCount < maxBlastCellsPerTick else { continue } // Per-tick blast cap

                let cellMaterial = material(at: pos)
                guard cellMaterial != .empty else { continue }

                // Indestructible guard: sanctuary walls cannot be destroyed by explosions.
                if cellMaterial.isIndestructible {
                    continue
                }

                let hardness = MaterialBehavior.forMaterial(cellMaterial).hardness
                guard hardness > 0 else { continue } // hardness 0 = never targeted (empty, fire, steam)

                let destroyChance = max(0, min(100, power - hardness))
                guard destroyChance > 0 else { continue }

                let roll = Int(blastRoll(at: pos, tick: tick, salt: 0x517cc1b727220a95) % 100)
                guard roll < destroyChance else { continue }

                // Determine conversion: fire or steam (hot gas) based on material and a second roll.
                // Fire for flammables and organics; steam for liquids and ice.
                let conversionRoll = Int(blastRoll(at: pos, tick: tick, salt: 0x9a2e8b4f7c3d1a6e) % 100)
                let becomesFire: Bool
                let becomesSteam: Bool
                switch cellMaterial {
                case .pitch, .oil, .blood, .slime, .gunpowder, .sand, .magicLiquid:
                    becomesFire = conversionRoll < 30
                    becomesSteam = false
                case .water, .ice, .acid:
                    becomesFire = false
                    becomesSteam = conversionRoll < 40
                case .lava:
                    becomesFire = conversionRoll < 20
                    becomesSteam = conversionRoll < 40 // lava can produce steam
                case .solid, .gold:
                    becomesFire = conversionRoll < 10
                    becomesSteam = false
                default:
                    becomesFire = false
                    becomesSteam = false
                }

                let newMaterial: Material
                if becomesFire {
                    newMaterial = .fire
                } else if becomesSteam {
                    newMaterial = .steam
                } else {
                    newMaterial = .empty
                }

                // Destroy the cell (or convert).
                let newThermal: ThermalCellState
                if newMaterial == .fire {
                    newThermal = ThermalCellState(heat: 300, isBurning: true)
                } else if newMaterial == .steam {
                    newThermal = ThermalCellState(heat: 200)
                } else {
                    newThermal = .zero
                }
                set(newMaterial, at: pos, thermal: newThermal)
                destroyed.append(pos)
                blastFlash.insert(pos)
                blastCellCount += 1

                // Spawn debris when cell is destroyed to .empty (not fire/steam conversion).
                if newMaterial == .empty {
                    let roll = blastRoll(at: pos, tick: tick, salt: debrisSpawnSalt)
                    if roll % 100 < debrisSpawnChance && debris.count < maxDebrisPerExplosion {
                        let dx = pos.x - center.x
                        let dy = pos.y - center.y
                        let distance = max(abs(dx), abs(dy))
                        let speedQ8: Int32
                        if distance == 0 {
                            speedQ8 = 0
                        } else {
                            let raw = (power * 128) / max(1, distance)
                            speedQ8 = Int32(min(max(raw, 128), 512))
                        }
                        let vx: Int32 = distance == 0 ? 0 : (Int32(dx) * speedQ8 + Int32(distance) / 2) / Int32(distance)
                        let vy: Int32 = distance == 0 ? 0 : (Int32(dy) * speedQ8 + Int32(distance) / 2) / Int32(distance)
                        let particle = DebrisParticle(
                            id: nextDebrisId,
                            material: cellMaterial,
                            position: FixedPoint.fromCells(x: pos.x, y: pos.y),
                            velocity: FixedPoint(x: vx, y: vy),
                            gravityFactor: debrisGravityFactor,
                            lifetimeTicks: debrisLifetimeTicks
                        )
                        nextDebrisId &+= 1
                        debris.append(particle)
                    }
                }

                // Heat flammable neighbors (8-connected).
                let neighbors8 = [(-1, -1), (0, -1), (1, -1), (-1, 0), (1, 0), (-1, 1), (0, 1), (1, 1)]
                for (ndx, ndy) in neighbors8 {
                    let npos = CellPosition(x: pos.x + ndx, y: pos.y + ndy)
                    guard canVisit(npos) else { continue }
                    let nmat = material(at: npos)
                    let behavior = MaterialBehavior.forMaterial(nmat)
                    if let threshold = behavior.ignitionThreshold, threshold > 0 {
                        // Heating amount scales with power and distance (falloff with Chebyshev distance from blast center)
                        let distFromCenter = max(abs(npos.x - center.x), abs(npos.y - center.y))
                        let falloff = max(1, radius + 1 - distFromCenter)
                        let heatAmount = UInt16(min(Int(UInt16.max), max(0, (power / 2) * falloff)))
                        let currentThermal = thermalUnchecked(at: npos)
                        let heatedThermal = behavior.heated(currentThermal, amount: heatAmount)
                        if heatedThermal != currentThermal {
                            set(nmat, at: npos, thermal: heatedThermal)
                        }
                    }
                }

                // Gunpowder chains: enqueue a chained explosion at this cell.
                if cellMaterial == .gunpowder {
                    pendingExplosions.append(ExplosionInput(
                        center: pos,
                        radius: 3,
                        power: 100
                    ))
                }
            }
        }

        return ExplosionResult(destroyed: destroyed, blastFlash: Array(blastFlash))
    }

    /// Processes all pending chained explosions up to `maxChainDepth`.
    /// Returns the combined blast flash cells from all explosions in this pass.
    mutating func processPendingExplosions(tick: UInt64, explodedCells: inout Set<CellPosition>, blastCellCount: inout Int, activeChunks: ChunkRegion? = nil) -> [CellPosition] {
        var flash: Set<CellPosition> = []
        var depth = 0

        while !pendingExplosions.isEmpty && depth < maxChainDepth {
            let input = pendingExplosions.removeFirst()
            let result = applyExplosion(input: input, tick: tick, explodedCells: &explodedCells, blastCellCount: &blastCellCount, activeChunks: activeChunks)
            flash.formUnion(result.blastFlash)

            depth += 1
        }

        return Array(flash)
    }
}
