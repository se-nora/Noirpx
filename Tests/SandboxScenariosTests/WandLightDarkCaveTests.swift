@testable import CaptureComparison
@testable import GamePresentation
@testable import SandboxScenarios
import SimulationCore
import XCTest

/// The `wand-light-dark-cave` showcase: the witch runs, turns, runs back and
/// stops within the time box, and the light of her wand slides along the ceiling
/// with its tip. Its video is composited with the game's ambient, every other
/// one with the default.
final class WandLightDarkCaveTests: XCTestCase {
    /// The character, her body and the wand's light on the ceiling after `tick` steps.
    private struct Moment {
        let tick: Int
        let position: CellPosition
        let body: WitchBody
        let tip: CellPosition
        /// World columns of the ceiling's face that the wand light changes, ascending.
        let ceilingColumns: [Int]

        /// Twice the centre column of the lit stretch of ceiling.
        var doubledCentre: Int { ceilingColumns[0] + ceilingColumns[ceilingColumns.count - 1] }
        /// Cells from her root to the tip in Q8; positive while it is on her right.
        var tipOffset: Int32 {
            body.positions[WitchRig.Joint.wandTip.rawValue].x - body.positions[WitchRig.Joint.root.rawValue].x
        }
    }

    /// Stops a render once the compared frame is out.
    private struct Enough: Error {}

    /// Completed ticks at which the advertised events happen.
    private struct Events: Equatable {
        var start = 0
        var turn = 0
        var stop = 0
        /// The last tick on which a foot moved.
        var settled = 0
    }

    /// The events the duration rationale names.
    private static let measured = Events(start: 9, turn: 59, stop: 99, settled: 102)
    /// The lowest row of the ceiling.
    private static let ceilingFace = 26

    /// One play of the scenario, read by every test of its moments.
    private static let played = Result { try play() }

    private static func play() throws -> [Moment] {
        let scenario = SandboxScenario.wandLightDarkCave
        let viewport = try XCTUnwrap(ScenarioRender.caveViewport(try XCTUnwrap(scenario.cave),
                                                                 width: ScenarioCommand.defaultWidth,
                                                                 height: ScenarioCommand.defaultHeight))
        var runner = try SandboxRunner(scenario: scenario)
        var moments: [Moment] = []
        while !runner.isFinished {
            try runner.step()
            let run = runner.run
            XCTAssertEqual(run.outcome, .playing, "tick \(runner.tick)")
            let snapshot = run.simulation.snapshot
            let lights = ScenarioRender.renderFrame(snapshot: snapshot, character: run.character, witch: run.witchBody,
                                                    creatures: run.creatures).lightSources
            XCTAssertEqual(Set(lights.map(\.type)), [.player, .ambient], "nothing in the cave glows, tick \(runner.tick)")
            let lit = LightingPass.lightMap(lightSources: lights, snapshot: snapshot, viewport: viewport)
            let withoutWand = LightingPass.lightMap(
                lightSources: lights.filter { $0.id != RenderLightSource.wandLightId },
                snapshot: snapshot, viewport: viewport)
            let row = viewport.center.y + viewport.rows / 2 - 1 - Self.ceilingFace
            let columns = (0..<viewport.columns).filter { column in
                let texel = 4 * (row * viewport.columns + column)
                return lit[texel..<(texel + 4)] != withoutWand[texel..<(texel + 4)]
            }.map { $0 + viewport.center.x - viewport.columns / 2 }
            moments.append(Moment(tick: runner.tick, position: run.character.position, body: run.witchBody,
                                  tip: try XCTUnwrap(RenderWitch(run.witchBody).wandTipCell),
                                  ceilingColumns: columns))
        }
        return moments
    }

    private func events(_ moments: [Moment]) -> Events {
        var events = Events()
        let ankles = [WitchRig.Joint.footNear, .footFar].map(\.rawValue)
        for (before, after) in zip(moments, moments.dropFirst()) {
            let dx = after.position.x - before.position.x
            if dx > 0, events.start == 0 { events.start = after.tick }
            if dx < 0, events.turn == 0 { events.turn = after.tick }
            if dx == 0, events.turn > 0, events.stop == 0 { events.stop = after.tick }
            if ankles.contains(where: { before.body.positions[$0] != after.body.positions[$0] }) {
                events.settled = after.tick
            }
        }
        return events
    }

    func testSheRunsTurnsAndStopsAtTheTicksTheRationaleNames() throws {
        let moments = try Self.played.get()
        XCTAssertEqual(events(moments), Self.measured)
        XCTAssertEqual(SandboxScenario.wandLightDarkCave.durationTicks, Self.measured.settled + 8, "no idle tail")
        let last = try XCTUnwrap(moments.last)
        XCTAssertEqual(last.tick, SandboxScenario.wandLightDarkCave.durationTicks)
        XCTAssertEqual(last.body.facing, .left)
    }

