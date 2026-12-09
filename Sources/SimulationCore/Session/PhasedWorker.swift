import Darwin
import Synchronization

/// One worker of the phased material pass.
///
/// The owner keeps one worker per worker index. During a phase a worker claims
/// units from a shared cursor and runs each unit's cells through the same
/// material resolution as the scan pass, reading and writing cells only through
/// the table's base addresses. It never touches `Simulation`; everything the
/// owner must apply to shared chunk metadata (occupancy, acting rows, dirty
/// rects, explosions) is accumulated here and merged serially after the phase.
///
/// Same-colour tiles are at least `PhasedChunkTable.tileSize` cells apart and a
/// cell reaches at most `PhasedChunkTable.maximumReach` cells, so the cells,
/// thermal states, motion states and moved stamps that two workers touch in one
/// phase are disjoint. The phase's `DispatchQueue.concurrentPerform` call
/// returning orders all worker writes before the merge.
final class PhasedWorker {
    /// The unit cursor shared by the workers of one phase.
    final class UnitCursor: Sendable {
        let next = Atomic<Int>(0)
    }

    /// What a worker reads during one phase: addresses into the owner's table,
    /// valid until the phase returns.
    struct PhaseContext: @unchecked Sendable {
        let entries: UnsafePointer<PhasedChunkTable.Entry>
        let actingRows: UnsafePointer<UInt64>
        let units: UnsafePointer<PhasedChunkTable.Unit>
        let unitCount: Int
        let neighbourhoods: UnsafePointer<Int32>
        let initialThermalStates: UnsafePointer<ThermalCellState>
        let tick: UInt64
        let randomState: UInt64
        let activeChunks: ChunkRegion?
        let auditsReach: Bool
        let characterPosition: CellPosition?
        let audioPlaybackAttached: Bool
    }

    /// The workers and cursor of one concurrent phase, handed to
    /// `concurrentPerform`. Iteration `w` uses only `workers[w]`.
    struct PhaseJob: @unchecked Sendable {
        let workers: [PhasedWorker]
        let context: PhaseContext
        let cursor: UnitCursor

        func run(iteration: Int) {
            workers[iteration].runPhase(context, cursor: cursor)
        }
    }

    /// Changes this worker made to one table entry in the current phase.
    struct Accumulator {
        var touched = false
        var occupiedDelta = 0
        /// Rows whose acting bits may have changed.
        var touchedRows: UInt64 = 0
        /// Union of every written cell grown by one and clamped to the chunk.
        var minX = SimulationGrid.chunkSize
        var maxX = -1
        var minY = SimulationGrid.chunkSize
        var maxY = -1
    }

    /// An explosion a unit requested, keyed for a total order across workers.
    struct PendingExplosion {
        let unitOrdinal: Int
        let sequence: Int
        let input: ExplosionInput
    }

    /// Per-worker contact candidate. Sequence = unitOrdinal << 32 | perUnitCandidateIndex
    /// for worker-count invariant total ordering.
    struct ContactCandidate: Equatable {
        let primary: Material
        let secondary: Material
        let position: CellPosition
        let intensity: UInt8
        let isOneOff: Bool
        let bucketX: Int32
        let bucketY: Int32
        let sequence: UInt64
    }

    /// 16×16 cell bucket for spatial aggregation.
    struct Bucket16: Hashable, Comparable {
        let x: Int32
        let y: Int32
        static func < (lhs: Bucket16, rhs: Bucket16) -> Bool {
            if lhs.y != rhs.y { return lhs.y < rhs.y }
            return lhs.x < rhs.x
        }
    }

    /// Priority key for candidate selection (lower = higher priority).
    private struct CandidatePriority: Comparable {
        let isSustainedFire: Bool
        let characterDistance: Int
        let bucketY: Int32
        let bucketX: Int32
        let primaryRaw: UInt8
        let secondaryRaw: UInt8
        let sequence: UInt64

        static func < (lhs: CandidatePriority, rhs: CandidatePriority) -> Bool {
            if lhs.isSustainedFire != rhs.isSustainedFire { return !lhs.isSustainedFire }
            if lhs.characterDistance != rhs.characterDistance { return lhs.characterDistance < rhs.characterDistance }
            if lhs.bucketY != rhs.bucketY { return lhs.bucketY < rhs.bucketY }
            if lhs.bucketX != rhs.bucketX { return lhs.bucketX < rhs.bucketX }
            if lhs.primaryRaw != rhs.primaryRaw { return lhs.primaryRaw < rhs.primaryRaw }
            if lhs.secondaryRaw != rhs.secondaryRaw { return lhs.secondaryRaw < rhs.secondaryRaw }
            return lhs.sequence < rhs.sequence
        }
    }

    private static let chunkShift = SimulationGrid.chunkSize.trailingZeroBitCount
    private static let localMask = SimulationGrid.chunkSize - 1

    private(set) var accumulators: UnsafeMutablePointer<Accumulator>
    private var accumulatorCapacity = 0
    /// Entries with a touched accumulator this phase, in first-touch order.
    private(set) var touchedEntries: [Int] = []
    private(set) var explosions: [PendingExplosion] = []
    /// Units this worker processed in the current phase.
    private(set) var processedUnitCount = 0
    /// The thread that ran this worker's last phase.
    private(set) var threadID: UInt64 = 0
    /// Largest Chebyshev distance seen while the reach audit is on.
    private(set) var maxObservedReach = 0

