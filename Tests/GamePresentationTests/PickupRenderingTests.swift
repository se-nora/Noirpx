import XCTest
@testable import GamePresentation
@testable import SimulationCore
import Foundation

/// Headless tests for loot pickup glyphs and the remains material colors:
/// glyph content, parity between every pixel path, and read-only rendering.
final class PickupRenderingTests: XCTestCase {

    // MARK: - Helpers

    /// Player body spans x 50...54, y 1...9 on a solid floor at y = 0.
    private func makeRunWithPickups() throws -> CaveRun {
        var cells: [CellPosition: Material] = [:]
        for x in 0..<64 {
            cells[CellPosition(x: x, y: 0)] = .solid
        }
        var run = try CaveRun.authored(seed: 7, width: 64, height: 32, cells: cells,
                                       playerPosition: CellPosition(x: 50, y: 1))
        try run.advance(horizontal: 0, jump: false, heldJump: false, activeChunks: nil)
        run.testAppendPickup(.gold(amount: 5), at: CellPosition(x: 20, y: 1))
        run.testAppendPickup(.flask(FlaskFill(material: .oil, cells: 6)), at: CellPosition(x: 30, y: 1))
        // Overlaps the flask's right column: the later id draws on top.
        run.testAppendPickup(.gold(amount: 2), at: CellPosition(x: 31, y: 1))
        return run
    }

    private func makeViewport(_ run: CaveRun) -> FixtureViewport {
        FixtureViewport(
            drawableWidth: Double(FixtureViewport.longEdgeCells),
            drawableHeight: Double(FixtureViewport.longEdgeCells),
            center: run.character.cameraCenter,
            longEdgeCells: FixtureViewport.longEdgeCells,
            worldBounds: nil
        )!
    }

    private func makeCamera(_ run: CaveRun, viewport: FixtureViewport) -> RenderCamera {
        RenderCamera(
            position: SIMD2<Float>(Float(run.character.cameraCenter.x), Float(run.character.cameraCenter.y)),
            columns: viewport.columns,
            rows: viewport.rows,
            longEdgeCells: FixtureViewport.longEdgeCells
        )
    }

    private func makeFrame(_ run: CaveRun, pickups: [PickupEntity], creatures: [Creature] = []) -> RenderFrame {
        let snapshot = run.simulation.snapshot
        var animationTracking = CreatureAnimationTracking()
        return RenderFrameBuilder.make(
            snapshot: snapshot,
            character: run.character,
            witch: nil,
            creatures: creatures,
            blastFlash: snapshot.blastFlash,
            projectileSnapshots: snapshot.projectiles,
            debrisSnapshots: snapshot.debris,
            rigidBodySnapshots: snapshot.rigidBodies,
            animationTracking: &animationTracking,
            pickups: pickups
        )
    }

    private func pixel(_ pixels: [UInt8], at cell: CellPosition, viewport: FixtureViewport) -> [UInt8] {
        let x = cell.x - viewport.center.x + viewport.columns / 2
        let y = viewport.rows / 2 - 1 - cell.y + viewport.center.y
        let base = (y * viewport.columns + x) * 4
        return Array(pixels[base..<base + 4])
    }

    private func bytes(_ color: UInt32) -> [UInt8] {
        withUnsafeBytes(of: color.littleEndian) { Array($0) }
    }

    // MARK: - Glyphs

    func testGoldAndFlaskGlyphsDistinctNonEmpty() {
        let gold = RenderPickup(PickupEntity(id: 1, drop: .gold(amount: 5), position: CellPosition(x: 4, y: 4)))
        let water = RenderPickup(PickupEntity(id: 2, drop: .flask(FlaskFill(material: .water, cells: 3)),
                                              position: CellPosition(x: 8, y: 4)))
        let oil = RenderPickup(PickupEntity(id: 3, drop: .flask(FlaskFill(material: .oil, cells: 3)),
                                            position: CellPosition(x: 12, y: 4)))
        XCTAssertEqual(gold.kind, .gold)
        XCTAssertEqual(water.kind, .flask(.water))
        XCTAssertEqual(gold.position, CellPosition(x: 4, y: 4))

        XCTAssertEqual(gold.glyph.count, 4)
        XCTAssertTrue(gold.glyph.allSatisfy { $0.color == RenderPickup.goldColor })
        XCTAssertEqual(water.glyph.count, 5)
        XCTAssertEqual(water.glyph.filter { $0.color == FixturePixels.materialColor(.water) }.count, 4)
        XCTAssertTrue(water.glyph.contains { $0.dx == 0 && $0.dy == 2 && $0.color == RenderPickup.flaskGlassColor })

        let goldColors = Set(gold.glyph.map(\.color))
        let waterColors = Set(water.glyph.map(\.color))
        let oilColors = Set(oil.glyph.map(\.color))
        XCTAssertTrue(goldColors.isDisjoint(with: waterColors), "gold and flask glyphs share a color")
        XCTAssertNotEqual(waterColors, oilColors, "flask glyph ignores its fill")
        XCTAssertFalse(goldColors.contains(0))
        XCTAssertFalse(waterColors.contains(0))
    }

