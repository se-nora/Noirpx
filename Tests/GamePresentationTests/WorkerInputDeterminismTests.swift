import XCTest
import GamePresentation
import SimulationCore

/// Determinism tests for the worker input path that are expressible without
/// AppleHost (which is an Xcode-app-only target and cannot be imported by
/// SwiftPM tests). These drive the pure-Swift `TickCommandQueue` and a
/// `CaveRun` with the same tick loop shape the worker uses, comparing
/// `SimulationSnapshot.digest` sequences tick by tick.
final class WorkerInputDeterminismTests: XCTestCase {

    // MARK: - TickCommandQueue

    func testTickCommandQueueAppliesAtTargetTick() {
        var queue = TickCommandQueue<Int>()

        queue.enqueue(10, targetTick: 1)
        queue.enqueue(20, targetTick: 2)
        queue.enqueue(30, targetTick: 3)

        XCTAssertEqual(queue.drain(upToTick: 1), [10])
        XCTAssertEqual(queue.drain(upToTick: 2), [20])
        XCTAssertEqual(queue.drain(upToTick: 3), [30])
        XCTAssertTrue(queue.isEmpty)
    }

    func testTickCommandQueueFIFOWithinSameTick() {
        var queue = TickCommandQueue<String>()

        queue.enqueue("A", targetTick: 5)
        queue.enqueue("B", targetTick: 5)
        queue.enqueue("C", targetTick: 5)

        XCTAssertEqual(queue.drain(upToTick: 5), ["A", "B", "C"])
    }

    func testTickCommandQueueOutOfOrderEnqueue() {
        var queue = TickCommandQueue<String>()

        queue.enqueue("tick3", targetTick: 3)
        queue.enqueue("tick1", targetTick: 1)
        queue.enqueue("tick2", targetTick: 2)

        // Due commands drain in enqueue order, not tick order.
        XCTAssertEqual(queue.drain(upToTick: 2), ["tick1", "tick2"])
        XCTAssertEqual(queue.drain(upToTick: 3), ["tick3"])
    }

    func testTickCommandQueueKeepsFutureCommands() {
        var queue = TickCommandQueue<Int>()
        queue.enqueue(1, targetTick: 10)

        XCTAssertEqual(queue.drain(upToTick: 9), [])
        XCTAssertEqual(queue.count, 1)
        XCTAssertEqual(queue.drain(upToTick: 10), [1])
    }

    // MARK: - Determinism replay

    /// One recorded tick of input for the trace replay.
    private struct TraceEntry {
        var horizontal: Int
        var jump: Bool
        var heldJump: Bool
        var paintCell: CellPosition?
        var paintMaterial: Material
        var castHeld: Bool
        var castAim: CellPosition?
        var wandSlotDelta: Int
    }

    /// Applies one recorded tick of input to `run`/`wandController` and advances,
    /// mirroring the worker's `advanceRun` ordering: held cast start/tick/stop,
    /// spawn pending casts, held paint, wand slot delta, then advance.
    private func step(
        _ entry: TraceEntry,
        run: inout CaveRun,
        wandController: inout WandController
    ) throws {
        var heldInput = HeldInput()
        heldInput.setPaintHeld(entry.paintCell != nil, cell: entry.paintCell)
        heldInput.setCastHeld(entry.castHeld)

        let isCasting = !wandController.isIdle
        if heldInput.shouldAttemptCast(isCasting: isCasting) {
            _ = wandController.tryStartCast()
        }
        let pendingCasts = wandController.tick()
        if heldInput.shouldStopCast(isCasting: isCasting) {
            wandController.cancelCast()
        }
        if let aim = entry.castAim, !pendingCasts.isEmpty {
            let origin = CellPosition(
                x: run.character.position.x + FixtureCharacter.width / 2,
                y: run.character.position.y + FixtureCharacter.height / 2
            )
            for pending in pendingCasts {
                run.castSpell(blueprint: pending.blueprint, origin: origin, toward: aim)
            }
        }

        for (cell, material) in heldInput.paintThisTick(material: entry.paintMaterial, activeChunks: nil) {
            try? run.paint(material, at: cell)
        }

        if entry.wandSlotDelta != 0 {
            wandController.cycleActiveSlot(entry.wandSlotDelta)
        }

        try run.advance(
            horizontal: entry.horizontal,
            jump: entry.jump,
            heldJump: entry.heldJump,
            activeChunks: nil
        )
    }

