import XCTest
@testable import GamePresentation
@testable import SimulationCore

final class FixturePixelsChunkTests: XCTestCase {

    private let chunkWidth = Simulation.chunkWidth
    private let pixelCount = Simulation.chunkWidth * Simulation.chunkWidth
    private let bytesPerChunk = Simulation.chunkWidth * Simulation.chunkWidth * 4

    func testEmptyChunkBackground() {
        let chunk = makeChunk(material: .empty)
        let pixels = FixturePixels.rasterizeChunk(chunk: chunk, frame: 0)

        XCTAssertEqual(pixels.count, bytesPerChunk)
        // All pixels should be the background color: 0x1f140f little-endian = [0x0f, 0x14, 0x1f, 0xff]
        for y in 0..<chunkWidth {
            for x in 0..<chunkWidth {
                let idx = (y * chunkWidth + x) * 4
                XCTAssertEqual(pixels[idx], 0x0f, "R at (\(x),\(y))")
                XCTAssertEqual(pixels[idx + 1], 0x14, "G at (\(x),\(y))")
                XCTAssertEqual(pixels[idx + 2], 0x1f, "B at (\(x),\(y))")
                XCTAssertEqual(pixels[idx + 3], 0xff, "A at (\(x),\(y))")
            }
        }
    }

    func testSingleSandCellAtOrigin() {
        // Sand at local (0, 0) -> world (0, 0)
        // In chunk-local top-to-bottom: row 0 = localY 63, so (0,0) is at row 63 (bottom)
        var cells = [Material](repeating: .empty, count: chunkWidth * chunkWidth)
        cells[0] = .sand // local (0,0) -> index 0
        let chunk = ChunkSnapshot(position: ChunkPosition(x: 0, y: 0), cells: cells, thermalStates: nil)
        let pixels = FixturePixels.rasterizeChunk(chunk: chunk, frame: 0)

        // Bottom-left pixel (row 63, col 0) should be sand-colored
        let bottomLeftIdx = (63 * chunkWidth + 0) * 4
        // Should NOT be background
        XCTAssertNotEqual(pixels[bottomLeftIdx], 0x0f, "Bottom-left should be sand, not background")
        // All other pixels should be background
        for y in 0..<chunkWidth {
            for x in 0..<chunkWidth {
                if y == 63 && x == 0 { continue }
                let idx = (y * chunkWidth + x) * 4
                XCTAssertEqual(pixels[idx], 0x0f, "Non-sand pixel at (\(x),\(y)) should be background")
            }
        }
    }

    func testPositionMappingYFlip() {
        // Sand at local (32, 32) -> index = 32*64 + 32 = 2080
        // In chunk-local: row = 63 - 32 = 31, col = 32
        var cells = [Material](repeating: .empty, count: chunkWidth * chunkWidth)
        let index = 32 * chunkWidth + 32
        cells[index] = .sand
        let chunk = ChunkSnapshot(position: ChunkPosition(x: 0, y: 0), cells: cells, thermalStates: nil)
        let pixels = FixturePixels.rasterizeChunk(chunk: chunk, frame: 0)

        let expectedRow = chunkWidth - 1 - 32 // 31
        let expectedCol = 32
        let idx = (expectedRow * chunkWidth + expectedCol) * 4
        XCTAssertNotEqual(pixels[idx], 0x0f, "Pixel at row \(expectedRow), col \(expectedCol) should be sand")

        // Verify it's only at that position
        var sandCount = 0
        for y in 0..<chunkWidth {
            for x in 0..<chunkWidth {
                let i = (y * chunkWidth + x) * 4
                if pixels[i] != 0x0f { sandCount += 1 }
            }
        }
        XCTAssertEqual(sandCount, 1, "Exactly one non-background pixel")
    }

    func testDeterminism() {
        var cells = [Material](repeating: .empty, count: chunkWidth * chunkWidth)
        // Add a pattern
        for y in 0..<8 {
            for x in 0..<8 {
                cells[y * chunkWidth + x] = .sand
            }
        }
        let chunk = ChunkSnapshot(position: ChunkPosition(x: 0, y: 0), cells: cells, thermalStates: nil)

        let pixels1 = FixturePixels.rasterizeChunk(chunk: chunk, frame: 42)
        let pixels2 = FixturePixels.rasterizeChunk(chunk: chunk, frame: 42)

        XCTAssertEqual(pixels1, pixels2, "Same chunk + frame must produce identical bytes")
    }

