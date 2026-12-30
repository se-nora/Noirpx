import WorldTestSupport
import XCTest
@testable import GamePresentation
@testable import SimulationCore

/// The biome background behind empty cells: world-locked on every render
/// path, replacing only `.empty` pixels, and lit by the existing composite.
final class BackgroundCompositionTests: XCTestCase {
    private let generator = StreamedWorldGenerator(seed: DailyWorld.seed)
    private let legacyBytes: [UInt8] = [0x0f, 0x14, 0x1f, 0xff]

    private struct UnexpectedSource: Error {
        let source: BackgroundBiomeSource
    }

    private func emberShafts() throws -> BackgroundBiomeSource {
        .uniform(style: try XCTUnwrap(BackgroundPattern.styleIndex(forBiome: "Ember Shafts")))
    }

    /// Seed-1 residents x chunks 0...3, y chunks -264...-257 (depths 16,384...16,895), across band boundary 4.
    private func boundaryColumns() throws -> BackgroundBiomeSource {
        let residents = Set((0...3).flatMap { chunkX in (-264 ... -257).map { ChunkPosition(x: chunkX, y: $0) } })
        let source = BackgroundBiomeSource.streamed(generator: generator, residentChunks: residents)
        guard case .columns = source else { throw UnexpectedSource(source: source) }
        return source
    }

    /// World row of the first cell of band 4 at `x`.
    private func boundaryWorldY(atX x: Int) -> Int {
        -1 - generator.bandBoundaryDepth(4, atX: x)
    }

    private func makeViewport(columns: Int, rows: Int, center: CellPosition) throws -> FixtureViewport {
        let viewport = try XCTUnwrap(FixtureViewport(
            drawableWidth: Double(columns) * 10,
            drawableHeight: Double(rows) * 10,
            center: center,
            longEdgeCells: max(columns, rows)
        ))
        XCTAssertEqual(viewport.columns, columns)
        XCTAssertEqual(viewport.rows, rows)
        return viewport
    }

    /// A frame whose player is far off screen.
    private func makeFrame(background: BackgroundBiomeSource, tick: UInt64 = 0,
                           lights: [RenderLightSource] = []) -> RenderFrame {
        RenderFrame(
            materialDirtyRects: [],
            creatures: [],
            particleEmitters: [],
            lightSources: lights,
            camera: CameraData(targetCenter: SIMD2<Float>(-100_000, -100_000)),
            tick: tick,
            background: background
        )
    }

    /// Snapshot holding exactly `cells`, every other cell of their chunks
    /// (and of `extraChunks`) empty.
    private func makeSnapshot(_ cells: [CellPosition: Material], extraChunks: [ChunkPosition] = [],
                              tick: UInt64 = 0) -> SimulationSnapshot {
        let width = Simulation.chunkWidth
        var chunkCells: [ChunkPosition: [Material]] = [:]
        for position in extraChunks {
            chunkCells[position] = [Material](repeating: .empty, count: width * width)
        }
        for (cell, material) in cells {
            let position = ChunkPosition(x: cell.x >> 6, y: cell.y >> 6)
            var materials = chunkCells[position] ?? [Material](repeating: .empty, count: width * width)
            materials[(cell.y & (width - 1)) * width + (cell.x & (width - 1))] = material
            chunkCells[position] = materials
        }
        let chunks = chunkCells.map { position, materials in
            ChunkSnapshot(position: position, cells: materials,
                          thermalStates: [ThermalCellState](repeating: .zero, count: width * width))
        }
        return SimulationSnapshot(
            tick: tick, seed: 1, randomState: 1,
            chunks: chunks,
            blastFlash: BlastFlash(cells: [], tick: 0),
            projectiles: [], debris: [], rigidBodies: []
        )
    }

    private func graphLayers(snapshot: SimulationSnapshot, viewport: FixtureViewport, frame: RenderFrame,
                             includeLighting: Bool = false) -> [LayerOutput] {
        RenderGraph.defaultGraph.execute(
            frame: frame,
            viewport: viewport,
            camera: LightingPass.projectionCamera(for: nil, viewport: viewport),
            snapshot: snapshot,
            includeLighting: includeLighting
        )
    }

    private func graphComposite(snapshot: SimulationSnapshot, viewport: FixtureViewport,
                                frame: RenderFrame) -> [UInt8] {
        RenderGraph.composite(
            graphLayers(snapshot: snapshot, viewport: viewport, frame: frame),
            viewport: viewport,
            frame: frame,
            camera: LightingPass.projectionCamera(for: nil, viewport: viewport)
        )
    }

