import XCTest
@testable import SimulationCore

/// `StreamedRun.advance(input:residency:)` and the
/// `advance(horizontal:jump:heldJump:residency:)` forwarder produce the same
/// run tick for tick and ask residency for the same focus.
final class StreamedRunInputTests: XCTestCase {
    /// Holds what `StreamedRun.stateDigest` covers without computing the
    /// snapshot digest a second time: health and outcome are in `vitals`.
    private struct TickRecord: Equatable {
        let snapshotDigest: UInt64
        let usedSanctuaries: UInt8
        let creatureDigest: UInt64
        let character: FixtureCharacter
        let vitals: PlayerVitals
        let report: StreamedWorld.StepReport

        init(_ run: StreamedRun, report: StreamedWorld.StepReport) {
            snapshotDigest = run.snapshot.digest
            usedSanctuaries = run.usedSanctuaries
            creatureDigest = run.creaturePopulation.appendCreatureDigest(0)
            character = run.character
            vitals = run.vitals
            self.report = report
        }
    }

    /// Only the chunks a tick has to find resident, all critical: far less to
    /// digest than a `StreamedRunCamera` view loads, and a function of the
    /// focus alone.
    private func residency(focus: CellPosition) -> StreamedRun.Residency {
        let window = StreamedWorld.chunkWindow(around: focus, radius: StreamedWorld.simulatedRadius)
        return (window, Dictionary(uniqueKeysWithValues: window.positions.map { ($0, ChunkPriority.critical) }))
    }

    /// Jumps off the spawn pad, steers six cells toward the guide corridor
    /// and back with out-of-range `horizontal` values, levitates, then falls
    /// far enough to be hurt.
    func testAdvance_inputAndForwarderMatchTickForTick() throws {
        var runA = try StreamedRun(seed: StreamedRunTests.seed, start: .spawnPad, residency: residency(focus:))
        var runB = try StreamedRun(seed: StreamedRunTests.seed, start: .spawnPad, residency: residency(focus:))
        let spawn = runB.spawn
        let corridorX = runB.world.generator.corridorCenterX(atY: StreamedRun.spawnCenterRowY)
        let toward = corridorX >= spawn.x + FixtureCharacter.width / 2 ? 1 : -1
        var focusesA: [CellPosition] = []
        var focusesB: [CellPosition] = []

        for tick in 1...60 {
            let horizontal: Int
            switch tick {
            case 3...8: horizontal = 5 * toward
            case 9...14: horizontal = -9 * toward
            default: horizontal = 0
            }
            let jump = tick == 2
            let heldJump = (2...25).contains(tick)

            focusesA.removeAll()
            focusesB.removeAll()
            let reportA = try runA.advance(horizontal: horizontal, jump: jump, heldJump: heldJump) {
                focusesA.append($0)
                return residency(focus: $0)
            }
            let input = CharacterInput(horizontal: horizontal, jump: jump, heldJump: heldJump)
            let reportB = try runB.advance(input: input) {
                focusesB.append($0)
                return residency(focus: $0)
            }

            XCTAssertEqual(TickRecord(runA, report: reportA), TickRecord(runB, report: reportB), "tick \(tick)")
            XCTAssertEqual(focusesA, [StreamedRun.focus(forCameraCenter: runA.character.cameraCenter)],
                           "forwarder residency, tick \(tick)")
            XCTAssertEqual(focusesB, [StreamedRun.focus(forCameraCenter: runB.character.cameraCenter)],
                           "input residency, tick \(tick)")

            // Every input field must have had its effect on the run.
            switch tick {
            case 1:
                XCTAssertTrue(runB.character.grounded, "stands on the spawn pad")
            case 2:
                XCTAssertFalse(runB.character.grounded, "airborne after the jump press")
            case 8:
                XCTAssertEqual(runB.character.position.x, spawn.x + 6 * toward, "one cell per tick, not five")
            case 14:
                XCTAssertEqual(runB.character.position.x, spawn.x, "one cell per tick back, not nine")
            case 25:
                XCTAssertLessThan(runB.character.levitationEnergy, FixtureCharacter.maxLevitationEnergy,
                                  "held jump drains levitation energy")
            case 60:
                XCTAssertLessThan(runB.vitals.healthThousandths, 100_000, "the landing does fall damage")
                XCTAssertEqual(runB.vitals.outcome, .playing)
            default:
                break
            }
        }
        XCTAssertEqual(runA.stateDigest, runB.stateDigest)
    }
}