    func testTheGlowSlidesAlongTheCeilingWithTheTip() throws {
        let moments = try Self.played.get()
        for moment in moments {
            XCTAssertGreaterThan(moment.ceilingColumns.count, 8, "tick \(moment.tick)")
            guard !moment.ceilingColumns.isEmpty else { continue }
            XCTAssertEqual(Double(moment.doubledCentre) / 2, Double(moment.tip.x), accuracy: 1, "tick \(moment.tick)")
        }
        let right = moments.filter { (Self.measured.start..<Self.measured.turn).contains($0.tick) }
        let left = moments.filter { (Self.measured.turn..<Self.measured.stop).contains($0.tick) }
        XCTAssertGreaterThan(right[right.count - 1].doubledCentre - right[0].doubledCentre, 2 * 20, "it slides right")
        XCTAssertLessThan(left[left.count - 1].doubledCentre - left[0].doubledCentre, -2 * 20, "and back left")
    }

    func testTheTipChangesSideAtTheTurn() throws {
        let moments = try Self.played.get()
        for moment in moments where moment.tick < Self.measured.turn {
            XCTAssertGreaterThan(moment.tipOffset, 0, "tick \(moment.tick)")
        }
        let crossed = try XCTUnwrap(moments.first { $0.tipOffset < 0 }).tick
        XCTAssertEqual(crossed, Self.measured.turn, "she carries the light round as she turns")
        for moment in moments where moment.tick >= crossed {
            XCTAssertLessThan(moment.tipOffset, 0, "tick \(moment.tick)")
        }
    }

    /// Every video keeps the default but this one, whose subject the default
    /// would hide: there the player light alone already clips to full.
    func testOnlyThisScenarioIsRenderedWithTheGamesAmbient() throws {
        for scenario in SandboxCatalog.all {
            XCTAssertEqual(ScenarioRender.ambientLevel(of: scenario),
                           scenario.id == "wand-light-dark-cave" ? 0.15 : 0.5, scenario.id)
        }
        XCTAssertEqual(ScenarioRender.ambientLevel(of: SandboxFixture.scenario()), 0.5, "the default")

        for (scenario, ambient, other) in [
            (SandboxScenario.witchWalkStepJump, 0.5, 0.15), (.wandLightDarkCave, 0.15, 0.5)
        ] as [(SandboxScenario, Float, Float)] {
            var frames: [[UInt8]] = []
            let frame = 20
            do {
                _ = try ScenarioRender.render(scenario, width: 320, height: 180) {
                    frames.append($0)
                    if frames.count > frame { throw Enough() }
                }
            } catch is Enough {}
            XCTAssertEqual(frames[frame], try reference(scenario, frame: frame, ambient: ambient), scenario.id)
            XCTAssertNotEqual(frames[frame], try reference(scenario, frame: frame, ambient: other), scenario.id)
        }
    }

    /// Video frame `frame` of a Cave Run scenario composed step by step over `ambient`.
    private func reference(_ scenario: SandboxScenario, frame: Int, ambient: Float) throws -> [UInt8] {
        let width = 320, height = 180
        let viewport = try XCTUnwrap(ScenarioRender.caveViewport(try XCTUnwrap(scenario.cave), width: width, height: height))
        var runner = try SandboxRunner(scenario: scenario)
        while runner.tick < (frame + 1) * ScenarioRender.ticksPerFrame { try runner.step() }
        let run = runner.run
        let snapshot = run.simulation.snapshot
        let raster = FixturePixels.rasterize(snapshot: snapshot, viewport: viewport, character: run.character,
                                             witch: RenderWitch(run.witchBody), creatures: run.creatures,
                                             pickups: run.pickups, frame: UInt64(frame), background: .cave(run.biomeName))
        let light = ScenarioRender.frameLightMap(snapshot: snapshot, viewport: viewport, character: run.character,
                                                 witch: run.witchBody, creatures: run.creatures, residentChunks: nil)
        var cells = raster.pixels
        FixturePixels.applyLightMap(to: &cells, lightMap: light, width: viewport.columns, height: viewport.rows,
                                    ambient: ambient)
        ExitBandMarker.draw(into: &cells, columns: viewport.columns, rows: viewport.rows,
                            boundaryRow: run.exitBoundaryRow, tick: snapshot.tick,
                            cameraX: viewport.center.x, cameraY: viewport.center.y)
        var witch = try XCTUnwrap(raster.witch)
        witch.hideExitDashes(boundaryRow: run.exitBoundaryRow, tick: snapshot.tick)
        var image = upscaleNearest(cells, fromWidth: viewport.columns, fromHeight: viewport.rows,
                                   toWidth: width, toHeight: height)
        witch.composite(onto: &image, width: width, height: height, lightMap: light, ambient: ambient)
        DisplayListRaster.composite(onto: &image, ScenarioRender.captionList(title: scenario.title, width: width, height: height))
        return image
    }
}
