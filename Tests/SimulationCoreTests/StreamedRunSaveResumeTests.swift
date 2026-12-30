import WorldTestSupport
import XCTest
import GamePresentation
@testable import SimulationCore

/// Resuming a streamed run from its save ("NRSW"): a run saved mid-walk,
/// decoded and advanced matches the run that was never saved, and a store at
/// the shipped bound encodes within the byte bound.
final class StreamedRunSaveResumeTests: XCTestCase {
    /// The `StreamedRunTests` seed.
    private static let seed: UInt64 = StreamedRunTests.seed
    /// Ticks both runs advance after the save point: the queued paint, the
    /// brush work and chunk(R)'s install from the store land in the first
    /// ticks.
    private static let resumeTicks = 600
    /// Most ticks each leg of the route may take.
    private static let legTickLimit = 2_000
    private static let strokeRadius = 2
    private static let strokeLength = 8
    private static let blastRadius = 4

    private let codec = StreamedRunCodec()

    /// The camera residency of a run, remembering the last input it gave.
    private struct CameraDriver {
        private var camera = StreamedRunCamera()
        private(set) var last: StreamedRun.Residency?

        mutating func residency(focus: CellPosition) -> StreamedRun.Residency {
            let residency = camera.residency(focus: focus)
            last = residency
            return residency
        }
    }

    /// A cell painted in a chunk left of the start.
    private struct Mark {
        let chunk: ChunkPosition
        let cell: CellPosition
        let material: Material
    }

    /// A run at the save point and the cells of the edits to queue there.
    private struct SavePoint {
        var run: StreamedRun
        var driver: CameraDriver
        var left: GalleryController
        let pChunk: ChunkPosition
        /// The nearest mark whose chunk is stored: chunk(R).
        let r: Mark
        /// An unflagged resident chunk differing from its generated content.
        let changed: ChunkPosition
        /// The rock cell to paint, the stroke's centre line and the blast's
        /// centre, on disjoint cells.
        let q: CellPosition
        let stroke: [CellPosition]
        let blastCenter: CellPosition
    }

    /// Why a band's gallery cannot carry the script to its save point.
    private struct UnwalkableGallery: Error {
        let reason: String
    }