    func testNonShimmerStableAcrossFrames() {
        var cells = [Material](repeating: .empty, count: chunkWidth * chunkWidth)
        // Fill with solid (non-shimmer material)
        for i in 0..<cells.count {
            cells[i] = .solid
        }
        let chunk = ChunkSnapshot(position: ChunkPosition(x: 0, y: 0), cells: cells, thermalStates: nil)

        var allFrames: [[UInt8]] = []
        for frame in 0..<16 {
            allFrames.append(FixturePixels.rasterizeChunk(chunk: chunk, frame: UInt64(frame)))
        }

        // All frames should be identical
        for frame in 1..<allFrames.count {
            XCTAssertEqual(allFrames[frame], allFrames[0], "Frame \(frame) differs from frame 0 for .solid")
        }
    }

    func testWaterShimmer() {
        var cells = [Material](repeating: .empty, count: chunkWidth * chunkWidth)
        cells[0] = .water // local (0,0)
        let chunk = ChunkSnapshot(position: ChunkPosition(x: 0, y: 0), cells: cells, thermalStates: nil)

        let frame0 = FixturePixels.rasterizeChunk(chunk: chunk, frame: 0)
        let frame4 = FixturePixels.rasterizeChunk(chunk: chunk, frame: 4) // shimmer period 8, half=4 -> different
        let frame8 = FixturePixels.rasterizeChunk(chunk: chunk, frame: 8) // same as frame 0

        let bottomLeftIdx = (63 * chunkWidth + 0) * 4
        XCTAssertNotEqual(frame0[bottomLeftIdx], frame4[bottomLeftIdx], "Water should shimmer between frame 0 and 4")
        XCTAssertEqual(frame0[bottomLeftIdx], frame8[bottomLeftIdx], "Water shimmer should repeat at period 8")
    }

    func testFireShimmer() {
        var cells = [Material](repeating: .empty, count: chunkWidth * chunkWidth)
        cells[0] = .fire
        let chunk = ChunkSnapshot(position: ChunkPosition(x: 0, y: 0), cells: cells, thermalStates: nil)

        let frame0 = FixturePixels.rasterizeChunk(chunk: chunk, frame: 0)
        let frame4 = FixturePixels.rasterizeChunk(chunk: chunk, frame: 4)

        let bottomLeftIdx = (63 * chunkWidth + 0) * 4
        XCTAssertNotEqual(frame0[bottomLeftIdx], frame4[bottomLeftIdx], "Fire should shimmer between frame 0 and 4")
    }

    func testBurningPitch() {
        var cells = [Material](repeating: .empty, count: chunkWidth * chunkWidth)
        cells[0] = .pitch
        var thermalStates = [ThermalCellState](repeating: ThermalCellState.zero, count: chunkWidth * chunkWidth)
        thermalStates[0].isBurning = true
        let chunk = ChunkSnapshot(position: ChunkPosition(x: 0, y: 0), cells: cells, thermalStates: thermalStates)

        let pixels = FixturePixels.rasterizeChunk(chunk: chunk, frame: 0)
        let bottomLeftIdx = (63 * chunkWidth + 0) * 4

        // Burning pitch should use burning palette (not cold)
        let r = pixels[bottomLeftIdx]
        let g = pixels[bottomLeftIdx + 1]
        let b = pixels[bottomLeftIdx + 2]
        // Burning pitch is reddish (high R, low G/B)
        XCTAssertGreaterThan(r, g, "Burning pitch should be reddish")
        XCTAssertGreaterThan(r, b, "Burning pitch should be reddish")
    }

    func testNonBurningPitch() {
        var cells = [Material](repeating: .empty, count: chunkWidth * chunkWidth)
        cells[0] = .pitch
        var thermalStates = [ThermalCellState](repeating: ThermalCellState.zero, count: chunkWidth * chunkWidth)
        thermalStates[0].isBurning = false
        let chunk = ChunkSnapshot(position: ChunkPosition(x: 0, y: 0), cells: cells, thermalStates: thermalStates)

        let pixels = FixturePixels.rasterizeChunk(chunk: chunk, frame: 0)
        let bottomLeftIdx = (63 * chunkWidth + 0) * 4

        // Cold pitch at world (0,0) uses palette index 2: 0xffa24e78 little-endian = [0x78, 0x4e, 0xa2, 0xff]
        let r = pixels[bottomLeftIdx]
        let g = pixels[bottomLeftIdx + 1]
        let b = pixels[bottomLeftIdx + 2]
        let a = pixels[bottomLeftIdx + 3]
        XCTAssertEqual(r, 0x78, "Cold pitch R")
        XCTAssertEqual(g, 0x4e, "Cold pitch G")
        XCTAssertEqual(b, 0xa2, "Cold pitch B")
        XCTAssertEqual(a, 0xff, "Cold pitch A")
    }

