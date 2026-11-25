import XCTest
import AVFoundation
@testable import Noirpx

final class AudioAssetLoaderTests: XCTestCase {

    private let loader = AudioAssetLoader(bundle: .main)

    func testLoadExplosionAssets() {
        let low = loader.load(named: "explosion-low")
        let medium = loader.load(named: "explosion-medium")
        let high = loader.load(named: "explosion-high")

        XCTAssertNotNil(low, "explosion-low.caf should load")
        XCTAssertNotNil(medium, "explosion-medium.caf should load")
        XCTAssertNotNil(high, "explosion-high.caf should load")

        XCTAssertEqual(low?.format.sampleRate, 44100)
        XCTAssertEqual(low?.format.channelCount, 1)
        XCTAssertGreaterThan(low?.frameLength ?? 0, 0)
    }

    func testLoadSpellAssets() {
        let spell = loader.load(named: "spell")
        let fireball = loader.load(named: "spell-fireball")

        XCTAssertNotNil(spell, "spell.caf should load")
        XCTAssertNotNil(fireball, "spell-fireball.caf should load")
    }

    func testLoadCreatureAssets() {
        let hurt = loader.load(named: "creature-hurt")
        let death = loader.load(named: "creature-death")

        XCTAssertNotNil(hurt, "creature-hurt.caf should load")
        XCTAssertNotNil(death, "creature-death.caf should load")
    }

    func testLoadMaterialAssets() {
        let contact = loader.load(named: "material-contact")
        let water = loader.load(named: "water-splash")
        let fire = loader.load(named: "fire-crackle")

        XCTAssertNotNil(contact, "material-contact.caf should load")
        XCTAssertNotNil(water, "water-splash.caf should load")
        XCTAssertNotNil(fire, "fire-crackle.caf should load")
    }

    func testLoadAmbientAssets() {
        let surface = loader.load(named: "ambient-surface")
        let mine = loader.load(named: "ambient-mine")

        XCTAssertNotNil(surface, "ambient-surface.caf should load")
        XCTAssertNotNil(mine, "ambient-mine.caf should load")

        // Ambient beds should be longer (loopable)
        XCTAssertGreaterThan(surface?.frameLength ?? 0, 44100, "ambient-surface should be > 1s")
        XCTAssertGreaterThan(mine?.frameLength ?? 0, 44100, "ambient-mine should be > 1s")
    }

    func testMissingAssetReturnsNil() {
        let missing = loader.load(named: "nonexistent-asset")
        XCTAssertNil(missing, "missing asset should return nil")
    }

    func testCacheReturnsSameBuffer() {
        let buffer1 = loader.load(named: "spell")
        let buffer2 = loader.load(named: "spell")
        XCTAssertNotNil(buffer1)
        XCTAssertTrue(buffer1 === buffer2, "cached buffer should be same instance")
    }

    func testTotalAssetSizeUnderLimit() {
        // Verify all assets together are under 5 MB (target from goal)
        let assetNames = [
            "explosion-low", "explosion-medium", "explosion-high",
            "spell", "spell-fireball",
            "creature-hurt", "creature-death",
            "material-contact", "water-splash", "fire-crackle",
            "ambient-surface", "ambient-mine"
        ]
        var totalSize = 0
        for name in assetNames {
            guard let url = Bundle.main.url(forResource: name, withExtension: "caf"),
                  let attrs = try? FileManager.default.attributesOfItem(atPath: url.path),
                  let size = attrs[.size] as? Int else {
                XCTFail("asset \(name) not found in bundle")
                continue
            }
            totalSize += size
        }
        let limitMB = 5 * 1024 * 1024
        XCTAssertLessThan(totalSize, limitMB, "total asset size \(totalSize) bytes exceeds \(limitMB) bytes")
    }
}