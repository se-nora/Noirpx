import XCTest
import GamePresentation
@testable import SimulationCore

/// Mutation tests of the streamed run save ("NRSW"): every input is rejected
/// with `StreamedRunSaveError` or accepted and able to advance.
///
/// The sweep is a pure function of `StreamedRunMutationPlan.masterSeed` and the
/// case index. It runs on 4 lanes, and the journal whose path it prints keeps
/// each lane's running case and the one before it. After a trap, replay each
/// lane's running case with `NOIRPX_STREAMED_MUTATION_CASE=<index>`.
final class StreamedRunDecodeMutationTests: XCTestCase {
    private typealias Resident = (position: ChunkPosition, externallyModified: Bool, content: ChunkSnapshot?)

    private static let side = SimulationGrid.chunkSize
    /// The bottom-left cell of the settled run's focus chunk.
    private static let origin = CellPosition(x: StreamedSaveReferences.focusChunk.x * SimulationGrid.chunkSize,
                                             y: StreamedSaveReferences.focusChunk.y * SimulationGrid.chunkSize)
    private static let beside = ChunkPosition(x: StreamedSaveReferences.focusChunk.x + 1,
                                              y: StreamedSaveReferences.focusChunk.y)
    /// XCTest runs the tests of one process one at a time.
    private nonisolated(unsafe) static var cachedReferences: [StreamedSaveReference] = []

    private static func references() throws -> [StreamedSaveReference] {
        if cachedReferences.isEmpty {
            cachedReferences = try StreamedSaveReferences.all()
        }
        return cachedReferences
    }

    // MARK: - Walker, references, plan

    func testWalkerTilesEverySectionAndMatchesReferenceValues() throws {
        for reference in try Self.references() {
            let run = reference.run
            let simulation = run.world.simulation
            func value(_ section: StreamedRunSaveSection, _ name: String) throws -> Int {
                let field = try XCTUnwrap(reference.field(section, name), "\(reference.name) \(section) \(name)")
                return Int(truncatingIfNeeded: StreamedSaveFieldWalker.value(of: reference.bytes, at: field.offset,
                                                                             width: field.width))
            }
            XCTAssertEqual(try value(.run, "tick"), Int(run.currentTick), reference.name)
            XCTAssertEqual(try value(.commands, "count"), simulation.pendingCommands.count, reference.name)
            XCTAssertEqual(try value(.resident, "count"), run.residentChunks.count, reference.name)
            XCTAssertEqual(try value(.store, "revertedCount"), run.world.store.revertedCount, reference.name)
            XCTAssertEqual(try value(.store, "count"), run.world.store.count, reference.name)
            XCTAssertEqual(try value(.store, "bound"), run.world.store.bound, reference.name)
            XCTAssertEqual(try value(.flows, "count"), simulation.chunkFlows.count, reference.name)
            XCTAssertEqual(try value(.debris, "nextDebrisId"), Int(simulation.debrisState.nextId), reference.name)
            XCTAssertEqual(try value(.debris, "count"), simulation.debrisState.particles.count, reference.name)
            XCTAssertEqual(try value(.debris, "throwCount"), simulation.debrisState.queuedThrows.count,
                           reference.name)
            XCTAssertEqual(try value(.gold, "total"), run.gold.total, reference.name)
            XCTAssertEqual(try value(.gold, "nextPickupId"), Int(run.gold.nextPickupId), reference.name)
            XCTAssertEqual(try value(.gold, "count"), run.gold.pickups.count, reference.name)
            XCTAssertEqual(try value(.killed, "count"), run.creaturePopulation.killed.count, reference.name)
            let wand = WandController.streamedRunStart(seed: StreamedSaveReferences.seed).wand
            XCTAssertEqual(try value(.wand, "capacity"), wand.capacity, reference.name)
            XCTAssertEqual(try value(.wand, "slotCount"), wand.slots.count, reference.name)
        }
        let live = try Self.references()[0]
        let strokes = try XCTUnwrap(live.field(.brush, "count"))
        XCTAssertEqual(StreamedSaveFieldWalker.value(of: live.bytes, at: strokes.offset, width: strokes.width), 2)
        let stored = try Self.references()[1]
        for name in ["content.thermalCount", "content.motionCount"] {
            let field = try XCTUnwrap(stored.field(.store, name))
            XCTAssertEqual(StreamedSaveFieldWalker.value(of: stored.bytes, at: field.offset, width: field.width), 6,
                           name)
        }
    }

    func testEmptyAndHeaderOnlySavesAreRejected() throws {
        let live = try Self.references()[0]
        for length in [0, live.range(of: .header).upperBound] {
            XCTAssertThrowsError(try StreamedRunCodec().decode(Array(live.bytes.prefix(length)))) {
                XCTAssertTrue($0 is StreamedRunSaveError, "\($0)")
            }
        }
    }