    func testWorkerInputDeterminism() throws {
        let seed: UInt64 = 42
        let width = 256
        let height = 128
        let totalTicks = 200

        // Build a deterministic trace.
        var trace: [TraceEntry] = []
        var paintHeld = false
        var castHeld = false
        for tick in 0..<totalTicks {
            if tick % 10 == 0 {
                paintHeld = true
            } else if tick % 10 == 5 {
                paintHeld = false
            }
            if tick % 30 == 0 {
                castHeld = true
            } else if tick % 30 == 15 {
                castHeld = false
            }
            trace.append(TraceEntry(
                horizontal: 0,
                jump: false,
                heldJump: false,
                paintCell: paintHeld ? CellPosition(x: 100 + (tick % 50), y: 64) : nil,
                paintMaterial: .sand,
                castHeld: castHeld,
                castAim: castHeld ? CellPosition(x: 150, y: 60) : nil,
                wandSlotDelta: (tick % 40 == 0 && tick > 0) ? 1 : 0
            ))
        }

        // Reference pass. CaveRun init advances once → tick = 1.
        var referenceRun = try CaveRun(seed: seed, width: width, height: height, level: 1)
        var referenceWand = WandController()
        var referenceDigests: [UInt64] = []
        referenceDigests.append(referenceRun.simulation.snapshot.digest) // tick 1
        for entry in trace {
            try step(entry, run: &referenceRun, wandController: &referenceWand)
            referenceDigests.append(referenceRun.simulation.snapshot.digest)
        }

        // Replay pass with the same seed and trace.
        var replayRun = try CaveRun(seed: seed, width: width, height: height, level: 1)
        var replayWand = WandController()
        var replayDigests: [UInt64] = []
        replayDigests.append(replayRun.simulation.snapshot.digest)
        for entry in trace {
            try step(entry, run: &replayRun, wandController: &replayWand)
            replayDigests.append(replayRun.simulation.snapshot.digest)
        }

        XCTAssertEqual(referenceDigests.count, replayDigests.count)
        for (index, pair) in zip(referenceDigests, replayDigests).enumerated() {
            XCTAssertEqual(pair.0, pair.1, "Digest mismatch at tick \(index)")
        }
        // After N trace entries (each 1 advance), tick = 1 + N.
        XCTAssertEqual(replayRun.currentTick, UInt64(totalTicks) + 1)
    }

    func testDeterminismSensitivity() throws {
        let seed: UInt64 = 12345
        let width = 128
        let height = 64
        let totalTicks = 50

        var run1 = try CaveRun(seed: seed, width: width, height: height, level: 1)
        var wand1 = WandController()
        for tick in 0..<totalTicks {
            let entry = TraceEntry(
                horizontal: 0,
                jump: false,
                heldJump: false,
                paintCell: tick == 25 ? CellPosition(x: 50, y: 30) : nil,
                paintMaterial: .sand,
                castHeld: false,
                castAim: nil,
                wandSlotDelta: 0
            )
            try step(entry, run: &run1, wandController: &wand1)
        }

        var run2 = try CaveRun(seed: seed, width: width, height: height, level: 1)
        var wand2 = WandController()
        for _ in 0..<totalTicks {
            let entry = TraceEntry(
                horizontal: 0,
                jump: false,
                heldJump: false,
                paintCell: nil,
                paintMaterial: .sand,
                castHeld: false,
                castAim: nil,
                wandSlotDelta: 0
            )
            try step(entry, run: &run2, wandController: &wand2)
        }

        XCTAssertNotEqual(
            run1.simulation.snapshot.digest,
            run2.simulation.snapshot.digest,
            "An extra paint must change the digest"
        )
    }

    /// A fresh run-control swap (restart/newRun) must start at tick 1 (after
    /// the init advance) and reproduce the same initial digest for the same seed.
    func testRunControlProducesBaseline() throws {
        let seed: UInt64 = 999

        var run = try CaveRun(seed: seed, width: 256, height: 128, level: 1)
        let initialDigest = run.simulation.snapshot.digest
        // run.currentTick == 1 after init
        for _ in 0..<10 {
            try run.advance(horizontal: 0, jump: false, heldJump: false, activeChunks: nil)
        }
        // 1 + 10 = 11
        XCTAssertEqual(run.currentTick, 11)

        let freshRun = try CaveRun(seed: seed, width: 256, height: 128, level: 1)
        XCTAssertEqual(freshRun.currentTick, 1, "New run starts at tick 1 (after init advance)")
        XCTAssertEqual(freshRun.seed, seed, "New run preserves the seed")
        XCTAssertEqual(freshRun.simulation.snapshot.digest, initialDigest, "Same seed reproduces the baseline digest")
    }
}
