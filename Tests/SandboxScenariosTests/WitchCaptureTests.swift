@testable import CaptureComparison
@testable import GamePresentation
import SandboxScenarios
@testable import SimulationCore
import XCTest

/// Every capture entry point shows the witch, once: the cells hold no player,
/// and the picture is the upscaled cells with one `WitchLayer.composite`.
/// Drawing her twice in the same place changes no pixel, so the cells are
/// checked for a second figure as well.
final class WitchCaptureTests: XCTestCase {
    private let width = 640
    private let height = 360

    func testCaveFramesDrawHerInTheRunsPoseWithHazardMarksOnTop() throws {
        let scenario = try XCTUnwrap(SandboxCatalog.scenario(id: "player-status-effects"))
        let viewport = try XCTUnwrap(ScenarioRender.caveViewport(try XCTUnwrap(scenario.cave), width: width, height: height))
        var runner = try SandboxRunner(scenario: scenario)
        var frame: UInt64 = 0
        var framesOutOfIdle = 0, framesWithoutMarks = 0, marksOverHer = 0, framesWithHat = 0
        while !runner.isFinished {
            try runner.step()
            guard runner.tick % ScenarioRender.ticksPerFrame == 0 || runner.isFinished else { continue }
            let run = runner.run
            let snapshot = run.simulation.snapshot
            let background = BackgroundBiomeSource.cave(run.biomeName)
            let scene = ScenarioRender.frameCells(run, viewport: viewport, frame: frame, ambient: ScenarioRender.ambientLevel)

            func layer(_ witch: RenderWitch?) throws -> WitchLayer {
                var layer = try XCTUnwrap(FixturePixels.rasterize(
                    snapshot: snapshot, viewport: viewport, character: run.character, witch: witch,
                    creatures: run.creatures, pickups: run.pickups, boss: run.boss, frame: frame,
                    background: background).witch)
                layer.hideExitDashes(boundaryRow: run.exitBoundaryRow, tick: snapshot.tick)
                return layer
            }
            assertSame(scene.witch, try layer(RenderWitch(run.witchBody)), "tick \(runner.tick)")
            if scene.witch.pixels != (try layer(nil)).pixels { framesOutOfIdle += 1 }

            let image = scene.image(width: width, height: height)
            let cells = upscaleNearest(scene.cells, fromWidth: viewport.columns, fromHeight: viewport.rows,
                                       toWidth: width, toHeight: height)
            XCTAssertEqual(image, composited(scene.witch, over: cells, light: scene.lightMap,
                                             ambient: ScenarioRender.ambientLevel), "tick \(runner.tick)")
            if showsHat(image, over: cells, layer: scene.witch, width: width, height: height) { framesWithHat += 1 }

            let marks = PlayerOverlay.hazardMarks(in: snapshot, player: run.character.position,
                                                  cameraX: viewport.center.x, cameraY: viewport.center.y,
                                                  columns: viewport.columns, rows: viewport.rows)
            if marks.isEmpty {
                framesWithoutMarks += 1
                var bare = FixturePixels.rasterize(snapshot: snapshot, viewport: viewport, creatures: run.creatures,
                                                   pickups: run.pickups, boss: run.boss, frame: frame,
                                                   background: background).pixels
                FixturePixels.applyLightMap(to: &bare, lightMap: scene.lightMap, width: viewport.columns,
                                            height: viewport.rows, ambient: ScenarioRender.ambientLevel)
                ExitBandMarker.draw(into: &bare, columns: viewport.columns, rows: viewport.rows,
                                    boundaryRow: run.exitBoundaryRow, tick: snapshot.tick,
                                    cameraX: viewport.center.x, cameraY: viewport.center.y)
                XCTAssertEqual(scene.cells, bare, "the cells hold no player at tick \(runner.tick)")
            } else {
                var unhidden = WitchLayer()
                unhidden.draw(RenderWitch(run.witchBody), cameraX: viewport.center.x, cameraY: viewport.center.y,
                              columns: viewport.columns, rows: viewport.rows)
                let marked = Set(marks.map(\.index))
                for y in 0..<height {
                    for x in 0..<width {
                        let cell = (y * viewport.rows / height) * viewport.columns + x * viewport.columns / width
                        guard marked.contains(cell) else { continue }
                        XCTAssertEqual(rgba(image, x: x, y: y, width: width), rgba(cells, x: x, y: y, width: width),
                                       "mark at \(x),\(y), tick \(runner.tick)")
                        if let texel = unhidden.texel(atX: x, y: y, width: width, height: height),
                           unhidden.pixels[4 * texel + 3] != WitchRasterizer.emptyAlpha { marksOverHer += 1 }
                    }
                }
            }
            frame += 1
        }
        XCTAssertGreaterThan(framesOutOfIdle, 0, "the run's body is drawn, not the idle default")
        XCTAssertGreaterThan(framesWithoutMarks, 0)
        XCTAssertGreaterThan(marksOverHer, 0, "a hazard mark covers part of her")
        XCTAssertGreaterThan(framesWithHat, 0)
    }

