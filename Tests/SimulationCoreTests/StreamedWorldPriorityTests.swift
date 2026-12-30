import WorldTestSupport
import XCTest
import GamePresentation
@testable import SimulationCore

/// A camera drawable size, in pixels, and the cell view it gives.
struct PriorityView {
    let name: String
    let drawableWidth: Double
    let drawableHeight: Double

    /// 427 × 240 cells.
    static let landscape = PriorityView(name: "427x240", drawableWidth: 1_920, drawableHeight: 1_080)
    /// 427 × 267 cells.
    static let tall = PriorityView(name: "427x267", drawableWidth: 854, drawableHeight: 534)
    /// 427 × 197 cells (phone landscape).
    static let phone = PriorityView(name: "427x197", drawableWidth: 2_556, drawableHeight: 1_179)
    /// 427 × 427 cells.
    static let square = PriorityView(name: "427x427", drawableWidth: 854, drawableHeight: 854)
    /// 197 × 427 cells (phone portrait).
    static let portrait = PriorityView(name: "197x427", drawableWidth: 1_179, drawableHeight: 2_556)
}

/// The camera wiring a host uses for priority steps: one `FixtureViewport` per
/// step centered on the focus, and one `ViewportTracker.update` per step over
/// the visible range grown by `priorityKeepGap`. Each run starts with its own
/// fresh tracker.
struct PriorityCameraFixture {
    typealias Input = (visible: ChunkRegion, keep: ChunkRegion, priorities: [ChunkPosition: ChunkPriority])

    let drawableWidth: Double
    let drawableHeight: Double
    private var tracker = ViewportTracker()

    init(drawableWidth: Double = PriorityView.landscape.drawableWidth,
         drawableHeight: Double = PriorityView.landscape.drawableHeight) {
        self.drawableWidth = drawableWidth
        self.drawableHeight = drawableHeight
    }

    init(_ view: PriorityView) {
        self.init(drawableWidth: view.drawableWidth, drawableHeight: view.drawableHeight)
    }

    func viewport(_ focus: CellPosition) throws -> FixtureViewport {
        try XCTUnwrap(FixtureViewport(drawableWidth: drawableWidth, drawableHeight: drawableHeight, center: focus))
    }

    mutating func input(_ focus: CellPosition) throws -> Input {
        let viewport = try viewport(focus)
        let visible = viewport.visibleChunks
        let keep = PriorityTestSupport.grown(visible, by: StreamedWorld.priorityKeepGap)
        return (visible, keep, tracker.update(viewport: viewport, region: keep))
    }
}

extension StreamedWorld {
    mutating func recenter(on focus: CellPosition, _ input: PriorityCameraFixture.Input) throws -> StepReport {
        try recenter(on: focus, visible: input.visible, priorities: input.priorities)
    }

    mutating func advance(focus: CellPosition, _ input: PriorityCameraFixture.Input) throws -> StepReport {
        try advance(focus: focus, visible: input.visible, priorities: input.priorities)
    }

    mutating func stream(focus: CellPosition, _ input: PriorityCameraFixture.Input) throws -> StepReport {
        try stream(focus: focus, visible: input.visible, priorities: input.priorities)
    }
}

enum PriorityTestSupport {
    /// Everything a throw must leave unchanged.
    struct Fingerprint: Equatable {
        let digest: UInt64
        let stats: StreamedWorld.Stats
        let store: ModifiedChunkStore
        let focus: CellPosition?
        let tick: UInt64
        let resident: Set<ChunkPosition>
        let randomState: UInt64

        init(_ world: StreamedWorld) {
            digest = world.snapshot.digest
            stats = world.stats
            store = world.store
            focus = world.focus
            tick = world.currentTick
            resident = world.residentChunks
            randomState = world.simulation.currentRandomState
        }
    }

    static func grown(_ region: ChunkRegion, by gap: Int) -> ChunkRegion {
        ChunkRegion(x: (region.x.lowerBound - gap)...(region.x.upperBound + gap),
                    y: (region.y.lowerBound - gap)...(region.y.upperBound + gap))
    }

    /// The chunks of `region` inside `StreamedWorld.worldChunks`, in (y, x) order.
    static func inWorld(_ region: ChunkRegion) -> [ChunkPosition] {
        region.positions.filter(StreamedWorld.worldChunks.contains)
    }

    static func floorMod(_ value: Int, _ modulus: Int) -> Int {
        ((value % modulus) + modulus) % modulus
    }

    /// Full content of `chunk` as published, or all-empty when unallocated.
    static func published(_ world: StreamedWorld, _ chunk: ChunkPosition) -> ChunkSnapshot {
        world.snapshot.chunks.chunk(at: chunk)
            ?? ChunkSnapshot(position: chunk, cells: [Material](repeating: .empty, count: SimulationGrid.cellCount))
    }