    // Per-worker audio detection scratch (per phase, capacity 16)
    var contactCandidates: [ContactCandidate] = []
    var contactSequence: UInt64 = 0
    var fireCadence: [Bucket16: UInt64] = [:]
    var perUnitCandidateIndex: UInt64 = 0

    private var entries: UnsafePointer<PhasedChunkTable.Entry>?
    private var actingRows: UnsafePointer<UInt64>?
    private var initialThermalStates: UnsafePointer<ThermalCellState>?
    private var tick: UInt64 = 0
    private var randomState: UInt64 = 0
    private var activeChunks: ChunkRegion?
    private var auditsReach = false
    private var characterBucketX: Int32 = 0
    private var characterBucketY: Int32 = 0

    /// Entry indices of the 3 x 3 chunks around the current unit's chunk.
    private let neighbourhood = UnsafeMutablePointer<Int32>.allocate(capacity: 9)
    private var unitChunkX = 0
    private var unitChunkY = 0
    private var unitOrdinal = 0
    private var explosionSequence = 0
    private var sourceX = 0
    private var sourceY = 0
    private var drawIndex: UInt64 = 0

    private var canVisit: (CellPosition) -> Bool = { _ in false }
    private var materialAt: (CellPosition) -> Material = { _ in .empty }
    private var thermalAt: (CellPosition) -> ThermalCellState = { _ in .zero }
    private var verticalMaterialAt: (Int) -> Material? = { _ in nil }
    private var directionalRandom: () -> Bool = { false }
    private let noRandom: () -> Bool = { false }
    private var moved = MovedTracker.empty

    init() {
        accumulators = UnsafeMutablePointer<Accumulator>.allocate(capacity: 1)
        accumulators.initialize(to: Accumulator())
        accumulatorCapacity = 1
        neighbourhood.initialize(repeating: -1, count: 9)
        canVisit = { [unowned(unsafe) self] position in
            Simulation.coordinateBounds.contains(position.x) && Simulation.coordinateBounds.contains(position.y)
                && (self.activeChunks?.contains(ChunkPosition(
                    x: position.x >> Self.chunkShift, y: position.y >> Self.chunkShift)) ?? true)
        }
        materialAt = { [unowned(unsafe) self] position in
            self.material(x: position.x, y: position.y)
        }
        thermalAt = { [unowned(unsafe) self] position in
            self.thermal(x: position.x, y: position.y)
        }
        verticalMaterialAt = { [unowned(unsafe) self] verticalOffset in
            let targetY = self.sourceY + verticalOffset
            guard Simulation.coordinateBounds.contains(targetY) else { return nil }
            let target = ChunkPosition(x: self.sourceX >> Self.chunkShift, y: targetY >> Self.chunkShift)
            guard self.activeChunks?.contains(target) ?? true else { return nil }
            return self.material(x: self.sourceX, y: targetY)
        }
        directionalRandom = { [unowned(unsafe) self] in
            self.nextDraw() & 1 == 0
        }
        moved = MovedTracker(
            containsCheck: { [unowned(unsafe) self] position in self.isMoved(position) },
            insertCell: { [unowned(unsafe) self] position in self.markMoved(position) }
        )
    }

    deinit {
        accumulators.deinitialize(count: accumulatorCapacity)
        accumulators.deallocate()
        neighbourhood.deinitialize(count: 9)
        neighbourhood.deallocate()
    }

    /// Grows the accumulators to cover `entryCount` entries. Serial, before a phase.
    func prepare(entryCount: Int) {
        guard entryCount > accumulatorCapacity else { return }
        let capacity = max(entryCount, accumulatorCapacity * 2)
        let grown = UnsafeMutablePointer<Accumulator>.allocate(capacity: capacity)
        grown.moveInitialize(from: accumulators, count: accumulatorCapacity)
        (grown + accumulatorCapacity).initialize(repeating: Accumulator(), count: capacity - accumulatorCapacity)
        accumulators.deallocate()
        accumulators = grown
        accumulatorCapacity = capacity
    }

    /// Clears this phase's accumulators, explosions and counters. Serial, after the merge.
    func reset() {
        for entry in touchedEntries {
            accumulators[entry] = Accumulator()
        }
        touchedEntries.removeAll(keepingCapacity: true)
        explosions.removeAll(keepingCapacity: true)
        processedUnitCount = 0
        contactCandidates.removeAll(keepingCapacity: true)
        contactSequence = 0
        fireCadence.removeAll(keepingCapacity: true)
    }

    /// Clears the reach audit before a tick.
    func resetReachAudit() {
        maxObservedReach = 0
    }

    /// Claims and processes units until the cursor passes the last one.
    var audioPlaybackAttached = false

