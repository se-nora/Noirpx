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
        case .topsoil:       return [74, 61, 46]
        case .sandstone:     return [136, 168, 204]
        case .denseRock:     return [51, 68, 85]
        case .volcanicRock:  return [74, 51, 85]
        case .permafrost:    return [204, 238, 255]
        case .coal:          return [26, 26, 26]
        case .wood:          return [74, 51, 34]
        case .metal:         return [136, 168, 204]
        case .glass:         return [238, 255, 255]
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
        // Off screen, so no hazard mark covers the overlay pixel.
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
            var animationTracking = CreatureAnimationTracking()
            return RenderFrameBuilder.make(
                snapshot: snapshot,
                previousSnapshot: nil,
                character: character,
                witch: nil,
                creatures: [],
                blastFlash: snapshot.blastFlash,
                projectileSnapshots: snapshot.projectiles,
                debrisSnapshots: snapshot.debris,
                rigidBodySnapshots: [],
                animationTracking: &animationTracking
            )
        }
        func fixturePathsRGB(_ snapshot: SimulationSnapshot) -> (rasterize: [UInt8], fromRenderFrame: [UInt8]) {
            let monolithic = FixturePixels.rasterize(snapshot: snapshot, viewport: viewport, character: character)
            let (fromFrame, _, _) = FixturePixels.rasterizeFromRenderFrame(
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
        var animationTracking = CreatureAnimationTracking()
        let frame = RenderFrameBuilder.make(
            snapshot: snapshot,
            previousSnapshot: nil,
            character: character,
            witch: nil,
            creatures: [],
            blastFlash: snapshot.blastFlash,
            projectileSnapshots: [],
            debrisSnapshots: snapshot.debris,
            rigidBodySnapshots: [],
            animationTracking: &animationTracking,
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
            var animationTracking = CreatureAnimationTracking()
            let frame = RenderFrameBuilder.make(
                snapshot: snapshot,
                previousSnapshot: nil,
                character: character,
                witch: nil,
                creatures: [],
                blastFlash: snapshot.blastFlash,
                projectileSnapshots: [],
                debrisSnapshots: [],
                rigidBodySnapshots: [],
                animationTracking: &animationTracking
            )
            let monolithic = FixturePixels.rasterize(snapshot: snapshot, viewport: viewport, character: character).pixels
            let (fromFrame, _, _) = FixturePixels.rasterizeFromRenderFrame(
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

        // Eight flash cells in a row at age 6 (ring radius 48): world (3, 47) is
        // on seven of the rings and half faded, like a pixel covered once.
        let burst = render(age: 6, flashCells: (0...7).map { CellPosition(x: $0, y: 0) })
        let sharedRingOffset = centerOffset + (3 - 47 * viewport.columns) * 4
        XCTAssertEqual(Array(burst[centerOffset..<centerOffset + 3]), [122, 47, 45], "A flash cell of the burst")
        XCTAssertEqual(Array(burst[sharedRingOffset..<sharedRingOffset + 3]), [122, 47, 45],
                       "A pixel on seven rings of the burst")
    }

    /// Every pixel the blast flash covers, as a flash cell or on a shockwave
    /// ring, is blended once, however many flash cells cover it; every other
    /// pixel is untouched. A flash cell outside the viewport draws nothing, not
    /// even the part of its ring that reaches into the view.
    func testBlastFlashBlendsEachCoveredPixelOnceHoweverManyCellsCoverIt() throws {
        let center = CellPosition(x: 5, y: -3)
        let viewport = try XCTUnwrap(FixtureViewport(
            drawableWidth: 200, drawableHeight: 200, center: center, longEdgeCells: 200
        ))
        let columns = viewport.columns
        let rows = viewport.rows
        XCTAssertEqual([columns, rows], [200, 200])
        let camera = RenderCamera(
            position: SIMD2<Float>(Float(center.x), Float(center.y)), columns: columns, rows: rows, longEdgeCells: 200
        )
        let style = try XCTUnwrap(BackgroundPattern.styleIndex(forBiome: "Ember Shafts"))
        let background = BackgroundBiomeSource.uniform(style: style)
        let character = FixtureCharacter(position: CellPosition(x: 1000, y: 1000))
        let transparent = LayerOutput(pixels: [UInt8](repeating: 0, count: columns * rows * 4))
        let pattern = LayerOutput(pixels: (0..<columns * rows).flatMap { pixel -> [UInt8] in
            [UInt8(pixel * 7 % 256), UInt8(pixel * 13 % 251), UInt8(pixel * 29 % 241), 255]
        })
        let layers = [pattern, transparent, transparent, transparent, transparent]
        let flashTick: UInt64 = 100

        func snapshotAndFrame(age: Int, flashCells: [CellPosition]) -> (SimulationSnapshot, RenderFrame) {
            let snapshot = SimulationSnapshot(
                tick: flashTick + UInt64(age), seed: 42, randomState: 42,
                chunks: [], blastFlash: BlastFlash(cells: flashCells, tick: flashTick),
                projectiles: [], debris: [], rigidBodies: []
            )
            var animationTracking = CreatureAnimationTracking()
            let frame = RenderFrameBuilder.make(
                snapshot: snapshot,
                previousSnapshot: nil,
                character: character,
                witch: nil,
                creatures: [],
                blastFlash: snapshot.blastFlash,
                projectileSnapshots: [],
                debrisSnapshots: [],
                rigidBodySnapshots: [],
                animationTracking: &animationTracking,
                background: background
            )
            return (snapshot, frame)
        }
        let paths: [(name: String, render: (SimulationSnapshot, RenderFrame) -> [UInt8])] = [
            ("composite", { _, frame in
                RenderGraph.composite(layers, viewport: viewport, frame: frame, camera: camera, lighting: .unlit)
            }),
            ("rasterize", { snapshot, _ in
                FixturePixels.rasterize(snapshot: snapshot, viewport: viewport, character: character,
                                        background: background).pixels
            }),
            ("rasterizeFromRenderFrame", { snapshot, frame in
                FixturePixels.rasterizeFromRenderFrame(renderFrame: frame, viewport: viewport, camera: camera,
                                                       snapshot: snapshot).pixels
            }),
        ]

        func pixelIndex(column: Int, row: Int) -> Int? {
            (0..<columns).contains(column) && (0..<rows).contains(row) ? row * columns + column : nil
        }
        /// Pixel of each flash cell whose own pixel is in the viewport.
        func flashPixels(_ flashCells: [CellPosition]) -> [Int] {
            flashCells.compactMap {
                pixelIndex(column: $0.x - center.x + columns / 2, row: rows / 2 - 1 - $0.y + center.y)
            }
        }
        /// How many times each pixel is covered, as a flash cell or on a ring.
        func coverage(_ flashCells: [CellPosition], age: Int) -> [Int] {
            var counts = [Int](repeating: 0, count: columns * rows)
            let radius = 8 * age
            for flashPixel in flashPixels(flashCells) {
                counts[flashPixel] += 1
                guard radius > 0 else { continue }
                for dy in -radius...radius {
                    for dx in -radius...radius {
                        let squared = dx * dx + dy * dy
                        guard squared > (radius - 1) * (radius - 1), squared <= radius * radius,
                              let ringPixel = pixelIndex(column: flashPixel % columns + dx, row: flashPixel / columns + dy)
                        else { continue }
                        counts[ringPixel] += 1
                    }
                }
            }
            return counts
        }

        let cases: [(name: String, offsets: [(x: Int, y: Int)])] = [
            ("one cell", [(0, 0)]),
            ("eight adjacent", (0...7).map { ($0, 0) }),
            ("eight apart", [(0, 0), (8, 0)]),
            ("duplicate", [(0, 0), (0, 0)]),
            ("outside the viewport", [(0, 0), (101, 0)]),
            ("clipped by the edges", [(-98, 98)]),
        ]
        let lifetime = Int(BlastFlash.maxLifetimeTicks)
        for age in 0...lifetime {
            let (baseSnapshot, baseFrame) = snapshotAndFrame(age: age, flashCells: [])
            let bases = paths.map { $0.render(baseSnapshot, baseFrame) }
            let alpha = UInt8(255 * (lifetime - age) / lifetime)
            for (caseName, offsets) in cases {
                let flashCells = offsets.map { CellPosition(x: center.x + $0.x, y: center.y + $0.y) }
                let counts = age < lifetime
                    ? coverage(flashCells, age: age) : [Int](repeating: 0, count: columns * rows)
                if (1..<lifetime).contains(age) {
                    let ownPixels = Set(flashPixels(flashCells))
                    let ringCounts = counts.indices.filter { !ownPixels.contains($0) }.map { counts[$0] }
                    XCTAssertTrue(ringCounts.contains { $0 >= 1 }, "\(caseName) shows a ring at age \(age)")
                    if caseName == "eight adjacent" {
                        XCTAssertTrue(ringCounts.contains { $0 >= 2 }, "\(caseName) overlaps its rings at age \(age)")
                    }
                    if caseName == "eight apart", age == 1 {
                        XCTAssertEqual(ownPixels.map { counts[$0] }, [2, 2], "each flash cell is on the other's ring")
                    }
                }

                let (snapshot, frame) = snapshotAndFrame(age: age, flashCells: flashCells)
                for (path, base) in zip(paths, bases) {
                    var expected = base
                    for pixel in counts.indices where counts[pixel] > 0 {
                        let blended = FixturePixels.blendBlastFlash(
                            onto: FixturePixels.loadRGBA(base, pixel: pixel), alpha: alpha
                        )
                        FixturePixels.storeRGBA(blended, into: &expected, pixel: pixel)
                    }
                    let actual = path.render(snapshot, frame)
                    guard actual != expected else { continue }
                    let differingByte = zip(actual, expected).enumerated().first { $0.element.0 != $0.element.1 }?.offset
                    let pixel = (differingByte ?? 0) / 4
                    XCTFail("""
                    \(path.name), \(caseName), age \(age): first differing pixel at column \(pixel % columns), \
                    row \(pixel / columns), covered \(counts[pixel]) times
                    """)
                }
            }
        }
    }
}
