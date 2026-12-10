import XCTest
import SimulationCore
@testable import Noirpx

final class ContactSoundResolutionTests: XCTestCase {

    private let sounds = SoundCatalog.load(from: .main).sounds

    private func makeEngine() -> AudioEngine {
        AudioEngine(router: AudioRouter(storage: InMemoryAudioSettingsStorage()), engineStartMode: .skipped)
    }

    private func resolve(
        _ material: Material,
        _ secondary: Material?,
        in table: [String: SoundCatalog.Sound]? = nil
    ) -> String? {
        AudioEngine.resolveMaterialContactKey(material: material, secondaryMaterial: secondary, sounds: table ?? sounds)
    }

    private func table(_ keys: [String]) -> [String: SoundCatalog.Sound] {
        Dictionary(uniqueKeysWithValues: keys.map {
            ($0, SoundCatalog.Sound(takes: [], gain: 1, retriggerTicks: SoundCatalog.defaultRetriggerTicks))
        })
    }

    // MARK: - Every material pair

    func testAllMaterialPairsResolveToAKeyWithTakes() throws {
        let takeCounts = makeEngine().loadedTakeCountsForTesting
        for a in Material.allCases {
            for b in Material.allCases {
                let key = try XCTUnwrap(resolve(a, b), "\(a.assetName)+\(b.assetName)")
                XCTAssertGreaterThan(takeCounts[key] ?? 0, 0, "\(key) for \(a.assetName)+\(b.assetName)")
            }
        }
    }

    func testWaterWinsOverFire() {
        XCTAssertEqual(resolve(.water, .fire), "impact-water")
        XCTAssertEqual(resolve(.oil, .water), "impact-water")
    }

    func testReactionPairsResolveToTheirOwnSounds() {
        let reactions: [(Material, Material, String)] = [
            (.acid, .solid, "impact-acid-rock"),
            (.acid, .sand, "impact-acid-sand"),
            (.acid, .corpse, "impact-acid-corpse"),
            (.lava, .water, "impact-lava-water"),
        ]
        for (a, b, key) in reactions {
            XCTAssertEqual(resolve(a, b), key)
            XCTAssertEqual(resolve(b, a), key)
        }
    }

    func testOnlyTheFourReactionPairsChanged() {
        let reactionKeys: Set = ["impact-acid-rock", "impact-acid-sand", "impact-acid-corpse", "impact-lava-water"]
        let baseline = sounds.filter { !reactionKeys.contains($0.key) }

        var changed: Set<Set<Material>> = []
        for a in Material.allCases {
            for b in Material.allCases where resolve(a, b) != resolve(a, b, in: baseline) {
                changed.insert([a, b])
            }
        }
        XCTAssertEqual(changed, [[.acid, .solid], [.acid, .sand], [.acid, .corpse], [.lava, .water]])

        XCTAssertEqual(resolve(.acid, .solid, in: baseline), "materialContact")
        XCTAssertEqual(resolve(.solid, .acid, in: baseline), "materialContact")
        XCTAssertEqual(resolve(.lava, .water, in: baseline), "impact-water")
        XCTAssertEqual(resolve(.water, .lava, in: baseline), "impact-water")
    }

    func testFireWinsOverOthers() {
        XCTAssertEqual(resolve(.fire, .solid), "impact-fire")
        XCTAssertEqual(resolve(.fire, .oil), "impact-fire")
    }

    func testOrderIndependenceExceptPrimary() {
        XCTAssertEqual(resolve(.sand, .solid), "materialContact")
        XCTAssertEqual(resolve(.solid, .sand), "materialContact")

        let primaryOnly = table(["impact-sand", "materialContact"])
        XCTAssertEqual(resolve(.sand, .solid, in: primaryOnly), "impact-sand")
        XCTAssertEqual(resolve(.solid, .sand, in: primaryOnly), "materialContact")
    }

    // MARK: - Custom catalogs

    func testPairKeyWinsAndFallsBackWhenAbsent() {
        let withPair = table(["impact-sand-water", "impact-water", "materialContact"])
        XCTAssertEqual(resolve(.sand, .water, in: withPair), "impact-sand-water")
        XCTAssertEqual(resolve(.water, .sand, in: withPair), "impact-sand-water")
        XCTAssertEqual(resolve(.sand, .water, in: table(["impact-water", "materialContact"])), "impact-water")
    }

    func testEmptyCatalogResolvesNothing() {
        XCTAssertNil(resolve(.sand, .water, in: [:]))
        XCTAssertNil(resolve(.solid, nil, in: [:]))
    }

    // MARK: - Per-event lookup is a table read

    func testContactKeyLookupIsFast() {
        let engine = makeEngine()
        let event = AudioEvent.materialContact(material: .sand, secondaryMaterial: .solid,
                                               position: CellPosition(x: 0, y: 0), intensity: 255, tick: 1)
        let start = CFAbsoluteTimeGetCurrent()
        for _ in 0..<1000 {
            _ = engine.soundKeyForTesting(event)
        }
        XCTAssertLessThan(CFAbsoluteTimeGetCurrent() - start, 0.1)
        XCTAssertEqual(engine.soundKeyForTesting(event), "materialContact")
    }
}