    /// The S7 script: paint P under the gallery ceiling and one cell in each
    /// of the chunks left of the focus, walk right until P is evicted, walk
    /// left until P comes back from the store, then keep walking left, flying
    /// up every other second, until the save point holds every kind of saved
    /// state at once. At the save point a paint, a brush stroke and a painted
    /// blast are queued. The run decoded on four workers with a fresh camera
    /// and the uninterrupted run on one worker then advance with the same
    /// inputs and end equal.
    ///
    /// The script plays in the first band whose gallery carries it to the
    /// save point: in some worlds a gallery start hangs over a shaft or has no
    /// ceiling, or a ledge stops the walk.
    ///
    /// Chunk(R) is the nearest of the marked chunks that is still stored at
    /// the save point, so the walk left brings it back from the store soon
    /// after resume. Which one that is depends on the world: a gallery that
    /// descends to the right makes the way back slower, and the chunks of a
    /// column come back one after another.
    func testResumeMatchesUninterruptedRun() throws {
        try skipUnlessSlowTier()
        var reached: SavePoint?
        var reasons: [String] = []
        for band in 0..<StreamedWorldGenerator.bandCount where reached == nil {
            do {
                reached = try savePoint(band: band)
            } catch let gallery as UnwalkableGallery {
                reasons.append("band \(band): \(gallery.reason)")
            }
        }
        if !reasons.isEmpty { print("STREAMED-SAVE-RESUME seed=\(Self.seed) \(reasons.joined(separator: "; "))") }
        let point = try XCTUnwrap(reached, "a gallery reaches the save point; \(reasons.joined(separator: "; "))")
        var run = point.run
        var driver = point.driver
        var left = point.left
        let (pChunk, r, changed) = (point.pChunk, point.r, point.changed)
        let (q, stroke, blastCenter) = (point.q, point.stroke, point.blastCenter)

        // The edits queued at the save point, on disjoint cells.
        let qChunk = ChunkPosition(cell: q)
        XCTAssertTrue(try run.paint(.sand, at: q))
        try run.enqueuePaintStroke(from: stroke.first!, to: stroke.last!, radius: Self.strokeRadius,
                                   material: .solid)
        XCTAssertTrue(try run.enqueuePaintedBlast(center: blastCenter, radius: Self.blastRadius))

        // Every condition at the save point, asserted together.
        XCTAssertNotNil(run.world.store.chunk(at: r.chunk), "a stored chunk: chunk(R)")
        XCTAssertTrue(run.residentChunks.contains(pChunk) && run.world.isExternallyModified(pChunk),
                      "a flagged resident chunk: chunk(P)")
        XCTAssertTrue(run.residentChunks.contains(changed) && !run.world.isExternallyModified(changed),
                      "an unflagged resident chunk differing from generation")
        XCTAssertTrue(priorityInstallsPending(run, driver.last), "priority installs are pending")
        XCTAssertFalse(run.character.grounded)
        XCTAssertTrue(run.character.jumpBuffer.isEmpty, "no buffered jump press")
        XCTAssertEqual(run.character.liquidRemainderXQ8, 0, "no horizontal liquid carry")
        XCTAssertEqual(run.character.liquidRemainderYQ8, 0, "no vertical liquid carry")
        XCTAssertLessThan(run.character.levitationEnergy, FixtureCharacter.maxLevitationEnergy)
        XCTAssertEqual(run.world.simulation.pendingCommands.count, 1, "a queued paint")
        XCTAssertTrue(run.world.simulation.hasPendingBrushWork, "a queued stroke and blast")
        let simulated = StreamedWorld.chunkWindow(around: run.focus, radius: StreamedWorld.simulatedRadius)
        XCTAssertTrue(simulated.positions.allSatisfy { run.residentChunks.contains($0) },
                      "the simulated window is resident while priority installs are pending")
        XCTAssertEqual(run.vitals.outcome, .playing, "the run is alive at the save point")

        let uninterruptedWand = WandController.streamedRunStart(seed: run.seed)
        let bytes = try codec.encode(run, wands: uninterruptedWand)
        var uninterrupted = run
        let decoded = try codec.decode(bytes, workers: 4)
        var restored = decoded.run
        let restoredWand = decoded.wand
        restored.testDisableCreatures()
        XCTAssertEqual(uninterrupted.workerCount, 1)
        XCTAssertEqual(restored.workerCount, 4)
        XCTAssertEqual(try codec.encode(restored, wands: restoredWand), bytes,
                       "the decoded run and wand encode to the saved bytes")
        XCTAssertEqual(restored.snapshot.digest, uninterrupted.snapshot.digest)
        XCTAssertEqual(restored.vitals, uninterrupted.vitals)
        XCTAssertEqual(restored.world.simulation.pendingCommands, uninterrupted.world.simulation.pendingCommands)

        var restoredDriver = CameraDriver()
        var rReinstalled = false
        for tick in 1...Self.resumeTicks {
            let input = left.input(for: uninterrupted.character)
            let expected = try uninterrupted.advance(horizontal: input.horizontal, jump: input.jump,
                                                     heldJump: input.heldJump) { driver.residency(focus: $0) }
            let report = try restored.advance(horizontal: input.horizontal, jump: input.jump,
                                              heldJump: input.heldJump) { restoredDriver.residency(focus: $0) }
            XCTAssertEqual(report.installed, expected.installed, "tick \(tick)")
            XCTAssertEqual(report.installedFromStore, expected.installedFromStore, "tick \(tick)")
            XCTAssertEqual(report.evicted, expected.evicted, "tick \(tick)")
            XCTAssertEqual(report.stored, expected.stored, "tick \(tick)")
            XCTAssertEqual(restored.snapshot.digest, uninterrupted.snapshot.digest, "tick \(tick)")
            XCTAssertEqual(restored.vitals, uninterrupted.vitals, "tick \(tick)")
            XCTAssertEqual(restored.stateDigest, uninterrupted.stateDigest, "tick \(tick)")
            if tick == 1 {
                XCTAssertTrue(restored.world.simulation.pendingCommands.isEmpty)
                XCTAssertFalse(restored.world.simulation.hasPendingBrushWork)
                XCTAssertEqual(try restored.snapshot.material(at: q), .sand, "the queued paint applies after resume")
                XCTAssertTrue(restored.world.isExternallyModified(qChunk))
                for cell in stroke {
                    XCTAssertEqual(try restored.snapshot.material(at: cell), .solid, "the stroke applies at \(cell)")
                }
                XCTAssertNotEqual(try restored.snapshot.material(at: blastCenter), .solid,
                                  "the painted blast applies after resume")
            }
            if report.installedFromStore.contains(r.chunk) {
                rReinstalled = true
                XCTAssertEqual(try restored.snapshot.material(at: r.cell), r.material)
            }
        }
        XCTAssertTrue(rReinstalled, "chunk(R) reinstalls from the store after resume")

        XCTAssertEqual(restored.snapshot.digest, uninterrupted.snapshot.digest,
                       String(format: "digest 0x%016llx vs 0x%016llx",
                              restored.snapshot.digest, uninterrupted.snapshot.digest))
        XCTAssertEqual(restored.character, uninterrupted.character)
        XCTAssertEqual(restored.world.focus, uninterrupted.world.focus)
        XCTAssertEqual(restored.residentChunks, uninterrupted.residentChunks)
        XCTAssertEqual(restored.world.store, uninterrupted.world.store)
        XCTAssertEqual(try codec.encode(restored, wands: restoredWand),
                       try codec.encode(uninterrupted, wands: uninterruptedWand))
    }

