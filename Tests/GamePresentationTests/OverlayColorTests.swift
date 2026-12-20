import XCTest
import GamePresentation
@testable import SimulationCore

/// Overlay colours (projectiles, debris, blast flash) are pinned by their
/// displayed RGB, every consumer decodes them the same way, and the blast
/// flash fades by one shared source-over blend.
final class OverlayColorTests: XCTestCase {
    /// Displayed RGB of `FixturePixels.materialColor`, written as literals so a
    /// byte-order slip in the table cannot hide behind a call to it.
    private func expectedRGB(_ material: Material) -> [UInt8] {
        switch material {
        case .empty:         return [255, 255, 255]
        case .solid:         return [128, 128, 128]
        case .sand:          return [244, 208, 63]
        case .water:         return [52, 152, 219]
        case .fire:          return [231, 76, 60]
        case .pitch:         return [44, 44, 44]
        case .oil:           return [155, 140, 67]
        case .steam:         return [255, 232, 232]
        case .lava:          return [255, 68, 51]
        case .acid:          return [85, 204, 51]
        case .blood:         return [136, 34, 51]
        case .slime:         return [136, 221, 85]
        case .ice:           return [170, 221, 238]
        case .gunpowder:     return [85, 85, 85]
        case .gold:          return [255, 204, 51]
        case .magicLiquid:   return [153, 51, 204]
        case .sanctuaryWall: return [128, 128, 128]
        case .crystal:       return [153, 102, 255]
        case .corpse:        return [140, 58, 58]
        case .bone:          return [236, 228, 216]
        case .ash:           return [128, 125, 122]
        }
    }

    /// Fire flash over black, single cell, per age 0...11:
    /// channel = fire * alpha / 255 with alpha = 255 * (12 - age) / 12, truncating.
    private let flashOverBlackByAge: [[UInt8]] = [
        [231, 76, 60], [211, 69, 54], [192, 63, 49], [173, 56, 44],
        [154, 50, 40], [134, 44, 34], [115, 37, 29], [96, 31, 24],
        [77, 25, 20], [57, 18, 14], [38, 12, 9], [19, 6, 4],
    ]

    private static let consumerMaterials: [Material] = [.fire, .water, .sand, .lava, .blood, .gold]

    func testOverlayColorDisplayedRGBForEveryMaterial() {
        for material in Material.allCases {
            let bytes = withUnsafeBytes(of: FixturePixels.materialColor(material).littleEndian, Array.init)
            XCTAssertEqual(bytes, expectedRGB(material) + [255], "Displayed RGBA of the \(material) overlay colour")
        }
    }