    func testReferencesFillEverySectionRoundTripAndAdvance() throws {
        let references = try Self.references()
        let filled: [(StreamedRunSaveSection, String)] = [
            (.commands, "command.x"), (.brush, "stroke.from.x"), (.brush, "blast.x"), (.resident, "chunk.x"),
            (.store, "chunk.x"), (.flows, "chunk.x"), (.debris, "particle.id"), (.debris, "throw.min.x"),
            (.gold, "pickup.id"), (.killed, "killed.x"),
        ]
        for (section, name) in filled {
            XCTAssertTrue(references.contains { $0.field(section, name) != nil }, "\(section) \(name)")
        }
        for reference in references {
            let decoded = try StreamedRunCodec().decode(reference.bytes)
            let encoded = try StreamedRunCodec().encode(decoded.run, wands: decoded.wand)
            XCTAssertTrue(encoded == reference.bytes, "\(reference.name) re-encodes byte-identically")
            let outcome = StreamedSaveCase.run(reference.bytes, advance: true,
                                               residentCount: reference.run.residentChunks.count)
            guard case .accepted(caughtUp: false, stoppedAtLastTick: false) = outcome else {
                XCTFail("\(reference.name): \(outcome)")
                continue
            }
        }
        for reference in references.dropFirst() {
            var decoded = try StreamedRunCodec().decode(reference.bytes)
            let focus = decoded.run.focus
            for coordinate in [focus.x, focus.y] {
                let inChunk = ((coordinate % Self.side) + Self.side) % Self.side
                XCTAssertTrue((25..<Self.side - 25).contains(inChunk), "focus \(focus) far from chunk edges")
            }
            var camera = StreamedRunCamera()
            try StreamedSaveCase.step(&decoded.run, wand: &decoded.wand, camera: &camera)
            XCTAssertEqual(decoded.run.focus, focus, reference.name)
            XCTAssertFalse(decoded.run.residentChunks.isDisjoint(with: StreamedSaveReferences.storedPositions),
                           "\(reference.name): a stored chunk becomes resident")
        }
    }

    func testPlanCoversEverySectionAndCountField() throws {
        let references = try Self.references()
        let plan = StreamedRunMutationPlan(references: references)
        XCTAssertGreaterThanOrEqual(plan.count, 1_000)

        let cases = (0..<plan.count).map(plan.mutation(at:))
        XCTAssertEqual(Set(cases.map(\.section)), Set(StreamedSaveFieldWalker.sections))
        var names: [String] = []
        for reference in references {
            for field in reference.fields where field.kind == .count || field.kind == .length {
                let name = "\(field.section).\(field.name)"
                if !names.contains(name) { names.append(name) }
            }
        }
        for name in names {
            let parts = name.split(separator: ".", maxSplits: 1).map(String.init)
            XCTAssertTrue(cases.contains { "\($0.section)" == parts[0] && $0.label.hasPrefix("boundary \(parts[1])=") },
                          "boundary cases of \(name)")
        }
        print("streamed save mutation cases: \(plan.count); count and length fields: \(names.joined(separator: ", "))")

        let again = StreamedRunMutationPlan(references: references)
        XCTAssertEqual(cases.map(\.description), (0..<again.count).map { again.mutation(at: $0).description })
    }

    // MARK: - Sweep