    func runPhase(_ context: PhaseContext, cursor: UnitCursor) {
        entries = context.entries
        actingRows = context.actingRows
        initialThermalStates = context.initialThermalStates
        tick = context.tick
        randomState = context.randomState
        activeChunks = context.activeChunks
        auditsReach = context.auditsReach
        audioPlaybackAttached = context.audioPlaybackAttached
        // Compute character bucket for priority (flooring division matching SimulationGrid.locate)
        if let charPos = context.characterPosition {
            characterBucketX = charPos.x >= 0 ? Int32(charPos.x / 16) : Int32((charPos.x - 15) / 16)
            characterBucketY = charPos.y >= 0 ? Int32(charPos.y / 16) : Int32((charPos.y - 15) / 16)
        } else {
            characterBucketX = Int32.max
            characterBucketY = Int32.max
        }
        var thread: UInt64 = 0
        pthread_threadid_np(nil, &thread)
        threadID = thread
        while true {
            let unitIndex = cursor.next.wrappingAdd(1, ordering: .relaxed).oldValue
            guard unitIndex < context.unitCount else { break }
            process(context.units[unitIndex], neighbourhood: context.neighbourhoods + unitIndex * 9)
            processedUnitCount += 1
        }
        entries = nil
        actingRows = nil
        initialThermalStates = nil
    }

    // MARK: - Unit and cell processing

    private func process(_ unit: PhasedChunkTable.Unit, neighbourhood source: UnsafePointer<Int32>) {
        neighbourhood.update(from: source, count: 9)
        unitChunkX = unit.chunk.x
        unitChunkY = unit.chunk.y
        unitOrdinal = unit.ordinal
        explosionSequence = 0
        let entry = entries.unsafelyUnwrapped[unit.sourceEntry]
        if unit.isActing {
            let width = unit.maxX - unit.minX + 1
            let columns = (width == UInt64.bitWidth ? UInt64.max : (UInt64(1) << UInt64(width)) - 1)
                << UInt64(unit.minX)
            let rows = actingRows.unsafelyUnwrapped + unit.sourceEntry * SimulationGrid.chunkSize
            for localY in unit.minY...unit.maxY {
                var bits = rows[localY] & columns
                while bits != 0 {
                    let localX = bits.trailingZeroBitCount
                    bits &= bits &- 1
                    processCell(entry, localX: localX, localY: localY)
                }
            }
        } else {
            for localY in unit.minY...unit.maxY {
                for localX in unit.minX...unit.maxX {
                    processCell(entry, localX: localX, localY: localY)
                }
            }
        }
    }

    /// One cell's turn: the scan pass's per-cell resolution with phased draws,
    /// a capped climb and the worker's own write helpers.
    private func processCell(_ entry: PhasedChunkTable.Entry, localX: Int, localY: Int) {
        let index = localY * SimulationGrid.chunkSize + localX
        let cellMaterial = entry.cells[index]
        guard cellMaterial != .empty else { return }
        guard entry.movedStamp.unsafelyUnwrapped[index] != tick else { return }

        let position = CellPosition(
            x: unitChunkX * SimulationGrid.chunkSize + localX,
            y: unitChunkY * SimulationGrid.chunkSize + localY
        )

        // === SUSTAINED FIRE COLLECTION (at cell visit, no new scan) ===
        if audioPlaybackAttached {
            let thermalState = thermalAt(position)
            if cellMaterial == .fire || thermalState.isBurning {
                let bucketX = floorDiv16(position.x)
                let bucketY = floorDiv16(position.y)
                let bucket = Bucket16(x: bucketX, y: bucketY)
                let lastEmitTick = fireCadence[bucket] ?? 0
                let ticksSinceEmit = (tick > lastEmitTick) ? tick - lastEmitTick : 0
                // Rate limit: at most once per 10 ticks, at least once per 30 ticks
                if ticksSinceEmit >= 10 {
                    let intensity: UInt8
                    if cellMaterial == .fire {
                        intensity = UInt8(min(255, 50 + Int(thermalState.heat) / 200))
                    } else {
                        intensity = UInt8(min(255, 80 + Int(thermalState.heat) / 100))
                    }
                    let sequence = (UInt64(unitOrdinal) << 32) | contactSequence
                    contactSequence &+= 1
                    let candidate = ContactCandidate(
                        primary: cellMaterial,
                        secondary: cellMaterial,
                        position: position,
                        intensity: intensity,
                        isOneOff: false,
                        bucketX: bucketX,
                        bucketY: bucketY,
                        sequence: sequence
                    )
                    insertContactCandidateFire(candidate)
                }
            }
        }

        guard MaterialBehavior.acts(for: cellMaterial) else { return }
        sourceX = position.x
        sourceY = position.y
        drawIndex = 0
        let usesDirection = MaterialBehavior.usesDirection(for: cellMaterial)
        let direction = usesDirection ? (nextDraw() & 1 == 0 ? -1 : 1) : 0
        let rng = usesDirection ? directionalRandom : noRandom
        // The climb of displaced liquids and steam stops at the reach, so a
        // cell never touches a cell another worker may own in this phase.
        let maximumY = min(Simulation.coordinateBounds.upperBound, position.y + PhasedChunkTable.maximumReach)

        let action: MaterialAction
        if cellMaterial == .sand {
            action = MaterialVelocityResolver.resolve(
                material: cellMaterial,
                source: position,
                velocity: motion(x: position.x, y: position.y),
                destinations: [],
                fallbackAction: { MaterialAction() },
                direction: direction,
                maximumY: maximumY,
                canVisit: canVisit,
                materialAt: materialAt,
                verticalMaterialAt: verticalMaterialAt,
                moved: moved,
                thermal: thermalAt,
                rng: rng
            )
        } else {
            let destinations = MaterialBehavior.destinations(
                for: cellMaterial,
                source: position,
                direction: direction,
                canVisit: canVisit,
                materialAt: materialAt,
                rng: rng
            )
            let secondary = MaterialBehavior.secondaryDestinations(
                for: cellMaterial,
                source: position,
                direction: direction,
                canVisit: canVisit,
                materialAt: materialAt,
                rng: rng
            )
            let fallbackAction = cellMaterial == .steam ? MaterialAction() : MaterialBehavior.resolve(
                for: cellMaterial,
                source: position,
                current: cellMaterial,
                destinations: destinations,
                direction: direction,
                maximumY: maximumY,
                canVisit: canVisit,
                materialAt: materialAt,
                moved: moved,
                secondary: secondary,
                thermal: thermalAt,
                rng: rng
            )
            if cellMaterial == .water || cellMaterial == .steam {
                action = MaterialVelocityResolver.resolve(
                    material: cellMaterial,
                    source: position,
                    velocity: motion(x: position.x, y: position.y),
                    destinations: destinations,
                    fallbackAction: { fallbackAction },
                    direction: direction,
                    maximumY: maximumY,
                    canVisit: canVisit,
                    materialAt: materialAt,
                    verticalMaterialAt: verticalMaterialAt,
                    moved: moved,
                    thermal: thermalAt,
                    rng: rng
                )
            } else {
                action = fallbackAction
            }
        }

        if let verticalMove = action.verticalMove {
            applyVerticalMove(verticalMove)
            if verticalMove.direction > 0 {
                for step in 1...verticalMove.stepCount {
                    markMoved(CellPosition(x: verticalMove.source.x, y: verticalMove.source.y + step))
                }
            } else {
                markMoved(verticalMove.destination)
            }
            return
        }

        if action.writes.isEmpty && action.moved.isEmpty
            && action.thermalTransfers.isEmpty && action.thermalWrites.isEmpty
            && action.motionWrites.isEmpty && action.explosions.isEmpty {
            return
        }
        apply(action, actorMaterial: cellMaterial)
    }

