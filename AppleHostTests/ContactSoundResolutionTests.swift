import XCTest
import SimulationCore
@testable import Noirpx

final class ContactSoundResolutionTests: XCTestCase {

    private let sounds = SoundCatalog.load(from: .main).sounds

    /// The pairs that have their own catalog key.
    private let reactions: [(Material, Material, String)] = [
        (.acid, .solid, "impact-acid-rock"),
        (.acid, .sand, "impact-acid-sand"),
        (.acid, .corpse, "impact-acid-corpse"),
        (.acid, .topsoil, "impact-acid-topsoil"),
        (.acid, .sandstone, "impact-acid-sandstone"),
        (.acid, .denseRock, "impact-acid-denseRock"),
        (.acid, .volcanicRock, "impact-acid-volcanicRock"),
        (.acid, .permafrost, "impact-acid-permafrost"),
        (.acid, .coal, "impact-acid-coal"),
        (.acid, .wood, "impact-acid-wood"),
        (.lava, .water, "impact-lava-water"),
    ]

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

    func testSplashPairsResolveToTheLiquidOrTheFaller() {
        let splashes: [(Material, Material, String)] = [
            (.water, .water, "impact-water"),
            (.sand, .water, "impact-water"),
            (.water, .oil, "impact-water"),
            (.water, .lava, "impact-lava-water"),
            (.sand, .acid, "impact-acid-sand"),
            (.sand, .oil, "impact-sand"),
            (.sand, .blood, "impact-sand"),
            (.sand, .slime, "impact-sand"),
            (.sand, .magicLiquid, "impact-sand"),
            (.sand, .lava, "impact-sand"),
        ]
        for (faller, liquid, key) in splashes {
            XCTAssertEqual(resolve(faller, liquid), key, "\(faller.assetName) into \(liquid.assetName)")
        }
    }

    func testReactionPairsResolveToTheirOwnSounds() {
        for (a, b, key) in reactions {
            XCTAssertEqual(resolve(a, b), key)
            XCTAssertEqual(resolve(b, a), key)
        }
        for acidProof in [Material.metal, .glass] {
            XCTAssertEqual(resolve(.acid, acidProof), "materialContact", "\(acidProof)")
        }
    }

    func testReactionKeysChangeOnlyTheirOwnPairs() {
        let reactionKeys = Set(reactions.map(\.2))
        let baseline = sounds.filter { !reactionKeys.contains($0.key) }

        var changed: Set<Set<Material>> = []
        for a in Material.allCases {
            for b in Material.allCases where resolve(a, b) != resolve(a, b, in: baseline) {
                changed.insert([a, b])
            }
        }
        XCTAssertEqual(changed, Set(reactions.map { [$0.0, $0.1] }))

        XCTAssertEqual(resolve(.acid, .solid, in: baseline), "materialContact")
        XCTAssertEqual(resolve(.solid, .acid, in: baseline), "impact-rock")
        XCTAssertEqual(resolve(.lava, .water, in: baseline), "impact-water")
        XCTAssertEqual(resolve(.water, .lava, in: baseline), "impact-water")
    }

    func testPrimaryKeysChangeOnlyPairsThatFellToMaterialContact() {
        let primaryKeys: [Material: String] = [.solid: "impact-rock", .sand: "impact-sand", .lava: "impact-lava"]
        let baseline = sounds.filter { !primaryKeys.values.contains($0.key) }

        var changed = 0
        for a in Material.allCases {
            for b in [nil] + Material.allCases.map(Optional.some) {
                let before = resolve(a, b, in: baseline)
                let after = resolve(a, b)
                let pair = "\(a.assetName)+\(b?.assetName ?? "none")"
                if let key = primaryKeys[a], before == "materialContact" {
                    XCTAssertEqual(after, key, pair)
                    changed += 1
                } else {
                    XCTAssertEqual(after, before, pair)
                }
            }
        }
        // Each primary pairs with no secondary and with all 30 materials, less
        // those a pair, water or fire key already names: water and fire, and
        // acid for rock and sand.
        XCTAssertEqual(changed, 85, "rock 28, sand 28, lava 29")

        for a in Material.allCases {
            for b in Material.allCases {
                let pair = "\(a.assetName)+\(b.assetName)"
                if (a == .water || b == .water) && Set([a, b]) != [.lava, .water] {
                    XCTAssertEqual(resolve(a, b), "impact-water", pair)
                } else if (a == .fire || b == .fire) && a != .water && b != .water {
                    XCTAssertEqual(resolve(a, b), "impact-fire", pair)
                }
            }
        }

        for (a, b, key) in reactions {
            XCTAssertEqual(resolve(a, b), key)
            XCTAssertEqual(resolve(b, a), key)
        }
        XCTAssertEqual(resolve(.solid, .solid), "impact-rock")
        XCTAssertEqual(resolve(.sand, .sand), "impact-sand")
        XCTAssertEqual(resolve(.lava, .lava), "impact-lava")
    }

    func testFireWinsOverOthers() {
        XCTAssertEqual(resolve(.fire, .solid), "impact-fire")
        XCTAssertEqual(resolve(.fire, .oil), "impact-fire")
    }

    func testOrderIndependenceExceptPrimary() {
        XCTAssertEqual(resolve(.sand, .solid), "impact-sand")
        XCTAssertEqual(resolve(.solid, .sand), "impact-rock")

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
        XCTAssertEqual(engine.soundKeyForTesting(event), "impact-sand")
    }
}