    func testMutatedSavesAreRejectedOrAdvance() throws {
        let plan = StreamedRunMutationPlan(references: try Self.references())
        if let replay = ProcessInfo.processInfo.environment["NOIRPX_STREAMED_MUTATION_CASE"] {
            return try self.replay(replay, of: plan)
        }
        let journal = StreamedSaveJournal()
        var rejected: [StreamedRunSaveSection: Int] = [:]
        var accepted: [StreamedRunSaveSection: Int] = [:]
        var failures: [String] = []
        var caughtUp: [Int] = []
        var stopped: [Int] = []
        for (index, result) in Self.results(of: plan, advance: true, journal: journal).enumerated() {
            let (mutation, outcome) = result
            switch outcome {
            case .rejected:
                rejected[mutation.section, default: 0] += 1
            case .accepted(let didCatchUp, let atLastTick):
                accepted[mutation.section, default: 0] += 1
                if didCatchUp { caughtUp.append(index) }
                if atLastTick { stopped.append(index) }
            case .failed(let reason):
                failures.append("case \(index) \(mutation): \(reason)")
            }
        }
        XCTAssertTrue(failures.isEmpty,
                      "\(failures.count) failed cases\n" + failures.prefix(20).joined(separator: "\n"))

        var rejectedAgain: [StreamedRunSaveSection: Int] = [:]
        var acceptedAgain: [StreamedRunSaveSection: Int] = [:]
        var failedAgain: [String] = []
        for (index, result) in Self.results(of: plan, advance: false, journal: journal).enumerated() {
            let (mutation, outcome) = result
            switch outcome {
            case .rejected:
                rejectedAgain[mutation.section, default: 0] += 1
            case .accepted:
                acceptedAgain[mutation.section, default: 0] += 1
            case .failed(let reason):
                failedAgain.append("case \(index) \(mutation): \(reason)")
            }
        }
        XCTAssertTrue(failedAgain.isEmpty,
                      "\(failedAgain.count) failed decode-only cases\n"
                          + failedAgain.prefix(20).joined(separator: "\n"))

        print("streamed save mutation section: rejected/accepted")
        for section in StreamedSaveFieldWalker.sections {
            print("  \(section): \(rejected[section, default: 0])/\(accepted[section, default: 0])")
            XCTAssertGreaterThan(rejected[section, default: 0], 0, "\(section) rejections")
            if section != .header {
                XCTAssertGreaterThan(accepted[section, default: 0], 0, "\(section) acceptances")
            }
        }
        print("caught up: \(caughtUp); stopped at the last tick: \(stopped)")
        if failures.isEmpty {
            XCTAssertEqual(rejectedAgain, rejected)
            XCTAssertEqual(acceptedAgain, accepted)
            journal.finish()
        }
    }

    /// Every case of `plan` in case order, run on `lanes` threads. A case
    /// reads nothing another writes, and after a trap the journal names the
    /// case each lane was running: replay each to find the one that trapped.
    private static func results(of plan: StreamedRunMutationPlan, advance: Bool,
                                journal: StreamedSaveJournal) -> [(StreamedSaveMutation, StreamedSaveOutcome)] {
        let lanes = 4
        let residentCounts = plan.references.map { $0.run.residentChunks.count }
        let lock = NSLock()
        nonisolated(unsafe) let shared = plan
        nonisolated(unsafe) var results = [(StreamedSaveMutation, StreamedSaveOutcome)?](repeating: nil,
                                                                                       count: plan.count)
        DispatchQueue.concurrentPerform(iterations: lanes) { lane in
            for index in stride(from: lane, to: shared.count, by: lanes) {
                let mutation = shared.mutation(at: index)
                journal.record("case \(index) seed \(String(StreamedRunMutationPlan.masterSeed, radix: 16)) "
                    + "\(mutation.section) \(mutation.label)", lane: lane, sequence: index / lanes)
                let bytes = mutation.applied(to: shared.references[mutation.reference].bytes)
                let outcome = StreamedSaveCase.run(bytes, advance: advance,
                                                   residentCount: residentCounts[mutation.reference])
                lock.withLock { results[index] = (mutation, outcome) }
            }
        }
        return results.map { $0! }
    }

    private func replay(_ text: String, of plan: StreamedRunMutationPlan) throws {
        let index = try XCTUnwrap(Int(text), "case index \(text)")
        guard (0..<plan.count).contains(index) else { return XCTFail("case index out of 0..<\(plan.count)") }
        let mutation = plan.mutation(at: index)
        let reference = plan.references[mutation.reference]
        print("case \(index) of seed \(String(StreamedRunMutationPlan.masterSeed, radix: 16)): "
            + "reference \(reference.name), \(mutation)")
        fflush(nil)
        let outcome = StreamedSaveCase.run(mutation.applied(to: reference.bytes), advance: true,
                                           residentCount: reference.run.residentChunks.count)
        print("case \(index): \(outcome)")
        XCTFail("replay mode")
    }

    // MARK: - Saves at their limits

    /// A run restored from parts built in code: the window of `radius` chunks
    /// around the character's focus, less the stored chunks, plus `extra`.
    /// A chunk without `contents` holds generated terrain.
    private func builtRun(character: FixtureCharacter = StreamedSaveReferences.character,
                          contents: [ChunkPosition: ChunkSnapshot] = [:], flagged: Set<ChunkPosition> = [],
                          extra: [ChunkPosition] = [], radius: Int = StreamedWorld.wantedRadius,
                          tick: UInt64 = 0, commands: [SimulationCommand] = [],
                          store: ModifiedChunkStore = ModifiedChunkStore(), debris: DebrisState = DebrisState(),
                          gold: StreamedGold = StreamedGold()) throws -> StreamedRun {
        let focus = StreamedRun.focus(forCameraCenter: character.cameraCenter)
        let stored = Set(store.order)
        var positions = Set(StreamedWorld.chunkWindow(around: focus, radius: radius).positions
            .filter { !stored.contains($0) })
        positions.formUnion(extra)
        let resident: [Resident] = positions.sorted { ($0.y, $0.x) < ($1.y, $1.x) }.map {
            (position: $0, externallyModified: flagged.contains($0), content: contents[$0])
        }
        let world = try StreamedWorld(restoringSeed: StreamedSaveReferences.seed, workers: 1, tick: tick,
                                      randomState: StreamedSaveReferences.seed, resident: resident,
                                      commands: commands, store: store, focus: focus, debris: debris)
        return try StreamedRun(restoring: StreamedSaveReferences.start, world: world, character: character,
                               vitals: PlayerVitals(), usedSanctuaries: 0, gold: gold, killed: [])
    }