    /// One tick of the `StreamingBenchmark` descent: 8 cells down, x toward
    /// the corridor centre by at most 8 cells.
    static func descentStep(from focus: CellPosition, generator: StreamedWorldGenerator) -> CellPosition {
        let step = StreamedWorld.maxFocusStepPerTick
        let y = max(StreamedWorld.worldCells.minY, focus.y - step)
        let target = generator.corridorCenterX(atY: y)
        return CellPosition(x: focus.x + max(-step, min(step, target - focus.x)), y: y)
    }

    static func clampedToWorld(_ cell: CellPosition) -> CellPosition {
        let cells = StreamedWorld.worldCells
        return CellPosition(x: min(cells.maxX, max(cells.minX, cell.x)), y: min(cells.maxY, max(cells.minY, cell.y)))
    }
}

/// Priority-driven residency of the streamed world: input validation, the
/// install order and band rules, hysteresis, visibility at the declared camera
/// speed, and what survives an eviction and return.
final class StreamedWorldPriorityTests: XCTestCase {
    private typealias Support = PriorityTestSupport
    private let seed: UInt64 = DailyWorld.seed
    /// A focus in band 0, away from the world edges.
    private let home = CellPosition(x: 4_000, y: -3_000)

    private func assertThrows(_ expected: StreamedWorldError, _ world: inout StreamedWorld,
                              file: StaticString = #filePath, line: UInt = #line,
                              _ call: (inout StreamedWorld) throws -> Void) {
        let before = Support.Fingerprint(world)
        XCTAssertThrowsError(try call(&world), file: file, line: line) { error in
            XCTAssertEqual(error as? StreamedWorldError, expected, file: file, line: line)
        }
        XCTAssertEqual(Support.Fingerprint(world), before, "state changed after \(expected)", file: file, line: line)
    }

    private func startedWorld(_ camera: inout PriorityCameraFixture) throws -> StreamedWorld {
        var world = try StreamedWorld(seed: seed)
        _ = try world.recenter(on: home, try camera.input(home))
        return world
    }

    // MARK: - AC2: invalid input leaves the world unchanged

    func testPriorityStepVisibleOutsideWorldInvalidInputLeavesWorldUnchanged() throws {
        var camera = PriorityCameraFixture()
        var world = try startedWorld(&camera)
        var fresh = try StreamedWorld(seed: seed)
        let priorities = try camera.input(home).priorities
        let center = ChunkPosition(cell: home)
        let outside = ChunkRegion(x: 300...308, y: 2...7)
        let missingFocus = ChunkRegion(x: (center.x + 1)...(center.x + 4), y: (center.y - 2)...(center.y + 2))
        let wider = ChunkRegion(x: (center.x - 5)...(center.x + 4), y: (center.y - 2)...(center.y + 2))
        let taller = ChunkRegion(x: (center.x - 4)...(center.x + 4), y: (center.y - 2)...(center.y + 5))
        for region in [outside, missingFocus, wider, taller] {
            let expected = StreamedWorldError.invalidVisibleRegion(region)
            assertThrows(expected, &world) { _ = try $0.recenter(on: home, visible: region, priorities: priorities) }
            assertThrows(expected, &world) { _ = try $0.stream(focus: home, visible: region, priorities: priorities) }
            assertThrows(expected, &world) { _ = try $0.advance(focus: home, visible: region, priorities: priorities) }
            assertThrows(expected, &fresh) { _ = try $0.stream(focus: home, visible: region, priorities: priorities) }
        }
    }

    func testPriorityStepFocusStepTooLargeInvalidInputLeavesWorldUnchanged() throws {
        var camera = PriorityCameraFixture()
        var world = try startedWorld(&camera)
        var fresh = try StreamedWorld(seed: seed)
        for (dx, dy) in [(9, 0), (0, 9), (-9, -9)] {
            let next = CellPosition(x: home.x + dx, y: home.y + dy)
            let input = try camera.input(next)
            assertThrows(.focusStepTooLarge(from: home, to: next), &world) { _ = try $0.advance(focus: next, input) }
            assertThrows(.focusStepTooLarge(from: home, to: next), &world) { _ = try $0.stream(focus: next, input) }
        }
        for cell in [CellPosition(x: -1, y: -100), CellPosition(x: 16_384, y: -100),
                     CellPosition(x: 100, y: 0), CellPosition(x: 100, y: -32_769)] {
            let input = try camera.input(cell)
            assertThrows(.focusOutsideWorld(cell), &world) { _ = try $0.recenter(on: cell, input) }
            assertThrows(.focusOutsideWorld(cell), &fresh) { _ = try $0.recenter(on: cell, input) }
            assertThrows(.focusOutsideWorld(cell), &fresh) { _ = try $0.stream(focus: cell, input) }
        }
    }

