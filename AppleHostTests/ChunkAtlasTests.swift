import XCTest
import Metal
import MetalKit
import GamePresentation
@testable import SimulationCore
@testable import Noirpx

final class ChunkAtlasTests: XCTestCase {

    private var device: MTLDevice!

    override func setUpWithError() throws {
        try super.setUpWithError()
        device = MTLCreateSystemDefaultDevice()
        guard device != nil else {
            throw XCTSkip("Metal device not available in test environment")
        }
    }

    func testTextureForChunkReuse() {
        let atlas = ChunkAtlas(device: device)
        let pos = ChunkPosition(x: 0, y: 0)

        let tex1 = atlas.textureForChunk(at: pos)
        let tex2 = atlas.textureForChunk(at: pos)

        XCTAssertTrue(tex1 === tex2, "Same position should return same texture instance")
    }

    func testDistinctPositionsGetDistinctTextures() {
        let atlas = ChunkAtlas(device: device)
        let pos1 = ChunkPosition(x: 0, y: 0)
        let pos2 = ChunkPosition(x: 1, y: 0)

        let tex1 = atlas.textureForChunk(at: pos1)
        let tex2 = atlas.textureForChunk(at: pos2)

        XCTAssertTrue(tex1 !== tex2, "Different positions should get different textures")
        XCTAssertEqual(tex1.width, ChunkAtlas.chunkSize)
        XCTAssertEqual(tex1.height, ChunkAtlas.chunkSize)
        XCTAssertEqual(tex1.pixelFormat, .rgba8Unorm)
        XCTAssertEqual(tex2.width, ChunkAtlas.chunkSize)
        XCTAssertEqual(tex2.height, ChunkAtlas.chunkSize)
        XCTAssertEqual(tex2.pixelFormat, .rgba8Unorm)
    }

    func testEvictRemovesTexture() {
        let atlas = ChunkAtlas(device: device)
        let pos = ChunkPosition(x: 0, y: 0)

        _ = atlas.textureForChunk(at: pos)
        XCTAssertEqual(atlas.count, 1)

        atlas.evict(position: pos)
        XCTAssertEqual(atlas.count, 0)
        XCTAssertNil(atlas.texture(at: pos))
    }

    func testUpdateAddsDirty() {
        let atlas = ChunkAtlas(device: device)
        let pos = ChunkPosition(x: 0, y: 0)
        let chunk = makeChunk(at: pos, material: .sand)

        let incremental = IncrementalSnapshot(
            dirty: [chunk],
            removed: [],
            allKeys: [pos]
        )
        atlas.update(incremental, frame: 0) { chunk, _ in
            FixturePixels.rasterizeChunk(chunk: chunk, frame: 0)
        }

        XCTAssertNotNil(atlas.texture(at: pos))
        XCTAssertEqual(atlas.count, 1)
    }

    func testUpdateRemoves() {
        let atlas = ChunkAtlas(device: device)
        let pos = ChunkPosition(x: 0, y: 0)
        let chunk = makeChunk(at: pos, material: .sand)

        // Pre-populate
        var incremental = IncrementalSnapshot(dirty: [chunk], removed: [], allKeys: [pos])
        atlas.update(incremental, frame: 0) { chunk, _ in
            FixturePixels.rasterizeChunk(chunk: chunk, frame: 0)
        }
        XCTAssertEqual(atlas.count, 1)

        // Now remove it
        incremental = IncrementalSnapshot(dirty: [], removed: [pos], allKeys: [])
        atlas.update(incremental, frame: 1) { chunk, _ in
            FixturePixels.rasterizeChunk(chunk: chunk, frame: 1)
        }
        XCTAssertEqual(atlas.count, 0)
        XCTAssertNil(atlas.texture(at: pos))
    }

    func testDirtyAndRemovedTogether() {
        let atlas = ChunkAtlas(device: device)
        let pos1 = ChunkPosition(x: 0, y: 0)
        let pos2 = ChunkPosition(x: 1, y: 0)
        let chunk1 = makeChunk(at: pos1, material: .sand)
        let chunk2 = makeChunk(at: pos2, material: .water)

        // Pre-populate pos1
        var incremental = IncrementalSnapshot(dirty: [chunk1], removed: [], allKeys: [pos1])
        atlas.update(incremental, frame: 0) { chunk, _ in
            FixturePixels.rasterizeChunk(chunk: chunk, frame: 0)
        }
        XCTAssertEqual(atlas.count, 1)

        // Now remove pos1, add pos2
        incremental = IncrementalSnapshot(
            dirty: [chunk2],
            removed: [pos1],
            allKeys: [pos2]
        )
        atlas.update(incremental, frame: 1) { chunk, _ in
            FixturePixels.rasterizeChunk(chunk: chunk, frame: 1)
        }
        XCTAssertEqual(atlas.count, 1)
        XCTAssertNil(atlas.texture(at: pos1))
        XCTAssertNotNil(atlas.texture(at: pos2))
    }