    /// The focus chunk of the settled run: its floor, then `edits` by cell.
    private func focusContent(_ edits: [(CellPosition, Material)] = []) -> ChunkSnapshot {
        let floorTop = StreamedSaveReferences.floorTop
        let base = StreamedSaveReferences.settledContent(at: StreamedSaveReferences.focusChunk,
                                                         floor: floorTop - 8..<floorTop)
        var cells = base.cells
        for (position, material) in edits {
            cells[(position.y - Self.origin.y) * Self.side + position.x - Self.origin.x] = material
        }
        return ChunkSnapshot(position: base.position, cells: cells, thermalStates: base.thermalStates,
                             velocityYQ8: base.velocityYQ8, travelRemainderQ8: base.travelRemainderQ8)
    }

    /// Encodes `run`, decodes the save, checks that it re-encodes
    /// byte-identically and returns what decoding gave.
    private func roundTrip(_ run: StreamedRun, file: StaticString = #filePath,
                           line: UInt = #line) throws -> (run: StreamedRun, wand: WandController) {
        let codec = StreamedRunCodec()
        let bytes = try codec.encode(run, wands: WandController.streamedRunStart(seed: run.seed))
        let decoded = try codec.decode(bytes)
        let again = try codec.encode(decoded.run, wands: decoded.wand)
        XCTAssertTrue(again == bytes, "\(bytes.count) bytes re-encode identically", file: file, line: line)
        return decoded
    }

    /// Round-trips `run`, then steps it eight ticks, running `afterFirstStep`
    /// after the first.
    @discardableResult
    private func assertRoundTripsAndAdvances(_ run: StreamedRun, file: StaticString = #filePath, line: UInt = #line,
                                             afterFirstStep: (StreamedRun) throws -> Void = { _ in }) throws
        -> StreamedRun {
        var decoded = try roundTrip(run, file: file, line: line)
        var camera = StreamedRunCamera()
        try StreamedSaveCase.step(&decoded.run, wand: &decoded.wand, camera: &camera, ticks: 1)
        try afterFirstStep(decoded.run)
        try StreamedSaveCase.step(&decoded.run, wand: &decoded.wand, camera: &camera,
                                  ticks: StreamedSaveCase.ticks - 1)
        return decoded.run
    }

    func testSaveWithCommandsAtTheirLimitAdvances() throws {
        let focus = StreamedRun.focus(forCameraCenter: StreamedSaveReferences.character.cameraCenter)
        let commands = (0..<StreamedRunCodec.maximumCommandCount).map { index in
            SimulationCommand(tick: 1, position: CellPosition(x: focus.x - 128 + index % 256,
                                                              y: focus.y + 20 + index / 256),
                              material: .solid)
        }
        try assertRoundTripsAndAdvances(try builtRun(commands: commands)) { run in
            // The creature step may queue writes of its own for the next tick.
            XCTAssertTrue(run.world.simulation.pendingCommands.allSatisfy { $0.tick > run.currentTick })
            XCTAssertTrue(try commands.allSatisfy { try run.snapshot.material(at: $0.position) == .solid },
                          "every command applied")
        }
    }

    func testSaveWithBrushStrokesAtBothLimitsAdvances() throws {
        var run = try builtRun()
        let focus = run.focus
        for index in 0..<StreamedRunSaveLimits.maximumPaintStrokeCount {
            let from = CellPosition(x: focus.x - 128 + index % 7 * 32, y: focus.y + 20 + index / 7 % 200)
            try run.enqueuePaintStroke(from: from, to: CellPosition(x: from.x + 31, y: from.y), radius: 1,
                                       material: .solid)
        }
        let cost = StreamedRunSaveLimits.maximumPaintStrokeCount * 32
        XCTAssertEqual(cost, StreamedRunSaveLimits.maximumBrushCost)
        try assertRoundTripsAndAdvances(run) { run in
            XCTAssertFalse(run.world.simulation.hasPendingBrushWork)
        }
    }

