@testable import CaptureComparison
import GamePresentation
@testable import SandboxScenarios
@testable import SimulationCore
import XCTest

final class StreamedFallDeathTests: XCTestCase {
    private let scenario = SandboxScenario.streamedFallDeath
    /// The completed tick on which the character lands and dies, as measured.
    private let deathTick = 412
    /// The fall distance of that landing in cells, as measured.
    private let fallDistance = 1_215

    /// Health is untouched until the landing, which kills on the measured
    /// tick; the time box ends 30 ticks later.
    func testFallKillsAtTheMeasuredTick() throws {
        XCTAssertEqual(scenario.runKind, .streamed)
        XCTAssertEqual(try XCTUnwrap(scenario.streamed).start, .corridor(depth: 1_000))
        XCTAssertTrue(scenario.showsPlayerHealth)
        XCTAssertTrue(scenario.durationRationale.contains(String(deathTick)))
        XCTAssertTrue(scenario.durationRationale.contains(String(fallDistance)))
        XCTAssertEqual(scenario.durationTicks, deathTick + 30)

        var runner = try StreamedSandboxRunner(scenario: scenario, residency: StreamedRunCamera())
        while runner.tick < deathTick - 1 {
            try runner.step()
            XCTAssertEqual(runner.run.vitals.health, 100, "tick \(runner.tick)")
            XCTAssertEqual(runner.run.vitals.outcome, .playing, "tick \(runner.tick)")
        }
        try runner.step()
        XCTAssertTrue(runner.run.character.landedThisTick)
        XCTAssertEqual(runner.run.character.lastLandingFallDistance, fallDistance)
        XCTAssertEqual(runner.run.vitals.health, 0)
        XCTAssertEqual(runner.run.vitals.outcome, .died)
        XCTAssertEqual(runner.run.vitals.causeOfDeath, .fallDamage)
    }

    /// The held move and jump after the death change nothing, while the same
    /// inputs move a character that survived the same landing.
    func testHeldMoveAndJumpDoNotMoveTheDeadCharacter() throws {
        let streamed = try XCTUnwrap(scenario.streamed)
        let inputTicks = scenario.inputs.map(\.tick)
        XCTAssertEqual(inputTicks, [deathTick, deathTick, deathTick])

        var runner = try StreamedSandboxRunner(scenario: scenario, residency: StreamedRunCamera())
        while runner.tick < deathTick {
            try runner.step()
        }
        let resting = runner.run.character.position
        while !runner.isFinished {
            try runner.step()
            XCTAssertEqual(runner.run.character.position, resting, "tick \(runner.tick)")
            XCTAssertEqual(runner.run.vitals.health, 0, "tick \(runner.tick)")
            XCTAssertEqual(runner.run.vitals.causeOfDeath, .fallDamage, "tick \(runner.tick)")
        }

        var camera = StreamedRunCamera()
        var living = try StreamedRun(seed: scenario.seed, start: streamed.start) { camera.residency(focus: $0) }
        living.testSetHealth(100_000)
        for _ in 0..<deathTick {
            try living.advance(horizontal: 0, jump: false) { camera.residency(focus: $0) }
        }
        XCTAssertEqual(living.character.position, resting)
        for tick in deathTick..<scenario.durationTicks {
            try living.advance(horizontal: 1, jump: tick == deathTick, heldJump: true) { camera.residency(focus: $0) }
        }
        XCTAssertNotEqual(living.character.position, resting)
    }

    /// The rendered caption carries that frame's health: the first frame's
    /// white text is the title with HP 100, the last one's with HP 0.
    func testCaptionShowsTheHealthBeforeAndAfterTheFall() throws {
        let width = 640
        let height = 360
        var first: [UInt8]?
        var last: [UInt8] = []
        _ = try ScenarioRender.render(scenario, width: width, height: height) { frame in
            if first == nil { first = frame }
            last = frame
        }
        for (frame, health) in [(try XCTUnwrap(first), 100), (last, 0)] {
            var text = [UInt8](repeating: 0, count: width * height * 4)
            DisplayListRaster.composite(onto: &text, ScenarioRender.captionList(
                title: "\(scenario.title)  HP \(health)", width: width, height: height))
            let textWhite = whitePixels(text)
            let lastTextPixel = try XCTUnwrap(textWhite.last)
            let band = (lastTextPixel / width + 1) * width
            XCTAssertEqual(whitePixels(frame).filter { $0 < band }, textWhite, "HP \(health)")
        }
    }

    /// The indices of the pure white pixels of an RGBA frame.
    private func whitePixels(_ frame: [UInt8]) -> [Int] {
        (0..<frame.count / 4).filter { frame[4 * $0] == 255 && frame[4 * $0 + 1] == 255 && frame[4 * $0 + 2] == 255 }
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
            XCTAssertEqual(first.run.stateDigest, second.run.stateDigest, "tick \(first.tick)")
        }
        XCTAssertTrue(second.isFinished)
        XCTAssertEqual(first.run.character, second.run.character)
        XCTAssertEqual(first.run.vitals, second.run.vitals)
        XCTAssertEqual(first.fingerprint, second.fingerprint)
    }
}
