import XCTest
@testable import GamePresentation
@testable import SimulationCore

/// The render frame carries the run's biome background, and every
/// FixturePixels path paints it behind empty cells at the world cell it
/// maps materials to, leaving material pixels unchanged.
final class RenderFrameBuilderBackgroundTests: XCTestCase {
    private let style = BackgroundBiomeSource.uniform(style: 2)

    func testMakeStoresTheBackground() {
        let snapshot = Simulation(seed: 7).snapshot
        let character = FixtureCharacter(position: CellPosition(x: -2, y: 6))
        XCTAssertEqual(makeFrame(snapshot: snapshot, character: character, background: style).background, style)
        var tracking: RenderFrameBuilder.DeadCreatureTracking = [:]
        let defaulted = RenderFrameBuilder.make(snapshot: snapshot, previousSnapshot: nil, character: character, witch: nil,
                                                creatures: [], blastFlash: nil, projectileSnapshots: [],
                                                debrisSnapshots: [], rigidBodySnapshots: [],
                                                deadCreatureTracking: &tracking)
        XCTAssertEqual(defaulted.background, .none)
    }

    func testRenderFrameDefaultsToNoBackground() {
        let frame = RenderFrame(materialDirtyRects: [], creatures: [], particleEmitters: [], lightSources: [],
                                camera: CameraData(targetCenter: .zero), tick: 0)
        XCTAssertEqual(frame.background, .none)
    }

    func testReplacingEntitiesAndBlendKeepTheBackground() {
        func frame(tick: UInt64) -> RenderFrame {
            RenderFrame(materialDirtyRects: [], creatures: [], particleEmitters: [], lightSources: [],
                        camera: CameraData(targetCenter: .zero), tick: tick, background: style)
        }
        XCTAssertEqual(frame(tick: 1).replacingEntities(creatures: [], projectiles: [], witch: nil).background, style)
        XCTAssertEqual(EntityInterpolation.blend(previous: frame(tick: 1), current: frame(tick: 2),
                                                 alpha: 0.5).background, style)
    }

    /// Sandbox cave scenarios build their run with `CaveRun.authored`, whose
    /// biome is "surface": no background style, so their captures keep the
    /// legacy colour.
    func testAuthoredCaveRunHasNoBiomeBackground() throws {
        let run = try CaveRun.authored(seed: 3, width: 64, height: 64, cells: [:],
                                       playerPosition: CellPosition(x: 10, y: 10))
        XCTAssertEqual(run.biomeName, "surface")
        XCTAssertEqual(BackgroundBiomeSource.cave(run.biomeName), .none)
        let frame = makeFrame(snapshot: run.simulation.snapshot, character: run.character,
                              background: .cave(run.biomeName))
        XCTAssertEqual(frame.background, .none)
    }

    func testLevelOneCaveRunShowsTheMossySurfaceBackground() throws {
        let run = try CaveRun(seed: 42, width: 512, height: 256, level: 1)
        XCTAssertEqual(run.biomeName, "Mossy Surface")
        let mossy = try XCTUnwrap(BackgroundPattern.styleIndex(forBiome: "Mossy Surface"))
        XCTAssertEqual(BackgroundBiomeSource.cave(run.biomeName), .uniform(style: mossy))
    }

    // MARK: - FixturePixels

    /// Odd column and row counts (101 x 57) pin the integer half-size origin.
    func testRasterizeBackgroundChangesOnlyEmptyCells() throws {
        let snapshot = try materialSnapshot()
        let viewport = try oddViewport(center: CellPosition(x: -2, y: 10))
        XCTAssertEqual(viewport.columns % 2, 1)
        XCTAssertEqual(viewport.rows % 2, 1)
        let legacy = FixturePixels.rasterize(snapshot: snapshot, viewport: viewport).pixels
        let pinned = FixturePixels.rasterize(snapshot: snapshot, viewport: viewport, background: .none).pixels
        XCTAssertEqual(pinned, legacy)
        let styled = FixturePixels.rasterize(snapshot: snapshot, viewport: viewport, background: style).pixels
        assertOnlyEmptyCellsChange(legacy: legacy, styled: styled, snapshot: snapshot,
                                   columns: viewport.columns, rows: viewport.rows,
                                   originX: viewport.center.x - viewport.columns / 2,
                                   topY: viewport.center.y + viewport.rows / 2 - 1)
    }

    /// The camera position is fractional: the background follows the same
    /// rounded camera cell (-4, 9) as the materials. The frame's character
    /// (drawn at its camera target) stands outside the view.
    func testRasterizeFromRenderFrameUsesTheFrameBackground() throws {
        let snapshot = try materialSnapshot()
        let viewport = try oddViewport(center: CellPosition(x: -2, y: 10))
        let camera = RenderCamera(position: SIMD2<Float>(-3.6, 9.4), columns: viewport.columns, rows: viewport.rows,
                                  longEdgeCells: 101)
        let character = FixtureCharacter(position: CellPosition(x: 1000, y: 1000))
        let plain = makeFrame(snapshot: snapshot, character: character, background: .none)
        let styledFrame = makeFrame(snapshot: snapshot, character: character, background: style)
        let legacy = FixturePixels.rasterizeFromRenderFrame(renderFrame: plain, viewport: viewport, camera: camera,
                                                            snapshot: snapshot).pixels
        let styled = FixturePixels.rasterizeFromRenderFrame(renderFrame: styledFrame, viewport: viewport,
                                                            camera: camera, snapshot: snapshot).pixels
        assertOnlyEmptyCellsChange(legacy: legacy, styled: styled, snapshot: snapshot,
                                   columns: viewport.columns, rows: viewport.rows,
                                   originX: -4 - viewport.columns / 2, topY: 9 + viewport.rows / 2 - 1)
    }