    /// 2,048 stored chunks of far generated content with one painted cell
    /// each: the store payload stays within `maximumPayloadBytes` and the
    /// run round-trips. Prints the measured size and Release timings.
    func testStoreAtShippedBoundEncodesWithinByteBound() throws {
        XCTAssertEqual(StreamedRunCodec.maximumEncodedByteCount, 278_729_693)
        var camera = StreamedRunCamera()
        let fresh = try StreamedRun(seed: Self.seed) { camera.residency(focus: $0) }
        let generator = fresh.world.generator
        let columns = StreamedWorld.worldChunks.x.count
        let stored: [ChunkSnapshot] = (0..<ModifiedChunkStore.shippedBound).map { index in
            let position = ChunkPosition(x: index % columns, y: StreamedWorld.worldChunks.y.lowerBound + index / columns)
            let generated = generator.simulationChunkContent(at: position)
            var cells = generated.cells
            cells[0] = cells[0] == .sand ? .water : .sand
            return ChunkSnapshot(position: position, cells: cells, thermalStates: generated.thermalStates,
                                 velocityYQ8: generated.velocityYQ8, travelRemainderQ8: generated.travelRemainderQ8)
        }
        let store = ModifiedChunkStore(bound: ModifiedChunkStore.shippedBound, ordered: stored, revertedCount: 0)
        XCTAssertEqual(store.count, ModifiedChunkStore.shippedBound)
        XCTAssertLessThanOrEqual(store.storedPayloadBytes, ModifiedChunkStore.maximumPayloadBytes)
        XCTAssertTrue(Set(store.order).isDisjoint(with: fresh.residentChunks), "every stored chunk is far")

        let simulation = fresh.world.simulation
        let resident = fresh.residentChunks.sorted { ($0.y, $0.x) < ($1.y, $1.x) }
            .map { (position: $0, externallyModified: false, content: simulation.residentChunkContent(at: $0)) }
        let world = try StreamedWorld(restoringSeed: fresh.seed, workers: 1, tick: fresh.currentTick,
                                      randomState: simulation.currentRandomState, resident: resident,
                                      commands: [], store: store, focus: fresh.focus)
        let run = try StreamedRun(restoring: fresh.start, world: world, character: fresh.character,
                                  vitals: PlayerVitals(), usedSanctuaries: 0, gold: StreamedGold())

        let clock = ContinuousClock()
        var bytes: [UInt8] = []
        let wand = WandController.streamedRunStart(seed: run.seed)
        let encodeDuration = try clock.measure { bytes = try codec.encode(run, wands: wand) }
        var decoded: StreamedRun?
        let decodeDuration = try clock.measure { decoded = try codec.decode(bytes).run }
        let restored = try XCTUnwrap(decoded)
        XCTAssertEqual(restored.world.store, store)
        XCTAssertEqual(restored.snapshot.digest, run.snapshot.digest)
        XCTAssertEqual(try codec.encode(restored, wands: .streamedRunStart(seed: restored.seed)), bytes)
        XCTAssertLessThanOrEqual(bytes.count, StreamedRunCodec.maximumEncodedByteCount)

        func milliseconds(_ duration: Duration) -> Int {
            Int(duration.components.seconds) * 1_000 + Int(duration.components.attoseconds / 1_000_000_000_000_000)
        }
        print("STREAMED-SAVE-BOUND chunks=\(store.count) payloadBytes=\(store.storedPayloadBytes) "
              + "encodedBytes=\(bytes.count) encodeMs=\(milliseconds(encodeDuration)) "
              + "decodeMs=\(milliseconds(decodeDuration))")
    }

