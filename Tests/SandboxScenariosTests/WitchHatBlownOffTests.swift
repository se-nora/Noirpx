@testable import CaptureComparison
@testable import GamePresentation
@testable import SandboxScenarios
import SimulationCore
import XCTest

/// The `witch-hat-blown-off` showcase: a blast takes her hat off, it lies still
/// away from her, and she wears it again by walking over it, within the time box.
final class WitchHatBlownOffTests: XCTestCase {
    /// The character and her body after `tick` steps.
    private struct Moment {
        let tick: Int
        let character: FixtureCharacter
        let body: WitchBody

        var hatCells: [CellPosition] {
            body.hat.positions.map { CellPosition(x: Int($0.x) >> 8, y: Int($0.y) >> 8) }
        }
    }

    /// Completed ticks at which the advertised events happen.
    private struct Events: Equatable {
        var off = 0
        /// The hat's first tick in the row above the floor.
        var landed = 0
        /// From here on the free hat does not move.
        var still = 0
        var walk = 0
        var wornAgain = 0
        /// The first tick of standing after the walk.
        var stop = 0
        /// The last tick on which a foot moved.
        var settled = 0
    }

    /// The events the duration rationale names.
    private static let measured = Events(off: 15, landed: 33, still: 38, walk: 91, wornAgain: 95, stop: 106, settled: 109)
    private static let ankles: [WitchRig.Joint] = [.footNear, .footFar]
    private static let rowAboveFloor = 11

    private func play() throws -> [Moment] {
        var runner = try SandboxRunner(scenario: .witchHatBlownOff)
        var moments = [Moment(tick: 0, character: runner.run.character, body: runner.run.witchBody)]
        while !runner.isFinished {
            try runner.step()
            XCTAssertEqual(runner.run.outcome, .playing, "tick \(runner.tick)")
            moments.append(Moment(tick: runner.tick, character: runner.run.character, body: runner.run.witchBody))
        }
        return moments
    }

    private func events(_ moments: [Moment]) -> Events {
        var events = Events()
        for (before, after) in zip(moments, moments.dropFirst()) {
            let moved = after.character.position != before.character.position
            if before.body.isHatWorn, !after.body.isHatWorn { events.off = after.tick }
            if !after.body.isHatWorn {
                if events.landed == 0, after.hatCells.contains(where: { $0.y == Self.rowAboveFloor }) {
                    events.landed = after.tick
                }
                if after.body.hat.positions != before.body.hat.positions { events.still = after.tick }
            }
            if moved, events.off > 0, events.walk == 0 { events.walk = after.tick }
            if !before.body.isHatWorn, after.body.isHatWorn { events.wornAgain = after.tick }
            if !moved, events.walk > 0, events.stop == 0 { events.stop = after.tick }
            if Self.ankles.contains(where: { before.body.positions[$0.rawValue] != after.body.positions[$0.rawValue] }) {
                events.settled = after.tick
            }
        }
        return events
    }

    private func isInBox(_ cell: CellPosition, of character: FixtureCharacter) -> Bool {
        (0..<FixtureCharacter.width).contains(cell.x - character.position.x)
            && (0..<FixtureCharacter.height).contains(cell.y - character.position.y)
    }

    func testAdvertisedEventsHappenAtTheTicksTheRationaleNames() throws {
        let moments = try play()
        let events = events(moments)
        XCTAssertEqual(events, Self.measured)
        XCTAssertEqual(SandboxScenario.witchHatBlownOff.durationTicks, Self.measured.settled + 8, "no idle tail")

        for moment in moments {
            let isOff = (events.off..<events.wornAgain).contains(moment.tick)
            XCTAssertEqual(moment.body.isHatWorn, !isOff, "tick \(moment.tick)")
        }
    }

    func testTheHatLiesOutsideTheBoxSheStoodInBeforeSheWalks() throws {
        let moments = try play()
        let events = events(moments)
        XCTAssertLessThan(events.still, events.walk)
        let lying = moments[events.walk - 1]
        XCTAssertEqual(lying.character.position, moments[events.off - 1].character.position)
        for cell in lying.hatCells {
            XCTAssertFalse(isInBox(cell, of: lying.character), "\(cell)")
            XCTAssertGreaterThanOrEqual(cell.x, lying.character.position.x + FixtureCharacter.width, "away from the blast")
        }
    }

    func testSheWearsItAgainByWalkingOverIt() throws {
        let moments = try play()
        let events = events(moments)
        let before = moments[events.wornAgain - 1], after = moments[events.wornAgain]
        // Neither before the 30th tick off nor by the 1800-tick limit.
        XCTAssertTrue((29..<1799).contains(before.body.hat.ticksFree), "\(before.body.hat.ticksFree)")
        XCTAssertFalse(before.hatCells.contains { isInBox($0, of: before.character) })
        XCTAssertTrue(before.hatCells.contains { isInBox($0, of: after.character) })
        XCTAssertEqual(after.body.discontinuityCount, before.body.discontinuityCount, "her body was not placed anew")
    }

    /// The lying hat reaches the finished picture of the sandbox capture.
    func testTheCaptureShowsTheLyingHat() throws {
        let scenario = SandboxScenario.witchHatBlownOff
        let width = ScenarioCommand.defaultWidth, height = ScenarioCommand.defaultHeight
        let viewport = try XCTUnwrap(ScenarioRender.caveViewport(try XCTUnwrap(scenario.cave), width: width, height: height))
        let walk = events(try play()).walk
        var runner = try SandboxRunner(scenario: scenario)
        while runner.tick < walk - 1 { try runner.step() }

        let scene = ScenarioRender.frameCells(runner.run, viewport: viewport, frame: 0, ambient: ScenarioRender.ambientLevel)
        XCTAssertTrue(scene.witch.isHatDrawn)
        let image = scene.image(width: width, height: height)
        let cells = upscaleNearest(scene.cells, fromWidth: viewport.columns, fromHeight: viewport.rows,
                                   toWidth: width, toHeight: height)
        var hatPixels = 0, changedPixels = 0, bucklePixels = 0
        for y in 0..<height {
            for x in 0..<width {
                guard let texel = scene.witch.hatTexel(atX: x, y: y, width: width, height: height),
                      scene.witch.hatPixels[4 * texel + 3] != WitchRasterizer.emptyAlpha else { continue }
                XCTAssertNil(scene.witch.texel(atX: x, y: y, width: width, height: height).flatMap {
                    scene.witch.pixels[4 * $0 + 3] == WitchRasterizer.emptyAlpha ? nil : $0
                }, "the hat lies beside her")
                hatPixels += 1
                let pixel = 4 * (y * width + x)
                if image[pixel..<(pixel + 3)] != cells[pixel..<(pixel + 3)] { changedPixels += 1 }
                // The brass buckle: red over green over blue under any light here.
                if Array(scene.witch.hatPixels[(4 * texel)..<(4 * texel + 3)]) == [196, 160, 70],
                   image[pixel] > image[pixel + 1], image[pixel + 1] > image[pixel + 2] { bucklePixels += 1 }
            }
        }
        XCTAssertGreaterThan(bucklePixels, 0)
        XCTAssertGreaterThan(changedPixels, hatPixels * 9 / 10, "of \(hatPixels) hat pixels")
    }
}