    func testPriorityStepVisibleChunkNotCriticalInvalidInputLeavesWorldUnchanged() throws {
        var camera = PriorityCameraFixture()
        var world = try startedWorld(&camera)
        let input = try camera.input(home)
        let visible = input.visible
        let first = ChunkPosition(x: visible.x.lowerBound, y: visible.y.lowerBound)
        let middle = ChunkPosition(x: visible.x.lowerBound + visible.width / 2,
                                   y: visible.y.lowerBound + visible.height / 2)
        var missing = input.priorities
        missing[first] = nil
        var high = input.priorities
        high[middle] = .high
        // Two offenders: the first in (y, x) order is reported, not the first in x.
        let earlier = ChunkPosition(x: visible.x.lowerBound + 3, y: visible.y.lowerBound)
        let later = ChunkPosition(x: visible.x.lowerBound, y: visible.y.lowerBound + 1)
        var two = input.priorities
        two[later] = .frozen
        two[earlier] = .low
        let cases: [(map: [ChunkPosition: ChunkPriority], offender: ChunkPosition)] = [
            (missing, first), (high, middle), (two, earlier), ([:], first),
        ]
        for (map, offender) in cases {
            let expected = StreamedWorldError.visibleChunkNotCritical(offender)
            assertThrows(expected, &world) { _ = try $0.recenter(on: home, visible: visible, priorities: map) }
            assertThrows(expected, &world) { _ = try $0.stream(focus: home, visible: visible, priorities: map) }
            assertThrows(expected, &world) { _ = try $0.advance(focus: home, visible: visible, priorities: map) }
        }
    }

    func testPriorityStepNotStartedInvalidInputLeavesWorldUnchanged() throws {
        var camera = PriorityCameraFixture()
        var fresh = try StreamedWorld(seed: seed)
        let input = try camera.input(home)
        assertThrows(.notStarted, &fresh) { _ = try $0.advance(focus: home, input) }
    }

    func testPriorityAdvanceWithNonResidentSimulatedRegionThrowsWithoutChange() throws {
        var camera = PriorityCameraFixture()
        var world = try StreamedWorld(seed: seed)
        let input = try camera.input(home)
        _ = try world.stream(focus: home, input)
        let window = Support.inWorld(StreamedWorld.chunkWindow(around: home, radius: StreamedWorld.simulatedRadius))
        let missing = window.first { !world.residentChunks.contains($0) }
        XCTAssertNotNil(missing, "one budgeted step must leave the simulated window partly non-resident")
        let expected = try XCTUnwrap(missing)
        assertThrows(.activeRegionNotResident(expected), &world) { _ = try $0.advance(focus: home, input) }
    }

    func testPriorityRecenterWithPendingCommandsInvalidInputLeavesWorldUnchanged() throws {
        var camera = PriorityCameraFixture()
        let input = try camera.input(home)
        var commanded = try startedWorld(&camera)
        try commanded.enqueue(SimulationCommand(tick: commanded.currentTick + 1, position: home, material: .sand))
        assertThrows(.commandsPending, &commanded) { _ = try $0.recenter(on: home, input) }
        var exploding = try startedWorld(&camera)
        try exploding.queueExplosion(ExplosionInput(center: home, radius: 4, power: 50))
        assertThrows(.commandsPending, &exploding) { _ = try $0.recenter(on: home, input) }
    }

    func testPriorityStepCeilingExceededLeavesWorldUnchanged() throws {
        var camera = PriorityCameraFixture()
        var world = try StreamedWorld(seed: seed, installBudgetPerTick: 4,
                                      ceilings: .init(generationChunks: 16, simulationChunks: 100, cells: 4_194_304),
                                      workers: 1)
        let input = try camera.input(home)
        let planned = Support.inWorld(Support.grown(input.visible, by: StreamedWorld.priorityLoadGap)).count
        let before = Support.Fingerprint(world)
        XCTAssertThrowsError(try world.recenter(on: home, input)) { error in
            guard case .ceilingExceeded(let stats)? = error as? StreamedWorldError else {
                return XCTFail("expected ceilingExceeded, got \(error)")
            }
            XCTAssertEqual(stats.residentSimulationChunks, planned)
            XCTAssertEqual(stats.residentCells, planned * 4_096)
        }
        XCTAssertEqual(Support.Fingerprint(world), before)
        XCTAssertEqual(world.stats.allocatedSimulationChunks, 0)
    }

    // MARK: - AC3: what installs, in which order