    /// A run healed in room 1 and hurt again is saved and resumed: the used
    /// room's bit and the health come back, and ten ticks in the same room
    /// do not heal again and leave it equal to the run that was never saved.
    func testUsedSanctuaryBitSurvivesSaveAndResume() throws {
        let room = StreamedWorldGenerator(seed: Self.seed).sanctuaries[0]
        var camera = StreamedRunCamera()
        var run = try StreamedRun(seed: Self.seed, start: .corridor(depth: room.crossingDepth)) {
            camera.residency(focus: $0)
        }
        run.testDisableCreatures()
        run.testSetHealth(40)
        try run.advance(horizontal: 0, jump: false) { camera.residency(focus: $0) }
        XCTAssertEqual(run.vitals.health, PlayerVitals.baseMaxHealth)
        XCTAssertEqual(run.usedSanctuaries, 0b1)
        run.testDamage(60, cause: .fallDamage)

        let bytes = try codec.encode(run, wands: .streamedRunStart(seed: run.seed))
        var restored = try codec.decode(bytes).run
        restored.testDisableCreatures()
        XCTAssertEqual(try codec.encode(restored, wands: .streamedRunStart(seed: restored.seed)), bytes)
        XCTAssertEqual(restored.usedSanctuaries, 0b1)
        XCTAssertEqual(restored.vitals, run.vitals)
        var uninterrupted = run
        var restoredCamera = StreamedRunCamera()
        for tick in 1...10 {
            try uninterrupted.advance(horizontal: 0, jump: false) { camera.residency(focus: $0) }
            try restored.advance(horizontal: 0, jump: false) { restoredCamera.residency(focus: $0) }
            XCTAssertEqual(restored.stateDigest, uninterrupted.stateDigest, "tick \(tick)")
        }
        XCTAssertEqual(restored.sanctuaryIndex, 0)
        XCTAssertEqual(restored.vitals.health, 40)
        XCTAssertEqual(restored.usedSanctuaries, 0b1)
    }

    // MARK: Helpers