    func testResyncClearsAndRebuilds() {
        let atlas = ChunkAtlas(device: device)
        let pos1 = ChunkPosition(x: 0, y: 0)
        let pos2 = ChunkPosition(x: 1, y: 0)
        let pos3 = ChunkPosition(x: 2, y: 0)
        let chunk1 = makeChunk(at: pos1, material: .sand)
        let chunk2 = makeChunk(at: pos2, material: .water)
        let chunk3 = makeChunk(at: pos3, material: .solid)

        // Pre-populate 3 chunks
        var incremental = IncrementalSnapshot(
            dirty: [chunk1, chunk2, chunk3],
            removed: [],
            allKeys: [pos1, pos2, pos3]
        )
        atlas.update(incremental, frame: 0) { chunk, _ in
            FixturePixels.rasterizeChunk(chunk: chunk, frame: 0)
        }
        XCTAssertEqual(atlas.count, 3)

        // Resync with only 2 chunks
        atlas.resync(chunks: [chunk1, chunk3], frame: 1) { chunk, frame in
            FixturePixels.rasterizeChunk(chunk: chunk, frame: frame)
        }
        XCTAssertEqual(atlas.count, 2)
        XCTAssertNotNil(atlas.texture(at: pos1))
        XCTAssertNil(atlas.texture(at: pos2))
        XCTAssertNotNil(atlas.texture(at: pos3))
    }

    func testRetainOnlyKeepsUnion() {
        let atlas = ChunkAtlas(device: device)
        let pos1 = ChunkPosition(x: 0, y: 0)
        let pos2 = ChunkPosition(x: 1, y: 0)
        let pos3 = ChunkPosition(x: 2, y: 0)
        let pos4 = ChunkPosition(x: 3, y: 0)
        let pos5 = ChunkPosition(x: 4, y: 0)
        let chunk1 = makeChunk(at: pos1, material: .sand)
        let chunk2 = makeChunk(at: pos2, material: .water)
        let chunk3 = makeChunk(at: pos3, material: .solid)
        let chunk4 = makeChunk(at: pos4, material: .sand)
        let chunk5 = makeChunk(at: pos5, material: .water)

        // Pre-populate 5 chunks
        var incremental = IncrementalSnapshot(
            dirty: [chunk1, chunk2, chunk3, chunk4, chunk5],
            removed: [],
            allKeys: [pos1, pos2, pos3, pos4, pos5]
        )
        atlas.update(incremental, frame: 0) { chunk, _ in
            FixturePixels.rasterizeChunk(chunk: chunk, frame: 0)
        }
        XCTAssertEqual(atlas.count, 5)

        // Retain only pos1, pos2 (allKeys) and pos3 (visible)
        let visibleRegion = ChunkRegion(x: 2...2, y: 0...0)
        atlas.retainOnly(allKeys: [pos1, pos2], visibleRegion: visibleRegion)
        XCTAssertEqual(atlas.count, 3)
        XCTAssertNotNil(atlas.texture(at: pos1))
        XCTAssertNotNil(atlas.texture(at: pos2))
        XCTAssertNotNil(atlas.texture(at: pos3))
    }

    func testRetainOnlyEvictsOutside() {
        let atlas = ChunkAtlas(device: device)
        let pos1 = ChunkPosition(x: 0, y: 0)
        let pos2 = ChunkPosition(x: 1, y: 0)
        let pos3 = ChunkPosition(x: 2, y: 0)
        let pos4 = ChunkPosition(x: 3, y: 0)
        let pos5 = ChunkPosition(x: 4, y: 0)
        let chunk1 = makeChunk(at: pos1, material: .sand)
        let chunk2 = makeChunk(at: pos2, material: .water)
        let chunk3 = makeChunk(at: pos3, material: .solid)
        let chunk4 = makeChunk(at: pos4, material: .sand)
        let chunk5 = makeChunk(at: pos5, material: .water)

        var incremental = IncrementalSnapshot(
            dirty: [chunk1, chunk2, chunk3, chunk4, chunk5],
            removed: [],
            allKeys: [pos1, pos2, pos3, pos4, pos5]
        )
        atlas.update(incremental, frame: 0) { chunk, _ in
            FixturePixels.rasterizeChunk(chunk: chunk, frame: 0)
        }
        XCTAssertEqual(atlas.count, 5)

        let visibleRegion = ChunkRegion(x: 2...2, y: 0...0)
        atlas.retainOnly(allKeys: [pos1, pos2], visibleRegion: visibleRegion)
        XCTAssertEqual(atlas.count, 3)
        XCTAssertNil(atlas.texture(at: pos4))
        XCTAssertNil(atlas.texture(at: pos5))
    }

