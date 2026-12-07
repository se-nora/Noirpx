import XCTest
@testable import SimulationCore

/// Deterministic replay of a streamed run: the same seed, start and inputs
/// give the same final state.
///
/// The replay key is (seed, start, input sequence, install budget, build).
/// The script starts on the spawn pad, follows `DescentController` for 400
/// ticks, paints a 20-cell sand stroke in the spawn room on tick 10 and
/// presses jump on fixed ticks.
final class StreamedRunReplayTests: XCTestCase {
    /// The `StreamedRunTests` fixture seed: its spawn room has a pad.
    static let seed: UInt64 = StreamedRunTests.seed
    static let ticks = 400
    static let strokeTick = 10
    static let jumpTicks: Set<Int> = [30, 31, 90, 200, 333]

    /// The scripted run and the number of stroke cells painted.
    static func scriptedRun(seed: UInt64 = seed, stroke: Bool = true) throws -> (run: StreamedRun, painted: Int) {
        var run = try StreamedRun(seed: seed)
        var controller = DescentController(generator: run.world.generator)
        var painted = 0
        for tick in 1...ticks {
            if stroke && tick == strokeTick {
                for x in (run.spawn.x - 10)..<(run.spawn.x + 10) {
                    if try run.paint(.sand, at: CellPosition(x: x, y: run.spawn.y + 20)) {
                        painted += 1
                    }
                }
            }
            let input = controller.input(for: run.character)
            try run.advance(horizontal: input.horizontal, jump: input.jump || jumpTicks.contains(tick))
        }
        return (run, painted)
    }

    func testTwoRunsMatchFinalState() throws {
        let first = try Self.scriptedRun()
        let second = try Self.scriptedRun()
        XCTAssertEqual(first.painted, 20)
        XCTAssertEqual(first.run.currentTick, UInt64(Self.ticks))
        XCTAssertEqual(first.run.snapshot.digest, second.run.snapshot.digest)
        XCTAssertEqual(first.run.character, second.run.character)
        XCTAssertEqual(first.run.residentChunks, second.run.residentChunks)
        XCTAssertEqual(first.run.world.store, second.run.world.store)
        XCTAssertEqual(first.run.focus, second.run.focus)

        // Generator v1, wanted/keep/simulated radii 6/8/4, install cap 4,
        // `.scan`, digest v20, focus clamped for a 509-cell view.
        let expectedStreamedRunGolden: UInt64 = 0x9cf2cc7aa49291f1
        XCTAssertEqual(first.run.snapshot.digest, expectedStreamedRunGolden,
                       String(format: "digest 0x%016llx", first.run.snapshot.digest))
    }

    func testDifferentSeedOrInputDiffers() throws {
        let reference = try Self.scriptedRun().run.snapshot.digest
        XCTAssertNotEqual(try Self.scriptedRun(seed: Self.seed &+ 1).run.snapshot.digest, reference)
        XCTAssertNotEqual(try Self.scriptedRun(stroke: false).run.snapshot.digest, reference)
    }
}
