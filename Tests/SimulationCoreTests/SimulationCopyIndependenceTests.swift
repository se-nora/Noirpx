import WorldTestSupport
import XCTest
@testable import SimulationCore

/// A copy of a `Simulation` or `CaveRun` (`var copy = original`) is an
/// independent value: driving, editing or draining one side never changes what
/// the other simulates or publishes. Every test runs with one worker and with
/// two and compares each side with its own state before the change or with a
/// control built and driven the same way that was never copied.
final class SimulationCopyIndependenceTests: XCTestCase {
    private static func schedules() throws -> [(name: String, schedule: SimulationSchedule)] {
        [("single worker", .singleWorker), ("phased(2)", try .phased(workers: 2))]
    }

    // MARK: - Published frames

    /// What a host publishes for one tick: the full snapshot's digest and
    /// dirty chunks, and the incremental payload.
    private struct Frame: Equatable {
        let tick: UInt64
        let digest: UInt64
        let publishedDirty: [ChunkSnapshot]
        let dirty: [ChunkSnapshot]
        let removed: Set<ChunkPosition>
        let allKeys: Set<ChunkPosition>

        init(_ simulation: Simulation) {
            self.init(snapshot: simulation.snapshot, incremental: simulation.incrementalSnapshot)
        }

        init(snapshot: SimulationSnapshot, incremental: IncrementalSnapshot) {
            tick = snapshot.tick
            digest = snapshot.digest
            publishedDirty = snapshot.chunks.dirty
            dirty = incremental.dirty
            removed = incremental.removed
            allKeys = incremental.allKeys
        }

        var summary: String {
            "tick \(tick) digest \(String(digest, radix: 16)) published dirty \(names(publishedDirty.map(\.position)))"
                + " incremental dirty \(names(dirty.map(\.position))) removed \(names(removed))"
                + " keys \(names(allKeys))"
        }

        private func names<Positions: Sequence>(_ positions: Positions) -> String where Positions.Element == ChunkPosition {
            let sorted = positions.sorted { $0.y == $1.y ? $0.x < $1.x : $0.y < $1.y }
            return "[" + sorted.map { "(\($0.x),\($0.y))" }.joined(separator: " ") + "]"
        }
    }

    /// Reads what `simulation` publishes this tick, then drains it.
    private func publish(_ simulation: inout Simulation) -> Frame {
        let frame = Frame(simulation)
        drain(&simulation)
        return frame
    }

    private func drain(_ simulation: inout Simulation) {
        _ = simulation.takeDirtyChunks()
        _ = simulation.takeRemovedChunks()
    }

    /// Fails with a short description unless `actual` equals `expected`.
    @discardableResult
    private func expect(_ actual: Frame, equals expected: Frame, _ label: String,
                        file: StaticString = #filePath, line: UInt = #line) -> Bool {
        guard actual != expected else { return true }
        XCTFail("\(label): \(actual.summary) != control \(expected.summary)", file: file, line: line)
        return false
    }

    /// Records whether the control saw a chunk fall asleep and a chunk be
    /// deallocated, so the equality runs cover both.
    private struct ActivityTracker {
        private var awake: Set<ChunkPosition> = []
        private(set) var sawSleep = false
        private(set) var sawRemoval = false

        mutating func observe(_ simulation: Simulation, frame: Frame) {
            let nowAwake = frame.allKeys.filter { simulation.chunkBuffersForTesting(at: $0)?.isAwake == true }
            if !awake.subtracting(nowAwake).intersection(frame.allKeys).isEmpty { sawSleep = true }
            if !frame.removed.isEmpty { sawRemoval = true }
            awake = nowAwake
        }
    }

    // MARK: - Bare simulation scene

    /// A solid cell that tick 50 erases, deallocating its chunk (4, 4).
    private static let erasedSolid = CellPosition(x: 300, y: 300)
    /// A solid cell tick 45 places in chunk (-5, 4), which then falls asleep.
    private static let lateSolid = CellPosition(x: -300, y: 300)