    func testOilBurningPalette() {
        var cells = [Material](repeating: .empty, count: chunkWidth * chunkWidth)
        cells[0] = .oil
        var thermalStates = [ThermalCellState](repeating: ThermalCellState.zero, count: chunkWidth * chunkWidth)
        thermalStates[0].isBurning = true
        let chunk = ChunkSnapshot(position: ChunkPosition(x: 0, y: 0), cells: cells, thermalStates: thermalStates)

        let pixels = FixturePixels.rasterizeChunk(chunk: chunk, frame: 0)
        let bottomLeftIdx = (63 * chunkWidth + 0) * 4

        // Burning oil is also reddish/orange
        let r = pixels[bottomLeftIdx]
        let g = pixels[bottomLeftIdx + 1]
        XCTAssertGreaterThan(r, g, "Burning oil should be warm colored")
    }

    func testOutputSize() {
        let chunk = makeChunk(material: .sand)
        let pixels = FixturePixels.rasterizeChunk(chunk: chunk, frame: 0)
        XCTAssertEqual(pixels.count, bytesPerChunk)
    }

    func testAllShimmerMaterialsAnimate() {
        let shimmerMaterials: [Material] = [.water, .fire, .lava, .slime, .blood, .acid]
        for material in shimmerMaterials {
            var cells = [Material](repeating: .empty, count: chunkWidth * chunkWidth)
            cells[0] = material
            let chunk = ChunkSnapshot(position: ChunkPosition(x: 0, y: 0), cells: cells, thermalStates: nil)

            let frame0 = FixturePixels.rasterizeChunk(chunk: chunk, frame: 0)
            let frame4 = FixturePixels.rasterizeChunk(chunk: chunk, frame: 4)

            let bottomLeftIdx = (63 * chunkWidth + 0) * 4
            XCTAssertNotEqual(
                frame0[bottomLeftIdx],
                frame4[bottomLeftIdx],
                "Material \(material) should shimmer between frame 0 and 4"
            )
        }
    }

    // MARK: - Parity with full-viewport rasterize

    /// A 64x64 viewport centered so one chunk maps 1:1 onto the pixel buffer,
    /// letting `rasterize` and `rasterizeChunk` be compared byte-for-byte.
    private func singleChunkViewport(center: CellPosition) throws -> FixtureViewport {
        try XCTUnwrap(FixtureViewport(
            drawableWidth: Double(chunkWidth),
            drawableHeight: Double(chunkWidth),
            center: center,
            longEdgeCells: chunkWidth
        ))
    }

    private func makeVariedChunk(at position: ChunkPosition) -> ChunkSnapshot {
        var cells = [Material](repeating: .empty, count: chunkWidth * chunkWidth)
        var thermal = [ThermalCellState](repeating: .zero, count: chunkWidth * chunkWidth)
        let palette: [Material] = [.empty, .sand, .water, .pitch, .oil, .fire, .solid, .gold, .lava, .acid]
        for i in 0..<cells.count {
            let material = palette[i % palette.count]
            cells[i] = material
            if material == .pitch || material == .oil {
                thermal[i].isBurning = (i % 2 == 0)
            }
        }
        return ChunkSnapshot(position: position, cells: cells, thermalStates: thermal)
    }

    private func snapshot(chunk: ChunkSnapshot) -> SimulationSnapshot {
        SimulationSnapshot(
            tick: 0, seed: 1, randomState: 1,
            chunks: [chunk],
            blastFlash: BlastFlash(cells: [], tick: 0),
            projectiles: [], debris: [], rigidBodies: []
        )
    }

    func testRasterizeChunkMatchesFullRasterize() throws {
        let chunk = makeVariedChunk(at: ChunkPosition(x: 0, y: 0))
        let viewport = try singleChunkViewport(center: CellPosition(x: 32, y: 32))
        let snap = snapshot(chunk: chunk)
        for frame: UInt64 in [0, 1, 4, 7, 8] {
            let full = FixturePixels.rasterize(snapshot: snap, viewport: viewport, frame: frame).pixels
            let perChunk = FixturePixels.rasterizeChunk(chunk: chunk, frame: frame)
            XCTAssertEqual(full, perChunk, "Frame \(frame): per-chunk raster must match full rasterize")
        }
    }

