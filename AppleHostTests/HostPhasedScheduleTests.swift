import XCTest
import GamePersistence
import SimulationCore
@testable import Noirpx

/// Host-level tests verifying that every CaveRun construction path uses the
/// phased schedule with the host-chosen worker count.
final class HostPhasedScheduleTests: XCTestCase {

    private var worker: SimulationWorker!

    override func setUp() {
        worker = SimulationWorker()
    }

    override func tearDown() {
        worker = nil
        super.tearDown()
    }

    /// Helper to pump the worker without starting its thread.
    private func pump(steps: Int = 1) {
        for _ in 0..<steps { worker.pump(steps: 1) }
    }

    /// Expected worker count: 2 on 2+ core machines, otherwise 1.
    /// Matches SimulationWorker.hostPhasedSchedule() formula.
    private var expectedHostPhasedWorkerCount: Int {
        min(max(ProcessInfo.processInfo.activeProcessorCount, 1), 2)
    }

    /// Generates the standard cave_run input script: 600 ticks of
    /// walk right, walk left, idle, walk right, jump, walk right, idle.
    private func generateCaveRunInputs(ticks: Int) -> [(horizontal: Int, jump: Bool)] {
        var inputs: [(Int, Bool)] = []
        inputs.reserveCapacity(ticks)
        // 0-119: walk right (1, false)
        inputs.append(contentsOf: repeatElement((1, false), count: min(120, ticks)))
        if inputs.count >= ticks { return Array(inputs.prefix(ticks)) }
        // 120-239: walk left (-1, false)
        inputs.append(contentsOf: repeatElement((-1, false), count: min(120, ticks - inputs.count)))
        if inputs.count >= ticks { return Array(inputs.prefix(ticks)) }
        // 240-359: idle (0, false)
        inputs.append(contentsOf: repeatElement((0, false), count: min(120, ticks - inputs.count)))
        if inputs.count >= ticks { return Array(inputs.prefix(ticks)) }
        // 360-479: walk right (1, false)
        inputs.append(contentsOf: repeatElement((1, false), count: min(120, ticks - inputs.count)))
        if inputs.count >= ticks { return Array(inputs.prefix(ticks)) }
        // 480: jump (1, true)
        inputs.append((1, true))
        if inputs.count >= ticks { return Array(inputs.prefix(ticks)) }
        // 481-539: walk right (1, false)
        inputs.append(contentsOf: repeatElement((1, false), count: min(59, ticks - inputs.count)))
        if inputs.count >= ticks { return Array(inputs.prefix(ticks)) }
        // 540-599: idle (0, false)
        inputs.append(contentsOf: repeatElement((0, false), count: min(60, ticks - inputs.count)))
        return Array(inputs.prefix(ticks))
    }

    // MARK: - Construction Path Tests

    func testNewRunUsesPhasedSchedule() throws {
        worker.enqueueRunStart(.newRun(seed: 42, modifiers: []))
        pump(steps: 1) // world stamping tick
        let schedule = try XCTUnwrap(worker.currentScheduleForTesting)
        XCTAssertEqual(schedule.phasedWorkerCount, expectedHostPhasedWorkerCount)
    }

    func testRestartUsesPhasedSchedule() throws {
        // Start a run
        worker.enqueueRunStart(.newRun(seed: 42, modifiers: []))
        pump(steps: 1)
        // Restart
        worker.enqueueRunStart(.restart(newSeed: false))
        pump(steps: 1)
        let schedule = try XCTUnwrap(worker.currentScheduleForTesting)
        XCTAssertEqual(schedule.phasedWorkerCount, expectedHostPhasedWorkerCount)
    }

    func testLoadRunUsesPhasedSchedule() throws {
        // Start a run and save it
        worker.enqueueRunStart(.newRun(seed: 42, modifiers: []))
        pump(steps: 5)  // allow run to fully initialize
        let saveBytes = try XCTUnwrap(
            worker.encodedCaveRunForTesting(
                digest: worker.currentSnapshotDigestForTesting!,
                characterPosition: worker.currentCharacterPositionForTesting!,
                characterGrounded: true,
                characterVerticalVelocity: 0,
                characterVerticalRemainder: 0
            )
        )
        // Create a new worker and load
        let worker2 = SimulationWorker()
        worker2.enqueueRunStart(.loadRun(slot: 1, bytes: saveBytes, request: 1))
        for _ in 0..<20 { worker2.pump(steps: 1) } // process the load command and run initialization

        let schedule = try XCTUnwrap(worker2.currentScheduleForTesting)
        XCTAssertEqual(schedule.phasedWorkerCount, expectedHostPhasedWorkerCount)
    }

    func testNextLevelUsesPhasedSchedule() throws {
        worker.enqueueRunStart(.newRun(seed: 42, modifiers: []))
        pump(steps: 1)
        let initialSchedule = try XCTUnwrap(worker.currentScheduleForTesting)
        XCTAssertEqual(initialSchedule.phasedWorkerCount, expectedHostPhasedWorkerCount)

        worker.setLevelCompleteForTesting(true)
        pump(steps: 1) // process level completion and advance to next level
        let nextSchedule = try XCTUnwrap(worker.currentScheduleForTesting)
        XCTAssertEqual(nextSchedule.phasedWorkerCount, expectedHostPhasedWorkerCount,
                       "nextLevel should preserve the host's phased schedule")
    }

    func testSanctuaryEnterExitUsesPhasedSchedule() throws {
        // Similar to nextLevel, the core's enterSanctuary/exitSanctuary preserve
        // the schedule. This test verifies the host's initial run uses phased.
        worker.enqueueRunStart(.newRun(seed: 42, modifiers: []))
        pump(steps: 1)
        let schedule = try XCTUnwrap(worker.currentScheduleForTesting)
        XCTAssertEqual(schedule.phasedWorkerCount, expectedHostPhasedWorkerCount)
        // Core tests (PhasedScheduleTests) verify schedule propagation through
        // sanctuary enter/exit.
    }

    // MARK: - Parity Test

    func testParityN1vsN4IdenticalDigests() throws {
        // Drive two runs with identical seed (42) and scripted inputs
        // (same as cave_run scene: 600 ticks of horizontal/jump pattern),
        // run with 1 worker and 4 workers, compare snapshot.digest,
        // character position, level at every tick. Tick budget 600.

        // We use the core's ability to create CaveRun with explicit schedules.
        let schedule1 = try SimulationSchedule.phased(workers: 1)
        let schedule4 = try SimulationSchedule.phased(workers: 4)

        var run1 = try CaveRun(seed: 42, width: 1024, height: 512, schedule: schedule1)
        var run4 = try CaveRun(seed: 42, width: 1024, height: 512, schedule: schedule4)

        let inputs = generateCaveRunInputs(ticks: 600)

        for i in 0..<600 {
            let input = inputs[i]
            try run1.advance(horizontal: input.horizontal, jump: input.jump, activeChunks: nil)
            try run4.advance(horizontal: input.horizontal, jump: input.jump, activeChunks: nil)

            let digest1 = run1.simulation.snapshot.digest
            let digest4 = run4.simulation.snapshot.digest
            let pos1 = run1.character.position
            let pos4 = run4.character.position
            let level1 = run1.level
            let level4 = run4.level

            XCTAssertEqual(digest1, digest4, "Digests differ at tick \(i)")
            XCTAssertEqual(pos1, pos4, "Character positions differ at tick \(i)")
            XCTAssertEqual(level1, level4, "Levels differ at tick \(i)")
        }
    }
}