    func testRasterizeChunkPaintsTheBackgroundAtTheChunkCells() {
        let width = Simulation.chunkWidth
        var cells = [Material](repeating: .empty, count: width * width)
        cells[5 * width + 7] = .sand
        cells[63 * width] = .solid
        let chunk = ChunkSnapshot(position: ChunkPosition(x: -1, y: 2), cells: cells, thermalStates: nil)
        let legacy = FixturePixels.rasterizeChunk(chunk: chunk, frame: 0)
        XCTAssertEqual(FixturePixels.rasterizeChunk(chunk: chunk, frame: 0, background: .none), legacy)
        let styled = FixturePixels.rasterizeChunk(chunk: chunk, frame: 0, background: style)
        for row in 0..<width {
            for column in 0..<width {
                let pixel = row * width + column
                let localY = width - 1 - row
                if cells[localY * width + column] == .empty {
                    XCTAssertEqual(FixturePixels.loadRGBA(legacy, pixel: pixel), BackgroundPattern.legacyColor)
                    XCTAssertEqual(FixturePixels.loadRGBA(styled, pixel: pixel),
                                   BackgroundPattern.color(worldX: -width + column, worldY: 2 * width + localY,
                                                           style: 2), "chunk pixel (\(column), \(row))")
                } else {
                    XCTAssertEqual(FixturePixels.loadRGBA(styled, pixel: pixel),
                                   FixturePixels.loadRGBA(legacy, pixel: pixel))
                }
            }
        }
    }

    // MARK: - Helpers

    private func makeFrame(snapshot: SimulationSnapshot, character: FixtureCharacter,
                           background: BackgroundBiomeSource) -> RenderFrame {
        var tracking: RenderFrameBuilder.DeadCreatureTracking = [:]
        return RenderFrameBuilder.make(snapshot: snapshot, previousSnapshot: nil, character: character, witch: nil,
                                       creatures: [], blastFlash: nil, projectileSnapshots: [],
                                       debrisSnapshots: [], rigidBodySnapshots: [],
                                       deadCreatureTracking: &tracking, background: background)
    }

    /// Solid and sand blocks across the chunk corner at the origin, so the
    /// view holds empty and material cells on both sides of every chunk edge;
    /// nothing is drawn over the cells.
    private func materialSnapshot() throws -> SimulationSnapshot {
        var cells: [(CellPosition, Material)] = []
        for y in -6...4 {
            for x in -12...(-1) {
                cells.append((CellPosition(x: x, y: y), .solid))
            }
            for x in 3...9 {
                cells.append((CellPosition(x: x, y: y), .sand))
            }
        }
        let snapshot = try LightingFixtureScene.snapshot(cells)
        XCTAssertTrue(snapshot.projectiles.isEmpty)
        XCTAssertTrue(snapshot.debris.isEmpty)
        XCTAssertTrue(snapshot.blastFlash.cells.isEmpty)
        return snapshot
    }

    private func oddViewport(center: CellPosition) throws -> FixtureViewport {
        try XCTUnwrap(FixtureViewport(drawableWidth: 300, drawableHeight: 170, center: center, longEdgeCells: 101))
    }

    /// Pixel (col, row) shows world cell (originX + col, topY - row): an empty
    /// cell turns from the legacy colour into the style's texel, any other
    /// pixel keeps its bytes.
    private func assertOnlyEmptyCellsChange(legacy: [UInt8], styled: [UInt8], snapshot: SimulationSnapshot,
                                            columns: Int, rows: Int, originX: Int, topY: Int,
                                            file: StaticString = #filePath, line: UInt = #line) {
        let width = Simulation.chunkWidth
        let chunks = Dictionary(uniqueKeysWithValues: snapshot.fullChunks.map { ($0.position, $0) })
        func floorDivide(_ value: Int) -> Int { value >= 0 ? value / width : -((-value + width - 1) / width) }
        var emptyCount = 0
        var materialCount = 0
        for row in 0..<rows {
            for column in 0..<columns {
                let worldX = originX + column
                let worldY = topY - row
                let chunkX = floorDivide(worldX)
                let chunkY = floorDivide(worldY)
                let material = chunks[ChunkPosition(x: chunkX, y: chunkY)].map {
                    $0.cells[(worldY - chunkY * width) * width + worldX - chunkX * width]
                } ?? .empty
                let pixel = row * columns + column
                if material == .empty {
                    emptyCount += 1
                    XCTAssertEqual(FixturePixels.loadRGBA(legacy, pixel: pixel), BackgroundPattern.legacyColor,
                                   "legacy (\(column), \(row))", file: file, line: line)
                    XCTAssertEqual(FixturePixels.loadRGBA(styled, pixel: pixel),
                                   BackgroundPattern.color(worldX: worldX, worldY: worldY, style: 2),
                                   "styled (\(column), \(row))", file: file, line: line)
                } else {
                    materialCount += 1
                    XCTAssertEqual(FixturePixels.loadRGBA(styled, pixel: pixel),
                                   FixturePixels.loadRGBA(legacy, pixel: pixel),
                                   "material (\(column), \(row))", file: file, line: line)
                }
            }
        }
        XCTAssertGreaterThan(emptyCount, 0, file: file, line: line)
        XCTAssertGreaterThan(materialCount, 0, file: file, line: line)
    }
}