    /// A floor with sand poured across the chunk (0, 0) / (1, 0) border and
    /// water poured into a basin in chunk (2, 0) until tick 40.
    private static func sceneCommands(tick: UInt64) -> [SimulationCommand] {
        var cells: [(CellPosition, Material)] = []
        switch tick {
        case 1:
            for x in -20...160 { cells.append((CellPosition(x: x, y: 0), .solid)) }
            for y in 1...10 {
                cells.append((CellPosition(x: 130, y: y), .solid))
                cells.append((CellPosition(x: 150, y: y), .solid))
            }
            cells.append((erasedSolid, .solid))
        case 2...40:
            cells.append((CellPosition(x: 60 + Int(tick % 6), y: 40), .sand))
            cells.append((CellPosition(x: 135 + Int(tick % 10), y: 30), .water))
        case 45:
            cells.append((lateSolid, .solid))
        case 50:
            cells.append((erasedSolid, .empty))
        default:
            break
        }
        return cells.map { SimulationCommand(tick: tick, position: $0.0, material: $0.1) }
    }

    /// Queues the scene's commands for the next tick and advances.
    private func step(_ simulation: inout Simulation) throws {
        for command in Self.sceneCommands(tick: simulation.currentTick + 1) {
            try simulation.enqueue(command)
        }
        try simulation.advance()
    }

    private func scene(_ schedule: SimulationSchedule, ticks: Int) throws -> Simulation {
        var simulation = Simulation(seed: 11, schedule: schedule)
        for _ in 0..<ticks {
            try step(&simulation)
            _ = publish(&simulation)
        }
        return simulation
    }

    // MARK: - T1: copied simulation

    func testCopiedSimulationAndItsOriginalEachMatchANeverCopiedControl() throws {
        for (name, schedule) in try Self.schedules() {
            var original = try scene(schedule, ticks: 20)
            var control = try scene(schedule, ticks: 20)
            var copy = original
            var tracker = ActivityTracker()
            // Reports the first diverging tick only, but keeps driving so the
            // control's sleep and removal checks cover all 60 ticks.
            var diverged = false
            for _ in 0..<60 {
                try step(&original)
                let originalFrame = publish(&original)
                try step(&copy)
                let copyFrame = publish(&copy)
                try step(&control)
                let controlFrame = publish(&control)
                tracker.observe(control, frame: controlFrame)
                guard !diverged else { continue }
                let originalMatches = expect(originalFrame, equals: controlFrame, "\(name) original")
                let copyMatches = expect(copyFrame, equals: controlFrame, "\(name) copy")
                diverged = !(originalMatches && copyMatches)
            }
            XCTAssertTrue(tracker.sawSleep, "\(name): no chunk fell asleep after the copy")
            XCTAssertTrue(tracker.sawRemoval, "\(name): no chunk was deallocated after the copy")
        }
    }

    // MARK: - T2: copied Cave Run

    private func caveRun(_ schedule: SimulationSchedule) throws -> CaveRun {
        var run = try CaveRun(seed: DailyWorld.seed, width: 256, height: 128, schedule: schedule)
        _ = run.flask.collect(material: .water, cells: 10)
        run.mutateSimulation { $0.set(.solid, at: Self.erasedSolid) }
        XCTAssertEqual(run.simulation.material(at: Self.erasedSolid), .solid)
        for _ in 0..<20 {
            try run.advance(horizontal: 0, jump: false)
            _ = publish(&run)
        }
        return run
    }

    private struct RunFrame: Equatable {
        let frame: Frame
        let sessionDigest: UInt64
    }

    private func publish(_ run: inout CaveRun) -> RunFrame {
        let frame = Frame(run.simulation)
        let sessionDigest = run.sessionDigest
        _ = run.takeDirtyChunks()
        _ = run.takeRemovedChunks()
        return RunFrame(frame: frame, sessionDigest: sessionDigest)
    }

    private func expect(_ actual: RunFrame, equals expected: RunFrame, _ label: String) -> Bool {
        let framesMatch = expect(actual.frame, equals: expected.frame, label)
        guard actual.sessionDigest == expected.sessionDigest else {
            XCTFail("\(label): tick \(actual.frame.tick) session digest \(String(actual.sessionDigest, radix: 16))"
                    + " != control \(String(expected.sessionDigest, radix: 16))")
            return false
        }
        return framesMatch
    }