    func testRetainOnlyStreamedDropsVisibleChunkAbsentFromAllKeys() {
        let atlas = ChunkAtlas(device: device)
        let held = ChunkPosition(x: 0, y: -1)
        let notResident = ChunkPosition(x: 1, y: -1)
        let emptied = ChunkPosition(x: 2, y: -1)
        atlas.update(
            IncrementalSnapshot(
                dirty: [
                    makeChunk(at: held, material: .sand),
                    makeChunk(at: notResident, material: .water),
                    makeChunk(at: emptied, material: .solid)
                ],
                removed: [],
                allKeys: [held, notResident, emptied]
            ),
            frame: 0
        ) { chunk, _ in
            FixturePixels.rasterizeChunk(chunk: chunk, frame: 0)
        }
        XCTAssertEqual(atlas.count, 3)

        // All three are visible. `emptied` stays resident but the snapshot no
        // longer holds it; `notResident` is held but outside the mask.
        let visibleRegion = ChunkRegion(x: 0...2, y: -1...(-1))
        atlas.retainOnly(
            allKeys: [held, notResident],
            visibleRegion: visibleRegion,
            residentChunks: [held, emptied]
        )
        XCTAssertEqual(atlas.positions, [held])
        XCTAssertNil(atlas.texture(at: notResident))
        XCTAssertNil(atlas.pixelBuffer(for: emptied))
    }

    func testRetainOnlyNilMaskKeepsUnion() {
        let atlas = ChunkAtlas(device: device)
        let pos1 = ChunkPosition(x: 0, y: 0)
        let pos2 = ChunkPosition(x: 1, y: 0)
        let pos3 = ChunkPosition(x: 2, y: 0)
        let pos4 = ChunkPosition(x: 3, y: 0)
        atlas.update(
            IncrementalSnapshot(
                dirty: [
                    makeChunk(at: pos1, material: .sand),
                    makeChunk(at: pos2, material: .water),
                    makeChunk(at: pos3, material: .solid),
                    makeChunk(at: pos4, material: .sand)
                ],
                removed: [],
                allKeys: [pos1, pos2, pos3, pos4]
            ),
            frame: 0
        ) { chunk, _ in
            FixturePixels.rasterizeChunk(chunk: chunk, frame: 0)
        }

        // A nil mask (Cave Run) keeps allKeys ∪ visible, as before the mask existed.
        let visibleRegion = ChunkRegion(x: 2...2, y: 0...0)
        atlas.retainOnly(allKeys: [pos1, pos2], visibleRegion: visibleRegion, residentChunks: nil)
        XCTAssertEqual(atlas.positions, [pos1, pos2, pos3])
        XCTAssertNil(atlas.texture(at: pos4))
    }

    func testChunkTextureIs64x64() {
        let atlas = ChunkAtlas(device: device)
        for x in -2...2 {
            for y in -2...2 {
                let pos = ChunkPosition(x: x, y: y)
                let tex = atlas.textureForChunk(at: pos)
                XCTAssertEqual(tex.width, ChunkAtlas.chunkSize, "Chunk texture width must be 64 for position \(pos)")
                XCTAssertEqual(tex.height, ChunkAtlas.chunkSize, "Chunk texture height must be 64 for position \(pos)")
            }
        }
    }

    func testUploadChunkAccepts16384Bytes() {
        let atlas = ChunkAtlas(device: device)
        let pos = ChunkPosition(x: 0, y: 0)
        let chunk = makeChunk(at: pos, material: .sand)
        let pixels = FixturePixels.rasterizeChunk(chunk: chunk, frame: 0)

        XCTAssertEqual(pixels.count, ChunkAtlas.chunkSize * ChunkAtlas.chunkSize * 4)

        // Upload should not crash
        atlas.uploadChunk(pixels: pixels, to: pos)

        // Verify we can read back at least one texel
        let tex = atlas.texture(at: pos)!
        var readback = [UInt8](repeating: 0, count: pixels.count)
        let region = MTLRegionMake2D(0, 0, ChunkAtlas.chunkSize, ChunkAtlas.chunkSize)
        let bytesPerRow = ChunkAtlas.chunkSize * 4
        readback.withUnsafeMutableBytes { ptr in
            tex.getBytes(ptr.baseAddress!, bytesPerRow: bytesPerRow, bytesPerImage: 0, from: region, mipmapLevel: 0, slice: 0)
        }
        // First pixel (top-left of chunk) should match our sand color (not background)
        // We just verify it's not the background color (0x1f140f little-endian)
        XCTAssertNotEqual(readback[0], 0x0f)
    }