    func testLowAndFrozenEntriesNeverInstall() throws {
        // Away from the edges, and at the top-left corner where the view
        // reaches past the world.
        for focus in [home, CellPosition(x: 8, y: -8)] {
            let camera = PriorityCameraFixture()
            let visible = try camera.viewport(focus).visibleChunks
            var map: [ChunkPosition: ChunkPriority] = [:]
            for position in Support.grown(visible, by: 6).positions {
                if StreamedWorld.chunkGap(position, to: visible) == 0 {
                    map[position] = .critical
                } else {
                    map[position] = (position.x + position.y) & 1 == 0 ? .low : .frozen
                }
            }
            // Critical entries the rule ignores: beyond the load gap, and outside the world.
            map[ChunkPosition(x: visible.x.upperBound + 6, y: visible.y.lowerBound)] = .critical
            map[ChunkPosition(x: visible.x.upperBound, y: visible.y.lowerBound - 6)] = .critical
            for outside in [ChunkPosition(x: -1, y: -1), ChunkPosition(x: 256, y: -100),
                            ChunkPosition(x: 10, y: 0), ChunkPosition(x: 10, y: -513)] {
                map[outside] = .critical
            }
            var world = try StreamedWorld(seed: seed)
            let report = try world.recenter(on: focus, visible: visible, priorities: map)
            let expected = Set(Support.inWorld(visible))
            XCTAssertEqual(Set(report.installed), expected, "focus \(focus)")
            XCTAssertEqual(report.installed.count, expected.count, "focus \(focus)")
            XCTAssertEqual(world.residentChunks, expected, "focus \(focus)")
        }
    }

    private func assertPriorityOrder(_ world: StreamedWorld, _ report: StreamedWorld.StepReport,
                                     _ input: PriorityCameraFixture.Input, step: Int,
                                     file: StaticString = #filePath, line: UInt = #line) {
        let map = input.priorities
        func key(_ position: ChunkPosition) -> (Int, Int, Int, Int) {
            (map[position] == .critical ? 0 : 1, StreamedWorld.chunkGap(position, to: input.visible),
             position.y, position.x)
        }
        let installed = report.installed
        XCTAssertLessThanOrEqual(installed.count, StreamedWorld.maxPriorityInstallsPerTick, "step \(step)",
                                 file: file, line: line)
        for position in installed {
            XCTAssertTrue(StreamedWorld.worldChunks.contains(position), "step \(step): \(position) outside world",
                          file: file, line: line)
            XCTAssertTrue(map[position] == .critical || map[position] == .high,
                          "step \(step): \(position) is \(String(describing: map[position]))", file: file, line: line)
            XCTAssertLessThanOrEqual(StreamedWorld.chunkGap(position, to: input.visible), StreamedWorld.priorityLoadGap,
                                     "step \(step): \(position)", file: file, line: line)
        }
        for (a, b) in zip(installed, installed.dropFirst()) where !(key(a) < key(b)) {
            XCTFail("step \(step): \(a) installed before \(b)", file: file, line: line)
        }
        let wanted = map.filter { StreamedWorld.worldChunks.contains($0.key) && ($0.value == .critical || $0.value == .high) }
        if installed.count < StreamedWorld.maxPriorityInstallsPerTick {
            XCTAssertTrue(wanted.keys.allSatisfy(world.isResident),
                          "step \(step): a short step left a wanted chunk out", file: file, line: line)
        }
        if installed.contains(where: { map[$0] == .high }) {
            XCTAssertTrue(wanted.filter { $0.value == .critical }.keys.allSatisfy(world.isResident),
                          "step \(step): a high chunk installed before a critical one", file: file, line: line)
        }
    }

    func testPriorityInstallsCriticalThenHighInGapOrderOnDescentAndPan() throws {
        var camera = PriorityCameraFixture()
        var world = try StreamedWorld(seed: seed)
        let generator = world.generator
        var focus = CellPosition(x: generator.corridorCenterX(atY: -1), y: -1)
        var fillSteps = 0
        while true {
            let input = try camera.input(focus)
            let report = try world.stream(focus: focus, input)
            assertPriorityOrder(world, report, input, step: fillSteps)
            fillSteps += 1
            if report.installed.count < StreamedWorld.maxPriorityInstallsPerTick { break }
            guard fillSteps < 64 else { return XCTFail("the fill never drained") }
        }
        XCTAssertGreaterThan(fillSteps, 1, "the fill takes several capped steps")
        for step in 1...500 {
            focus = step <= 300
                ? Support.descentStep(from: focus, generator: generator)
                : Support.clampedToWorld(CellPosition(x: focus.x + 8, y: focus.y))
            let input = try camera.input(focus)
            let report = try world.advance(focus: focus, input)
            assertPriorityOrder(world, report, input, step: step)
        }
    }

