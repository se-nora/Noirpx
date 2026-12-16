@testable import CaptureComparison
@testable import SandboxScenarios
import GamePresentation
import SimulationCore
import XCTest

final class StreamedSanctuaryCrossingTests: XCTestCase {
    private let scenario = SandboxScenario.streamedSanctuaryCrossing
    /// The first completed tick at which the character is inside the room, as
    /// measured.
    private let enterTick = 49
    /// The completed tick of the landing on the hall floor, as measured.
    private let hallLandingTick = 60
    /// The completed tick of the landing in the undercroft, as measured.
    private let undercroftLandingTick = 183
    /// The first completed tick at which the character has left the room
    /// through the undercroft floor, as measured.
    private let exitTick = 258

    /// The character enters the room, lands on the hall floor unhurt, rests for
    /// at least 60 ticks, walks to the hole, lands in the undercroft unhurt and
    /// leaves through its floor, all inside the time box.
    func testCharacterRestsInTheSanctuaryAndLeavesAtTheMeasuredTicks() throws {
        let streamed = try XCTUnwrap(scenario.streamed)
        XCTAssertEqual(scenario.runKind, .streamed)
        XCTAssertEqual(streamed.start, .corridor(depth: 4_190))
        XCTAssertTrue(scenario.showsPlayerHealth)
        // The rest ends at the first `move` input.
        let walkTick = try XCTUnwrap(scenario.inputs.first).tick
        for input in scenario.inputs {
            guard case .move = input.action else { return XCTFail("\(input.action) is not a move") }
        }
        for tick in [enterTick, hallLandingTick, walkTick, undercroftLandingTick, exitTick] {
            XCTAssertTrue(scenario.durationRationale.contains(String(tick)), "tick \(tick)")
            XCTAssertLessThan(tick, scenario.durationTicks)
        }
        XCTAssertGreaterThanOrEqual(walkTick - hallLandingTick, 60)

        var runner = try StreamedSandboxRunner(scenario: scenario, residency: StreamedRunCamera())
        var entered: Int?
        var exited: Int?
        var landings: [Int] = []
        var rest: CellPosition?
        var previousDepth = StreamedWorldMap.depth(forWorldY: runner.run.character.position.y)
        var falling = false
        while !runner.isFinished {
            try runner.step()
            let run = runner.run
            let depth = StreamedWorldMap.depth(forWorldY: run.character.position.y)
            if run.sanctuaryIndex != nil {
                if entered == nil { entered = runner.tick }
                // A fall ends on the tick before the depth first holds.
                if falling && depth == previousDepth { landings.append(runner.tick - 1) }
            } else if entered != nil && exited == nil {
                exited = runner.tick
            }
            falling = depth > previousDepth
            previousDepth = depth
            XCTAssertEqual(run.vitals.health, PlayerVitals.baseMaxHealth, "tick \(runner.tick)")
            if runner.tick == hallLandingTick { rest = run.character.position }
            if runner.tick > hallLandingTick && runner.tick <= walkTick {
                XCTAssertEqual(run.character.position, rest, "tick \(runner.tick)")
            }
        }
        XCTAssertEqual(entered, enterTick)
        XCTAssertEqual(landings, [hallLandingTick, undercroftLandingTick])
        XCTAssertEqual(exited, exitTick)
        XCTAssertNil(runner.run.sanctuaryIndex)
        XCTAssertEqual(runner.run.biomeName, StreamedWorldGenerator.bandNames[1])
        // The time box ends 42 ticks after the exit.
        XCTAssertEqual(scenario.durationTicks, exitTick + 42)
    }

    /// At every captured frame each chunk the follow camera shows is resident,
    /// at the default video size and two smaller ones.
    func testEveryCapturedFollowViewIsResident() throws {
        let streamed = try XCTUnwrap(scenario.streamed)
        let sizes = [(ScenarioCommand.defaultWidth, ScenarioCommand.defaultHeight), (160, 90), (320, 180)]
        var runner = try StreamedSandboxRunner(scenario: scenario, residency: StreamedRunCamera())
        var frames = 0
        while !runner.isFinished {
            try runner.step()
            guard runner.tick % ScenarioRender.ticksPerFrame == 0 || runner.isFinished else { continue }
            frames += 1
            let resident = runner.run.residentChunks
            for (width, height) in sizes {
                let viewport = try XCTUnwrap(ScenarioRender.streamedViewport(
                    center: runner.run.character.cameraCenter, longEdgeCells: streamed.cameraLongEdgeCells,
                    width: width, height: height))
                let missing = viewport.visibleChunks.positions.filter { !resident.contains($0) }
                XCTAssertEqual(missing, [], "tick \(runner.tick), \(width)x\(height)")
            }
        }
        XCTAssertEqual(frames, (scenario.durationTicks + 1) / 2)
    }

    func testTwoFreshRunnersEndEqual() throws {
        var first = try StreamedSandboxRunner(scenario: scenario, residency: StreamedRunCamera())
        var second = try StreamedSandboxRunner(scenario: scenario, residency: StreamedRunCamera())
        while !first.isFinished {
            try first.step()
            try second.step()
            XCTAssertEqual(first.run.snapshot.digest, second.run.snapshot.digest, "tick \(first.tick)")
        }
        XCTAssertTrue(second.isFinished)
        XCTAssertEqual(first.run.character, second.run.character)
        XCTAssertEqual(first.fingerprint, second.fingerprint)
    }
}