    /// Applies a resolved action in the scan pass's order.
    private func apply(_ action: MaterialAction, actorMaterial: Material) {
        // === AUDIO DETECTION: Classify action at commit point (before writes applied) ===
        if audioPlaybackAttached {
            // Snapshot pre-write materials for all write positions
            var preWriteMaterials: [CellPosition: Material] = [:]
            preWriteMaterials.reserveCapacity(action.writes.count)
            for (writePos, _) in action.writes {
                preWriteMaterials[writePos] = material(x: writePos.x, y: writePos.y)
            }
            // Read thermal state at source position for classification
            let sourceThermal = thermal(x: sourceX, y: sourceY)
            // Classify the complete action
            if let contactClass = self.classifyAction(
                actor: actorMaterial,
                sourcePos: CellPosition(x: sourceX, y: sourceY),
                actorThermal: sourceThermal,
                writes: action.writes,
                preWriteMaterials: preWriteMaterials,
                thermalWrites: action.thermalWrites
            ) {
                switch contactClass {
                case .oneOff(let pair, let intensity, let reactionPos):
                    let bucketX = floorDiv16(reactionPos.x)
                    let bucketY = floorDiv16(reactionPos.y)
                    // Store ordered pair (min/max rawValue) for stable dedup
                    let orderedPair: (Material, Material) = (pair.0.rawValue <= pair.1.rawValue) ? pair : (pair.1, pair.0)
                    // sequence = unitOrdinal << 32 | perUnitCandidateIndex
                    let sequence = (UInt64(unitOrdinal) << 32) | perUnitCandidateIndex
                    perUnitCandidateIndex &+= 1
                    let candidate = ContactCandidate(
                        primary: orderedPair.0,
                        secondary: orderedPair.1,
                        position: reactionPos,
                        intensity: intensity,
                        isOneOff: true,
                        bucketX: bucketX,
                        bucketY: bucketY,
                        sequence: sequence
                    )
                    insertContactCandidate(candidate)
                case .fireSpawn:
                    // Fire spawn from lava (silent) — do nothing
                    break
                case .movement, .decay, .none:
                    break
                }
            }
        }

        // === SUSTAINED FIRE COLLECTION: at cell visit (fire or burning flammable) ===
        if audioPlaybackAttached {
            let currentThermal = thermal(x: sourceX, y: sourceY)
            if actorMaterial == .fire || currentThermal.isBurning {
                let bucketX = floorDiv16(sourceX)
                let bucketY = floorDiv16(sourceY)
                let intensity: UInt8
                if actorMaterial == .fire {
                    let elapsed = currentThermal.fireElapsed
                    intensity = UInt8(min(255, 50 + elapsed / 10))
                } else {
                    intensity = UInt8(min(255, 80 + currentThermal.heat / 100))
                }
                let sequence = (UInt64(unitOrdinal) << 32) | perUnitCandidateIndex
                perUnitCandidateIndex &+= 1
                let candidate = ContactCandidate(
                    primary: actorMaterial,
                    secondary: actorMaterial,
                    position: CellPosition(x: sourceX, y: sourceY),
                    intensity: intensity,
                    isOneOff: false,
                    bucketX: bucketX,
                    bucketY: bucketY,
                    sequence: sequence
                )
                insertContactCandidateFire(candidate)
            }
        }

        let transfers = Dictionary(uniqueKeysWithValues: action.thermalTransfers.map {
            ($0.destination, thermal(x: $0.source.x, y: $0.source.y))
        })
        let motionTransfers = action.thermalTransfers.map {
            (destination: $0.destination,
             material: material(x: $0.source.x, y: $0.source.y),
             motion: motion(x: $0.source.x, y: $0.source.y))
        }
        for (writePosition, writeMaterial) in action.writes {
            let state = transfers[writePosition] ?? thermal(x: writePosition.x, y: writePosition.y)
            set(writeMaterial, x: writePosition.x, y: writePosition.y, thermal: state)
        }
        for (writePosition, state) in action.thermalWrites {
            set(material(x: writePosition.x, y: writePosition.y), x: writePosition.x, y: writePosition.y,
                thermal: state)
        }
        // Motion follows its material only; a reaction that transformed the
        // destination must not inherit motion valid for the old material.
        for transfer in motionTransfers
        where material(x: transfer.destination.x, y: transfer.destination.y) == transfer.material {
            setMotionState(transfer.motion, x: transfer.destination.x, y: transfer.destination.y)
        }
        for (writePosition, state) in action.motionWrites {
            setMotionState(state, x: writePosition.x, y: writePosition.y)
        }
        for position in action.moved {
            markMoved(position)
        }
        for input in action.explosions {
            explosions.append(PendingExplosion(unitOrdinal: unitOrdinal, sequence: explosionSequence, input: input))
            explosionSequence += 1
        }
    }