    func testTrackerBandsMatchPriorityGaps() throws {
        for view in [PriorityView.landscape, .tall, .phone, .square] {
            let camera = PriorityCameraFixture(view)
            var tracker = ViewportTracker()
            var center = home
            for step in 0..<8 {
                let viewport = try camera.viewport(center)
                let visible = viewport.visibleChunks
                let region = Support.grown(visible, by: 6)
                let map = tracker.update(viewport: viewport, region: region)
                XCTAssertEqual(map.count, region.chunkCount)
                for (position, priority) in map {
                    let gap = StreamedWorld.chunkGap(position, to: visible)
                    let loads = priority == .critical || priority == .high
                    if loads != (gap <= StreamedWorld.priorityLoadGap) || (priority == .critical) != (gap <= 1) {
                        XCTFail("\(view.name) step \(step): \(position) at gap \(gap) is \(priority)")
                    }
                }
                center = CellPosition(x: center.x + 8, y: center.y - 8)
            }
        }
    }

    // MARK: - AC4: hysteresis

    func testOneChunkOscillationCausesNoChurn() throws {
        let base = CellPosition(x: 4_055, y: -3_078)
        XCTAssertEqual(Support.floorMod(base.x - 213, 64), 2)
        XCTAssertEqual(Support.floorMod(base.y - 120, 64), 2)
        let moved = CellPosition(x: base.x - 4, y: base.y - 4)
        var camera = PriorityCameraFixture()
        let atBase = try camera.viewport(base).visibleChunks
        let atMoved = try camera.viewport(moved).visibleChunks
        XCTAssertEqual(atMoved.x.lowerBound, atBase.x.lowerBound - 1)
        XCTAssertEqual(atMoved.y.lowerBound, atBase.y.lowerBound - 1)
        XCTAssertEqual(atMoved.x.upperBound, atBase.x.upperBound)
        XCTAssertEqual(atMoved.y.upperBound, atBase.y.upperBound)

        var world = try StreamedWorld(seed: seed)
        _ = try world.recenter(on: base, try camera.input(base))
        var installs = 0
        for step in 1...400 {
            let focus = step % 2 == 1 ? moved : base
            let report = try world.stream(focus: focus, try camera.input(focus))
            XCTAssertEqual(report.evicted, [], "step \(step)")
            if step > 8 {
                XCTAssertEqual(report.installed, [], "step \(step)")
            }
            installs += report.installed.count
        }
        XCTAssertGreaterThan(installs, 0, "the lower bounds' new chunks install")
    }

    func testChunkEvictedOnlyBeyondKeepGap() throws {
        var camera = PriorityCameraFixture()
        var world = try startedWorld(&camera)
        var focus = home
        var evictions = 0
        for step in 1...320 {
            let before = world.residentChunks
            focus = CellPosition(x: focus.x + (step <= 160 ? 8 : -8), y: focus.y)
            let input = try camera.input(focus)
            let report = try world.stream(focus: focus, input)
            let keepGap = StreamedWorld.priorityKeepGap
            for position in report.evicted where StreamedWorld.chunkGap(position, to: input.visible) != keepGap + 1 {
                XCTFail("step \(step): \(position) evicted at gap \(StreamedWorld.chunkGap(position, to: input.visible))")
            }
            XCTAssertTrue(world.residentChunks.allSatisfy { StreamedWorld.chunkGap($0, to: input.visible) <= keepGap },
                          "step \(step): a chunk beyond the keep gap stayed")
            XCTAssertTrue(before.filter { StreamedWorld.chunkGap($0, to: input.visible) <= keepGap }
                .allSatisfy(world.isResident), "step \(step): a chunk within the keep gap was lost")
            evictions += report.evicted.count
        }
        XCTAssertGreaterThan(evictions, 0)
    }

    // MARK: - AC5: visibility at the declared camera speed

    /// Every in-world visible chunk and every chunk of the simulated window
    /// around `focus` is resident.
    private func assertProtectedResident(_ world: StreamedWorld, visible: ChunkRegion, focus: CellPosition,
                                         _ label: @autoclosure () -> String,
                                         file: StaticString = #filePath, line: UInt = #line) -> Bool {
        let window = StreamedWorld.chunkWindow(around: focus, radius: StreamedWorld.simulatedRadius)
        XCTAssertEqual(world.simulatedRegion, window, label(), file: file, line: line)
        for position in Support.inWorld(visible) + window.positions where !world.isResident(position) {
            XCTFail("\(label()): \(position) not resident", file: file, line: line)
            return false
        }
        return true
    }

    func testPriorityVisibleAndSimulatedResidentAtMaxSpeed_Descent() throws {
        for view in [PriorityView.landscape, .tall, .phone] {
            var camera = PriorityCameraFixture(view)
            var world = try StreamedWorld(seed: seed)
            let generator = world.generator
            var focus = CellPosition(x: generator.corridorCenterX(atY: -1), y: -1)
            _ = try world.recenter(on: focus, try camera.input(focus))
            for tick in 1...600 {
                focus = Support.descentStep(from: focus, generator: generator)
                let input = try camera.input(focus)
                _ = try world.advance(focus: focus, input)
                guard assertProtectedResident(world, visible: input.visible, focus: focus,
                                              "\(view.name) tick \(tick)") else { break }
            }
        }
    }