    /// An empty cell next to the character's centre, outside its body.
    private func pourTarget(in run: CaveRun) -> CellPosition? {
        let center = CellPosition(x: run.character.position.x + FixtureCharacter.width / 2,
                                  y: run.character.position.y + FixtureCharacter.height / 2)
        for dy in -CaveRun.flaskReach...CaveRun.flaskReach {
            for dx in -CaveRun.flaskReach...CaveRun.flaskReach {
                let cell = CellPosition(x: center.x + dx, y: center.y + dy)
                if run.simulation.material(at: cell) == .empty, !run.character.contains(cell) { return cell }
            }
        }
        return nil
    }

    private func enqueue(_ material: Material, at cell: CellPosition, in run: inout CaveRun) throws {
        let tick = run.simulation.currentTick + 1
        try run.mutateSimulation { try $0.enqueue(SimulationCommand(tick: tick, position: cell, material: material)) }
    }

    func testCopiedCaveRunAndItsOriginalEachMatchANeverCopiedControl() throws {
        for (name, schedule) in try Self.schedules() {
            var original = try caveRun(schedule)
            var control = try caveRun(schedule)
            var copy = original
            var tracker = ActivityTracker()
            var diverged = false
            for index in 0..<60 {
                if index == 0 || index == 5 {
                    guard let target = pourTarget(in: control) else {
                        XCTFail("\(name): no empty cell to pour into at tick \(control.simulation.currentTick)")
                        break
                    }
                    let poured = [original.pourFluid(at: target), copy.pourFluid(at: target),
                                  control.pourFluid(at: target)]
                    XCTAssertEqual(poured, [true, true, true], "\(name): pour at tick \(control.simulation.currentTick)")
                }
                if index == 2 {
                    try enqueue(.solid, at: Self.lateSolid, in: &original)
                    try enqueue(.solid, at: Self.lateSolid, in: &copy)
                    try enqueue(.solid, at: Self.lateSolid, in: &control)
                }
                if index == 10 {
                    try enqueue(.empty, at: Self.erasedSolid, in: &original)
                    try enqueue(.empty, at: Self.erasedSolid, in: &copy)
                    try enqueue(.empty, at: Self.erasedSolid, in: &control)
                }
                try original.advance(horizontal: 0, jump: false)
                let originalFrame = publish(&original)
                try copy.advance(horizontal: 0, jump: false)
                let copyFrame = publish(&copy)
                try control.advance(horizontal: 0, jump: false)
                let controlFrame = publish(&control)
                tracker.observe(control.simulation, frame: controlFrame.frame)
                guard !diverged else { continue }
                let originalMatches = expect(originalFrame, equals: controlFrame, "\(name) original run")
                let copyMatches = expect(copyFrame, equals: controlFrame, "\(name) copied run")
                diverged = !(originalMatches && copyMatches)
            }
            XCTAssertTrue(tracker.sawSleep, "\(name): no chunk fell asleep after the copy")
            XCTAssertTrue(tracker.sawRemoval, "\(name): no chunk was deallocated after the copy")
        }
    }

    // MARK: - T3, T4: one side changes, the other stays

    /// The other side's digest and live chunk contents.
    private struct LiveState {
        let digest: UInt64
        let chunks: [ChunkPosition: ChunkSnapshot]

        init(_ simulation: Simulation) {
            let snapshot = simulation.snapshot
            digest = snapshot.digest
            var chunks: [ChunkPosition: ChunkSnapshot] = [:]
            for position in snapshot.chunks.fullKeys {
                chunks[position] = simulation.residentChunkContent(at: position)
            }
            self.chunks = chunks
        }
    }

    private func expectUnchanged(_ simulation: Simulation, since before: LiveState, _ label: String) {
        let after = LiveState(simulation)
        XCTAssertEqual(after.digest, before.digest, "\(label): digest")
        XCTAssertEqual(Set(after.chunks.keys), Set(before.chunks.keys), "\(label): allocated chunks")
        for (position, chunk) in before.chunks {
            guard let now = after.chunks[position] else { continue }
            XCTAssertTrue(now.cells == chunk.cells, "\(label): cells of chunk (\(position.x),\(position.y))")
            XCTAssertTrue(now.thermalStates == chunk.thermalStates,
                          "\(label): thermal states of chunk (\(position.x),\(position.y))")
        }
    }