    private func nextDraw() -> UInt64 {
        let value = PhasedRandom.draw(state: randomState, tick: tick, x: sourceX, y: sourceY, index: drawIndex)
        drawIndex &+= 1
        return value
    }

    // MARK: - Table access

    /// The entry holding cell (x, y), or -1 when the table has none. Every
    /// cell a unit reaches lies in the 3 x 3 chunks around the unit's chunk.
    @inline(__always)
    private func entryIndex(x: Int, y: Int) -> Int {
        if auditsReach { audit(x: x, y: y) }
        assert(max(abs(x - sourceX), abs(y - sourceY)) <= PhasedChunkTable.maximumReach,
               "phased access beyond the maximum reach")
        let dx = (x >> Self.chunkShift) - unitChunkX + 1
        let dy = (y >> Self.chunkShift) - unitChunkY + 1
        guard dx >= 0, dx < 3, dy >= 0, dy < 3 else {
            preconditionFailure("phased access outside the unit's neighbourhood")
        }
        return Int(neighbourhood[dy * 3 + dx])
    }

    @inline(__always)
    private func localIndex(x: Int, y: Int) -> Int {
        (y & Self.localMask) * SimulationGrid.chunkSize + (x & Self.localMask)
    }

    private func audit(x: Int, y: Int) {
        maxObservedReach = max(maxObservedReach, max(abs(x - sourceX), abs(y - sourceY)))
    }

    private func material(x: Int, y: Int) -> Material {
        let entry = entryIndex(x: x, y: y)
        guard entry >= 0 else { return .empty }
        return entries.unsafelyUnwrapped[entry].cells[localIndex(x: x, y: y)]
    }

    private func thermal(x: Int, y: Int) -> ThermalCellState {
        let entry = entryIndex(x: x, y: y)
        guard entry >= 0 else { return .zero }
        return entries.unsafelyUnwrapped[entry].thermalStates[localIndex(x: x, y: y)]
    }

    private func motion(x: Int, y: Int) -> MaterialMotionState {
        let entry = entryIndex(x: x, y: y)
        guard entry >= 0 else { return .zero }
        let index = localIndex(x: x, y: y)
        let table = entries.unsafelyUnwrapped[entry]
        return MaterialMotionState(velocityYQ8: table.velocityYQ8[index],
                                   travelRemainderQ8: table.travelRemainderQ8[index])
    }

    private func isMoved(_ position: CellPosition) -> Bool {
        let entry = entryIndex(x: position.x, y: position.y)
        guard entry >= 0, let stamp = entries.unsafelyUnwrapped[entry].movedStamp else { return false }
        return stamp[localIndex(x: position.x, y: position.y)] == tick
    }

    private func markMoved(_ position: CellPosition) {
        let entry = writableEntryIndex(x: position.x, y: position.y)
        entries.unsafelyUnwrapped[entry].movedStamp.unsafelyUnwrapped[localIndex(x: position.x, y: position.y)] = tick
    }

    /// The entry for a write; traps on read-only entries and cells outside the table.
    private func writableEntryIndex(x: Int, y: Int) -> Int {
        let entry = entryIndex(x: x, y: y)
        guard entry >= 0, entries.unsafelyUnwrapped[entry].access != .readOnly else {
            preconditionFailure("phased write outside the writable table at (\(x), \(y))")
        }
        return entry
    }