    func testOverlayConsumersAgreeOnRGB() throws {
        let viewport = try XCTUnwrap(FixtureViewport(drawableWidth: 200, drawableHeight: 200, center: .init(x: 0, y: 0)))
        let camera = RenderCamera(
            position: SIMD2<Float>(0, 0),
            columns: viewport.columns,
            rows: viewport.rows,
            longEdgeCells: FixtureViewport.longEdgeCells
        )
        let context = RenderContext(viewport: viewport, frameIndex: 1, camera: camera)
        // Off screen, so the player block never covers the overlay pixel.
        let character = FixtureCharacter(position: CellPosition(x: 1000, y: 1000))
        let centerOffset = ((viewport.rows / 2 - 1) * viewport.columns + viewport.columns / 2) * 4
        func centerRGB(_ pixels: [UInt8]) -> [UInt8] {
            Array(pixels[centerOffset..<centerOffset + 3])
        }
        func snapshot(projectiles: [ProjectileSnapshot] = [], debris: [DebrisParticleSnapshot] = [],
                      blastFlash: BlastFlash = BlastFlash(cells: [], tick: 0)) -> SimulationSnapshot {
            SimulationSnapshot(
                tick: 1, seed: 42, randomState: 42,
                chunks: [], blastFlash: blastFlash,
                projectiles: projectiles, debris: debris, rigidBodies: []
            )
        }
        func renderFrame(for snapshot: SimulationSnapshot) -> RenderFrame {
            var deadTracking: RenderFrameBuilder.DeadCreatureTracking = [:]
            return RenderFrameBuilder.make(
                snapshot: snapshot,
                previousSnapshot: nil,
                character: character,
                creatures: [],
                blastFlash: snapshot.blastFlash,
                projectileSnapshots: snapshot.projectiles,
                debrisSnapshots: snapshot.debris,
                rigidBodySnapshots: [],
                deadCreatureTracking: &deadTracking
            )
        }
        func fixturePathsRGB(_ snapshot: SimulationSnapshot) -> (rasterize: [UInt8], fromRenderFrame: [UInt8]) {
            let monolithic = FixturePixels.rasterize(snapshot: snapshot, viewport: viewport, character: character)
            let (fromFrame, _) = FixturePixels.rasterizeFromRenderFrame(
                renderFrame: renderFrame(for: snapshot), viewport: viewport, camera: camera, snapshot: snapshot
            )
            return (centerRGB(monolithic.pixels), centerRGB(fromFrame))
        }
        let blueprints = RecipeRegistry.blueprintById.sorted { $0.key < $1.key }

        for material in Self.consumerMaterials {
            let expected = expectedRGB(material)
            let debris = DebrisParticleSnapshot(from: DebrisParticle(
                id: 1, material: material, position: FixedPoint.fromCells(x: 0, y: 0),
                velocity: .zero, gravityFactor: 128, lifetimeTicks: 120
            ))
            let debrisSnapshot = snapshot(debris: [debris])
            let debrisFrame = renderFrame(for: debrisSnapshot)

            // (a) ParticlePass debris pixel.
            let particleOutput = ParticlePass().execute(context: context, frame: debrisFrame)
            XCTAssertEqual(centerRGB(particleOutput.pixels), expected, "ParticlePass debris \(material)")

            // (c, d) FixturePixels debris overlay on both rasterize paths.
            let debrisPaths = fixturePathsRGB(debrisSnapshot)
            XCTAssertEqual(debrisPaths.rasterize, expected, "rasterize debris \(material)")
            XCTAssertEqual(debrisPaths.fromRenderFrame, expected, "rasterizeFromRenderFrame debris \(material)")

            // (e) RenderFrameBuilder debris emitter colour.
            let emitter = try XCTUnwrap(debrisFrame.particleEmitters.first { $0.type == .debris })
            let emitterRGB = [emitter.params.color.x, emitter.params.color.y, emitter.params.color.z]
                .map { UInt8(($0 * 255).rounded()) }
            XCTAssertEqual(emitterRGB, expected, "RenderFrameBuilder debris emitter \(material)")

            // (b) ProjectilePass, plus the projectile overlay on both rasterize paths.
            let blueprint = blueprints.first { $0.value.primaryMaterial == material }
            if material == .sand {
                XCTAssertNil(blueprint, "no sand-primary blueprint: ProjectilePass cannot draw sand")
                continue
            }
            let blueprintId = try XCTUnwrap(blueprint?.key, "no \(material)-primary blueprint")
            let projectile = ProjectileSnapshot(
                id: 1, blueprintId: blueprintId, position: FixedPoint.fromCells(x: 0, y: 0),
                velocity: FixedPoint(x: 0, y: 0), gravityFactor: 0, maxSpeed: 128,
                lifetimeTicks: 60, age: 0, hasImpacted: false
            )
            let projectileSnapshot = snapshot(projectiles: [projectile])
            let projectileOutput = ProjectilePass().execute(context: context, frame: renderFrame(for: projectileSnapshot))
            XCTAssertEqual(centerRGB(projectileOutput.pixels), expected, "ProjectilePass \(material) (\(blueprintId))")
            let projectilePaths = fixturePathsRGB(projectileSnapshot)
            XCTAssertEqual(projectilePaths.rasterize, expected, "rasterize projectile \(material)")
            XCTAssertEqual(projectilePaths.fromRenderFrame, expected, "rasterizeFromRenderFrame projectile \(material)")
        }

        // The explosion emitter of an active blast flash carries the fire colour.
        let flashFrame = renderFrame(for: snapshot(blastFlash: BlastFlash(cells: [CellPosition(x: 0, y: 0)], tick: 1)))
        let explosion = try XCTUnwrap(flashFrame.particleEmitters.first { $0.type == .explosion })
        XCTAssertEqual(explosion.params.color, SIMD3<Float>(231, 76, 60) / 255, "Explosion emitter colour")
    }