    private func cell(_ viewport: FixtureViewport, column: Int, row: Int) -> CellPosition {
        CellPosition(x: viewport.center.x - viewport.columns / 2 + column,
                     y: viewport.center.y + viewport.rows / 2 - 1 - row)
    }

    private func pixelOffset(_ viewport: FixtureViewport, at cell: CellPosition) -> Int? {
        let column = cell.x - viewport.center.x + viewport.columns / 2
        let row = viewport.rows / 2 - 1 - cell.y + viewport.center.y
        guard (0..<viewport.columns).contains(column), (0..<viewport.rows).contains(row) else { return nil }
        return (row * viewport.columns + column) * 4
    }

    private func rgba(_ pixels: [UInt8], at offset: Int) -> [UInt8] {
        Array(pixels[offset..<offset + 4])
    }

    private func bytes(_ color: UInt32) -> [UInt8] {
        withUnsafeBytes(of: color) { Array($0) }
    }

    // MARK: - AC3 world lock

    func testBackgroundIsWorldLockedWhenTheCameraMoves() throws {
        let empty = makeSnapshot([:])
        let ember = try emberShafts()
        let columns = try boundaryColumns()
        let cases: [(name: String, source: BackgroundBiomeSource, center: CellPosition)] = [
            ("uniform", ember, CellPosition(x: -20, y: 130)),
            ("columns", columns, CellPosition(x: 100, y: boundaryWorldY(atX: 100))),
        ]
        let shifts = [(x: 37, y: 0), (x: 0, y: 23)]
        for (name, source, center) in cases {
            for shift in shifts {
                let shifted = CellPosition(x: center.x + shift.x, y: center.y + shift.y)
                let viewportA = try makeViewport(columns: 61, rows: 37, center: center)
                let viewportB = try makeViewport(columns: 61, rows: 37, center: shifted)
                let rasterA = FixturePixels.rasterize(snapshot: empty, viewport: viewportA, background: source).pixels
                let rasterB = FixturePixels.rasterize(snapshot: empty, viewport: viewportB, background: source).pixels
                let graphA = graphComposite(snapshot: empty, viewport: viewportA, frame: makeFrame(background: source))
                let graphB = graphComposite(snapshot: empty, viewport: viewportB, frame: makeFrame(background: source))
                XCTAssertEqual(graphA, rasterA, "\(name): graph composite equals rasterize")

                var overlap = 0
                var rasterMismatches = 0
                var graphMismatches = 0
                for row in 0..<viewportA.rows {
                    for column in 0..<viewportA.columns {
                        let world = cell(viewportA, column: column, row: row)
                        guard let offsetB = pixelOffset(viewportB, at: world) else { continue }
                        let offsetA = (row * viewportA.columns + column) * 4
                        overlap += 1
                        if rgba(rasterA, at: offsetA) != rgba(rasterB, at: offsetB) { rasterMismatches += 1 }
                        if rgba(graphA, at: offsetA) != rgba(graphB, at: offsetB) { graphMismatches += 1 }
                    }
                }
                let expectedOverlap = (viewportA.columns - shift.x) * (viewportA.rows - shift.y)
                XCTAssertEqual(overlap, expectedOverlap, "\(name) shift \(shift)")
                XCTAssertEqual(rasterMismatches, 0, "\(name) shift \(shift): rasterize is world-locked")
                XCTAssertEqual(graphMismatches, 0, "\(name) shift \(shift): graph composite is world-locked")

                var horizontalChanges = 0
                var verticalChanges = 0
                for row in 1..<viewportA.rows {
                    for column in 1..<viewportA.columns {
                        let offset = (row * viewportA.columns + column) * 4
                        if rgba(rasterA, at: offset) != rgba(rasterA, at: offset - 4) { horizontalChanges += 1 }
                        if rgba(rasterA, at: offset) != rgba(rasterA, at: offset - viewportA.columns * 4) { verticalChanges += 1 }
                    }
                }
                XCTAssertGreaterThan(horizontalChanges, 0, "\(name): the image differs from itself shifted by one column")
                XCTAssertGreaterThan(verticalChanges, 0, "\(name): the image differs from itself shifted by one row")
            }
        }
    }

    // MARK: - AC4 only empty cells change