    /// Plays the script in `band`'s gallery up to its save point. Throws
    /// `UnwalkableGallery` where the gallery's shape stops it; what the store
    /// and the paints must do on the way is asserted.
    private func savePoint(band: Int) throws -> SavePoint {
        var driver = CameraDriver()
        var run = try StreamedRun(seed: Self.seed, start: .gallery(band: band), workers: 1) {
            driver.residency(focus: $0)
        }
        // A save drops creatures, so the exact resume runs without them.
        run.testDisableCreatures()
        var settleTicks = 0
        while !run.character.grounded, settleTicks < 60 {
            try run.advance(horizontal: 0, jump: false) { driver.residency(focus: $0) }
            settleTicks += 1
        }
        guard run.character.grounded else {
            throw UnwalkableGallery(reason: "the start \(run.spawn) is still falling at "
                                    + "\(run.character.position) after 60 ticks")
        }
        guard let p = try enclosedRock(in: run, above: run.character) else {
            throw UnwalkableGallery(reason: "no rock ceiling within 200 rows above \(run.character.position)")
        }
        let pChunk = ChunkPosition(cell: p)
        XCTAssertTrue(try run.paint(.sand, at: p))
        let focusChunk = ChunkPosition(cell: run.focus)
        let size = SimulationGrid.chunkSize
        // Nearest first, as far as the start's residency reaches: the way back
        // must still have a stored one when the other conditions meet.
        let marked = try (1...8).map { ChunkPosition(x: focusChunk.x - $0, y: focusChunk.y) }
            .filter { run.residentChunks.contains($0) }
            .map { chunk in
                let cell = CellPosition(x: chunk.x * size + size / 2, y: chunk.y * size + size / 2)
                return Mark(chunk: chunk, cell: cell,
                            material: try run.snapshot.material(at: cell) == .solid ? .empty : .solid)
            }
        for mark in marked { XCTAssertTrue(try run.paint(mark.material, at: mark.cell)) }
        try run.advance(horizontal: 0, jump: false) { driver.residency(focus: $0) }
        XCTAssertEqual(try run.snapshot.material(at: p), .sand)
        for mark in marked {
            XCTAssertEqual(try run.snapshot.material(at: mark.cell), mark.material, "\(mark.chunk)")
        }

        /// Fails the test when the step of `report` lost a painted chunk, so
        /// that only the gallery's shape can stop the script: such a chunk is
        /// resident and flagged or else stored, comes back only from the
        /// store, is resident in the visible range and gone past the keep gap.
        func checkPaintedChunks(after report: StreamedWorld.StepReport) throws {
            let visible = try XCTUnwrap(driver.last).visible
            for chunk in [pChunk] + marked.map(\.chunk) {
                let isResident = run.residentChunks.contains(chunk)
                let gap = StreamedWorld.chunkGap(chunk, to: visible)
                let place = "\(chunk) at tick \(run.currentTick)"
                XCTAssertTrue(isResident ? run.world.isExternallyModified(chunk)
                                         : run.world.store.chunk(at: chunk) != nil, "the paint is kept: \(place)")
                XCTAssertEqual(report.installed.contains(chunk), report.installedFromStore.contains(chunk),
                               "installed from the store: \(place)")
                if gap == 0 { XCTAssertTrue(isResident, "resident in the visible range: \(place)") }
                if gap > StreamedWorld.priorityKeepGap {
                    XCTAssertFalse(isResident, "evicted past the keep gap: \(place)")
                }
            }
        }

        /// Walks until `report` satisfies `isDone`, at most `legTickLimit` ticks.
        func walk(_ controller: inout GalleryController,
                  until isDone: (StreamedWorld.StepReport) -> Bool) throws -> Bool {
            for _ in 0..<Self.legTickLimit {
                let input = controller.input(for: run.character)
                let report = try run.advance(horizontal: input.horizontal, jump: input.jump,
                                             heldJump: input.heldJump) { driver.residency(focus: $0) }
                try checkPaintedChunks(after: report)
                if isDone(report) { return true }
            }
            return false
        }
        var right = GalleryController(direction: 1, band: band, generator: run.world.generator)
        guard try walk(&right, until: { $0.evicted.contains(pChunk) }) else {
            throw UnwalkableGallery(reason: "the walk right stops at \(run.character.position), chunk(P) resident")
        }
        XCTAssertNotNil(run.world.store.chunk(at: pChunk))
        for mark in marked {
            XCTAssertNotNil(run.world.store.chunk(at: mark.chunk), "\(mark.chunk) left the view before chunk(P)")
        }
        var left = GalleryController(direction: -1, band: band, generator: run.world.generator)
        guard try walk(&left, until: { $0.installedFromStore.contains(pChunk) }) else {
            throw UnwalkableGallery(reason: "the walk left stops at \(run.character.position), chunk(P) stored")
        }
        XCTAssertEqual(try run.snapshot.material(at: p), .sand, "chunk(P) comes back with its paint")

        // The save point: the first tick that holds a stored chunk, a flagged
        // resident chunk, an unflagged resident chunk differing from its
        // generated content, pending priority installs, an airborne character
        // that has spent levitation and holds no buffered jump press and no
        // liquid carry (a save keeps neither, so a restored run would
        // diverge), and room for the queued edits.
        for tick in 0..<Self.legTickLimit {
            let input = left.input(for: run.character)
            let isFlying = tick % 120 < 60
            let report = try run.advance(horizontal: input.horizontal,
                                         jump: input.jump || isFlying && run.character.grounded,
                                         heldJump: input.heldJump || isFlying) { driver.residency(focus: $0) }
            try checkPaintedChunks(after: report)
            guard let r = marked.first(where: { run.world.store.chunk(at: $0.chunk) != nil }),
                  run.residentChunks.contains(pChunk), run.world.isExternallyModified(pChunk),
                  priorityInstallsPending(run, driver.last),
                  !run.character.grounded, run.character.jumpBuffer.isEmpty,
                  run.character.liquidRemainderXQ8 == 0, run.character.liquidRemainderYQ8 == 0,
                  run.character.levitationEnergy < FixtureCharacter.maxLevitationEnergy,
                  let changed = unflaggedResidentChunkDifferingFromGeneration(in: run),
                  let q = try enclosedRock(in: run, above: run.character) else { continue }
            let body = run.character.bodyRect
            let region = try XCTUnwrap(run.world.simulatedRegion)
            guard let stroke = try emptyStroke(in: run, avoiding: [q], body: body, region: region),
                  let blastCenter = try solidBlastCenter(in: run, avoiding: [q] + stroke, body: body,
                                                         region: region) else { continue }
            return SavePoint(run: run, driver: driver, left: left, pChunk: pChunk, r: r, changed: changed,
                             q: q, stroke: stroke, blastCenter: blastCenter)
        }
        throw UnwalkableGallery(reason: "the walk left reaches \(run.character.position) without a save point")
    }