    /// A debris overlay keeps its displayed RGB over a biome background, which
    /// shows on the cell beside it, on both rasterize paths and the graph.
    func testOverlayDrawsOverBiomeBackground() throws {
        let viewport = try XCTUnwrap(FixtureViewport(drawableWidth: 200, drawableHeight: 200, center: .init(x: 0, y: 0)))
        let camera = RenderCamera(
            position: SIMD2<Float>(0, 0),
            columns: viewport.columns,
            rows: viewport.rows,
            longEdgeCells: FixtureViewport.longEdgeCells
        )
        let style = try XCTUnwrap(BackgroundPattern.styleIndex(forBiome: "Ember Shafts"))
        let background = BackgroundBiomeSource.uniform(style: style)
        let character = FixtureCharacter(position: CellPosition(x: 1000, y: 1000))
        let debris = DebrisParticleSnapshot(from: DebrisParticle(
            id: 1, material: .fire, position: FixedPoint.fromCells(x: 0, y: 0),
            velocity: .zero, gravityFactor: 128, lifetimeTicks: 120
        ))
        let snapshot = SimulationSnapshot(
            tick: 1, seed: 42, randomState: 42,
            chunks: [], blastFlash: BlastFlash(cells: [], tick: 0),
            projectiles: [], debris: [debris], rigidBodies: []
        )
        var deadTracking: RenderFrameBuilder.DeadCreatureTracking = [:]
        let frame = RenderFrameBuilder.make(
            snapshot: snapshot,
            previousSnapshot: nil,
            character: character,
            creatures: [],
            blastFlash: snapshot.blastFlash,
            projectileSnapshots: [],
            debrisSnapshots: snapshot.debris,
            rigidBodySnapshots: [],
            deadCreatureTracking: &deadTracking,
            background: background
        )
        let centerOffset = ((viewport.rows / 2 - 1) * viewport.columns + viewport.columns / 2) * 4
        let besideOffset = centerOffset + 4
        let besideColor = BackgroundPattern.color(worldX: 1, worldY: 0, style: style)
        let besideBackground = withUnsafeBytes(of: besideColor) { Array($0) }
        let layers = RenderGraph.defaultGraph.execute(
            frame: frame, viewport: viewport, camera: camera, snapshot: snapshot, includeLighting: false
        )
        let paths: [(name: String, pixels: [UInt8])] = [
            ("rasterize", FixturePixels.rasterize(snapshot: snapshot, viewport: viewport, character: character,
                                                  background: background).pixels),
            ("rasterizeFromRenderFrame", FixturePixels.rasterizeFromRenderFrame(
                renderFrame: frame, viewport: viewport, camera: camera, snapshot: snapshot
            ).pixels),
            ("graph", RenderGraph.composite(layers, viewport: viewport, frame: frame, camera: camera)),
        ]
        for (name, pixels) in paths {
            XCTAssertEqual(Array(pixels[centerOffset..<centerOffset + 3]), expectedRGB(.fire), "\(name) debris over the background")
            XCTAssertEqual(Array(pixels[besideOffset..<besideOffset + 4]), besideBackground, "\(name) background beside the debris")
        }
    }

    func testBlastFlashFadeOverBlack() throws {
        let viewport = try XCTUnwrap(FixtureViewport(
            drawableWidth: 160, drawableHeight: 160, center: CellPosition(x: 0, y: 0), longEdgeCells: 16
        ))
        let camera = RenderCamera(
            position: .zero, columns: viewport.columns, rows: viewport.rows, longEdgeCells: FixtureViewport.longEdgeCells
        )
        let pixelCount = viewport.columns * viewport.rows
        func layer(_ rgba: [UInt8]) -> LayerOutput {
            LayerOutput(pixels: Array((0..<pixelCount).map { _ in rgba }.joined()))
        }
        let transparent = layer([0, 0, 0, 0])
        let layers = [layer([0, 0, 0, 255]), transparent, transparent, transparent, transparent]
        func composite(frameTick: UInt64, flashCells: [CellPosition]) -> [UInt8] {
            let frame = RenderFrame(
                materialDirtyRects: [],
                creatures: [],
                particleEmitters: [],
                lightSources: [],
                camera: CameraData(targetCenter: .zero),
                tick: frameTick,
                blastFlash: BlastFlash(cells: flashCells, tick: 100)
            )
            return RenderGraph.composite(layers, viewport: viewport, frame: frame, camera: camera, lighting: .unlit)
        }
        let flashCell = [CellPosition(x: 0, y: 0)]
        let flashIndex = ((viewport.rows / 2 - 1) * viewport.columns + viewport.columns / 2) * 4

        var previous: [UInt8]?
        for age in 0...12 {
            let pixels = composite(frameTick: 100 + UInt64(age), flashCells: flashCell)
            let rgb = Array(pixels[flashIndex..<flashIndex + 3])
            if age < flashOverBlackByAge.count {
                XCTAssertEqual(rgb, flashOverBlackByAge[age], "Flash over black at age \(age)")
            } else {
                XCTAssertEqual(rgb, [0, 0, 0], "No flash left at age \(age)")
            }
            if let previous {
                for channel in 0..<3 {
                    XCTAssertLessThan(rgb[channel], previous[channel], "Channel \(channel) weaker at age \(age)")
                }
            }
            previous = rgb
        }
        for frameTick: UInt64 in [99, 112, 113, 200] {
            XCTAssertEqual(composite(frameTick: frameTick, flashCells: flashCell),
                           composite(frameTick: frameTick, flashCells: []),
                           "No flash drawn at frame tick \(frameTick)")
        }

        for age in 0..<flashOverBlackByAge.count {
            let fade = try XCTUnwrap(FixturePixels.blastFlashFade(frameTick: 100 + UInt64(age), flashTick: 100))
            XCTAssertEqual(fade.age, age)
            let blended = FixturePixels.blendBlastFlash(onto: 0xff00_0000, alpha: fade.alpha)
            XCTAssertEqual(withUnsafeBytes(of: blended.littleEndian, Array.init), flashOverBlackByAge[age] + [255],
                           "blendBlastFlash over black at age \(age)")
        }
        XCTAssertNil(FixturePixels.blastFlashFade(frameTick: 99, flashTick: 100), "No fade before the flash")
        XCTAssertNil(FixturePixels.blastFlashFade(frameTick: 112, flashTick: 100), "No fade at the lifetime")
        XCTAssertNil(FixturePixels.blastFlashFade(frameTick: 113, flashTick: 100), "No fade after the lifetime")
    }

