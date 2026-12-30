@testable import CaptureComparison
import GamePresentation
import SimulationCore
import WorldTestSupport
import XCTest

/// A Cave Run capture frame draws the HUD only while the player carries a
/// status; `ScenarioRender.caveStatusState` is that decision.
final class CaveStatusCaptureTests: XCTestCase {
    private func canvas() throws -> HUDCanvas {
        try XCTUnwrap(HUDCanvas(destinationWidth: ScenarioCommand.defaultWidth,
                                destinationHeight: ScenarioCommand.defaultHeight))
    }

    func testCaveStatusStateIsNilWithoutStatuses() throws {
        let run = try CaveRun(seed: DailyWorld.seed, width: 256, height: 128)
        XCTAssertEqual(run.playerStatuses.count, 0)
        XCTAssertNil(ScenarioRender.caveStatusState(run: run, canvas: try canvas(), topInset: 12))
    }

    func testCaveStatusStateCarriesRunStatuses() throws {
        var run = try CaveRun(seed: DailyWorld.seed, width: 256, height: 128)
        XCTAssertTrue(run.applyPlayerStatus(StatusEffect(status: .frozen, remainingTicks: 90, source: .spell, potency: 0)))
        XCTAssertTrue(run.applyPlayerStatus(StatusEffect(status: .wet, remainingTicks: 30, source: .materialWater, potency: 0)))
        let canvas = try canvas()
        let state = try XCTUnwrap(ScenarioRender.caveStatusState(run: run, canvas: canvas, topInset: 12))
        XCTAssertEqual(state.playerStatuses, run.playerStatuses)
        XCTAssertEqual(state.worldKind, .cave)
        XCTAssertEqual(state.safeAreaInsets.top, 12)
        XCTAssertEqual(state.viewportWidth, canvas.width)
        XCTAssertEqual(state.viewportHeight, canvas.height)
        XCTAssertNil(state.cellsToExit, "no readout besides the statuses")
        XCTAssertNil(state.health, "no meters")
    }
}
