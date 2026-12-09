import XCTest
@testable import GamePresentation
@testable import SimulationCore

final class CreatureRenderParityTests: XCTestCase {

    /// Test that FixturePixels.creatureColor returns the expected values
    func testCreatureColorMatchesAtlas() {
        let atlas = CreatureSpriteAtlas()
        
        for kind in Creature.Kind.allCases {
            let baseColor = FixturePixels.creatureColor(kind: kind)
            let r = UInt8(baseColor & 0xFF)
            let g = UInt8((baseColor >> 8) & 0xFF)
            let b = UInt8((baseColor >> 16) & 0xFF)
            
            // Get atlas pixel at body center of first idle frame
            // Atlas is 128x128, frameSize=16, idle row=0, frames per row=8
            // Frame 0 at x=0..15, y=0..15. Creature centered in frame.
            // Center depends on species width/height: (7,7) for odd dims, (8,8) for even
            let atlasPixels = atlas.atlas(for: kind)
            let frameX = 0 // first frame
            let frameY = 0 // idle row
            
            // Check both (7,7) and (8,8) since center varies by species dimensions
            let atlasIdx7 = ((frameY + 7) * 128 + (frameX + 7)) * 4
            let atlasIdx8 = ((frameY + 8) * 128 + (frameX + 8)) * 4
            
            let match7 = atlasPixels[atlasIdx7] == r && atlasPixels[atlasIdx7 + 1] == g && atlasPixels[atlasIdx7 + 2] == b
            let match8 = atlasPixels[atlasIdx8] == r && atlasPixels[atlasIdx8 + 1] == g && atlasPixels[atlasIdx8 + 2] == b
            
            XCTAssertTrue(match7 || match8, "Atlas color mismatch for \(kind) at both (7,7) and (8,8). Expected RGB(\(r),\(g),\(b)), got at (7,7): (\(atlasPixels[atlasIdx7]),\(atlasPixels[atlasIdx7+1]),\(atlasPixels[atlasIdx7+2])) at (8,8): (\(atlasPixels[atlasIdx8]),\(atlasPixels[atlasIdx8+1]),\(atlasPixels[atlasIdx8+2]))")
        }
    }

    /// Test that lighter(emberwing) = RGB=(255,159,40) with R strongest
    func testLighterEmberwing() {
        let baseColor = FixturePixels.creatureColor(kind: .emberwing)
        let lighterColor = FixturePixels.lighter(color: baseColor)

        let r = UInt8(lighterColor & 0xFF)
        let g = UInt8((lighterColor >> 8) & 0xFF)
        let b = UInt8((lighterColor >> 16) & 0xFF)
        let a = UInt8((lighterColor >> 24) & 0xFF)

        // Base emberwing: RGB=(255,119,0), lighter adds 40 to each channel (clamped at 255)
        // R: 255 + 40 = 255 (clamped)
        // G: 119 + 40 = 159
        // B: 0 + 40 = 40
        XCTAssertEqual(r, 0xFF, "Lighter emberwing R should be 255")
        XCTAssertEqual(g, 0x9F, "Lighter emberwing G should be 159 (0x9F)")
        XCTAssertEqual(b, 0x28, "Lighter emberwing B should be 40 (0x28)")
        XCTAssertEqual(a, 0xFF, "Lighter emberwing A should be 255")

        // Verify R is strongest component
        XCTAssertTrue(r >= g && r >= b, "R should be strongest component in lighter emberwing")
    }
}