    func testBackgroundReplacesOnlyEmptyCells() throws {
        var cells: [CellPosition: Material] = [:]
        for x in -6 ... -2 { for y in 0...3 { cells[CellPosition(x: x, y: y)] = .solid } }
        for x in 0...3 { for y in 0...2 { cells[CellPosition(x: x, y: y)] = .water } }
        for position in [CellPosition(x: 5, y: 1), CellPosition(x: 6, y: 1), CellPosition(x: 5, y: 2)] {
            cells[position] = .fire
        }
        for x in 8...10 { for y in -3...0 { cells[CellPosition(x: x, y: y)] = .sand } }
        let tick: UInt64 = 3
        let snapshot = makeSnapshot(cells, tick: tick)
        let viewport = try makeViewport(columns: 41, rows: 31, center: CellPosition(x: 2, y: 0))
        let ember = try emberShafts()
        guard case .uniform(let style) = ember else { throw UnexpectedSource(source: ember) }

        let renders: [(name: String, legacy: [UInt8], biome: [UInt8])] = [
            ("rasterize",
             FixturePixels.rasterize(snapshot: snapshot, viewport: viewport, frame: tick).pixels,
             FixturePixels.rasterize(snapshot: snapshot, viewport: viewport, frame: tick, background: ember).pixels),
            ("graph",
             graphComposite(snapshot: snapshot, viewport: viewport, frame: makeFrame(background: .none, tick: tick)),
             graphComposite(snapshot: snapshot, viewport: viewport, frame: makeFrame(background: ember, tick: tick))),
        ]
        for (name, legacy, biome) in renders {
            var emptyCount = 0
            var filledCount = 0
            for row in 0..<viewport.rows {
                for column in 0..<viewport.columns {
                    let world = cell(viewport, column: column, row: row)
                    let offset = (row * viewport.columns + column) * 4
                    if cells[world] == nil {
                        emptyCount += 1
                        XCTAssertEqual(rgba(legacy, at: offset), legacyBytes, "\(name) \(world): .none keeps the legacy colour")
                        XCTAssertEqual(rgba(biome, at: offset),
                                       bytes(BackgroundPattern.color(worldX: world.x, worldY: world.y, style: style)),
                                       "\(name) \(world): empty cell shows the pattern")
                        XCTAssertNotEqual(rgba(biome, at: offset), rgba(legacy, at: offset), "\(name) \(world): empty cell changes")
                    } else {
                        filledCount += 1
                        XCTAssertEqual(rgba(biome, at: offset), rgba(legacy, at: offset), "\(name) \(world): material unchanged")
                    }
                }
            }
            XCTAssertEqual(filledCount, cells.count, name)
            XCTAssertEqual(emptyCount, viewport.columns * viewport.rows - cells.count, name)
        }
    }

    // MARK: - AC7 one colour per world cell on every path

    func testRasterizeChunkRasterizeAndGraphAgreePerWorldCell() throws {
        let chunkPositions = [ChunkPosition(x: -1, y: -1), ChunkPosition(x: 0, y: -1)]
        let materials: [CellPosition: Material] = [
            CellPosition(x: -40, y: -40): .solid,
            CellPosition(x: 10, y: -10): .water,
        ]
        let probes = [
            CellPosition(x: -64, y: -64), CellPosition(x: -1, y: -1), CellPosition(x: 0, y: -1),
            CellPosition(x: 63, y: -33), CellPosition(x: -30, y: -50), CellPosition(x: 17, y: -5),
        ]
        let viewport = try makeViewport(columns: 128, rows: 64, center: CellPosition(x: 0, y: -32))
        let ember = try emberShafts()
        guard case .uniform(let style) = ember else { throw UnexpectedSource(source: ember) }
        let columns = try boundaryColumns()
        for (name, source) in [("uniform", ember), ("columns", columns)] {
            for tick: UInt64 in [0, 5] {
                let snapshot = makeSnapshot(materials, extraChunks: chunkPositions, tick: tick)
                let raster = FixturePixels.rasterize(snapshot: snapshot, viewport: viewport, frame: tick, background: source).pixels
                let graph = graphComposite(snapshot: snapshot, viewport: viewport,
                                           frame: makeFrame(background: source, tick: tick))
                var chunkPixels: [ChunkPosition: [UInt8]] = [:]
                for position in chunkPositions {
                    let chunk = try XCTUnwrap(snapshot.chunk(at: position))
                    chunkPixels[position] = FixturePixels.rasterizeChunk(chunk: chunk, frame: tick, background: source)
                }
                for probe in probes {
                    let width = Simulation.chunkWidth
                    let position = ChunkPosition(x: probe.x >> 6, y: probe.y >> 6)
                    let chunkOffset = ((width - 1 - (probe.y - position.y * width)) * width + (probe.x - position.x * width)) * 4
                    let fromChunk = rgba(try XCTUnwrap(chunkPixels[position]), at: chunkOffset)
                    let offset = try XCTUnwrap(pixelOffset(viewport, at: probe))
                    XCTAssertEqual(rgba(raster, at: offset), fromChunk, "\(name) tick \(tick) \(probe): rasterize vs chunk")
                    XCTAssertEqual(rgba(graph, at: offset), fromChunk, "\(name) tick \(tick) \(probe): graph vs chunk")
                    XCTAssertNotEqual(fromChunk, legacyBytes, "\(name) \(probe): the background is set")
                    if name == "uniform" {
                        XCTAssertEqual(fromChunk, bytes(BackgroundPattern.color(worldX: probe.x, worldY: probe.y, style: style)))
                    }
                }
            }
        }
    }