    func testStreamedFramesDrawHerInTheRunsPose() throws {
        let scenario = try XCTUnwrap(SandboxCatalog.scenario(id: "guide-corridor-descent"))
        let streamed = try XCTUnwrap(scenario.streamed)
        var runner = try StreamedSandboxRunner(scenario: scenario, residency: StreamedRunCamera())
        var framesOutOfIdle = 0, framesWithoutMarks = 0, framesWithHat = 0
        for frame in 0..<UInt64(40) {
            for _ in 0..<ScenarioRender.ticksPerFrame { try runner.step() }
            let run = runner.run
            let viewport = try XCTUnwrap(ScenarioRender.streamedViewport(
                center: run.character.cameraCenter, longEdgeCells: streamed.cameraLongEdgeCells,
                width: width, height: height))
            let background = BackgroundBiomeSource.streamed(generator: run.world.generator,
                                                            residentChunks: run.residentChunks)
            let scene = ScenarioRender.streamedLitCells(run: run, viewport: viewport, frame: frame,
                                                        ambient: ScenarioRender.ambientLevel)

            func layer(_ witch: RenderWitch?) throws -> WitchLayer {
                try XCTUnwrap(FixturePixels.rasterize(
                    snapshot: run.snapshot, viewport: viewport, character: run.character, witch: witch,
                    creatures: run.creatures, pickups: run.pickups, frame: frame, background: background).witch)
            }
            assertSame(scene.witch, try layer(RenderWitch(run.witchBody)), "tick \(runner.tick)")
            if scene.witch.pixels != (try layer(nil)).pixels { framesOutOfIdle += 1 }

            let image = scene.image(width: width, height: height)
            let cells = upscaleNearest(scene.cells, fromWidth: viewport.columns, fromHeight: viewport.rows,
                                       toWidth: width, toHeight: height)
            XCTAssertEqual(image, composited(scene.witch, over: cells, light: scene.lightMap,
                                             ambient: ScenarioRender.ambientLevel), "tick \(runner.tick)")
            if showsHat(image, over: cells, layer: scene.witch, width: width, height: height) { framesWithHat += 1 }

            let marks = PlayerOverlay.hazardMarks(in: run.snapshot, player: run.character.position,
                                                  cameraX: viewport.center.x, cameraY: viewport.center.y,
                                                  columns: viewport.columns, rows: viewport.rows)
            guard marks.isEmpty else { continue }
            framesWithoutMarks += 1
            var bare = FixturePixels.rasterize(snapshot: run.snapshot, viewport: viewport, creatures: run.creatures,
                                               pickups: run.pickups, frame: frame, background: background).pixels
            FixturePixels.applyLightMap(to: &bare, lightMap: scene.lightMap, width: viewport.columns,
                                        height: viewport.rows, ambient: ScenarioRender.ambientLevel)
            XCTAssertEqual(scene.cells, bare, "the cells hold no player at tick \(runner.tick)")
        }
        XCTAssertGreaterThan(framesOutOfIdle, 0, "the run's body is drawn, not the idle default")
        XCTAssertGreaterThan(framesWithoutMarks, 0)
        XCTAssertGreaterThan(framesWithHat, 0)
    }