    func testPriorityVisibleAndSimulatedResidentAtMaxSpeed_Pan() throws {
        for view in [PriorityView.landscape, .tall, .phone] {
            var camera = PriorityCameraFixture(view)
            var world = try StreamedWorld(seed: seed)
            var focus = CellPosition(x: 2_000, y: -9_000)
            _ = try world.recenter(on: focus, try camera.input(focus))
            for tick in 1...600 {
                focus = tick <= 400
                    ? CellPosition(x: focus.x + 8, y: focus.y)
                    : CellPosition(x: focus.x + 8, y: focus.y - 8)
                let input = try camera.input(focus)
                _ = try world.advance(focus: focus, input)
                guard assertProtectedResident(world, visible: input.visible, focus: focus,
                                              "\(view.name) tick \(tick)") else { break }
            }
        }
    }

    func testPriorityVisibleResidentOnRandomWalkAtMaxSpeed() throws {
        for view in [PriorityView.square, .portrait] {
            var camera = PriorityCameraFixture(view)
            var world = try StreamedWorld(seed: seed)
            var focus = CellPosition(x: 300, y: -300)
            _ = try world.recenter(on: focus, try camera.input(focus))
            var shuffler = DeterministicShuffler(seed: 0xBEEF)
            for step in 1...2_000 {
                let dx = Int(shuffler.next() % 17) - 8
                let dy = Int(shuffler.next() % 17) - 8
                focus = Support.clampedToWorld(CellPosition(x: focus.x + dx, y: focus.y + dy))
                let input = try camera.input(focus)
                _ = try world.stream(focus: focus, input)
                guard assertProtectedResident(world, visible: input.visible, focus: focus,
                                              "\(view.name) step \(step)") else { break }
            }
        }
    }

    /// The §6 inequality over the guarantee's domain (both camera edges
    /// 130...427 cells): the cap covers the install growth of every backlog
    /// run shorter than the lead time, and the protected set lies within the
    /// visible range grown by r.
    func testPriorityVisibilityInequalityHolds() throws {
        let side = Simulation.chunkWidth
        let speed = StreamedWorld.maxFocusStepPerTick
        let loadGap = StreamedWorld.priorityLoadGap
        let keepGap = StreamedWorld.priorityKeepGap
        let cap = StreamedWorld.maxPriorityInstallsPerTick
        XCTAssertEqual(side, 64)
        func radius(_ minEdge: Int) -> Int { minEdge >= 258 ? 2 : 3 }
        func leadTime(_ r: Int) -> Int { (side * (loadGap - r) - 7 + speed - 1) / speed }
        XCTAssertEqual(leadTime(2), 16)
        XCTAssertEqual(leadTime(3), 8)
        func growth(_ width: Int, _ height: Int, ticks n: Int) -> Int {
            func upper(_ edge: Int) -> Int { (edge + speed * n + 62) / side + 1 }
            func settled(_ edge: Int) -> Int { (edge + side - 1) / side }
            let shell = 2 * loadGap
            return (upper(width) + shell) * (upper(height) + shell) - (settled(width) + shell) * (settled(height) + shell)
        }
        XCTAssertEqual(growth(427, 427, ticks: 16), 99)
        XCTAssertEqual(growth(427, 267, ticks: 16), 93)
        XCTAssertEqual(growth(427, 240, ticks: 8), 58)
        XCTAssertEqual(growth(427, 197, ticks: 8), 58)
        var worst = (r2: 0, r3: 0)
        for width in 130...StreamedRun.viewEdgeCells {
            for height in 130...StreamedRun.viewEdgeCells {
                let r = radius(min(width, height))
                let n = leadTime(r)
                let grown = growth(width, height, ticks: n)
                if r == 2 { worst.r2 = max(worst.r2, grown) } else { worst.r3 = max(worst.r3, grown) }
                if grown > n * cap {
                    XCTFail("\(width)x\(height): growth \(grown) over \(n) ticks exceeds \(n * cap)")
                    return
                }
            }
        }
        XCTAssertEqual(worst.r2, 99)
        XCTAssertEqual(worst.r3, 58)
        XCTAssertGreaterThanOrEqual(keepGap, loadGap + 1)
        let span = 2 * StreamedWorld.visibleRadius + 1 + 2 * keepGap
        XCTAssertLessThanOrEqual(span, 25)
        XCTAssertLessThanOrEqual(span * span * SimulationGrid.cellCount, StreamedWorld.maxResidentCells)

        let base = CellPosition(x: 64 * 100, y: -64 * 100)
        let edges = [130, 197, 240, 257, 258, 267, StreamedRun.viewEdgeCells]
        for width in edges {
            for height in edges {
                let r = radius(min(width, height))
                for offsetY in 0..<side {
                    for offsetX in 0..<side {
                        let focus = CellPosition(x: base.x + offsetX, y: base.y + offsetY)
                        let viewport = try XCTUnwrap(FixtureViewport(
                            drawableWidth: Double(width), drawableHeight: Double(height), center: focus,
                            longEdgeCells: max(width, height)))
                        guard viewport.columns == width, viewport.rows == height else {
                            return XCTFail("\(width)x\(height): viewport is \(viewport.columns)x\(viewport.rows)")
                        }
                        let visible = viewport.visibleChunks
                        let center = ChunkPosition(cell: focus)
                        let radiusWindow = Support.grown(ChunkRegion(x: center.x...center.x, y: center.y...center.y),
                                                         by: StreamedWorld.visibleRadius)
                        let protected = Support.grown(visible, by: r)
                        let inside = radiusWindow.x.contains(visible.x.lowerBound)
                            && radiusWindow.x.contains(visible.x.upperBound)
                            && radiusWindow.y.contains(visible.y.lowerBound)
                            && radiusWindow.y.contains(visible.y.upperBound)
                        let covered = protected.x.contains(radiusWindow.x.lowerBound)
                            && protected.x.contains(radiusWindow.x.upperBound)
                            && protected.y.contains(radiusWindow.y.lowerBound)
                            && protected.y.contains(radiusWindow.y.upperBound)
                        if !inside || !covered {
                            XCTFail("\(width)x\(height) at \(focus): visible \(visible), inside \(inside), covered \(covered)")
                            return
                        }
                    }
                }
            }
        }
    }

