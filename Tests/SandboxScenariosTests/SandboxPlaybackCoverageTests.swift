import GamePresentation
@testable import SandboxScenarios
import SimulationCore
import XCTest

/// The in-app playback panel leaves every scenario's content in view: for each
/// app-playable scenario, framed as the app frames playback (the scenario camera
/// clamped to the scenario world, `FixtureViewport`), the world cells under the
/// panel (`GameUI.standard` on the `HUDCanvas` of the drawable, no safe-area
/// insets as on macOS) hold none of the scenario's layout shapes, player,
/// creatures, painted cells, or cast targets.
final class SandboxPlaybackCoverageTests: XCTestCase {
    /// The Release capture size of the acceptance run and a 720p window.
    private let drawables: [(width: Int, height: Int)] = [(2556, 1456), (1280, 720)]

    /// World cells under the playback panel, or nil when the panel misses the world.
    private func coveredCells(_ scenario: SandboxScenario, cave: SandboxCaveWorld, finished: Bool,
                              drawableWidth: Int, drawableHeight: Int) throws -> FixtureViewport.CellRange? {
        let viewport = try XCTUnwrap(FixtureViewport(
            drawableWidth: Double(drawableWidth), drawableHeight: Double(drawableHeight),
            center: cave.camera.center, longEdgeCells: cave.camera.longEdgeCells,
            worldBounds: FixtureViewport.CellRange(x: 0...cave.worldWidth - 1, y: 0...cave.worldHeight - 1)))
        // As MetalRenderer: the HUD canvas covers the world viewport rect.
        let canvas = try XCTUnwrap(HUDCanvas(destinationWidth: Int(viewport.width),
                                             destinationHeight: Int(viewport.height)))
        let state = DisplayListState.sandboxPlayback(SandboxPlaybackDisplay(title: scenario.title, finished: finished),
                                                     version: "0.0.0", viewportWidth: canvas.width,
                                                     viewportHeight: canvas.height)
        var ui = GameUI.standard(canvas: canvas)
        let list = ui.displayList(state: state)
        guard case .fillRect(let panel, _)? = list.items.first else {
            XCTFail("no panel for \(scenario.id)")
            return nil
        }

        // The panel in drawable pixels, clipped to the world viewport.
        let scale = Double(canvas.pixelScale)
        let left = max(viewport.x, viewport.x + Double(canvas.placement.x) + Double(panel.x) * scale)
        let top = max(viewport.y, viewport.y + Double(canvas.placement.y) + Double(panel.y) * scale)
        let right = min(viewport.x + viewport.width, viewport.x + Double(canvas.placement.x) + Double(panel.x + panel.width) * scale)
        let bottom = min(viewport.y + viewport.height,
                         viewport.y + Double(canvas.placement.y) + Double(panel.y + panel.height) * scale)
        guard left < right, top < bottom else { return nil }
        let epsilon = 1e-6
        let topLeft = try XCTUnwrap(viewport.cell(atX: left, y: top))
        let bottomRight = try XCTUnwrap(viewport.cell(atX: right - epsilon, y: bottom - epsilon))
        return FixtureViewport.CellRange(x: topLeft.x...bottomRight.x, y: bottomRight.y...topLeft.y)
    }

    /// Cells that show what the scenario is about.
    private func contentCells(_ scenario: SandboxScenario, cave: SandboxCaveWorld) -> [CellPosition] {
        var cells = cave.layout.shapes.flatMap(\.rect.cells)
        cells.append(cave.layout.player)
        cells += cave.layout.creatures.map(\.position)
        for input in scenario.inputs {
            switch input.action {
            case .paint(_, let rect): cells += rect.cells
            case .cast(_, let aim): cells.append(aim)
            case .castWand(let aim): cells.append(aim)
            case .paintedBlast(let center, _): cells.append(center)
            case .move, .jump, .levitate: break
            }
        }
        return cells
    }

    func testPanelCoversNoScenarioContent() throws {
        XCTAssertFalse(SandboxCatalog.appPlayable.isEmpty)
        for scenario in SandboxCatalog.appPlayable {
            let cave = try XCTUnwrap(scenario.cave, scenario.id)
            let content = contentCells(scenario, cave: cave)
            XCTAssertFalse(content.isEmpty, scenario.id)
            for drawable in drawables {
                for finished in [false, true] {
                    guard let covered = try coveredCells(scenario, cave: cave, finished: finished,
                                                         drawableWidth: drawable.width,
                                                         drawableHeight: drawable.height) else { continue }
                    for cell in content {
                        XCTAssertFalse(covered.contains(cell),
                                       "\(scenario.id) \(cell) under the panel \(covered) at \(drawable) finished \(finished)")
                    }
                }
            }
        }
    }

    /// The lava source of lava-meets-water (columns 62-64, rows 58-60) is in
    /// view and not under the panel at the capture sizes.
    func testLavaSourceIsVisibleBesideThePanel() throws {
        let scenario = try XCTUnwrap(SandboxCatalog.appPlayable.first { $0.id == "lava-meets-water" })
        let cave = try XCTUnwrap(scenario.cave)
        let source = SandboxRect(x: 62, y: 58, width: 3, height: 3).cells
        for drawable in drawables {
            let viewport = try XCTUnwrap(FixtureViewport(
                drawableWidth: Double(drawable.width), drawableHeight: Double(drawable.height),
                center: cave.camera.center, longEdgeCells: cave.camera.longEdgeCells,
                worldBounds: FixtureViewport.CellRange(x: 0...cave.worldWidth - 1, y: 0...cave.worldHeight - 1)))
            for finished in [false, true] {
                let covered = try coveredCells(scenario, cave: cave, finished: finished, drawableWidth: drawable.width,
                                               drawableHeight: drawable.height)
                for cell in source {
                    XCTAssertTrue(viewport.visibleCellRange.contains(cell), "\(cell) in view at \(drawable)")
                    XCTAssertFalse(covered?.contains(cell) ?? false,
                                   "\(cell) under the panel \(String(describing: covered)) at \(drawable)")
                }
            }
        }
    }
}