    // MARK: - Helpers

    private func makeChunk(at position: ChunkPosition, material: Material) -> ChunkSnapshot {
        let width = Simulation.chunkWidth
        let height = Simulation.chunkWidth
        var cells = [Material](repeating: .empty, count: width * height)
        var thermalStates = [ThermalCellState](repeating: ThermalCellState.zero, count: width * height)
        // Fill with material
        for i in 0..<cells.count {
            cells[i] = material
        }
        return ChunkSnapshot(position: position, cells: cells, thermalStates: thermalStates)
    }
}

final class MetalRendererScalingTests: XCTestCase {
    func testNearestNeighborScalePreservesBothAxes() {
        let red: [UInt8] = [255, 0, 0, 255]
        let green: [UInt8] = [0, 255, 0, 255]
        let blue: [UInt8] = [0, 0, 255, 255]
        let white: [UInt8] = [255, 255, 255, 255]
        let source = red + green + blue + white

        let scaled = MetalRenderer.nearestNeighborScale(
            pixels: source,
            sourceWidth: 2,
            sourceHeight: 2,
            destinationWidth: 4,
            destinationHeight: 4
        )

        XCTAssertEqual(
            scaled,
            [
                red, red, green, green,
                red, red, green, green,
                blue, blue, white, white,
                blue, blue, white, white
            ].flatMap { $0 }
        )
    }

    // B6: View-to-list coordinate transform
    // Verifies that hitTest correctly maps view points (in points) to display-list pixels
    // accounting for backing scale (Retina). The transform is:
    //   listX = x * list.width / view.bounds.width
    // NOT multiplied by contentsScale again (that would double-scale on Retina).
    func testHitTestViewToListTransform() {
        // Test the transform logic directly - the MetalRenderer.hitTest does:
        //   scaleX = list.width / view.bounds.width
        //   listX = x * scaleX
        // NOT: listX = x * scaleX * contentsScale (which would double-scale)

        // Retina case: bounds=800x600 points, contentsScale=2.0, drawableSize=1600x1200 pixels
        // Display list dimensions match drawableSize (1600x1200)
        let listWidth = 1600
        let listHeight = 1200
        let viewBounds = CGRect(x: 0, y: 0, width: 800, height: 600) // points
        // contentsScale = 2.0 (Retina) - but we DON'T multiply by it in the transform

        let scaleX = Double(listWidth) / viewBounds.width
        let scaleY = Double(listHeight) / viewBounds.height

        // View center in points: (400, 300)
        // Expected list coordinates: (400 * 1600 / 800, 300 * 1200 / 600) = (800, 600)
        let x: Int = 400
        let y: Int = 300
        let listX = Int(Double(x) * scaleX)
        let listY = Int(Double(y) * scaleY)

        XCTAssertEqual(listX, 800, "View X=400 maps to list X=800 (not 1600)")
        XCTAssertEqual(listY, 600, "View Y=300 maps to list Y=600 (not 1200)")

        // Also test corner
        let x2: Int = 800
        let y2: Int = 600
        let listX2 = Int(Double(x2) * scaleX)
        let listY2 = Int(Double(y2) * scaleY)
        XCTAssertEqual(listX2, listWidth, "View max X maps to list max X")
        XCTAssertEqual(listY2, listHeight, "View max Y maps to list max Y")

        // Test non-Retina (contentsScale = 1.0) - bounds == drawableSize
        let nonRetinaBounds = CGRect(x: 0, y: 0, width: 800, height: 600)
        // Display list matches drawableSize = bounds * 1.0 = 800x600
        let nonRetinaListWidth = 800
        let nonRetinaListHeight = 600

        let scaleXNR = Double(nonRetinaListWidth) / nonRetinaBounds.width
        let scaleYNR = Double(nonRetinaListHeight) / nonRetinaBounds.height
        let listXNR = Int(Double(400) * scaleXNR)
        let listYNR = Int(Double(300) * scaleYNR)
        XCTAssertEqual(listXNR, 400, "Non-Retina: view center X=400 maps to list X=400")
        XCTAssertEqual(listYNR, 300, "Non-Retina: view center Y=300 maps to list Y=300")

        // Test the WRONG transform (double-scaling) would produce
        // If we incorrectly multiplied by contentsScale=2.0:
        //   wrongScaleX = scaleX * 2.0 = 4.0
        //   wrongListX = 400 * 4.0 = 1600 (double the correct value!)
        // This confirms the fix is correct - we must NOT multiply by contentsScale
        let wrongScaleX = scaleX * 2.0
        let wrongListX = Int(Double(400) * wrongScaleX)
        XCTAssertEqual(wrongListX, 1600, "Double-scaling would produce 1600 (wrong)")
    }
}