    func testWandPartGlyphDistinctFromGoldFlaskAndMaterials() {
        let part = RenderPickup(PickupEntity(id: 1, drop: .wandPart(WandPart(partType: .core, tier: 0, partId: "p")),
                                             position: CellPosition(x: 4, y: 4)))
        XCTAssertEqual(part.kind, .wandPart)
        XCTAssertEqual(part.glyph.count, 4)
        XCTAssertEqual(Set(part.glyph.map { CellPosition(x: $0.dx, y: $0.dy) }),
                       [CellPosition(x: 0, y: 0), CellPosition(x: 1, y: 0),
                        CellPosition(x: 0, y: 1), CellPosition(x: 1, y: 1)])
        XCTAssertTrue(part.glyph.allSatisfy { $0.color == 0xffe65aaa })
        XCTAssertNotEqual(RenderPickup.wandPartColor, RenderPickup.goldColor)
        XCTAssertNotEqual(RenderPickup.wandPartColor, RenderPickup.flaskGlassColor)
        for material in Material.allCases {
            XCTAssertNotEqual(RenderPickup.wandPartColor, FixturePixels.materialColor(material),
                              "wand part shares a color with \(material)")
        }
    }

    func testNewMaterialsHaveDistinctColors() {
        let remains: [Material] = [.corpse, .bone, .ash]
        for material in remains {
            let color = FixturePixels.materialColor(material)
            for other in Material.allCases where other != material {
                XCTAssertNotEqual(color, FixturePixels.materialColor(other), "\(material) shares a color with \(other)")
            }
            XCTAssertNotEqual(
                FixturePixels.cellColor(material: material, isBurning: false, worldX: 3, worldY: 5, tick: 0), 0,
                "\(material) draws no cell color"
            )
        }
    }

    // MARK: - Parity

    func testRasterizeAndRenderGraphDrawPickupsIdentically() throws {
        let run = try makeRunWithPickups()
        let snapshot = run.simulation.snapshot
        let viewport = makeViewport(run)
        let camera = makeCamera(run, viewport: viewport)
        // The first gold lies in front of the crawler.
        let creatures = [Creature(id: 1, kind: .crawler, position: CellPosition(x: 19, y: 1))]
        let frame = makeFrame(run, pickups: run.pickups, creatures: creatures)
        XCTAssertEqual(frame.pickups.map(\.id), [1, 2, 3])

        let raster = FixturePixels.rasterize(snapshot: snapshot, viewport: viewport, character: run.character,
                                             creatures: creatures, pickups: run.pickups, frame: snapshot.tick)
        let frameRaster = FixturePixels.rasterizeFromRenderFrame(renderFrame: frame, viewport: viewport,
                                                                 camera: camera, snapshot: snapshot)
        let fixture = raster.pixels, fromFrame = frameRaster.pixels
        let outputs = RenderGraph.executeHeadless(frame: frame, viewport: viewport, camera: camera, snapshot: snapshot)
        let graph = RenderGraph.composite(outputs, viewport: viewport, frame: frame, camera: camera)

        XCTAssertTrue(fixture == fromFrame, "rasterize and rasterizeFromRenderFrame differ")
        XCTAssertTrue(graph == fromFrame, "RenderGraph composite and rasterizeFromRenderFrame differ")

        let figures = CreatureFigureFixture.windowPictures(of: RenderGraph.figureLayer(
            outputs, viewport: viewport, frame: frame, camera: camera, flash: nil))
        XCTAssertEqual(CreatureFigureFixture.windowPictures(of: raster.figures), figures)
        XCTAssertEqual(CreatureFigureFixture.windowPictures(of: frameRaster.figures), figures)
        let uncovered = FixturePixels.rasterize(snapshot: snapshot, viewport: viewport, character: run.character,
                                                creatures: creatures, frame: snapshot.tick).figures
        XCTAssertNotEqual(CreatureFigureFixture.windowPictures(of: uncovered), figures,
                          "the pickup is behind the creature")

        let goldBytes = bytes(RenderPickup.goldColor)
        let oilBytes = bytes(FixturePixels.materialColor(.oil))
        XCTAssertEqual(pixel(graph, at: CellPosition(x: 20, y: 1), viewport: viewport), goldBytes)
        XCTAssertEqual(pixel(graph, at: CellPosition(x: 21, y: 2), viewport: viewport), goldBytes)
        XCTAssertEqual(pixel(graph, at: CellPosition(x: 30, y: 1), viewport: viewport), oilBytes)
        XCTAssertEqual(pixel(graph, at: CellPosition(x: 30, y: 3), viewport: viewport),
                       bytes(RenderPickup.flaskGlassColor))
        XCTAssertEqual(pixel(graph, at: CellPosition(x: 31, y: 1), viewport: viewport), goldBytes,
                       "later pickup id draws on top")

        let without = FixturePixels.rasterize(snapshot: snapshot, viewport: viewport, character: run.character,
                                              frame: snapshot.tick).pixels
        XCTAssertFalse(without == fixture, "pickups draw nothing")
        XCTAssertTrue(
            without == FixturePixels.rasterizeFromRenderFrame(renderFrame: makeFrame(run, pickups: []),
                                                              viewport: viewport, camera: camera,
                                                              snapshot: snapshot).pixels,
            "frames without pickups differ between paths"
        )
    }