    func testSaveWithResidentChunksAtBothCeilingsAdvances() throws {
        let extra = (-48 ... -17).flatMap { y in (112...143).map { ChunkPosition(x: $0, y: y) } }
        let run = try builtRun(extra: extra)
        XCTAssertEqual(run.residentChunks.count, StreamedWorld.maxResidentSimulationChunks)
        XCTAssertEqual(generationChunkCount(of: run), StreamedWorld.maxResidentGenerationChunks)
        try assertRoundTripsAndAdvances(run) { run in
            XCTAssertFalse(run.lastReport.evicted.isEmpty)
        }
    }

    func testSaveWithResidentGenerationChunksAtTheirCeilingAdvances() throws {
        let far = (0..<12).map { ChunkPosition(x: $0 * 8, y: -400) }
        let run = try builtRun(extra: far)
        XCTAssertEqual(generationChunkCount(of: run), StreamedWorld.maxResidentGenerationChunks)
        try assertRoundTripsAndAdvances(run) { run in
            XCTAssertTrue(Set(far).isSubset(of: run.lastReport.evicted))
        }
    }

    /// The generation chunks, 8 chunks a side, that hold a resident chunk.
    private func generationChunkCount(of run: StreamedRun) -> Int {
        Set(run.residentChunks.map { ChunkPosition(x: $0.x >> 3, y: $0.y >> 3) }).count
    }

    func testSaveWithThermalAndMotionEntriesAtTheirLimitAdvances() throws {
        let resident = ChunkPosition(x: 130, y: -30)
        let far = StreamedSaveReferences.storedPositions[0]
        let velocity = Material.sand.properties.motion!.velocityRangeQ8.lowerBound
        func sand(at position: ChunkPosition) -> ChunkSnapshot {
            ChunkSnapshot(position: position,
                          cells: [Material](repeating: .sand, count: SimulationGrid.cellCount),
                          thermalStates: [ThermalCellState](repeating: ThermalCellState(temperature: 40),
                                                            count: SimulationGrid.cellCount),
                          velocityYQ8: [Int32](repeating: velocity, count: SimulationGrid.cellCount),
                          travelRemainderQ8: [Int32](repeating: 0, count: SimulationGrid.cellCount))
        }
        let store = ModifiedChunkStore(bound: ModifiedChunkStore.shippedBound, ordered: [sand(at: far)],
                                       revertedCount: 0)
        let run = try builtRun(contents: [resident: sand(at: resident)], flagged: [resident], store: store)
        let encoded = try StreamedRunCodec().encodeWithSectionOffsets(
            run, wands: WandController.streamedRunStart(seed: run.seed))
        let fields = try StreamedSaveFieldWalker.fields(of: encoded.bytes, offsets: encoded.offsets)
        for section in [StreamedRunSaveSection.resident, .store] {
            for name in ["content.thermalCount", "content.motionCount"] {
                XCTAssertTrue(fields.contains {
                    $0.section == section && $0.name == name
                        && StreamedSaveFieldWalker.value(of: encoded.bytes, at: $0.offset, width: $0.width)
                            == UInt64(SimulationGrid.cellCount)
                }, "\(section) \(name)")
            }
        }
        try assertRoundTripsAndAdvances(run) { run in
            XCTAssertTrue(run.lastReport.installedFromStore.contains(far))
        }
    }

    func testSaveWithThrowsAtTheirLimitsAdvances() throws {
        let limit = SimulationGrid.coordinateLimit
        let origin = Self.origin
        let pool = (28..<32).flatMap { row in
            (40..<Self.side).map { column in (CellPosition(x: origin.x + column, y: origin.y + row), Material.water) }
        }
        func materialThrow(minX: Int, minY: Int, impulse: Int32, matter: ThrownMatter) -> MaterialThrow {
            MaterialThrow(cells: CellRect(minX: minX, minY: minY, maxX: minX + 63, maxY: minY + 63),
                          impulse: FixedPoint(x: impulse, y: maxThrowImpulseY), cellLimit: 64, matter: matter)
        }
        let throwsAtLimits = [
            materialThrow(minX: -limit, minY: -limit, impulse: -maxThrowImpulseX, matter: .liquid),
            materialThrow(minX: limit - 63, minY: -limit, impulse: maxThrowImpulseX, matter: .sand),
            materialThrow(minX: -limit, minY: limit - 63, impulse: -maxThrowImpulseX, matter: .sand),
            materialThrow(minX: origin.x + 40, minY: origin.y + 28, impulse: maxThrowImpulseX, matter: .liquid),
        ]
        let particles = (0..<maxLiveDebrisOfAllOrigins).map { number in
            let thrown = number >= maxLiveDebris
            return DebrisParticle(id: UInt64(number + 1), material: thrown ? .sand : .solid,
                                  position: FixedPoint.fromCells(x: origin.x + number % Self.side,
                                                                 y: origin.y + 50 + number / Self.side),
                                  velocity: FixedPoint(x: 0, y: 0), gravityFactor: debrisGravityFactor,
                                  lifetimeTicks: debrisLifetimeTicks, origin: thrown ? .thrown : .explosion)
        }
        let contents = [StreamedSaveReferences.focusChunk: focusContent(pool)]

        let full = try builtRun(contents: contents,
                                debris: DebrisState(particles: particles,
                                                    nextId: UInt64(maxLiveDebrisOfAllOrigins + 1),
                                                    queuedThrows: throwsAtLimits))
        try assertRoundTripsAndAdvances(full) { run in
            XCTAssertTrue(run.world.simulation.debrisState.queuedThrows.isEmpty)
        }

        let empty = try builtRun(contents: contents,
                                 debris: DebrisState(particles: [], nextId: 1, queuedThrows: throwsAtLimits))
        try assertRoundTripsAndAdvances(empty) { run in
            let thrown = run.world.simulation.debrisState.particles.filter { $0.origin == .thrown }
            XCTAssertFalse(thrown.isEmpty, "the pool is thrown")
        }
    }