    /// Copies `setUp()`, applies `change` to one side, and checks the other
    /// side kept its digest and chunk contents; both directions.
    private func expectChangeStaysOnOneSide(_ label: String, setUp: () throws -> Simulation,
                                            change: (inout Simulation) throws -> Void) rethrows {
        for changesCopy in [false, true] {
            var original = try setUp()
            var copy = original
            let direction = "\(label), \(changesCopy ? "copy" : "original") changed"
            let before = LiveState(original)
            if changesCopy {
                try change(&copy)
                XCTAssertNotEqual(LiveState(copy).digest, before.digest, "\(direction): change had no effect")
                expectUnchanged(original, since: before, direction)
            } else {
                try change(&original)
                XCTAssertNotEqual(LiveState(original).digest, before.digest, "\(direction): change had no effect")
                expectUnchanged(copy, since: before, direction)
            }
        }
    }

    func testAdvancingOneCopyLeavesTheOtherUnchanged() throws {
        for (name, schedule) in try Self.schedules() {
            try expectChangeStaysOnOneSide("\(name) advance", setUp: { try scene(schedule, ticks: 20) }) { simulation in
                for _ in 0..<30 {
                    try step(&simulation)
                    _ = publish(&simulation)
                }
            }
        }
    }

    func testEditingAnOverflowChunkOfOneCopyLeavesTheOtherUnchanged() throws {
        // Past the default `worldRect`, so the chunk lives in the overflow dictionary.
        let outside = CellPosition(x: 600, y: 300)
        for (name, schedule) in try Self.schedules() {
            try expectChangeStaysOnOneSide("\(name) overflow edit", setUp: {
                var simulation = try scene(schedule, ticks: 10)
                XCTAssertFalse(simulation.worldRect.contains(SimulationGrid.locate(outside).0))
                simulation.set(.solid, at: outside)
                XCTAssertTrue(try simulation.setThermalState(.init(temperature: 40), at: outside))
                return simulation
            }) { simulation in
                simulation.set(.sand, at: outside)
                XCTAssertTrue(try simulation.setThermalState(.init(temperature: 90), at: outside))
            }
        }
    }

    func testEditingOneCopyOutsideATickLeavesTheOtherUnchanged() throws {
        for (name, schedule) in try Self.schedules() {
            try expectChangeStaysOnOneSide("\(name) edit", setUp: { try scene(schedule, ticks: 10) }) { simulation in
                // The first edit writes a chunk both sides hold, not one it creates.
                let emptyCell = CellPosition(x: 20, y: 30)
                XCTAssertNotNil(simulation.residentChunkContent(at: Self.paintedChunk))
                XCTAssertEqual(simulation.material(at: emptyCell), .empty)
                simulation.set(.solid, at: emptyCell)
                simulation.set(.solid, at: Self.lateSolid)
                simulation.set(.empty, at: Self.erasedSolid)
                XCTAssertNotNil(simulation.residentChunkContent(at: ChunkPosition(x: -5, y: 4)))
                XCTAssertNil(simulation.residentChunkContent(at: ChunkPosition(x: 4, y: 4)))
            }
        }
    }

    // MARK: - T5: different inputs per copy

    /// The chunk the painter paints in; it holds a settled solid patch.
    private static let paintedChunk = ChunkPosition(x: 0, y: 0)

    /// A settled solid patch in `paintedChunk`: not dirty for five ticks in a row.
    private func settledPatch(_ schedule: SimulationSchedule) throws -> Simulation {
        var simulation = Simulation(seed: 5, schedule: schedule)
        for y in 10...20 {
            for x in 20...40 {
                simulation.set(.solid, at: CellPosition(x: x, y: y))
            }
        }
        var cleanTicks = 0
        for _ in 0..<40 where cleanTicks < 5 {
            try simulation.advance()
            let frame = publish(&simulation)
            cleanTicks = frame.publishedDirty.contains { $0.position == Self.paintedChunk } ? 0 : cleanTicks + 1
        }
        XCTAssertEqual(cleanTicks, 5, "the patch never settled")
        XCTAssertEqual(simulation.chunkBuffersForTesting(at: Self.paintedChunk)?.isAwake, false)
        return simulation
    }