    func testWandPartPickupDrawsIdenticallyOnRasterAndRenderGraph() throws {
        var run = try makeRunWithPickups()
        run.testAppendPickup(.wandPart(WandPart(partType: .emitter, tier: 2, partId: "p")),
                             at: CellPosition(x: 40, y: 1))
        let snapshot = run.simulation.snapshot
        let viewport = makeViewport(run)
        let camera = makeCamera(run, viewport: viewport)
        let frame = makeFrame(run, pickups: run.pickups)

        let fixture = FixturePixels.rasterize(snapshot: snapshot, viewport: viewport, character: run.character,
                                              pickups: run.pickups, frame: snapshot.tick).pixels
        let fromFrame = FixturePixels.rasterizeFromRenderFrame(renderFrame: frame, viewport: viewport,
                                                               camera: camera, snapshot: snapshot).pixels
        let outputs = RenderGraph.executeHeadless(frame: frame, viewport: viewport, camera: camera, snapshot: snapshot)
        let graph = RenderGraph.composite(outputs, viewport: viewport, frame: frame, camera: camera)

        XCTAssertTrue(fixture == fromFrame, "rasterize and rasterizeFromRenderFrame differ")
        XCTAssertTrue(graph == fromFrame, "RenderGraph composite and rasterizeFromRenderFrame differ")
        for cell in [CellPosition(x: 40, y: 1), CellPosition(x: 41, y: 1),
                     CellPosition(x: 40, y: 2), CellPosition(x: 41, y: 2)] {
            XCTAssertEqual(pixel(graph, at: cell, viewport: viewport), bytes(RenderPickup.wandPartColor), "\(cell)")
        }
    }

    // MARK: - Read-only rendering

    func testRenderingDoesNotMutateRunOrSnapshot() throws {
        let run = try makeRunWithPickups()
        let snapshot = run.simulation.snapshot
        let digest = snapshot.digest
        let sessionDigest = run.sessionDigest
        let pickups = run.pickups
        let runGold = run.runGold

        let viewport = makeViewport(run)
        let camera = makeCamera(run, viewport: viewport)
        let frame = makeFrame(run, pickups: run.pickups)
        _ = FixturePixels.rasterize(snapshot: snapshot, viewport: viewport, character: run.character,
                                    creatures: run.creatures, pickups: run.pickups, frame: snapshot.tick)
        _ = FixturePixels.rasterizeFromRenderFrame(renderFrame: frame, viewport: viewport,
                                                   camera: camera, snapshot: snapshot)
        let outputs = RenderGraph.executeHeadless(frame: frame, viewport: viewport, camera: camera, snapshot: snapshot)
        _ = RenderGraph.composite(outputs, viewport: viewport, frame: frame, camera: camera)

        XCTAssertEqual(snapshot.digest, digest)
        XCTAssertEqual(run.simulation.snapshot.digest, digest)
        XCTAssertEqual(run.sessionDigest, sessionDigest)
        XCTAssertEqual(run.pickups, pickups)
        XCTAssertEqual(run.runGold, runGold)
        XCTAssertEqual(pickups.count, 3)
    }
}