    func testRasterizeChunkMatchesFullRasterizeNegativeChunk() throws {
        let chunk = makeVariedChunk(at: ChunkPosition(x: -1, y: 0))
        let viewport = try singleChunkViewport(center: CellPosition(x: -32, y: 32))
        let snap = snapshot(chunk: chunk)
        for frame: UInt64 in [0, 4] {
            let full = FixturePixels.rasterize(snapshot: snap, viewport: viewport, frame: frame).pixels
            let perChunk = FixturePixels.rasterizeChunk(chunk: chunk, frame: frame)
            XCTAssertEqual(full, perChunk, "Frame \(frame): negative-chunk per-chunk raster must match full rasterize")
        }
    }

    // MARK: - Helpers

    private func makeChunk(material: Material) -> ChunkSnapshot {
        let width = chunkWidth
        let height = chunkWidth
        let cells = [Material](repeating: material, count: width * height)
        let thermalStates = [ThermalCellState](repeating: ThermalCellState.zero, count: width * height)
        let pos = ChunkPosition(x: 0, y: 0)
        return ChunkSnapshot(position: pos, cells: cells, thermalStates: thermalStates)
    }

    // MARK: - New tests for render-material-color-exhaustive

    /// Test that rasterizeChunk, rasterize, and MaterialPassCPU agree byte-for-byte
    /// for all Material.allCases values (including sanctuaryWall=16, crystal=17).
    /// Covers both shimmer phases (ticks 0..7), chunk positions (0,0) and (-1,0),
    /// and cold/burning for pitch and oil.
    /// On pre-change code this test traps for materials 16 and 17.
    func testRasterizeParityAllMaterials() throws {
        let materials = Material.allCases
        let positions: [ChunkPosition] = [.init(x: 0, y: 0), .init(x: -1, y: 0)]
        let ticks: [UInt64] = [0, 1, 2, 3, 4, 5, 6, 7]  // covers both shimmer phases

        // For pitch and oil, test both cold and burning; for others, cold only.
        let burningVariants: (Material) -> [Bool] = { material in
            switch material {
            case .pitch, .oil: return [false, true]
            default: return [false]
            }
        }

        for material in materials {
            for position in positions {
                for tick in ticks {
                    for isBurning in burningVariants(material) {
                        // Build a chunk with this material at a known cell
                        var cells = [Material](repeating: .empty, count: 64*64)
                        var thermal = [ThermalCellState](repeating: .zero, count: 64*64)
                        cells[0] = material
                        if material == .pitch || material == .oil {
                            thermal[0].isBurning = isBurning
                        }
                        let chunk = ChunkSnapshot(position: position, cells: cells, thermalStates: thermal)

                        // Viewport center must be inside the chunk being rendered so
                        // FixturePixels.rasterize includes it in visibleChunks.
                        let centerX = position.x * 64 + 32
                        let centerY = position.y * 64 + 32
                        let viewport = try XCTUnwrap(singleChunkViewport(center: CellPosition(x: centerX, y: centerY)))

                        // rasterizeChunk
                        let chunkPixels = FixturePixels.rasterizeChunk(chunk: chunk, frame: tick)

                        // Full rasterize — construct SimulationSnapshot from chunk
                        let snap = SimulationSnapshot(
                            tick: tick, seed: 1, randomState: 1,
                            chunks: [chunk],
                            blastFlash: BlastFlash(cells: [], tick: 0),
                            projectiles: [], debris: [], rigidBodies: []
                        )
                        let fullPixels = FixturePixels.rasterize(
                            snapshot: snap, viewport: viewport, frame: tick
                        ).pixels

                        // MaterialPassCPU — construct RenderFrame with all required fields.
                        // Use CameraData with targetCenter far off-screen so MaterialPassCPU's
                        // unconditional character overlay (MaterialPassCPU.swift:114-123) is
                        // clipped by the bounds guard and does not affect the comparison pixels.
                        // CameraData only has targetCenter, zoom, events — no columns/rows/longEdgeCells.
                        let offscreen = SIMD2<Float>(-1000, -1000)
                        let frame = RenderFrame(
                            materialDirtyRects: [],
                            creatures: [],
                            particleEmitters: [],
                            lightSources: [],
                            camera: CameraData(targetCenter: offscreen, zoom: 1),
                            tick: tick,
                            projectiles: [],
                            debris: [],
                            blastFlash: BlastFlash(cells: [], tick: 0)
                        )
                        let cpuPixels = MaterialPassCPU().execute(
                            viewport: viewport, frame: frame, camera: nil, snapshot: snap
                        )

                        XCTAssertEqual(chunkPixels, fullPixels,
                            "material=\(material) pos=\(position) tick=\(tick) isBurning=\(isBurning): chunk vs full")
                        XCTAssertEqual(chunkPixels, cpuPixels,
                            "material=\(material) pos=\(position) tick=\(tick) isBurning=\(isBurning): chunk vs CPU")
                    }
                }
            }
        }
    }