    /// Whether an in-world `.critical` or `.high` chunk of `residency` within
    /// `StreamedWorld.priorityLoadGap` of its visible range is not resident.
    private func priorityInstallsPending(_ run: StreamedRun, _ residency: StreamedRun.Residency?) -> Bool {
        guard let residency else { return false }
        return residency.priorities.contains { position, priority in
            (priority == .critical || priority == .high) && StreamedWorld.worldChunks.contains(position)
                && !run.residentChunks.contains(position)
                && StreamedWorld.chunkGap(position, to: residency.visible) <= StreamedWorld.priorityLoadGap
        }
    }

    /// The lowest rock cell in `character`'s centre column, within 200 rows
    /// above its head, whose eight neighbours are rock, so sand painted there
    /// cannot move.
    private func enclosedRock(in run: StreamedRun, above character: FixtureCharacter) throws -> CellPosition? {
        let column = character.position.x + FixtureCharacter.width / 2
        func isEnclosedRock(_ cell: CellPosition) throws -> Bool {
            for dy in -1...1 {
                for dx in -1...1 {
                    if try run.snapshot.material(at: CellPosition(x: cell.x + dx, y: cell.y + dy)) != .solid {
                        return false
                    }
                }
            }
            return true
        }
        let top = character.position.y + FixtureCharacter.height
        for y in top..<(top + 200) {
            let cell = CellPosition(x: column, y: y)
            if try isEnclosedRock(cell) { return cell }
        }
        return nil
    }