    /// The accumulator of `entry`, recording the entry as touched this phase.
    private func touch(_ entry: Int) -> UnsafeMutablePointer<Accumulator> {
        let accumulator = accumulators + entry
        if !accumulator.pointee.touched {
            accumulator.pointee.touched = true
            touchedEntries.append(entry)
        }
        return accumulator
    }

    private func markDirty(_ accumulator: UnsafeMutablePointer<Accumulator>, x: Int, y: Int) {
        let localX = x & Self.localMask
        let localY = y & Self.localMask
        accumulator.pointee.minX = min(accumulator.pointee.minX, max(localX - 1, 0))
        accumulator.pointee.maxX = max(accumulator.pointee.maxX, min(localX + 1, Self.localMask))
        accumulator.pointee.minY = min(accumulator.pointee.minY, max(localY - 1, 0))
        accumulator.pointee.maxY = max(accumulator.pointee.maxY, min(localY + 1, Self.localMask))
    }

    // MARK: - Writes (scan semantics, metadata deferred to the merge)

    private func set(_ material: Material, x: Int, y: Int, thermal: ThermalCellState = .zero) {
        let entryIndex = writableEntryIndex(x: x, y: y)
        let entry = entries.unsafelyUnwrapped[entryIndex]
        let index = localIndex(x: x, y: y)
        let previous = entry.cells[index]
        // Indestructible guard: no-op if trying to overwrite an indestructible material.
        if previous.isIndestructible {
            return
        }
        // A provisional chunk stands for a missing one: emptying an empty cell
        // there is a no-op, as `Simulation.set` is for a missing chunk.
        if entry.access == .provisional && previous == .empty && material == .empty {
            return
        }
        let accumulator = touch(entryIndex)
        var newThermal = material == .empty ? .zero : thermal
        if thermal == .zero {
            newThermal = initialThermalStates.unsafelyUnwrapped[Int(material.rawValue)]
        }
        entry.writableThermalStates.unsafelyUnwrapped[index] = newThermal
        entry.writableVelocityYQ8.unsafelyUnwrapped[index] = 0
        entry.writableTravelRemainderQ8.unsafelyUnwrapped[index] = 0
        markDirty(accumulator, x: x, y: y)
        // Thermal-only write: no material change, but thermal changes wake the chunk.
        guard previous != material else { return }
        entry.writableCells.unsafelyUnwrapped[index] = material
        if previous == .empty {
            accumulator.pointee.occupiedDelta += 1
        } else if material == .empty {
            accumulator.pointee.occupiedDelta -= 1
        }
        if MaterialBehavior.acts(for: previous) != MaterialBehavior.acts(for: material) {
            accumulator.pointee.touchedRows |= UInt64(1) << UInt64(y & Self.localMask)
        }
    }

    private func setMotionState(_ state: MaterialMotionState, x: Int, y: Int) {
        let entryIndex = writableEntryIndex(x: x, y: y)
        let entry = entries.unsafelyUnwrapped[entryIndex]
        let index = localIndex(x: x, y: y)
        guard entry.cells[index] != .empty else { return }
        guard entry.velocityYQ8[index] != state.velocityYQ8
                || entry.travelRemainderQ8[index] != state.travelRemainderQ8 else { return }
        let accumulator = touch(entryIndex)
        entry.writableVelocityYQ8.unsafelyUnwrapped[index] = state.velocityYQ8
        entry.writableTravelRemainderQ8.unsafelyUnwrapped[index] = state.travelRemainderQ8
        markDirty(accumulator, x: x, y: y)
    }

    /// Moves one cell through verified-empty space. Within a chunk the occupancy
    /// cannot change, so the cell is relocated without the generic `set` path.
    private func applyVerticalMove(_ move: MaterialVerticalMove) {
        let sourceEntry = writableEntryIndex(x: move.source.x, y: move.source.y)
        let destinationEntry = writableEntryIndex(x: move.destination.x, y: move.destination.y)
        guard sourceEntry == destinationEntry else {
            set(.empty, x: move.source.x, y: move.source.y)
            set(move.material, x: move.destination.x, y: move.destination.y, thermal: move.thermalState)
            setMotionState(move.motion, x: move.destination.x, y: move.destination.y)
            return
        }
        let entry = entries.unsafelyUnwrapped[sourceEntry]
        let accumulator = touch(sourceEntry)
        let sourceIndex = localIndex(x: move.source.x, y: move.source.y)
        let destinationIndex = localIndex(x: move.destination.x, y: move.destination.y)
        let thermal = move.thermalState == .zero
            ? initialThermalStates.unsafelyUnwrapped[Int(move.material.rawValue)]
            : move.thermalState
        entry.writableCells.unsafelyUnwrapped[sourceIndex] = .empty
        entry.writableCells.unsafelyUnwrapped[destinationIndex] = move.material
        entry.writableThermalStates.unsafelyUnwrapped[sourceIndex] = .zero
        entry.writableThermalStates.unsafelyUnwrapped[destinationIndex] = thermal
        entry.writableVelocityYQ8.unsafelyUnwrapped[sourceIndex] = 0
        entry.writableVelocityYQ8.unsafelyUnwrapped[destinationIndex] = move.motion.velocityYQ8
        entry.writableTravelRemainderQ8.unsafelyUnwrapped[sourceIndex] = 0
        entry.writableTravelRemainderQ8.unsafelyUnwrapped[destinationIndex] = move.motion.travelRemainderQ8
        accumulator.pointee.touchedRows |= UInt64(1) << UInt64(move.source.y & Self.localMask)
        accumulator.pointee.touchedRows |= UInt64(1) << UInt64(move.destination.y & Self.localMask)
        markDirty(accumulator, x: move.source.x, y: move.source.y)
        markDirty(accumulator, x: move.destination.x, y: move.destination.y)
    }