    // MARK: - AC6 lighting

    func testLightBrightensTheBackground() throws {
        let viewport = try makeViewport(columns: 41, rows: 41, center: CellPosition(x: 0, y: 0))
        let snapshot = makeSnapshot([:], extraChunks: [
            ChunkPosition(x: -1, y: -1), ChunkPosition(x: 0, y: -1), ChunkPosition(x: -1, y: 0), ChunkPosition(x: 0, y: 0),
        ])
        let light = RenderLightSource(
            id: 1, type: .point, position: CellPosition(x: 3, y: 2), color: SIMD3<Float>(repeating: 1),
            radius: 5, castsOcclusion: true, intensity: 0.4, shadowSoftness: 0
        )
        let frame = makeFrame(background: try emberShafts(), lights: [light])
        let camera = LightingPass.projectionCamera(for: nil, viewport: viewport)
        let layers = graphLayers(snapshot: snapshot, viewport: viewport, frame: frame, includeLighting: true)
        let base = RenderGraph.composite(layers, viewport: viewport, frame: frame, camera: camera)
        let lit = RenderGraph.composite(layers, viewport: viewport, frame: frame, camera: camera, lighting: .lit(ambient: 0.15))
        func ambientOnlySum(_ offset: Int) -> Int {
            (0..<3).reduce(0) { $0 + Int((Float(base[offset + $1]) * 0.15).rounded(.toNearestOrEven)) }
        }
        func litSum(_ offset: Int) -> Int {
            (0..<3).reduce(0) { $0 + Int(lit[offset + $1]) }
        }
        let lightOffset = try XCTUnwrap(pixelOffset(viewport, at: light.position))
        XCTAssertEqual(layers[5].pixels[lightOffset], 102, "light byte at the source")
        XCTAssertGreaterThan(litSum(lightOffset), ambientOnlySum(lightOffset))
        var brightened = 0
        for offset in stride(from: 0, to: base.count, by: 4) where layers[5].pixels[offset] >= 32 {
            brightened += 1
            XCTAssertGreaterThan(litSum(offset), ambientOnlySum(offset), "pixel \(offset / 4)")
        }
        XCTAssertGreaterThan(brightened, 1)
    }

    /// Geometry of `LightingTests.testPenumbraWidensWithSoftnessAndDistance`:
    /// the background in a wall's soft shadow sits between its umbra and
    /// clear lit colours.
    func testSoftShadowPenumbraShadesTheBackground() throws {
        let viewport = try XCTUnwrap(FixtureViewport(
            drawableWidth: 1610,
            drawableHeight: 1610,
            center: CellPosition(x: 0, y: 0),
            longEdgeCells: 161
        ))
        var cells: [(CellPosition, Material)] = []
        for x in -45...(-10) {
            for y in -80...0 {
                cells.append((CellPosition(x: x, y: y), .solid))
            }
        }
        let snapshot = try LightingFixtureScene.snapshot(cells)
        let light = RenderLightSource(
            id: 1, type: .point, position: CellPosition(x: -60, y: 10), color: SIMD3<Float>(repeating: 1),
            radius: 300, castsOcclusion: true, intensity: 1, shadowSoftness: 4
        )
        let lightMap = LightingPass.lightMap(lightSources: [light], snapshot: snapshot, viewport: viewport)
        let column = 30
        let reds = try (-81...79).map { worldY -> UInt8 in
            lightMap[try XCTUnwrap(pixelOffset(viewport, at: CellPosition(x: column, y: worldY)))]
        }
        let penumbra = zip(-81...79, reds).filter { $0.1 > 0 && $0.1 < 255 }
        XCTAssertGreaterThanOrEqual(penumbra.count, 1, "column \(column) holds a penumbra texel")
        for index in 1..<reds.count {
            XCTAssertGreaterThanOrEqual(reds[index], reds[index - 1], "light rises from umbra to clear at y \(index - 81)")
        }

        let probe = try XCTUnwrap(penumbra.first { (64...191).contains($0.1) }, "a mid-penumbra texel")
        let probeCell = CellPosition(x: column, y: probe.0)
        XCTAssertEqual(try snapshot.material(at: probeCell), .empty)
        let offset = try XCTUnwrap(pixelOffset(viewport, at: probeCell))
        let raster = FixturePixels.rasterize(snapshot: snapshot, viewport: viewport, background: try emberShafts()).pixels
        let base = rgba(raster, at: offset)
        XCTAssertNotEqual(base, legacyBytes)
        let ambient: Float = 0.15
        func litSum(light: [UInt8]) -> Int {
            var pixel = base
            FixturePixels.applyLightMap(to: &pixel, lightMap: light, width: 1, height: 1, ambient: ambient)
            return pixel.prefix(3).reduce(0) { $0 + Int($1) }
        }
        let umbraSum = litSum(light: [0, 0, 0, 255])
        let clearSum = litSum(light: [255, 255, 255, 255])
        let penumbraSum = litSum(light: rgba(lightMap, at: offset))
        XCTAssertGreaterThan(penumbraSum, umbraSum)
        XCTAssertLessThan(penumbraSum, clearSum)
    }