    /// The painter's command for step `index`: a solid cell inside `paintedChunk`, away from its edges.
    private static func paintCommand(tick: UInt64, index: Int) -> SimulationCommand {
        SimulationCommand(tick: tick, position: CellPosition(x: 24 + index % 12, y: 30 + index / 12), material: .solid)
    }

    /// The other side's command for step `index`: a solid cell in chunk (3, 3), far from `paintedChunk`.
    private static func otherCommand(tick: UInt64, index: Int) -> SimulationCommand {
        SimulationCommand(tick: tick, position: CellPosition(x: 200 + index % 10, y: 220 + index / 10), material: .solid)
    }

    func testCopiesWithDifferentInputsEachPublishTheirOwnSnapshots() throws {
        for (name, schedule) in try Self.schedules() {
            for copyPaints in [false, true] {
                let label = "\(name), \(copyPaints ? "copy" : "original") paints"
                var original = try settledPatch(schedule)
                var copy = original
                var painterControl = try settledPatch(schedule)
                var otherControl = try settledPatch(schedule)
                for index in 0..<40 {
                    let tick = original.currentTick + 1
                    let paint = Self.paintCommand(tick: tick, index: index)
                    let other = Self.otherCommand(tick: tick, index: index)
                    if copyPaints {
                        try copy.enqueue(paint)
                        try original.enqueue(other)
                    } else {
                        try original.enqueue(paint)
                        try copy.enqueue(other)
                    }
                    try painterControl.enqueue(paint)
                    try otherControl.enqueue(other)

                    try original.advance()
                    try copy.advance()
                    // The other side must publish neither the painter's cells nor its
                    // dirty chunks: chunk contents and dirty sets are per copy.
                    let painterFrame = Frame(copyPaints ? copy : original)
                    let otherSnapshot = (copyPaints ? original : copy).snapshot
                    let otherFrame = Frame(snapshot: otherSnapshot,
                                           incremental: (copyPaints ? original : copy).incrementalSnapshot)
                    let otherChunk = otherSnapshot.chunk(at: Self.paintedChunk)
                    drain(&original)
                    drain(&copy)

                    try painterControl.advance()
                    let painterControlFrame = publish(&painterControl)
                    try otherControl.advance()
                    let otherControlSnapshot = otherControl.snapshot
                    let otherControlFrame = Frame(snapshot: otherControlSnapshot,
                                                  incremental: otherControl.incrementalSnapshot)
                    let otherControlChunk = otherControlSnapshot.chunk(at: Self.paintedChunk)
                    drain(&otherControl)

                    XCTAssertTrue(otherChunk == otherControlChunk,
                                  "\(label): tick \(tick) the other side publishes the painted chunk's contents")
                    let otherMatches = expect(otherFrame, equals: otherControlFrame, "\(label) other side")
                    let painterMatches = expect(painterFrame, equals: painterControlFrame, "\(label) painter")
                    guard otherMatches, painterMatches, otherChunk == otherControlChunk else { break }
                }
            }
        }
    }

    // MARK: - T6: draining one unmutated copy

    /// A settled sand heap on a floor in chunk (0, 0), published (not dirty for
    /// five ticks in a row; resting sand still acts, so the chunk stays awake),
    /// then one cell of that chunk written outside a tick with no snapshot
    /// after, so the snapshot cache still holds the chunk's old entry.
    private func writtenAfterSettling(_ schedule: SimulationSchedule) throws -> Simulation {
        var simulation = Simulation(seed: 3, schedule: schedule)
        for x in 10...30 { simulation.set(.solid, at: CellPosition(x: x, y: 10)) }
        for y in 11...13 {
            for x in 15...20 { simulation.set(.sand, at: CellPosition(x: x, y: y)) }
        }
        var cleanTicks = 0
        for _ in 0..<60 where cleanTicks < 5 {
            try simulation.advance()
            let frame = publish(&simulation)
            cleanTicks = frame.publishedDirty.contains { $0.position == Self.paintedChunk } ? 0 : cleanTicks + 1
        }
        XCTAssertEqual(cleanTicks, 5, "the sand never settled")
        simulation.set(.solid, at: CellPosition(x: 40, y: 30))
        return simulation
    }