    // MARK: - AC6: eviction and return

    private func assertSameContent(_ actual: ChunkSnapshot, _ expected: ChunkSnapshot, _ message: String,
                                   file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertEqual(actual.position, expected.position, file: file, line: line)
        XCTAssertTrue(actual.cells == expected.cells, "\(message): cells differ", file: file, line: line)
        XCTAssertTrue(actual.thermalStates == expected.thermalStates, "\(message): thermal differs",
                      file: file, line: line)
        XCTAssertTrue(actual.velocityYQ8 == expected.velocityYQ8, "\(message): velocity differs",
                      file: file, line: line)
        XCTAssertTrue(actual.travelRemainderQ8 == expected.travelRemainderQ8, "\(message): remainder differs",
                      file: file, line: line)
    }

    /// Streams x += 8 from `focus` until `done` holds for the union of the
    /// reports (at most 200 steps); returns the path taken.
    private func streamAway(_ world: inout StreamedWorld, _ camera: inout PriorityCameraFixture, from focus: CellPosition,
                            until done: ([StreamedWorld.StepReport]) -> Bool) throws -> [CellPosition] {
        var path: [CellPosition] = []
        var reports: [StreamedWorld.StepReport] = []
        var current = focus
        while !done(reports) {
            guard path.count < 200 else {
                XCTFail("not done after 200 steps")
                break
            }
            current = CellPosition(x: current.x + 8, y: current.y)
            reports.append(try world.stream(focus: current, try camera.input(current)))
            path.append(current)
        }
        return path
    }

    /// Streams back along `path` reversed to `focus`, then in place, until
    /// `done` holds for the union of the reports (at most 64 steps in place).
    private func streamBack(_ world: inout StreamedWorld, _ camera: inout PriorityCameraFixture, along path: [CellPosition],
                            to focus: CellPosition,
                            until done: ([StreamedWorld.StepReport]) -> Bool) throws -> [StreamedWorld.StepReport] {
        var reports: [StreamedWorld.StepReport] = []
        let route = Array(path.reversed().dropFirst()) + [focus]
        for position in route {
            reports.append(try world.stream(focus: position, try camera.input(position)))
        }
        var extra = 0
        while !done(reports) {
            guard extra < 64 else {
                XCTFail("not done after 64 steps in place")
                break
            }
            reports.append(try world.stream(focus: focus, try camera.input(focus)))
            extra += 1
        }
        return reports
    }

