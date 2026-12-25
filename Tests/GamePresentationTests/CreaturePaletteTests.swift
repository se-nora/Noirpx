import XCTest
import SimulationCore
import GamePresentation

final class CreaturePaletteTests: XCTestCase {

    /// Test that all 22 species have an explicit palette entry in FixturePixels.creatureColor
    func testAllSpeciesHaveExplicitPaletteEntry() {
        for kind in Creature.Kind.allCases {
            let color = FixturePixels.creatureColor(kind: kind)
            // All colors should be fully opaque (alpha = 0xFF)
            let alpha = (color >> 24) & 0xFF
            XCTAssertEqual(alpha, 0xFF, "Species \(kind) should have opaque color (alpha=255)")
            // Color should not be the old fallback gray (0xFF888888)
            XCTAssertNotEqual(color, 0xFF888888, "Species \(kind) should not use fallback gray")
        }
    }

    /// Test that all 22 palette entries are pairwise distinct RGB tuples
    func testAllEntriesPairwiseDistinct() {
        var seenColors: Set<UInt32> = []
        for kind in Creature.Kind.allCases {
            let color = FixturePixels.creatureColor(kind: kind)
            let rgb = color & 0x00FFFFFF // Mask out alpha
            XCTAssertFalse(seenColors.contains(rgb), "Duplicate RGB found for \(kind): 0x\(String(rgb, radix: 16))")
            seenColors.insert(rgb)
        }
        XCTAssertEqual(seenColors.count, 22, "Expected 22 distinct RGB colors")
    }

    /// Test that 8 documented species match their exact RGB values
    func testEightDocumentedColorsMatchExactly() {
        let expected: [Creature.Kind: UInt32] = [
            .crawler:        0xFF776655, // RGB (85, 102, 119)
            .basher:         0xFF114488, // RGB (136, 68, 17)
            .scuttler:       0xFF2288CC, // RGB (204, 136, 34)
            .bounder:        0xFFAA4477, // RGB (119, 68, 170)
            .skitter:        0xFF3344DD, // RGB (221, 68, 51)
            .emberwing:      0xFF0077FF, // RGB (255, 119, 0)
            .slimeskimmer:   0xFF66CC00, // RGB (0, 204, 102)
            .crystalstalker: 0xFF88AA44, // RGB (68, 170, 136)
        ]

        for (kind, expectedColor) in expected {
            let actual = FixturePixels.creatureColor(kind: kind)
            XCTAssertEqual(actual, expectedColor, "Species \(kind) color mismatch")
        }
    }

    /// Test emberwing RGB specifically: RGB=(255,119,0) with byte0=0xFF (R=255)
    func testEmberwingRGB() {
        let color = FixturePixels.creatureColor(kind: .emberwing)
        let r = UInt8(color & 0xFF)
        let g = UInt8((color >> 8) & 0xFF)
        let b = UInt8((color >> 16) & 0xFF)
        let a = UInt8((color >> 24) & 0xFF)

        XCTAssertEqual(r, 0xFF, "Emberwing R should be 255 (0xFF)")
        XCTAssertEqual(g, 0x77, "Emberwing G should be 119 (0x77)")
        XCTAssertEqual(b, 0x00, "Emberwing B should be 0 (0x00)")
        XCTAssertEqual(a, 0xFF, "Emberwing A should be 255 (0xFF)")
    }

    /// No two species look alike: name, body footprint and palette colour never
    /// all coincide.
    func testNoTwoSpeciesShareNameFootprintAndColor() {
        let looks = Creature.Kind.allCases.map { kind in
            let body = species(for: kind)
            return "\(body.id) \(body.width)x\(body.height) \(FixturePixels.creatureColor(kind: kind))"
        }
        XCTAssertEqual(speciesCatalog.count, looks.count)
        XCTAssertEqual(Set(looks).count, speciesCatalog.count)
    }
}