    /// Draining empties only the value's own dirty set: both copies publish the
    /// written chunk's live contents, and only the undrained one lists it dirty.
    func testDrainingOneUnmutatedCopyLeavesWhatTheOtherPublishes() throws {
        for (name, schedule) in try Self.schedules() {
            let undrainedControl = try Frame(writtenAfterSettling(schedule))
            var drainedControlSimulation = try writtenAfterSettling(schedule)
            _ = drainedControlSimulation.takeDirtyChunks()
            let drainedControl = Frame(drainedControlSimulation)
            XCTAssertEqual(undrainedControl.digest, drainedControl.digest,
                           "\(name): draining must not change the published contents")
            XCTAssertNotEqual(undrainedControl.publishedDirty, drainedControl.publishedDirty,
                              "\(name): draining must empty the published dirty chunks")

            for copyDrains in [true, false] {
                let label = "\(name), \(copyDrains ? "copy" : "original") drained"
                var original = try writtenAfterSettling(schedule)
                var copy = original
                if copyDrains {
                    _ = copy.takeDirtyChunks()
                    expect(Frame(original), equals: undrainedControl, "\(label): original")
                    expect(Frame(copy), equals: drainedControl, "\(label): copy")
                } else {
                    _ = original.takeDirtyChunks()
                    expect(Frame(copy), equals: undrainedControl, "\(label): copy")
                    expect(Frame(original), equals: drainedControl, "\(label): original")
                }
            }
        }
    }

    // MARK: - T7: snapshot tables

    /// The snapshot cache's tables: identities and spare entry counts.
    private struct SnapshotTables: Equatable {
        let current: ObjectIdentifier
        let spares: [ObjectIdentifier]
        let spareEntryCounts: [Int]

        init(_ simulation: Simulation) {
            (current, spares, spareEntryCounts) = simulation.snapshotTableIdentitiesForTesting
        }
    }

    private func paint(_ simulation: inout Simulation, index: Int) throws {
        try simulation.enqueue(Self.paintCommand(tick: simulation.currentTick + 1, index: index))
        try simulation.advance()
    }

    /// A shared cache would let a mutated copy empty the original's free spare
    /// at the start of `advance` and replace its current table when publishing.
    func testMutatedCopiesOwnTheirSnapshotTables() throws {
        for (name, schedule) in try Self.schedules() {
            for advancesFirst in [true, false] {
                let label = "\(name), first mutation \(advancesFirst ? "advance" : "cell write")"
                var a = try settledPatch(schedule)
                var control = try settledPatch(schedule)

                // Holding a snapshot across a tick that changes a chunk leaves
                // one spare table, still filled, once the snapshot is released.
                try paint(&a, index: 0)
                try paint(&control, index: 0)
                var held: SimulationSnapshot? = a.snapshot
                try paint(&a, index: 1)
                try paint(&control, index: 1)
                _ = publish(&a)
                _ = publish(&control)
                withExtendedLifetime(held) {}
                held = nil
                let tables = SnapshotTables(a)
                XCTAssertEqual(tables.spares.count, 1, "\(label): spare tables")
                XCTAssertGreaterThan(try XCTUnwrap(tables.spareEntryCounts.first), 0, "\(label): spare entries")

                var b = a
                XCTAssertEqual(SnapshotTables(b).current, tables.current, "\(label): an unmutated copy shares the cache")
                if advancesFirst {
                    try paint(&b, index: 2)
                } else {
                    let emptyCell = CellPosition(x: 40, y: 40)
                    XCTAssertNotNil(b.residentChunkContent(at: Self.paintedChunk))
                    XCTAssertEqual(b.material(at: emptyCell), .empty)
                    b.set(.solid, at: emptyCell)
                }
                XCTAssertEqual(SnapshotTables(a), tables, "\(label): after the copy's first mutation")
                _ = publish(&b)
                XCTAssertEqual(SnapshotTables(a), tables, "\(label): after the copy published")
                XCTAssertNotEqual(SnapshotTables(b).current, tables.current, "\(label): the copy's current table")

                for index in 3..<6 {
                    try paint(&b, index: index)
                    _ = publish(&b)
                }
                XCTAssertEqual(SnapshotTables(a), tables, "\(label): after more ticks of the copy")
                XCTAssertNotEqual(SnapshotTables(b).current, tables.current, "\(label): the copy's current table")
                expect(publish(&a), equals: publish(&control), "\(label): original")
            }
        }
    }
}