    // MARK: - Audio Contact Detection Helpers

    private enum ContactClass: Equatable {
        case oneOff(pair: (Material, Material), intensity: UInt8, position: CellPosition)
        case fireSpawn
        case movement
        case decay
        case none

        static func == (lhs: ContactClass, rhs: ContactClass) -> Bool {
            switch (lhs, rhs) {
            case (.oneOff(let lPair, let lInt, let lPos), .oneOff(let rPair, let rInt, let rPos)):
                return lPair.0 == rPair.0 && lPair.1 == rPair.1 && lInt == rInt && lPos == rPos
            case (.fireSpawn, .fireSpawn), (.movement, .movement), (.decay, .decay), (.none, .none):
                return true
            default:
                return false
            }
        }
    }

    @inline(__always)
    private func floorDiv16(_ x: Int) -> Int32 {
        x >= 0 ? Int32(x / 16) : Int32((x - 15) / 16)
    }

    private func classifyAction(
        actor: Material,
        sourcePos: CellPosition,
        actorThermal: ThermalCellState,
        writes: [(CellPosition, Material)],
        preWriteMaterials: [CellPosition: Material],
        thermalWrites: [(CellPosition, ThermalCellState)]
    ) -> ContactClass? {
        guard !writes.isEmpty else { return ContactClass.none }
        
        // Track the first reaction position for one-off reactions
        var reactionPosition: CellPosition = sourcePos

        func isMovementWrite(_ writePos: CellPosition, _ writeMat: Material, _ preMat: Material) -> Bool {
            if preMat == .empty && writeMat == actor { return true }
            if preMat == actor && writeMat == .empty { return true }
            return false
        }

        if actor == .lava {
            var hasWaterToSteam = false
            var allLavaToSolid = true
            var hasEmptyToFire = false
            for (writePos, writeMat) in writes {
                let preMat = preWriteMaterials[writePos] ?? .empty
                if preMat == .water && writeMat == .steam { hasWaterToSteam = true }
                if !(preMat == .lava && writeMat == .solid) { allLavaToSolid = false }
                if preMat == .empty && writeMat == .fire { hasEmptyToFire = true }
            }
            if hasWaterToSteam {
                // Find the position where water turned to steam
                for (writePos, writeMat) in writes {
                    let preMat = preWriteMaterials[writePos] ?? .empty
                    if preMat == .water && writeMat == .steam {
                        reactionPosition = writePos
                        break
                    }
                }
                return .oneOff(pair: (.lava, .water), intensity: 200, position: reactionPosition)
            }
            if allLavaToSolid && !hasWaterToSteam { return .decay }
            if hasEmptyToFire { return .fireSpawn }
        }

        if actor == .acid {
            var hasDissolve = false
            var dissolvePair: (Material, Material) = (.acid, .solid)
            for (writePos, writeMat) in writes {
                let preMat = preWriteMaterials[writePos] ?? .empty
                if (preMat == .solid || preMat == .sand) && writeMat == .empty {
                    hasDissolve = true
                    dissolvePair = (.acid, preMat)
                    reactionPosition = writePos
                }
            }
            if hasDissolve { return .oneOff(pair: dissolvePair, intensity: 180, position: reactionPosition) }
        }

        if actor == .blood {
            var hasSlimeReaction = false
            for (writePos, writeMat) in writes {
                let preMat = preWriteMaterials[writePos] ?? .empty
                if preMat == .slime && writeMat == .empty {
                    hasSlimeReaction = true
                    reactionPosition = writePos
                }
            }
            if hasSlimeReaction { return .oneOff(pair: (.blood, .slime), intensity: 160, position: reactionPosition) }
        }

        if actor == .fire || actor == .pitch || actor == .oil || actor == .blood {
            var hasWaterToSteamNeighbor = false
            var hasQuenchThermalWrite = false
            for (writePos, writeMat) in writes {
                let preMat = preWriteMaterials[writePos] ?? .empty
                if preMat == .water && writeMat == .steam {
                    hasWaterToSteamNeighbor = true
                    reactionPosition = writePos
                }
            }
            for (writePos, thermalState) in thermalWrites {
                let preMat = preWriteMaterials[writePos] ?? .empty
                if preMat == actor && (preMat == .fire || preMat == .pitch || preMat == .oil || preMat == .blood) {
                    hasQuenchThermalWrite = true
                }
            }
            if hasWaterToSteamNeighbor && hasQuenchThermalWrite {
                return .oneOff(pair: (actor, .water), intensity: 150, position: reactionPosition)
            }
        }

        if actor == .fire {
            var allFireToEmpty = true
            var hasWaterToSteam = false
            for (writePos, writeMat) in writes {
                let preMat = preWriteMaterials[writePos] ?? .empty
                if !(preMat == .fire && writeMat == .empty) { allFireToEmpty = false }
                if preMat == .water && writeMat == .steam { hasWaterToSteam = true }
            }
            if hasWaterToSteam {
                return .oneOff(pair: (.fire, .water), intensity: 150, position: reactionPosition)
            }
            if allFireToEmpty { return .decay }
            // Sustained fire: fire continues burning (check current thermal state)
            if actorThermal.isBurning {
                reactionPosition = sourcePos
                return .fireSpawn  // Reuse fireSpawn for sustained fire
            }
        }
        if actor == .pitch || actor == .oil || actor == .blood {
            var allSelfToEmpty = true
            for (writePos, writeMat) in writes {
                let preMat = preWriteMaterials[writePos] ?? .empty
                if !(preMat == actor && writeMat == .empty) { allSelfToEmpty = false }
            }
            if allSelfToEmpty { return .decay }
        }

        if actor == .magicLiquid {
            for (writePos, writeMat) in writes {
                let preMat = preWriteMaterials[writePos] ?? .empty
                if preMat != .empty && preMat != .magicLiquid {
                    reactionPosition = writePos
                    return .oneOff(pair: (.magicLiquid, preMat), intensity: 140, position: reactionPosition)
                }
            }
        }

        var allMovement = true
        for (writePos, writeMat) in writes {
            let preMat = preWriteMaterials[writePos] ?? .empty
            if !isMovementWrite(writePos, writeMat, preMat) {
                allMovement = false
                break
            }
        }
        if allMovement { return .movement }

        if actor == .steam {
            var allSteamToWater = true
            for (writePos, writeMat) in writes {
                let preMat = preWriteMaterials[writePos] ?? .empty
                if !(preMat == .steam && writeMat == .water) { allSteamToWater = false }
            }
            if allSteamToWater { return .decay }
        }

        return ContactClass.none
    }