    func testFixturePathsFlashFade() throws {
        let viewport = try XCTUnwrap(FixtureViewport(drawableWidth: 200, drawableHeight: 200, center: .init(x: 0, y: 0)))
        let camera = RenderCamera(
            position: SIMD2<Float>(0, 0),
            columns: viewport.columns,
            rows: viewport.rows,
            longEdgeCells: FixtureViewport.longEdgeCells
        )
        let character = FixtureCharacter(position: CellPosition(x: 1000, y: 1000))
        let centerOffset = ((viewport.rows / 2 - 1) * viewport.columns + viewport.columns / 2) * 4
        func render(age: UInt64, flashCells: [CellPosition]) -> [UInt8] {
            let snapshot = SimulationSnapshot(
                tick: 100 + age, seed: 42, randomState: 42,
                chunks: [], blastFlash: BlastFlash(cells: flashCells, tick: 100),
                projectiles: [], debris: [], rigidBodies: []
            )
            var deadTracking: RenderFrameBuilder.DeadCreatureTracking = [:]
            let frame = RenderFrameBuilder.make(
                snapshot: snapshot,
                previousSnapshot: nil,
                character: character,
                creatures: [],
                blastFlash: snapshot.blastFlash,
                projectileSnapshots: [],
                debrisSnapshots: [],
                rigidBodySnapshots: [],
                deadCreatureTracking: &deadTracking
            )
            let monolithic = FixturePixels.rasterize(snapshot: snapshot, viewport: viewport, character: character).pixels
            let (fromFrame, _) = FixturePixels.rasterizeFromRenderFrame(
                renderFrame: frame, viewport: viewport, camera: camera, snapshot: snapshot
            )
            XCTAssertEqual(monolithic, fromFrame, "rasterize and rasterizeFromRenderFrame agree at age \(age)")
            return monolithic
        }
        let flashCell = [CellPosition(x: 0, y: 0)]

        let ageZero = render(age: 0, flashCells: flashCell)
        XCTAssertEqual(Array(ageZero[centerOffset..<centerOffset + 3]), [231, 76, 60], "Age 0 is the fire colour")
        let ageSix = render(age: 6, flashCells: flashCell)
        // alpha 127 over the background (15, 20, 31): (231 * 127 + 15 * 128) / 255 = 122, ...
        XCTAssertEqual(Array(ageSix[centerOffset..<centerOffset + 3]), [122, 47, 45], "Age 6 is half faded")

        var previousRed: UInt8?
        for age: UInt64 in 0...12 {
            let red = render(age: age, flashCells: flashCell)[centerOffset]
            if let previousRed {
                XCTAssertLessThan(red, previousRed, "Red weaker at age \(age)")
            }
            previousRed = red
        }
        for age: UInt64 in [12, 13] {
            XCTAssertEqual(render(age: age, flashCells: flashCell), render(age: age, flashCells: []),
                           "No flash drawn at age \(age)")
        }
    }
}
