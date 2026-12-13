import XCTest
@testable import SimulationCore

/// Scripts, step records and the mode runner of `StreamedPregenerationTests`.
enum StreamedPregenerationSupport {
    static let seed = StreamedWorldReplayTests.seed
    /// A focus in band 0, at least 8 chunks from every world edge.
    static let home = CellPosition(x: 4_000, y: -3_000)

    /// Deadline of a test wait; the core reads no clock, the caller picks it.
    static func deadline() -> Date {
        Date(timeIntervalSinceNow: 60)
    }

    /// The window of `wantedRadius` around `focus` in plan order (distance, y, x).
    static func planOrder(around focus: CellPosition) -> [ChunkPosition] {
        let center = ChunkPosition(cell: focus)
        func distance(_ position: ChunkPosition) -> Int {
            max(abs(position.x - center.x), abs(position.y - center.y))
        }
        return StreamedWorld.chunkWindow(around: focus, radius: StreamedWorld.wantedRadius).positions.sorted {
            (distance($0), $0.y, $0.x) < (distance($1), $1.y, $1.x)
        }
    }

    // MARK: Scripts

    /// One call of a script, after queueing sand at `sandBefore` for the next tick.
    struct Step {
        enum Call {
            case recenter(CellPosition)
            case advance(CellPosition)
            case stream(CellPosition)
            case priorityRecenter(CellPosition)
            case priorityAdvance(CellPosition)
        }

        let call: Call
        var sandBefore: [CellPosition] = []

        /// Whether the step is a recenter, which may evict any chunk.
        var isJump: Bool {
            switch call {
            case .recenter, .priorityRecenter: true
            case .advance, .stream, .priorityAdvance: false
            }
        }
    }

    /// Performs script steps; priority steps share one fresh camera fixture.
    struct Driver {
        private var camera = PriorityCameraFixture()
        /// The visible range of the last priority step; nil after a focus step.
        private(set) var lastVisible: ChunkRegion?

        mutating func perform(_ step: Step, on world: inout StreamedWorld) throws -> StreamedWorld.StepReport {
            for cell in step.sandBefore {
                try world.enqueue(SimulationCommand(tick: world.currentTick + 1, position: cell, material: .sand))
            }
            lastVisible = nil
            switch step.call {
            case .recenter(let focus):
                return try world.recenter(on: focus)
            case .advance(let focus):
                return try world.advance(focus: focus)
            case .stream(let focus):
                return try world.stream(focus: focus)
            case .priorityRecenter(let focus):
                let input = try camera.input(focus)
                lastVisible = input.visible
                return try world.recenter(on: focus, input)
            case .priorityAdvance(let focus):
                let input = try camera.input(focus)
                lastVisible = input.visible
                return try world.advance(focus: focus, input)
            }
        }
    }

    /// Script A, `StreamedWorldReplayTests`' focus script: a sand stroke over
    /// chunks (31, -64) and (32, -64), 132 diagonal advances that evict them
    /// into the store, and a recenter back that reloads them.
    static func focusScript() -> [Step] {
        let start = StreamedWorldReplayTests.start
        var steps = [Step(call: .recenter(start)), Step(call: .advance(start)),
                     Step(call: .advance(start),
                          sandBefore: (2_028...2_068).map { CellPosition(x: $0, y: -4_060) })]
        var focus = start
        for _ in 0..<132 {
            focus = CellPosition(x: focus.x + 8, y: focus.y - 8)
            steps.append(Step(call: .advance(focus)))
        }
        steps.append(Step(call: .recenter(start)))
        steps.append(contentsOf: repeatElement(Step(call: .advance(start)), count: 16))
        return steps
    }