    func testPriorityDrivenModifiedChunkSurvivesEvictionAndReturn() throws {
        var camera = PriorityCameraFixture()
        var world = try StreamedWorld(seed: seed)
        let generator = world.generator
        let y = -3_000
        let focus = CellPosition(x: generator.corridorCenterX(atY: y), y: y)
        _ = try world.recenter(on: focus, try camera.input(focus))
        // A sand stroke on the corridor, and 128 cells east a sand patch on a
        // rock floor with a blast in it, all applied in one tick:
        // - Two chunks are always flagged: every command write sets its cell
        //   and marks its chunk outside the material pass, same-material
        //   writes included, so the floor flags its chunk even on rock. The
        //   stroke spans x focus.x - 10...+10 and the patch and floor
        //   focus.x + 123...+133; the gap is wider than a 64-cell chunk, so
        //   the two share no chunk for any corridor x.
        // - The patch is simulated: the corridor center is 8,192 +/- 640, so
        //   the patch is inside the world, and its far edge is at most 3
        //   chunks from the focus chunk, inside `simulatedRadius` (4).
        // - A modified chunk holds heat: commands apply at the start of the
        //   tick and pending explosions after the material pass, so the blast
        //   meets the patch. Sand (hardness 30) mostly breaks, and a broken
        //   sand cell becomes burning fire (heat 300) on 30% of rolls, which
        //   lives 32 ticks, so it still burns after 3 ticks.
        // - The blast stays in the flagged chunks: it spans y -3,002...-2,990,
        //   inside chunk row -47, and x stays within the patch's columns. The
        //   rolls are deterministic per seed.
        // 21 + 11 + 81 = 113 commands, within `maxSpellCommandsPerTick`.
        let tick = world.currentTick + 1
        let patchX = focus.x + 128
        var commands: [SimulationCommand] = []
        for x in (focus.x - 10)...(focus.x + 10) {
            commands.append(SimulationCommand(tick: tick, position: CellPosition(x: x, y: y), material: .sand))
        }
        for x in (patchX - 5)...(patchX + 5) {
            commands.append(SimulationCommand(tick: tick, position: CellPosition(x: x, y: y - 1), material: .solid))
        }
        for patchY in y...(y + 8) {
            for x in (patchX - 4)...(patchX + 4) {
                commands.append(SimulationCommand(tick: tick, position: CellPosition(x: x, y: patchY), material: .sand))
            }
        }
        for command in commands {
            try world.enqueue(command)
        }
        try world.queueExplosion(ExplosionInput(center: CellPosition(x: patchX, y: y + 4), radius: 6, power: 100))
        for _ in 0..<3 {
            _ = try world.advance(focus: focus, try camera.input(focus))
        }
        let modified = world.residentChunks.filter { world.simulation.isExternallyModified($0) }
            .sorted { ($0.y, $0.x) < ($1.y, $1.x) }
        XCTAssertGreaterThanOrEqual(modified.count, 2, "the stroke and the patch flag chunks")
        let recorded = modified.map { Support.published(world, $0) }
        XCTAssertTrue(recorded.contains { $0.thermalStates.contains { $0 != .zero } }, "a modified chunk holds heat")

        let path = try streamAway(&world, &camera, from: focus) { reports in
            Set(modified).isSubset(of: Set(reports.flatMap(\.stored)))
        }
        for expected in recorded {
            let stored = try XCTUnwrap(world.store.chunk(at: expected.position))
            assertSameContent(stored, expected, "stored vs evicted")
        }
        _ = try streamBack(&world, &camera, along: path, to: focus) { reports in
            Set(modified).isSubset(of: Set(reports.flatMap(\.installedFromStore)))
        }
        for expected in recorded {
            assertSameContent(Support.published(world, expected.position), expected, "reload vs evicted")
            XCTAssertTrue(world.simulation.isExternallyModified(expected.position), "reloaded chunk stays flagged")
            XCTAssertNil(world.store.chunk(at: expected.position), "reloaded chunk left the store")
        }
    }

    func testUnmodifiedChunkRegeneratesIdentically() throws {
        var camera = PriorityCameraFixture(.tall)
        var world = try startedWorld(&camera)
        let center = ChunkPosition(cell: home)
        let visible = try camera.viewport(home).visibleChunks
        let watched = ChunkPosition(x: center.x, y: center.y + 5)
        XCTAssertTrue((2...3).contains(StreamedWorld.chunkGap(watched, to: visible)))
        XCTAssertFalse(try XCTUnwrap(world.simulatedRegion).contains(watched))
        XCTAssertTrue(world.isResident(watched))
        for _ in 0..<4 {
            _ = try world.advance(focus: home, try camera.input(home))
        }
        var reports: [StreamedWorld.StepReport] = []
        let path = try streamAway(&world, &camera, from: home) { away in
            reports = away
            return away.contains { $0.evicted.contains(watched) }
        }
        reports += try streamBack(&world, &camera, along: path, to: home) { back in
            back.contains { $0.installed.contains(watched) }
        }
        XCTAssertFalse(reports.contains { $0.stored.contains(watched) }, "an unmodified chunk is never stored")
        XCTAssertFalse(reports.contains { $0.installedFromStore.contains(watched) })
        XCTAssertTrue(world.isResident(watched))
        let fresh = world.generator.simulationChunkContent(at: watched)
        assertSameContent(Support.published(world, watched), fresh, "reload vs fresh generation")
    }
}