    // MARK: - Positions

    func testSavesAtWorldAndCoordinateEdgesAdvance() throws {
        let limit = SimulationGrid.coordinateLimit
        let cells = StreamedWorld.worldCells
        let right = cells.maxX - FixtureCharacter.width + 1
        let top = cells.maxY - FixtureCharacter.height + 1
        let farRight = limit - FixtureCharacter.width + 1
        let farTop = limit - FixtureCharacter.height + 1
        let positions: [(x: Int, y: Int, velocity: Int)] = [
            (cells.minX, cells.minY, 0), (right, cells.minY, 0), (cells.minX, top, 0), (right, top, 0),
            (-100, -2_016, 0), (16_500, -2_016, 0), (8_192, -32_900, 0), (8_192, 100, 0),
            (-limit, -limit, -12), (farRight, -limit, -12), (-limit, farTop, 12), (farRight, farTop, 12),
        ]
        // One test holds every position, so a trap needs the journal to say
        // which one it was.
        let journal = StreamedSaveJournal()
        for (index, (x, y, velocity)) in positions.enumerated() {
            journal.record("edge \(index): character at (\(x), \(y)) velocity \(velocity)", lane: 0, sequence: index)
            let character = FixtureCharacter(position: CellPosition(x: x, y: y), grounded: false,
                                             verticalVelocity: velocity, verticalRemainder: 0)
            do {
                try assertRoundTripsAndAdvances(try builtRun(character: character))
            } catch {
                XCTFail("character at (\(x), \(y)): \(error)")
            }
        }
        journal.finish()
    }

    /// A save holding only the simulated window cannot install the row its
    /// falling character needs next within one step, so it stops with the
    /// documented error until it has caught up (`save-format.md`).
    func testWindowOnlySaveStopsUntilItCatchesUp() throws {
        let cameraCenter = CellPosition(x: Self.origin.x + 32, y: Self.origin.y + 1)
        let character = FixtureCharacter(position: CellPosition(x: cameraCenter.x - FixtureCharacter.width / 2,
                                                             y: cameraCenter.y - FixtureCharacter.height / 2),
                                         grounded: false, verticalVelocity: -12, verticalRemainder: 0)
        XCTAssertEqual(character.cameraCenter, cameraCenter)
        // Empty chunks around the character, so that it keeps falling.
        let focus = StreamedSaveReferences.focusChunk
        let air = (focus.y - 2...focus.y).flatMap { y in
            (focus.x - 1...focus.x + 1).map { ChunkPosition(x: $0, y: y) }
        }
        let contents = Dictionary(uniqueKeysWithValues: air.map {
            ($0, ChunkSnapshot(position: $0, cells: [Material](repeating: .empty, count: SimulationGrid.cellCount)))
        })
        var decoded = try roundTrip(try builtRun(character: character, contents: contents, flagged: Set(air),
                                                 radius: StreamedWorld.simulatedRadius))
        let start = decoded.run
        var wand = decoded.wand
        var camera = StreamedRunCamera()

        try StreamedSaveCase.step(&decoded.run, wand: &decoded.wand, camera: &camera, ticks: 1)
        let tick = decoded.run.currentTick
        XCTAssertThrowsError(try decoded.run.advance(horizontal: 0, jump: false) { camera.residency(focus: $0) }) {
            XCTAssertEqual($0 as? StreamedWorldError, .activeRegionNotResident(ChunkPosition(x: 132, y: -37)))
        }
        XCTAssertEqual(decoded.run.currentTick, tick)

        var caughtUp = try StreamedSaveCase.caughtUp(start, camera: &camera)
        try StreamedSaveCase.step(&caughtUp, wand: &wand, camera: &camera)
        XCTAssertEqual(caughtUp.currentTick, start.currentTick + UInt64(StreamedSaveCase.ticks))
    }