    /// `BeaconRun` has no witch body: she stands idle at the character.
    func testBeaconReferenceFramesDrawHerIdleOverTheUpscaledCells() throws {
        var capture = try BeaconCapture(width: 800, height: 450, seed: 42, version: "test", hudEnabled: false)
        for tick in 0..<6 {
            let viewport = capture.viewport
            let snapshot = capture.simulation.snapshot
            let raster = FixturePixels.rasterize(snapshot: snapshot, viewport: viewport, character: capture.character,
                                                 witch: RenderWitch(WitchBody(at: capture.character.position)))
            let light = FixturePixels.lightMap(snapshot: snapshot, viewport: viewport, character: capture.character)
            assertReferenceFrame(capture.captureFrame(), cells: raster.pixels, witch: try XCTUnwrap(raster.witch),
                                 light: light, viewport: viewport, "tick \(tick)")
            try capture.advanceTick(horizontal: 1, jump: false, pulse: false)
        }
    }

    func testCaveReferenceFramesDrawHerInTheRunsPoseOverTheUpscaledCells() throws {
        var capture = try CaveCapture(width: 800, height: 450, seed: 42, version: "test", hudEnabled: false)
        var framesOutOfIdle = 0
        for tick in 0..<12 {
            let viewport = capture.viewport
            let run = capture.caveRun
            let snapshot = run.simulation.snapshot
            func raster(_ witch: RenderWitch?) -> (pixels: [UInt8], renderedChunks: Int, witch: WitchLayer?) {
                FixturePixels.rasterize(snapshot: snapshot, viewport: viewport, character: run.character, witch: witch,
                                        pickups: run.pickups, boss: run.boss, frame: capture.frameCount,
                                        background: .cave(run.biomeName))
            }
            let posed = raster(RenderWitch(run.witchBody))
            if posed.witch?.pixels != raster(nil).witch?.pixels { framesOutOfIdle += 1 }
            let light = FixturePixels.lightMap(snapshot: snapshot, viewport: viewport, character: run.character,
                                               witch: RenderWitch(run.witchBody))
            assertReferenceFrame(capture.captureFrame(), cells: posed.pixels, witch: try XCTUnwrap(posed.witch),
                                 light: light, viewport: viewport, "tick \(tick)")
            try capture.advanceTick(horizontal: 1, jump: false, heldJump: false, paintMaterial: nil,
                                    paintPosition: nil, castSpell: false, castTarget: nil)
        }
        XCTAssertGreaterThan(framesOutOfIdle, 0, "the run's body is drawn, not the idle default")
    }

    func testExitDashesAreInFrontOfHer() throws {
        let scenario = try XCTUnwrap(SandboxCatalog.scenario(id: "level-exit-band"))
        let viewport = try XCTUnwrap(ScenarioRender.caveViewport(try XCTUnwrap(scenario.cave), width: width, height: height))
        var runner = try SandboxRunner(scenario: scenario)
        try runner.step()
        var run = runner.run
        // Standing across the exit boundary row, in the pocket under the ledge.
        let boundaryRow = try XCTUnwrap(run.exitBoundaryRow)
        let position = CellPosition(x: 62, y: boundaryRow - 2)
        run.character = FixtureCharacter(position: position)
        run.witchBody = WitchBody(at: position)

        let scene = ScenarioRender.frameCells(run, viewport: viewport, frame: 0, ambient: ScenarioRender.ambientLevel)
        let image = scene.image(width: width, height: height)
        let behind = ScenarioRender.litCells(run, viewport: viewport, frame: 0, ambient: ScenarioRender.ambientLevel).witch
        let row = try XCTUnwrap(ExitBandMarker.screenRow(boundaryRow: boundaryRow, cameraY: viewport.center.y,
                                                         rows: viewport.rows))
        let tick = run.simulation.snapshot.tick
        var dashesOverHer = 0, gapsOverHer = 0
        for y in 0..<height where y * viewport.rows / height == row {
            for x in 0..<width {
                guard let texel = behind.texel(atX: x, y: y, width: width, height: height),
                      behind.pixels[4 * texel + 3] != WitchRasterizer.emptyAlpha else { continue }
                let worldX = viewport.center.x - viewport.columns / 2 + x * viewport.columns / width
                if ExitBandMarker.isDash(worldX: worldX, tick: tick) {
                    dashesOverHer += 1
                    XCTAssertEqual(rgba(image, x: x, y: y, width: width),
                                   [ExitBandMarker.color.r, ExitBandMarker.color.g, ExitBandMarker.color.b, 255])
                } else {
                    gapsOverHer += 1
                    XCTAssertEqual(scene.witch.pixels[4 * texel + 3], behind.pixels[4 * texel + 3])
                }
            }
        }
        XCTAssertGreaterThan(dashesOverHer, 0)
        XCTAssertGreaterThan(gapsOverHer, 0, "she shows between the dashes")
    }

