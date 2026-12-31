import Darwin
import Synchronization

/// One worker of the phased material pass.
///
/// The owner keeps one worker per worker index. During a phase a worker claims
/// units from a shared cursor and runs each unit's cells through the material
/// resolution, reading and writing cells only through the table's base
/// addresses. It never touches `Simulation`; everything the
/// owner must apply to shared chunk metadata (occupancy, acting rows, dirty
/// rects, explosions) or to the tick's contact and splash buffers is
/// accumulated here and merged serially after the phase.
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
        let tick: UInt64
        let randomState: UInt64
        let activeChunks: ChunkRegion?
        /// Off only in tests that follow the energy of a closed scene.
        let exchangesWithAmbient: Bool
        let auditsReach: Bool
        let phase: Int
        let collectsContacts: Bool
        let characterBucket: ContactBucket?
        /// The cadence as of tick start; workers only read it.
        let fireCadence: [ContactBucket: UInt64]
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
        /// Rows that received a cell off its ambient temperature.
        var warmTileRows = WarmTileRows()
        /// Union of every written cell grown by one and clamped to the chunk.
        var minX = SimulationGrid.chunkSize
        var maxX = -1
        var minY = SimulationGrid.chunkSize
        var maxY = -1
        /// Any written cell's `StoredCell` changed vs. its previous value —
        /// gates `insertDirty` at the merge.
        var anyCellChanged = false
    }

    /// An explosion a unit requested, keyed for a total order across workers.
    struct PendingExplosion {
        let unitOrdinal: Int
        let sequence: Int
        let input: ExplosionInput
    }

    private static let chunkShift = SimulationGrid.chunkSize.trailingZeroBitCount
    private static let localMask = SimulationGrid.chunkSize - 1

    private(set) var accumulators: UnsafeMutablePointer<Accumulator>
    private var accumulatorCapacity = 0
    /// Entries with a touched accumulator this phase, in first-touch order.
    private(set) var touchedEntries: [Int] = []
    /// Liquid moves this phase per destination entry, apart from the
    /// accumulators: recording a move never touches or wakes a chunk.
    private(set) var flowSums: UnsafeMutablePointer<FlowSum>
    private var flowCapacity = 0
    /// Entries with a non-zero `flowSums` count this phase, in first-move order.
    private(set) var flowTouchedEntries: [Int] = []
    private(set) var explosions: [PendingExplosion] = []
    /// This phase's best `MaterialContact.eventCap` contact candidates in rank
    /// order; reserved on the first phase with a sink, never filled without one.
    private(set) var contacts: [ContactCandidate] = []
    /// Phase changes of the actions this worker applied in the current phase.
    private(set) var phaseChangeCounts = PhaseChangeCounts()
    /// This phase's splashes whose liquid the owner still has to check after the
    /// pass, and the cells where a faller stopped without moving. Never
    /// allocated without a sink.
    private(set) var splashCandidates: [SplashCandidate] = []
    private(set) var inPlaceStops: [CellPosition] = []
    /// Units this worker processed in the current phase.
    private(set) var processedUnitCount = 0
    /// The thread that ran this worker's last phase.
    private(set) var threadID: UInt64 = 0
    /// Largest Chebyshev distance seen while the reach audit is on.
    private(set) var maxObservedReach = 0

    private var entries: UnsafePointer<PhasedChunkTable.Entry>?
    private var actingRows: UnsafePointer<UInt64>?
    private var tick: UInt64 = 0
    private var randomState: UInt64 = 0
    private var activeChunks: ChunkRegion?
    private var exchangesWithAmbient = true
    private var auditsReach = false
    private var phase = 0
    private var collectsContacts = false
    private var characterBucket: ContactBucket?
    /// The tick-start cadence, read only during a phase and dropped after it.
    private var fireCadence: [ContactBucket: UInt64] = [:]

    /// Entry indices of the 3 x 3 chunks around the current unit's chunk.
    private let neighbourhood = UnsafeMutablePointer<Int32>.allocate(capacity: 9)
    private var unitChunkX = 0
    private var unitChunkY = 0
    /// The ambient temperature of the current unit's tile, which holds every
    /// cell the unit processes.
    private var unitAmbient: Int16 = 0
    private var unitOrdinal = 0
    private var explosionSequence = 0
    private var contactIndex = 0
    private var lastBurningBucket: ContactBucket?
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

    /// The transfers of the action being applied, with each source's cell as it
    /// was before any write. Empty between actions; keeps its capacity.
    private var transferStates: [(source: CellPosition, destination: CellPosition, material: Material,
                                  thermal: ThermalCellState, motion: MaterialMotionState)] = []

    init() {
        accumulators = UnsafeMutablePointer<Accumulator>.allocate(capacity: 1)
        accumulators.initialize(to: Accumulator())
        accumulatorCapacity = 1
        flowSums = UnsafeMutablePointer<FlowSum>.allocate(capacity: 1)
        flowSums.initialize(to: FlowSum())
        flowCapacity = 1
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
        flowSums.deinitialize(count: flowCapacity)
        flowSums.deallocate()
        neighbourhood.deinitialize(count: 9)
        neighbourhood.deallocate()
    }

    /// Grows the accumulators and flow sums to cover `entryCount` entries. Serial, before a phase.
    func prepare(entryCount: Int) {
        if entryCount > accumulatorCapacity {
            let capacity = max(entryCount, accumulatorCapacity * 2)
            let grown = UnsafeMutablePointer<Accumulator>.allocate(capacity: capacity)
            grown.moveInitialize(from: accumulators, count: accumulatorCapacity)
            (grown + accumulatorCapacity).initialize(repeating: Accumulator(), count: capacity - accumulatorCapacity)
            accumulators.deallocate()
            accumulators = grown
            accumulatorCapacity = capacity
        }
        if entryCount > flowCapacity {
            let capacity = max(entryCount, flowCapacity * 2)
            let grown = UnsafeMutablePointer<FlowSum>.allocate(capacity: capacity)
            grown.moveInitialize(from: flowSums, count: flowCapacity)
            (grown + flowCapacity).initialize(repeating: FlowSum(), count: capacity - flowCapacity)
            flowSums.deallocate()
            flowSums = grown
            flowCapacity = capacity
        }
    }

    /// Clears this phase's accumulators, flow sums, explosions, contacts, splash
    /// buffers and counters. Serial, after the merge.
    func reset() {
        for entry in touchedEntries {
            accumulators[entry] = Accumulator()
        }
        touchedEntries.removeAll(keepingCapacity: true)
        for entry in flowTouchedEntries {
            flowSums[entry] = FlowSum()
        }
        flowTouchedEntries.removeAll(keepingCapacity: true)
        explosions.removeAll(keepingCapacity: true)
        contacts.removeAll(keepingCapacity: true)
        phaseChangeCounts = PhaseChangeCounts()
        splashCandidates.removeAll(keepingCapacity: true)
        inPlaceStops.removeAll(keepingCapacity: true)
        processedUnitCount = 0
    }

    /// Clears the reach audit before a tick.
    func resetReachAudit() {
        maxObservedReach = 0
    }

    /// Claims and processes units until the cursor passes the last one.
    func runPhase(_ context: PhaseContext, cursor: UnitCursor) {
        entries = context.entries
        actingRows = context.actingRows
        tick = context.tick
        randomState = context.randomState
        activeChunks = context.activeChunks
        exchangesWithAmbient = context.exchangesWithAmbient
        auditsReach = context.auditsReach
        phase = context.phase
        collectsContacts = context.collectsContacts
        characterBucket = context.characterBucket
        fireCadence = context.fireCadence
        if collectsContacts && contacts.capacity < MaterialContact.eventCap {
            contacts.reserveCapacity(MaterialContact.eventCap)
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
        // Drops this worker's reference so the drain's cadence write does not copy.
        fireCadence = [:]
    }

    // MARK: - Unit and cell processing

    private func process(_ unit: PhasedChunkTable.Unit, neighbourhood source: UnsafePointer<Int32>) {
        neighbourhood.update(from: source, count: 9)
        unitChunkX = unit.chunk.x
        unitChunkY = unit.chunk.y
        unitOrdinal = unit.ordinal
        explosionSequence = 0
        contactIndex = 0
        lastBurningBucket = nil
        let entry = entries.unsafelyUnwrapped[unit.sourceEntry]
        unitAmbient = entry.tileAmbients[unit.minX / PhasedChunkTable.tileSize, unit.minY / PhasedChunkTable.tileSize]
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

    /// One cell's turn: the per-cell resolution with phased draws, a capped
    /// climb and the worker's own write helpers.
    private func processCell(_ entry: PhasedChunkTable.Entry, localX: Int, localY: Int) {
        let index = localY * SimulationGrid.chunkSize + localX
        let cellMaterial = entry.cells[index]
        guard cellMaterial != .empty else { return }
        guard entry.movedStamp.unsafelyUnwrapped[index] != tick else { return }
        guard MaterialBehavior.acts(for: cellMaterial) else { return }
        let position = CellPosition(
            x: unitChunkX * SimulationGrid.chunkSize + localX,
            y: unitChunkY * SimulationGrid.chunkSize + localY
        )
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
                thermal: thermalAt,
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
                ambient: unitAmbient,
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

        // Before any write applies: a vertical move clears the source's motion.
        if collectsContacts, SplashDetection.isFaller(cellMaterial) {
            detectSplash(of: cellMaterial, at: position, action: action)
        }

        if let verticalMove = action.verticalMove {
            applyVerticalMove(verticalMove)
            if verticalMove.material.isLiquid {
                recordFlow(from: verticalMove.source, to: verticalMove.destination)
            }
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
            && action.restingThermalWrite == nil && action.ambientThermalWrite == nil
            && action.motionWrites.isEmpty && action.explosions.isEmpty {
            return
        }

        // Classify before any write applies, so `materialAt` reads pre-write materials.
        if collectsContacts, MaterialContact.isActor(cellMaterial) {
            offerContact(of: cellMaterial, at: position, writes: action.writes,
                         sourceThermal: entry.thermalStates[index])
        }
        apply(action)
        if let phaseChange = action.phaseChange {
            phaseChangeCounts.record(phaseChange)
        }
    }

    /// Contact detection for one acting cell, offering into this worker's buffer
    /// with the key (phase, unit ordinal, index within the unit).
    private func offerContact(of cellMaterial: Material, at position: CellPosition,
                              writes: [(CellPosition, Material)], sourceThermal: ThermalCellState) {
        let sourceIsBurning = MaterialContact.canBurn(cellMaterial) && sourceThermal.isBurning
        switch MaterialContact.classify(actor: cellMaterial, source: position,
                                        sourceIsBurning: sourceIsBurning,
                                        writes: writes, materialAt: materialAt) {
        case .none:
            break
        case .reaction(let other, let at, let intensity):
            MaterialContact.offer(ContactCandidate(reaction: cellMaterial, other: other, position: at,
                                                   intensity: intensity, characterBucket: characterBucket,
                                                   key: nextContactKey()),
                                  into: &contacts)
        case .burning:
            let bucket = ContactBucket(containing: position)
            if bucket != lastBurningBucket {
                lastBurningBucket = bucket
                if MaterialContact.isFireDue(lastPlayed: fireCadence[bucket], nextTick: tick) {
                    MaterialContact.offer(ContactCandidate(burning: cellMaterial, position: position,
                                                           characterBucket: characterBucket,
                                                           key: nextContactKey()),
                                          into: &contacts)
                }
            }
        }
    }

    /// Splash detection for one falling cell: records where it stopped in place
    /// and, when it hit a resting liquid fast enough, the splash to check after
    /// the pass.
    private func detectSplash(of cellMaterial: Material, at position: CellPosition, action: MaterialAction) {
        let previousMotion = motion(x: position.x, y: position.y)
        guard let stop = SplashDetection.fallStop(of: action, material: cellMaterial, source: position,
                                                  previousMotion: previousMotion) else { return }
        if stop.isInPlace { inPlaceStops.append(stop.position) }
        let speedQ8 = -previousMotion.velocityYQ8
        guard let liquid = SplashDetection.liquidHit(
            by: stop, speedQ8: speedQ8,
            blocker: verticalMaterialAt(stop.liquidCell.y - position.y),
            blockerMotion: motion(x: stop.liquidCell.x, y: stop.liquidCell.y),
            blockerMoved: isMoved(stop.liquidCell)
        ) else { return }
        let contact = ContactCandidate(splash: cellMaterial, liquid: liquid, position: stop.position,
                                       intensity: SplashDetection.intensity(speedQ8: speedQ8),
                                       characterBucket: characterBucket, key: nextContactKey())
        splashCandidates.append(SplashCandidate(contact: contact, liquidCell: stop.liquidCell))
    }

    private func nextContactKey() -> ContactKey {
        defer { contactIndex += 1 }
        return ContactKey(phase: phase, unitOrdinal: unitOrdinal, index: contactIndex)
    }

    /// Applies a resolved action: material writes, thermal writes, the resting
    /// cell's thermal write, its cooling to the surroundings, transferred
    /// motion, motion writes, moved cells, explosions.
    private func apply(_ action: MaterialAction) {
        for (source, destination) in action.thermalTransfers {
            precondition(!transferStates.contains { $0.destination == destination },
                         "An action transfers two cells to one destination")
            transferStates.append((source: source,
                                   destination: destination,
                                   material: material(x: source.x, y: source.y),
                                   thermal: thermal(x: source.x, y: source.y),
                                   motion: motion(x: source.x, y: source.y)))
        }
        for (writePosition, writeMaterial) in action.writes {
            let state = transferStates.first { $0.destination == writePosition }?.thermal
                ?? thermal(x: writePosition.x, y: writePosition.y)
            set(writeMaterial, x: writePosition.x, y: writePosition.y, thermal: state)
        }
        for (writePosition, state) in action.thermalWrites {
            set(material(x: writePosition.x, y: writePosition.y), x: writePosition.x, y: writePosition.y,
                thermal: state)
        }
        if let (restingPosition, state) = action.restingThermalWrite {
            set(material(x: restingPosition.x, y: restingPosition.y), x: restingPosition.x, y: restingPosition.y,
                thermal: state)
        }
        if exchangesWithAmbient, let (coolingPosition, state) = action.ambientThermalWrite {
            set(material(x: coolingPosition.x, y: coolingPosition.y), x: coolingPosition.x, y: coolingPosition.y,
                thermal: state)
        }
        // Motion follows its material only; a reaction that transformed the
        // destination must not inherit motion valid for the old material.
        // The same test decides whether a liquid moved and feeds the flow field.
        for transfer in transferStates
        where material(x: transfer.destination.x, y: transfer.destination.y) == transfer.material {
            setMotionState(transfer.motion, x: transfer.destination.x, y: transfer.destination.y)
            if transfer.material.isLiquid && transfer.source != transfer.destination {
                recordFlow(from: transfer.source, to: transfer.destination)
            }
        }
        transferStates.removeAll(keepingCapacity: true)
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

    /// Credits one liquid move to its destination's entry in `flowSums`. The
    /// destination was just written, so its entry exists; the lookup reads the
    /// neighbourhood directly so that recording is not a cell access for the
    /// reach audit.
    private func recordFlow(from source: CellPosition, to destination: CellPosition) {
        let neighbourX = (destination.x >> Self.chunkShift) - unitChunkX + 1
        let neighbourY = (destination.y >> Self.chunkShift) - unitChunkY + 1
        let entry = Int(neighbourhood[neighbourY * 3 + neighbourX])
        let sum = flowSums + entry
        if sum.pointee.count == 0 {
            flowTouchedEntries.append(entry)
        }
        sum.pointee.add(FlowSum(dx: destination.x - source.x, dy: destination.y - source.y, count: 1))
    }

    private func accumulateWakeRect(_ accumulator: UnsafeMutablePointer<Accumulator>, x: Int, y: Int) {
        let localX = x & Self.localMask
        let localY = y & Self.localMask
        accumulator.pointee.minX = min(accumulator.pointee.minX, max(localX - 1, 0))
        accumulator.pointee.maxX = max(accumulator.pointee.maxX, min(localX + 1, Self.localMask))
        accumulator.pointee.minY = min(accumulator.pointee.minY, max(localY - 1, 0))
        accumulator.pointee.maxY = max(accumulator.pointee.maxY, min(localY + 1, Self.localMask))
    }

    // MARK: - Writes (metadata deferred to the merge)

    private func storedCell(of entry: PhasedChunkTable.Entry, at index: Int) -> Simulation.StoredCell {
        Simulation.StoredCell(material: entry.cells[index],
                              thermal: entry.thermalStates[index],
                              velocityYQ8: entry.velocityYQ8[index],
                              travelRemainderQ8: entry.travelRemainderQ8[index])
    }

    /// The thermal state every phased write stores for `material`: nil is the
    /// state a fresh cell starts with at `ambient`, the temperature of the tile
    /// it is written to; a value is stored exactly, `.zero` included. An empty
    /// cell carries none.
    @inline(__always)
    static func storedThermalState(_ thermal: ThermalCellState?, of material: Material,
                                   ambient: Int16) -> ThermalCellState {
        guard material != .empty else { return .zero }
        return thermal ?? ThermalPropertyTable.rows[Int(material.rawValue)].startState(ambient: ambient)
    }

    /// Writes one cell, its thermal state as `storedThermalState` says.
    private func set(_ material: Material, x: Int, y: Int, thermal: ThermalCellState? = nil) {
        let entryIndex = writableEntryIndex(x: x, y: y)
        let entry = entries.unsafelyUnwrapped[entryIndex]
        let index = localIndex(x: x, y: y)
        let previous = storedCell(of: entry, at: index)
        let previousMaterial = previous.material
        // Indestructible guard: no-op if trying to overwrite an indestructible material.
        if previousMaterial.isIndestructible {
            return
        }
        // A provisional chunk stands for a missing one: emptying an empty cell
        // there is a no-op, as `Simulation.set` is for a missing chunk.
        if entry.access == .provisional && previousMaterial == .empty && material == .empty {
            return
        }
        let accumulator = touch(entryIndex)
        let storedThermal = Self.storedThermalState(thermal, of: material, ambient: entry.tileAmbients[cellIndex: index])
        entry.writableThermalStates.unsafelyUnwrapped[index] = storedThermal
        if material != .empty {
            accumulator.pointee.warmTileRows.note(storedThermal, atIndex: index, ambients: entry.tileAmbients)
        }
        entry.writableVelocityYQ8.unsafelyUnwrapped[index] = 0
        entry.writableTravelRemainderQ8.unsafelyUnwrapped[index] = 0
        accumulateWakeRect(accumulator, x: x, y: y)
        // Thermal-only write: no material change, but thermal changes wake the chunk.
        guard previousMaterial != material else {
            if storedCell(of: entry, at: index) != previous {
                accumulator.pointee.anyCellChanged = true
            }
            return
        }
        entry.writableCells.unsafelyUnwrapped[index] = material
        accumulator.pointee.anyCellChanged = true
        if previousMaterial == .empty {
            accumulator.pointee.occupiedDelta += 1
        } else if material == .empty {
            accumulator.pointee.occupiedDelta -= 1
        }
        if MaterialBehavior.acts(for: previousMaterial) != MaterialBehavior.acts(for: material) {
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
        accumulator.pointee.anyCellChanged = true
        accumulateWakeRect(accumulator, x: x, y: y)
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
        let previousSource = storedCell(of: entry, at: sourceIndex)
        let previousDestination = storedCell(of: entry, at: destinationIndex)
        let thermal = Self.storedThermalState(move.thermalState, of: move.material,
                                              ambient: entry.tileAmbients[cellIndex: destinationIndex])
        entry.writableCells.unsafelyUnwrapped[sourceIndex] = .empty
        entry.writableCells.unsafelyUnwrapped[destinationIndex] = move.material
        entry.writableThermalStates.unsafelyUnwrapped[sourceIndex] = .zero
        entry.writableThermalStates.unsafelyUnwrapped[destinationIndex] = thermal
        accumulator.pointee.warmTileRows.note(thermal, atIndex: destinationIndex, ambients: entry.tileAmbients)
        entry.writableVelocityYQ8.unsafelyUnwrapped[sourceIndex] = 0
        entry.writableVelocityYQ8.unsafelyUnwrapped[destinationIndex] = move.motion.velocityYQ8
        entry.writableTravelRemainderQ8.unsafelyUnwrapped[sourceIndex] = 0
        entry.writableTravelRemainderQ8.unsafelyUnwrapped[destinationIndex] = move.motion.travelRemainderQ8
        accumulator.pointee.touchedRows |= UInt64(1) << UInt64(move.source.y & Self.localMask)
        accumulator.pointee.touchedRows |= UInt64(1) << UInt64(move.destination.y & Self.localMask)
        if storedCell(of: entry, at: sourceIndex) != previousSource
            || storedCell(of: entry, at: destinationIndex) != previousDestination {
            accumulator.pointee.anyCellChanged = true
        }
        accumulateWakeRect(accumulator, x: move.source.x, y: move.source.y)
        accumulateWakeRect(accumulator, x: move.destination.x, y: move.destination.y)
    }
}