    @inline(__always)
    private func insertContactCandidate(_ candidate: ContactCandidate) {
        guard audioPlaybackAttached else { return }
        // Dedup: if same (primary, secondary, bucket) exists, keep earlier sequence
        if let existingIdx = contactCandidates.firstIndex(where: {
            $0.primary == candidate.primary && $0.secondary == candidate.secondary &&
            $0.bucketX == candidate.bucketX && $0.bucketY == candidate.bucketY
        }) {
            if contactCandidates[existingIdx].sequence <= candidate.sequence { return }
            contactCandidates.remove(at: existingIdx)
        }
        // Insert maintaining priority order
        let priority = candidatePriority(candidate)
        var insertIdx = contactCandidates.count
        for (idx, existing) in contactCandidates.enumerated() {
            let existingPriority = candidatePriority(existing)
            if priority < existingPriority {
                insertIdx = idx
                break
            }
        }
        if insertIdx < contactCandidates.count {
            contactCandidates.insert(candidate, at: insertIdx)
        } else {
            contactCandidates.append(candidate)
        }
        if contactCandidates.count > 16 { contactCandidates.removeLast() }
    }

    @inline(__always)
    private func insertContactCandidateFire(_ candidate: ContactCandidate) {
        guard audioPlaybackAttached else { return }
        // Dedup by (primary, secondary, bucket) — distinct pairs in same bucket tracked separately
        if let existingIdx = contactCandidates.firstIndex(where: {
            $0.primary == candidate.primary && $0.secondary == candidate.secondary &&
            $0.bucketX == candidate.bucketX && $0.bucketY == candidate.bucketY
        }) {
            if contactCandidates[existingIdx].sequence <= candidate.sequence { return }
            contactCandidates.remove(at: existingIdx)
        }
        // Insert maintaining priority order
        let priority = candidatePriority(candidate)
        var insertIdx = contactCandidates.count
        for (idx, existing) in contactCandidates.enumerated() {
            let existingPriority = candidatePriority(existing)
            if priority < existingPriority {
                insertIdx = idx
                break
            }
        }
        if insertIdx < contactCandidates.count {
            contactCandidates.insert(candidate, at: insertIdx)
        } else {
            contactCandidates.append(candidate)
        }
        if contactCandidates.count > 16 { contactCandidates.removeLast() }
    }

    @inline(__always)
    private func candidatePriority(_ candidate: ContactCandidate) -> CandidatePriority {
        let charDist = max(abs(candidate.bucketX - characterBucketX), abs(candidate.bucketY - characterBucketY))
        // Extract perUnitCandidateIndex from sequence (lower 32 bits)
        let perUnitIndex = UInt64(candidate.sequence & 0xFFFFFFFF)
        return CandidatePriority(
            isSustainedFire: !candidate.isOneOff,
            characterDistance: Int(charDist),
            bucketY: candidate.bucketY,
            bucketX: candidate.bucketX,
            primaryRaw: candidate.primary.rawValue,
            secondaryRaw: candidate.secondary.rawValue,
            sequence: perUnitIndex
        )
    }
}