    /// Cells of a horizontal stroke centerline right of the character (the
    /// side the run walks away from) whose cells within the stroke radius
    /// are all empty, at least 20 cells from `cells` and the body.
    private func emptyStroke(in run: StreamedRun, avoiding cells: [CellPosition], body: SimulationCore.CellRect,
                             region: ChunkRegion) throws -> [CellPosition]? {
        let reach = Self.strokeRadius
        for dx in stride(from: 24, through: 160, by: 8) {
            for dy in [0, 8, 16, -8, 24, 32] {
                let line = (0...Self.strokeLength).map { CellPosition(x: body.maxX + dx + $0, y: body.minY + dy) }
                guard line.allSatisfy({ region.contains(ChunkPosition(cell: $0)) }),
                      line.allSatisfy({ cell in gap(cell, body) >= 20 && cells.allSatisfy { gap(cell, $0) >= 20 } })
                else { continue }
                var empty = true
                for cell in line {
                    for y in (cell.y - reach)...(cell.y + reach) {
                        for x in (cell.x - reach)...(cell.x + reach) {
                            if try run.snapshot.material(at: CellPosition(x: x, y: y)) != .empty {
                                empty = false
                            }
                        }
                    }
                }
                if empty { return line }
            }
        }
        return nil
    }

    /// A rock cell below the character whose blast radius plus two keeps
    /// clear of `cells`, the stroke radius around them and the body.
    private func solidBlastCenter(in run: StreamedRun, avoiding cells: [CellPosition], body: SimulationCore.CellRect,
                                  region: ChunkRegion) throws -> CellPosition? {
        let clearance = Self.blastRadius + 2
        for dx in [0, -16, 16, -32, 32] {
            for depth in 1...160 {
                let cell = CellPosition(x: body.minX + dx, y: body.minY - depth)
                guard region.contains(ChunkPosition(cell: cell)),
                      gap(cell, body) >= clearance,
                      cells.allSatisfy({ gap(cell, $0) >= clearance + Self.strokeRadius }),
                      try run.snapshot.material(at: cell) == .solid else { continue }
                return cell
            }
        }
        return nil
    }

    /// Chebyshev distance between `cell` and `rect` (0 inside it).
    private func gap(_ cell: CellPosition, _ rect: SimulationCore.CellRect) -> Int {
        max(max(rect.minX - cell.x, cell.x - rect.maxX, 0), max(rect.minY - cell.y, cell.y - rect.maxY, 0))
    }

    private func gap(_ cell: CellPosition, _ other: CellPosition) -> Int {
        max(abs(cell.x - other.x), abs(cell.y - other.y))
    }

    /// A resident chunk with no external write whose content differs from
    /// its generated content in some plane, by the encoder's comparison.
    private func unflaggedResidentChunkDifferingFromGeneration(in run: StreamedRun) -> ChunkPosition? {
        let world = run.world
        let ordered = run.residentChunks.sorted { ($0.y, $0.x) < ($1.y, $1.x) }
        return ordered.first { position in
            guard !world.isExternallyModified(position) else { return false }
            let content = StreamedResidency.normalized(world.simulation.residentChunkContent(at: position)
                ?? ChunkSnapshot(position: position,
                                 cells: [Material](repeating: .empty, count: SimulationGrid.cellCount)))
            return content != world.generator.simulationChunkContent(at: position)
        }
    }
}
