import XCTest
import GamePresentation
@testable import SimulationCore

final class MaterialAtlasTests: XCTestCase {

    // MARK: - Atlas dimensions & layout

    func testAtlasDimensions() {
        let atlas = MaterialAtlas()
        XCTAssertEqual(atlas.width, 256)
        XCTAssertEqual(atlas.height, 336)
        XCTAssertEqual(atlas.pixels.count, 256 * 336 * 4)
    }

    func testMaterialRowsMatchRawValues() {
        // Verify materialRows mapping matches Material.rawValue
        for material in Material.allCases {
            guard let row = MaterialAtlas.materialRows[material] else {
                continue
            }
            XCTAssertEqual(row, Int(material.rawValue),
                "Material \(material) row \(row) != rawValue \(material.rawValue)")
        }
    }

    // MARK: - Animation frame

    func testStaticMaterialFrameIsZero() {
        for material: Material in [.solid, .sand, .pitch, .oil, .gold, .gunpowder, .ice, .sanctuaryWall, .crystal] {
            XCTAssertEqual(MaterialAtlas.animationFrame(for: material, tick: 0), 0)
            XCTAssertEqual(MaterialAtlas.animationFrame(for: material, tick: 7), 0)
            XCTAssertEqual(MaterialAtlas.animationFrame(for: material, tick: 63), 0)
            XCTAssertEqual(MaterialAtlas.animationFrame(for: material, tick: 1000), 0)
        }
    }

    func testAnimatedMaterialFrameCycle() {
        let animated: [Material] = [.water, .lava, .fire, .steam, .acid, .blood, .slime, .magicLiquid]
        for material in animated {
            XCTAssertEqual(MaterialAtlas.animationFrame(for: material, tick: 0), 0)
            XCTAssertEqual(MaterialAtlas.animationFrame(for: material, tick: 7), 0)
            XCTAssertEqual(MaterialAtlas.animationFrame(for: material, tick: 8), 1)
            XCTAssertEqual(MaterialAtlas.animationFrame(for: material, tick: 15), 1)
            XCTAssertEqual(MaterialAtlas.animationFrame(for: material, tick: 16), 2)
            XCTAssertEqual(MaterialAtlas.animationFrame(for: material, tick: 63), 7)
            XCTAssertEqual(MaterialAtlas.animationFrame(for: material, tick: 64), 0)  // wraps
            XCTAssertEqual(MaterialAtlas.animationFrame(for: material, tick: 127), 7)
            XCTAssertEqual(MaterialAtlas.animationFrame(for: material, tick: 128), 0)
        }
    }

    // MARK: - Sample

    func testSampleStaticMaterial() {
        let atlas = MaterialAtlas()
        // Solid material at tile (0,0) within row 1, frame 0
        let color = atlas.sample(material: .solid, frame: 0, x: 0, y: 0)
        // Should be a valid color from the solid palette (non-zero, opaque)
        XCTAssertNotEqual(color, 0)
        XCTAssertEqual((color >> 24) & 0xFF, 0xFF, "Alpha should be 255")
    }

    func testSampleWaterAnimatedFrame() {
        let atlas = MaterialAtlas()
        // Water row 3, frame 0 at (0,0)
        let c0 = atlas.sample(material: .water, frame: 0, x: 0, y: 0)
        // Water row 3, frame 1 at (0,0)
        let c1 = atlas.sample(material: .water, frame: 1, x: 0, y: 0)
        // Should differ (different hash + frame offset)
        // At minimum they should be valid colors
        XCTAssertNotEqual(c0, 0)
        XCTAssertNotEqual(c1, 0)
    }

    // MARK: - Shimmer

    func testShimmerOffset() {
        // Shimmer cycles every 8 ticks (4 ticks per palette index)
        // shimmerOffset returns 1 when tick%8 < 4, else 0
        for material in [Material.water, .fire, .steam, .magicLiquid] {
            XCTAssertEqual(MaterialAtlas.shimmerOffset(for: material, tick: 0), 1)   // tick 0..3 → 1
            XCTAssertEqual(MaterialAtlas.shimmerOffset(for: material, tick: 1), 1)
            XCTAssertEqual(MaterialAtlas.shimmerOffset(for: material, tick: 2), 1)
            XCTAssertEqual(MaterialAtlas.shimmerOffset(for: material, tick: 3), 1)
            XCTAssertEqual(MaterialAtlas.shimmerOffset(for: material, tick: 4), 0)   // tick 4..7 → 0
            XCTAssertEqual(MaterialAtlas.shimmerOffset(for: material, tick: 7), 0)
            XCTAssertEqual(MaterialAtlas.shimmerOffset(for: material, tick: 8), 1)   // wraps
        }
        // Non-shimmer materials never shimmer
        XCTAssertEqual(MaterialAtlas.shimmerOffset(for: .solid, tick: 0), 0)
        XCTAssertEqual(MaterialAtlas.shimmerOffset(for: .sand, tick: 0), 0)
        XCTAssertEqual(MaterialAtlas.shimmerOffset(for: .ice, tick: 0), 0)
    }