    // MARK: - Counters at their limits

    func testSaveNearTheLastTickAdvancesToItAndStops() throws {
        let live = try Self.references()[0]
        let field = try XCTUnwrap(live.field(.run, "tick"))
        var bytes = live.bytes
        bytes.replaceSubrange(field.offset..<field.offset + field.width,
                              with: StreamedSaveFieldWalker.littleEndian(.max - 8, width: field.width))
        var decoded = try StreamedRunCodec().decode(bytes)
        let spawn = decoded.run.spawn
        XCTAssertNotEqual(decoded.run.testAddCreature(kind: .crawler,
                                                      position: CellPosition(x: spawn.x - 40, y: spawn.y + 20)), 0)
        XCTAssertFalse(decoded.run.creatures.isEmpty)
        XCTAssertFalse(decoded.run.world.simulation.debrisState.particles.isEmpty)
        XCTAssertFalse(decoded.run.pickups.isEmpty)

        var camera = StreamedRunCamera()
        XCTAssertFalse(try StreamedSaveCase.step(&decoded.run, wand: &decoded.wand, camera: &camera))
        XCTAssertEqual(decoded.run.currentTick, .max)
        XCTAssertThrowsError(try decoded.run.advance(horizontal: 0, jump: false) { camera.residency(focus: $0) }) {
            XCTAssertEqual($0 as? SimulationError, .tickOverflow)
        }
        XCTAssertEqual(decoded.run.currentTick, .max)
    }

    /// The store is at its bound and the reverted count at its largest value;
    /// the step that evicts a modified chunk stores it and reverts another.
    func testSaveWithAFullStoreAndRevertedCountAtItsLimitAdvances() throws {
        let cells = [Material](repeating: .solid, count: SimulationGrid.cellCount)
        let chunks = (-100 ... -93).flatMap { y in
            (0...255).map { ChunkSnapshot(position: ChunkPosition(x: $0, y: y), cells: cells) }
        }
        XCTAssertEqual(chunks.count, ModifiedChunkStore.shippedBound)
        let store = ModifiedChunkStore(bound: ModifiedChunkStore.shippedBound, ordered: chunks,
                                       revertedCount: .max)
        let modified = ChunkPosition(x: 140, y: -32)
        let content = StreamedSaveReferences.settledContent(at: modified, floor: 0..<8)
        let run = try builtRun(contents: [modified: content], flagged: [modified], extra: [modified], store: store)
        try assertRoundTripsAndAdvances(run) { run in
            XCTAssertTrue(run.lastReport.stored.contains(modified))
            XCTAssertTrue(run.lastReport.installedFromStore.isEmpty)
            XCTAssertEqual(run.lastReport.stats.storedModifiedChunks, ModifiedChunkStore.shippedBound)
            XCTAssertEqual(run.lastReport.stats.revertedModifiedChunks, .max)
        }
    }

    func testThrowWithTheLastDebrisIdWrapsTheId() throws {
        let sandRow = Self.origin.y + 8
        let sandColumns = Self.beside.x * Self.side + 40...Self.beside.x * Self.side + 45
        let materialThrow = MaterialThrow(
            cells: CellRect(minX: sandColumns.lowerBound, minY: sandRow, maxX: sandColumns.upperBound, maxY: sandRow),
            impulse: FixedPoint(x: 0, y: 512), cellLimit: 1, matter: .sand)
        let content = StreamedSaveReferences.settledContent(at: Self.beside, floor: 0..<8)
        let run = try builtRun(contents: [Self.beside: content], flagged: [Self.beside],
                               debris: DebrisState(particles: [], nextId: .max, queuedThrows: [materialThrow]))
        var decoded = try roundTrip(run)
        var camera = StreamedRunCamera()
        try StreamedSaveCase.step(&decoded.run, wand: &decoded.wand, camera: &camera, ticks: 1)
        let debris = decoded.run.world.simulation.debrisState
        XCTAssertEqual(debris.particles.map(\.id), [.max])
        XCTAssertEqual(debris.particles.map(\.origin), [.thrown])
        XCTAssertEqual(debris.nextId, 0)
        let left = try sandColumns.filter {
            try decoded.run.snapshot.material(at: CellPosition(x: $0, y: sandRow)) == .sand
        }
        XCTAssertEqual(left.count, sandColumns.count - 1, "the thrown cell is emptied")
        assertUnsaveable(decoded.run, wand: decoded.wand)
        try StreamedSaveCase.step(&decoded.run, wand: &decoded.wand, camera: &camera)
    }