    /// Pins colors of materials 0–15 to literal expected values captured before the change,
    /// so all paths cannot drift together.
    /// Values captured at (worldX=0, worldY=0, tick=0, isBurning=false).
    func testPinnedLiteralColors() {
        let expected: [UInt32] = [
            0x00000000, // 0: empty -> 0
            0xFF7A6D64, // 1: solid
            0xFF65B8E1, // 2: sand
            0xFFE8A852, // 3: water
            0xFF2A5AE6, // 4: fire
            0xFFA24E78, // 5: pitch cold
            0xFF408996, // 6: oil cold
            0xFFF0F0FF, // 7: steam
            0xFF2D3DE6, // 8: lava
            0xFF3FC95A, // 9: acid
            0xFF332288, // 10: blood
            0xFF66E399, // 11: slime
            0xFFF2E2B3, // 12: ice
            0xFF4D4D4D, // 13: gunpowder
            0xFF3FC9F7, // 14: gold
            0xFFD444A4, // 15: magicLiquid
        ]
        
        for (material, expectedColor) in zip(Material.allCases.prefix(16), expected) {
            let color = FixturePixels.cellColor(
                material: material,
                isBurning: false,
                worldX: 0,
                worldY: 0,
                tick: 0
            )
            XCTAssertEqual(color, expectedColor, "Material \(material) (rawValue \(material.rawValue)) color mismatch")
        }
    }

    /// Asserts that cellColor handles every Material.allCases value (compile-time
    /// exhaustive switch) and returns non-zero for all except .empty.
    func testAllMaterialsHaveCellColorCase() {
        for material in Material.allCases {
            let color = FixturePixels.cellColor(
                material: material,
                isBurning: false,
                worldX: 0,
                worldY: 0,
                tick: 0
            )
            if material == .empty {
                XCTAssertEqual(color, 0, "Empty should return 0")
            } else {
                XCTAssertNotEqual(color, 0, "Material \(material) should return non-zero color")
            }
        }
    }

    /// Asserts palettePointers count matches Material.allCases count (18).
    func testPalettePointersExhaustive() {
        XCTAssertEqual(FixturePixels.palettePointers.count, Material.allCases.count)
        // Also verify sanctuaryWall and crystal have valid palettes
        XCTAssertNotNil(FixturePixels.palettePointers[Int(Material.sanctuaryWall.rawValue)])
        XCTAssertNotNil(FixturePixels.palettePointers[Int(Material.crystal.rawValue)])
        // Empty should be nil
        XCTAssertNil(FixturePixels.palettePointers[Int(Material.empty.rawValue)])
    }

    func testSanctuaryPaletteDistinctFromRock() throws {
        let rock = try XCTUnwrap(FixturePixels.palettePointers[Int(Material.solid.rawValue)])
        let sanctuary = FixturePixels.sanctuaryWallPalette
        for shell in sanctuary {
            for index in sanctuary.indices {
                let difference = [0, 8, 16].reduce(0) { total, shift in
                    total + abs(Int((shell >> shift) & 0xff) - Int((rock[index] >> shift) & 0xff))
                }
                XCTAssertGreaterThanOrEqual(difference, 48, "\(shell) against rock \(rock[index])")
            }
        }
    }

    /// Asserts isShimmerMaterial count matches Material.allCases count (18).
    func testIsShimmerMaterialExhaustive() {
        XCTAssertEqual(FixturePixels.isShimmerMaterial.count, Material.allCases.count)
        // Verify expected shimmer materials
        let expectedShimmer: Set<Material> = [.water, .fire, .steam, .lava, .acid, .blood, .slime, .magicLiquid]
        for material in Material.allCases {
            let isShimmer = FixturePixels.isShimmerMaterial[Int(material.rawValue)]
            if expectedShimmer.contains(material) {
                XCTAssertTrue(isShimmer, "\(material) should be shimmer")
            } else {
                XCTAssertFalse(isShimmer, "\(material) should not shimmer")
            }
        }
    }
}