    // MARK: - Material layer stays opaque

    func testMaterialLayerIsOpaqueAndFollowsTheBackground() throws {
        let cells: [CellPosition: Material] = [
            CellPosition(x: 0, y: 0): .solid, CellPosition(x: 1, y: 0): .water, CellPosition(x: -3, y: 4): .sand,
        ]
        let snapshot = makeSnapshot(cells)
        let viewport = try makeViewport(columns: 41, rows: 31, center: CellPosition(x: 0, y: 0))
        let boundaryViewport = try makeViewport(columns: 41, rows: 31, center: CellPosition(x: 100, y: boundaryWorldY(atX: 100)))
        let ember = try emberShafts()
        let columns = try boundaryColumns()
        for (name, source) in [("none", BackgroundBiomeSource.none), ("uniform", ember), ("columns", columns)] {
            for target in [viewport, boundaryViewport] {
                let layer = MaterialPassCPU().execute(viewport: target, frame: makeFrame(background: source), snapshot: snapshot)
                XCTAssertEqual(layer.count, target.columns * target.rows * 4)
                XCTAssertTrue(stride(from: 3, to: layer.count, by: 4).allSatisfy { layer[$0] == 255 },
                              "\(name) at \(target.center): layer 1 is opaque")
            }
        }

        let otherName = try XCTUnwrap(BackgroundPattern.biomeNames.first { $0 != "Ember Shafts" })
        let other = BackgroundBiomeSource.uniform(style: try XCTUnwrap(BackgroundPattern.styleIndex(forBiome: otherName)))
        let layersA = graphLayers(snapshot: snapshot, viewport: viewport, frame: makeFrame(background: ember))
        let layersB = graphLayers(snapshot: snapshot, viewport: viewport, frame: makeFrame(background: other))
        let compositeA = graphComposite(snapshot: snapshot, viewport: viewport, frame: makeFrame(background: ember))
        let compositeB = graphComposite(snapshot: snapshot, viewport: viewport, frame: makeFrame(background: other))
        XCTAssertEqual(layersA[0].pixels, layersB[0].pixels, "BackgroundPass is untouched")
        var changedEmpty = 0
        for row in 0..<viewport.rows {
            for column in 0..<viewport.columns {
                let world = cell(viewport, column: column, row: row)
                let offset = (row * viewport.columns + column) * 4
                if cells[world] == nil {
                    if rgba(layersA[1].pixels, at: offset) != rgba(layersB[1].pixels, at: offset) { changedEmpty += 1 }
                } else {
                    XCTAssertEqual(rgba(layersA[1].pixels, at: offset), rgba(layersB[1].pixels, at: offset), "\(world)")
                    XCTAssertEqual(rgba(compositeA, at: offset), rgba(compositeB, at: offset), "\(world)")
                }
                XCTAssertEqual(rgba(compositeA, at: offset), rgba(layersA[1].pixels, at: offset), "\(world): layer 1 wins")
                XCTAssertEqual(rgba(compositeB, at: offset), rgba(layersB[1].pixels, at: offset), "\(world): layer 1 wins")
            }
        }
        XCTAssertGreaterThan(changedEmpty, (viewport.columns * viewport.rows - cells.count) / 2,
                             "switching \"Ember Shafts\" to \"\(otherName)\" changes the empty pixels")
    }
}