    /// The blast is in a rock block in the air, so that its debris is still in
    /// flight after the step.
    func testBlastWithTheLastDebrisIdWrapsTheId() throws {
        let settled = StreamedSaveReferences.settledContent(at: Self.beside, floor: 0..<8)
        var cells = settled.cells
        for row in 20..<27 {
            for column in 17..<24 {
                cells[row * Self.side + column] = .solid
            }
        }
        let content = ChunkSnapshot(position: Self.beside, cells: cells, thermalStates: settled.thermalStates,
                                    velocityYQ8: settled.velocityYQ8,
                                    travelRemainderQ8: settled.travelRemainderQ8)
        var run = try builtRun(contents: [Self.beside: content], flagged: [Self.beside],
                               debris: DebrisState(nextId: .max))
        XCTAssertTrue(try run.enqueuePaintedBlast(
            center: CellPosition(x: Self.beside.x * Self.side + 20, y: Self.origin.y + 23), radius: 6))
        var decoded = try roundTrip(run)
        var camera = StreamedRunCamera()
        try StreamedSaveCase.step(&decoded.run, wand: &decoded.wand, camera: &camera, ticks: 1)
        let debris = decoded.run.world.simulation.debrisState
        XCTAssertTrue(debris.particles.contains { $0.id == .max && $0.origin == .explosion })
        XCTAssertGreaterThan(debris.nextId, 0, "the id wrapped")
        XCTAssertTrue(debris.particles.allSatisfy { $0.id == .max || $0.id < debris.nextId })
        assertUnsaveable(decoded.run, wand: decoded.wand)
        try StreamedSaveCase.step(&decoded.run, wand: &decoded.wand, camera: &camera)
    }

    func testKillWithTheLastPickupIdWrapsTheId() throws {
        let run = try builtRun(contents: [StreamedSaveReferences.focusChunk: focusContent()],
                               gold: StreamedGold(total: 0, pickups: [], nextPickupId: .max))
        var decoded = try roundTrip(run)
        let position = CellPosition(x: Self.origin.x + 4, y: Self.origin.y + StreamedSaveReferences.floorTop)
        var chosen: (run: StreamedRun, id: UInt64)?
        for kind in Creature.Kind.allCases where chosen == nil {
            var copy = decoded.run
            let id = copy.testAddCreature(kind: kind, position: position)
            guard let creature = copy.creatures.first(where: { $0.id == id }) else { continue }
            let lootSeed = LootTable.seed(runSeed: copy.seed, creatureId: id, deathTick: copy.currentTick + 1)
            let goldDrops = LootTable.drops(for: species(for: kind), carriedFlask: creature.carriedFlask,
                                            seed: lootSeed).filter {
                if case .gold(let amount) = $0 { return amount > 0 }
                return false
            }
            if goldDrops.count == 1 { chosen = (copy, id) }
        }
        let (added, id) = try XCTUnwrap(chosen, "a creature dropping one gold entry")
        decoded.run = added
        decoded.run.testKillCreature(id: id)
        var camera = StreamedRunCamera()
        try StreamedSaveCase.step(&decoded.run, wand: &decoded.wand, camera: &camera, ticks: 1)
        XCTAssertEqual(decoded.run.pickups.map(\.id), [.max])
        XCTAssertEqual(decoded.run.gold.nextPickupId, 0)
        assertUnsaveable(decoded.run, wand: decoded.wand)
        try StreamedSaveCase.step(&decoded.run, wand: &decoded.wand, camera: &camera)
    }

    func testGoldCollectedAtTheLargestTotalSaturates() throws {
        let character = StreamedSaveReferences.character
        let cell = CellPosition(x: character.bodyRect.maxX + 1, y: character.position.y)
        let drop = PickupEntity(id: 1, drop: .gold(amount: 7),
                                position: CellPosition(x: character.position.x + 2, y: character.position.y + 2),
                                remainingTicks: PickupEntity.lifetimeTicks)
        let run = try builtRun(contents: [StreamedSaveReferences.focusChunk: focusContent([(cell, .gold)])],
                               gold: StreamedGold(total: .max, pickups: [drop], nextPickupId: 2))
        try assertRoundTripsAndAdvances(run) { run in
            XCTAssertEqual(try run.snapshot.material(at: cell), .empty)
            XCTAssertTrue(run.pickups.isEmpty)
            XCTAssertEqual(run.gold.total, .max)
        }
    }

    /// A wrapped id leaves a state no save holds, so encoding rejects it.
    private func assertUnsaveable(_ run: StreamedRun, wand: WandController, file: StaticString = #filePath,
                                  line: UInt = #line) {
        XCTAssertThrowsError(try StreamedRunCodec().encode(run, wands: wand), file: file, line: line) {
            XCTAssertTrue($0 is StreamedRunSaveError, "\($0)", file: file, line: line)
        }
    }
}