    /// Script B: a far priority recenter on the guide corridor, a 160-tick
    /// corridor descent, then `panTicks` ticks right and back left (a reversal).
    static func priorityScript(generator: StreamedWorldGenerator, panTicks: Int = 48) -> [Step] {
        let startY = -2_048
        var focus = CellPosition(x: generator.corridorCenterX(atY: startY), y: startY)
        var steps = [Step(call: .priorityRecenter(focus))]
        for _ in 0..<160 {
            focus = PriorityTestSupport.descentStep(from: focus, generator: generator)
            steps.append(Step(call: .priorityAdvance(focus)))
        }
        for dx in [StreamedWorld.maxFocusStepPerTick, -StreamedWorld.maxFocusStepPerTick] {
            for _ in 0..<panTicks {
                focus = CellPosition(x: focus.x + dx, y: focus.y)
                steps.append(Step(call: .priorityAdvance(focus)))
            }
        }
        return steps
    }

    // MARK: Records

    /// One step's comparable state.
    struct Record: Equatable {
        let tick: UInt64
        let randomState: UInt64
        let dirty: Set<ChunkPosition>
        let removed: Set<ChunkPosition>
        let report: StreamedWorld.StepReport
        /// The snapshot digest, on the steps `run` digests; nil on the others.
        let digest: UInt64?

        init(_ world: StreamedWorld, _ report: StreamedWorld.StepReport, digested: Bool) {
            tick = world.currentTick
            randomState = world.simulation.currentRandomState
            dirty = world.simulation.currentDirtyChunks
            removed = world.simulation.currentRemovedChunks
            self.report = report
            digest = digested ? world.snapshot.digest : nil
        }
    }

    /// How a run uses pre-generation.
    enum Mode: String {
        /// `pregeneration: false`.
        case off
        /// Default world, workers never held.
        case on
        /// Default world in cycles of 8 steps: gate held for the cycle (the
        /// first step's workers parked), then opened and drained.
        case delayed
    }

    /// Runs `steps` on a fresh world in `mode`; returns every step's record
    /// and the world, with no worker held or running.
    ///
    /// The snapshot digest, which costs about 20 times a step (far more under
    /// ThreadSanitizer), is taken on the last step of every 8-step cycle, the
    /// last step and every step before a jump. Without a jump an installed
    /// chunk stays resident for more than 8 steps (eviction lies at least one
    /// 64-cell chunk beyond the install band, and the focus moves at most 8
    /// cells a step), so every installed chunk is in some digest. The slow
    /// tier (`NOIRPX_SLOW_TESTS=1`, set by `checks.sh --full`) takes the
    /// digest on every step.
    static func run(_ steps: [Step], mode: Mode, seed: UInt64 = seed,
                    file: StaticString = #filePath, line: UInt = #line)
        throws -> (records: [Record], world: StreamedWorld) {
        var world = try StreamedWorld(seed: seed, pregeneration: mode != .off)
        let core = world.pregenerator?.core
        XCTAssertEqual(core == nil, mode == .off, "\(mode)", file: file, line: line)
        var driver = Driver()
        var records: [Record] = []
        let cycle = 8
        for (index, step) in steps.enumerated() {
            if mode == .delayed, index % cycle == 0 {
                core?.hold()
            }
            let report = try driver.perform(step, on: &world)
            let digested = isSlowTestTierEnabled()
                || index % cycle == cycle - 1 || index == steps.count - 1 || steps[index + 1].isJump
            records.append(Record(world, report, digested: digested))
            guard mode == .delayed, let core else { continue }
            if index % cycle == 0 {
                XCTAssertTrue(core.waitUntilParked(deadline: deadline()), "step \(index): workers did not park",
                              file: file, line: line)
            }
            if index % cycle == cycle - 1 {
                core.open()
                XCTAssertTrue(core.waitUntilIdle(deadline: deadline()), "step \(index): workers did not finish",
                              file: file, line: line)
            }
        }
        if let core {
            core.open()
            XCTAssertTrue(core.waitUntilIdle(deadline: deadline()), "\(mode): workers did not finish",
                          file: file, line: line)
        }
        return (records, world)
    }
}