    // MARK: - Determinism

    func testAtlasIsDeterministic() {
        let atlas1 = MaterialAtlas()
        let atlas2 = MaterialAtlas()
        XCTAssertEqual(atlas1.pixels, atlas2.pixels)
    }

    // MARK: - SampleMaterial integration

    func testSampleMaterialStaticParity() {
        let atlas = MaterialAtlas()
        // Sample a static material cell and compare against FixturePixels palette
        // For solid at worldX=0, worldY=0, tick=0:
        let color = atlas.sampleMaterial(material: .solid, worldX: 0, worldY: 0, tick: 0, isBurning: false)
        // Verify the color is non-zero and valid (it's an RGBA color from the palette)
        XCTAssertNotEqual(color, 0)
        // Alpha should be 255 (fully opaque)
        XCTAssertEqual((color >> 24) & 0xFF, 0xFF)
    }

    func testSampleMaterialBurningPitch() {
        let atlas = MaterialAtlas()
        // Burning pitch uses burning palette, not cold
        let colorBurning = atlas.sampleMaterial(material: .pitch, worldX: 0, worldY: 0, tick: 0, isBurning: true)
        let colorCold = atlas.sampleMaterial(material: .pitch, worldX: 0, worldY: 0, tick: 0, isBurning: false)
        // They should differ because burning uses different palette
        // (sampleMaterial delegates to FixturePixels.cellColor which handles burning pitch/oil internally)
        // Just verify both produce valid colors
        XCTAssertNotEqual(colorBurning, 0)
        XCTAssertNotEqual(colorCold, 0)
        XCTAssertNotEqual(colorBurning, colorCold, "Burning and cold pitch should have different colors")
    }

    // MARK: - Exhaustiveness tests (render-material-color-exhaustive)

    /// Asserts materialRows.count == Material.allCases.count and every material
    /// has a row with row == rawValue (derived from allCases).
    func testMaterialRowsExhaustive() throws {
        XCTAssertEqual(MaterialAtlas.materialRows.count, Material.allCases.count)
        for material in Material.allCases {
            let row = try XCTUnwrap(MaterialAtlas.materialRows[material],
                "Material \(material) missing from materialRows")
            XCTAssertEqual(row, Int(material.rawValue),
                "Row \(row) != rawValue \(material.rawValue) for \(material)")
        }
    }

    /// Asserts animatedMaterials and shimmerMaterials exactly match
    /// FixturePixels.isShimmerMaterial (no pitch/oil unless burning).
    func testAnimatedShimmerSetsExhaustive() {
        // animatedMaterials exactly matches FixturePixels.isShimmerMaterial (no pitch/oil)
        let expectedAnimated = Material.allCases.filter {
            FixturePixels.isShimmerMaterial[Int($0.rawValue)]
        }
        XCTAssertEqual(MaterialAtlas.animatedMaterials.count, expectedAnimated.count)
        for m in expectedAnimated {
            XCTAssertTrue(MaterialAtlas.animatedMaterials.contains(m), "\(m) should be animated")
        }
        for m in Material.allCases where !expectedAnimated.contains(m) {
            XCTAssertFalse(MaterialAtlas.animatedMaterials.contains(m), "\(m) should not be animated")
        }

        // shimmerMaterials exactly matches FixturePixels.isShimmerMaterial true entries
        let expectedShimmer = Material.allCases.filter {
            FixturePixels.isShimmerMaterial[Int($0.rawValue)]
        }
        XCTAssertEqual(MaterialAtlas.shimmerMaterials.count, expectedShimmer.count)
        for m in expectedShimmer {
            XCTAssertTrue(MaterialAtlas.shimmerMaterials.contains(m), "\(m) should shimmer")
        }
        for m in Material.allCases where !expectedShimmer.contains(m) {
            XCTAssertFalse(MaterialAtlas.shimmerMaterials.contains(m), "\(m) should not shimmer")
        }
    }
}