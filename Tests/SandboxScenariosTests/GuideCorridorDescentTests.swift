@testable import CaptureComparison
@testable import SandboxScenarios
import SimulationCore
import XCTest

final class GuideCorridorDescentTests: XCTestCase {
    private let scenario = SandboxScenario.guideCorridorDescent
    /// The first completed tick at which the depth (-1 - y) of the
    /// character's bottom row is at least 600, as measured.
    private let depth600Tick = 186
    /// Chunk installs after the start, up to and including `depth600Tick`.
    private let installsByDepth600 = 78

    private func depth(_ runner: StreamedSandboxRunner) -> Int {
        -1 - runner.run.character.position.y
    }

    func testDescentReachesDepth600AtTheMeasuredTick() throws {
        XCTAssertEqual(scenario.runKind, .streamed)
        XCTAssertTrue(scenario.durationRationale.contains(String(depth600Tick)))
        XCTAssertTrue(scenario.durationRationale.contains(String(installsByDepth600)))
        XCTAssertTrue((0...120).contains(scenario.durationTicks - depth600Tick))

        var runner = try StreamedSandboxRunner(scenario: scenario)
        var reached: Int?
        var previousDepth = depth(runner)
        while !runner.isFinished {
            try runner.step()
            if runner.tick == 11 {
                XCTAssertLessThan(runner.run.character.position.y, -73, "below the spawn-room floor by tick 11")
            }
            if runner.tick > 11 {
                XCTAssertGreaterThanOrEqual(depth(runner), previousDepth, "tick \(runner.tick): the fall never rises")
            }
            previousDepth = depth(runner)
            if reached == nil && depth(runner) >= 600 {
                reached = runner.tick
                XCTAssertEqual(runner.installsAfterStart, installsByDepth600)
            }
        }
        XCTAssertEqual(reached, depth600Tick)
    }

    /// The start installs every chunk near the spawn pad; the fall must load
    /// more below it (the focus is clamped at y = -254 near the top).
    func testChunksInstallAfterTickZero() throws {
        var runner = try StreamedSandboxRunner(scenario: scenario)
        while !runner.isFinished && runner.installsAfterStart == 0 {
            try runner.step()
        }
        XCTAssertGreaterThan(runner.installsAfterStart, 0)
        XCTAssertGreaterThan(runner.tick, 0)
    }

    /// At every captured frame each chunk the follow camera shows is resident,
    /// at the default video size and two smaller ones.
    func testEveryCapturedFollowViewIsResident() throws {
        let streamed = try XCTUnwrap(scenario.streamed)
        let sizes = [(800, 450), (160, 90), (320, 180)]
        var runner = try StreamedSandboxRunner(scenario: scenario)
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
        var first = try StreamedSandboxRunner(scenario: scenario)
        var second = try StreamedSandboxRunner(scenario: scenario)
        while !first.isFinished {
            try first.step()
            try second.step()
            XCTAssertEqual(first.run.snapshot.digest, second.run.snapshot.digest, "tick \(first.tick)")
        }
        XCTAssertTrue(second.isFinished)
        XCTAssertEqual(first.run.character, second.run.character)
        XCTAssertEqual(first.installsAfterStart, second.installsAfterStart)
        XCTAssertEqual(first.fingerprint, second.fingerprint)
    }
}