    // MARK: - Helpers

    private func assertSame(_ layer: WitchLayer, _ expected: WitchLayer, _ message: String,
                            line: UInt = #line) {
        XCTAssertEqual(layer.column, expected.column, message, line: line)
        XCTAssertEqual(layer.row, expected.row, message, line: line)
        XCTAssertEqual(layer.pixels, expected.pixels, message, line: line)
        XCTAssertEqual(layer.isHatDrawn, expected.isHatDrawn, message, line: line)
        XCTAssertEqual(layer.hatColumn, expected.hatColumn, message, line: line)
        XCTAssertEqual(layer.hatRow, expected.hatRow, message, line: line)
        XCTAssertEqual(layer.hatPixels, expected.hatPixels, message, line: line)
    }

    private func composited(_ witch: WitchLayer, over cells: [UInt8], light: [UInt8], ambient: Float) -> [UInt8] {
        var image = cells
        witch.composite(onto: &image, width: width, height: height, lightMap: light, ambient: ambient)
        return image
    }

    private func assertReferenceFrame(_ frame: [UInt8], cells: [UInt8], witch: WitchLayer, light: [UInt8],
                                      viewport: FixtureViewport, _ message: String, line: UInt = #line) {
        let ambient = RenderLightSource.defaultAmbientLevel
        var lit = cells
        FixturePixels.applyLightMap(to: &lit, lightMap: light, width: viewport.columns, height: viewport.rows,
                                    ambient: ambient)
        let upscaled = upscaleNearest(lit, fromWidth: viewport.columns, fromHeight: viewport.rows,
                                      toWidth: 800, toHeight: 450)
        var expected = upscaled
        witch.composite(onto: &expected, width: 800, height: 450, lightMap: light, ambient: ambient)
        XCTAssertEqual(frame, expected, message, line: line)
        XCTAssertTrue(showsHat(frame, over: upscaled, layer: witch, width: 800, height: 450), message, line: line)
    }

    /// Whether the brass buckle of her hat reaches the picture: warm (red over
    /// green over blue) under any light here, and not the cell behind it. Her
    /// belt has one too, in the lower half of the picture.
    private func showsHat(_ image: [UInt8], over cells: [UInt8], layer: WitchLayer, width: Int, height: Int) -> Bool {
        for y in 0..<height {
            for x in 0..<width {
                guard let texel = layer.texel(atX: x, y: y, width: width, height: height),
                      texel / WitchRasterizer.width < 20,
                      Array(layer.pixels[(4 * texel)..<(4 * texel + 3)]) == [196, 160, 70] else { continue }
                let pixel = rgba(image, x: x, y: y, width: width)
                if pixel[0] > pixel[1], pixel[1] > pixel[2], pixel != rgba(cells, x: x, y: y, width: width) {
                    return true
                }
            }
        }
        return false
    }

    private func rgba(_ image: [UInt8], x: Int, y: Int, width: Int) -> [UInt8] {
        let offset = 4 * (y * width + x)
        return Array(image[offset..<(offset + 4)])
    }
}
