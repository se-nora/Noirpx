import SimulationCore
import XCTest
@testable import Noirpx

/// The screen, loading and run-frame rules of `MusicDirector`.
final class MusicDirectorTests: XCTestCase {

    // MARK: - Helpers

    private static let seed: UInt64 = 0x5EED

    private let slugs = ["surface", "mine", "coal", "flooded", "frozen", "fungal", "ember", "crystallab"]

    private func input(seed: UInt64 = MusicDirectorTests.seed, level: Int, biomeName: String? = nil,
                       inSanctuary: Bool = false, isStreamed: Bool = false) -> MusicBundleInput {
        MusicBundleInput(seed: seed, level: level,
                         biomeName: biomeName ?? CaveBiomeRoster.biomeName(forLevel: level),
                         inSanctuary: inSanctuary, isStreamed: isStreamed)
    }

    private func cue(_ director: inout MusicDirector, _ screen: AppScreen, isLoading: Bool = false,
                     input: MusicBundleInput? = nil) -> MusicCue {
        director.cue(screen: screen, isLoading: isLoading, input: input)
    }

    private func runCue(_ input: MusicBundleInput) -> MusicCue {
        var director = MusicDirector(titleIndex: 0)
        return director.cue(screen: .playing, isLoading: false, input: input)
    }

    // MARK: - Biome tracks

    func testVariantIsFixedForSeedAndLevel() {
        let variants = (1...8).map { MusicVariant.usesAlternate(seed: Self.seed, level: $0) }
        XCTAssertEqual(variants, [false, true, true, true, true, false, false, true])
    }

    func testEveryBiomeNameHasItsTracks() {
        for (index, slug) in slugs.enumerated() {
            let level = index + 1
            let name = CaveBiomeRoster.biomeName(forLevel: level)
            let cue = runCue(input(level: level))
            if MusicVariant.usesAlternate(seed: Self.seed, level: level) {
                XCTAssertEqual(cue.key, "biome/\(slug)/explore_b", name)
                XCTAssertEqual(cue.baseAsset, "music-\(slug)-base-b", name)
                XCTAssertNil(cue.layerAsset, name)
            } else {
                XCTAssertEqual(cue.key, "biome/\(slug)/explore_a", name)
                XCTAssertEqual(cue.baseAsset, "music-\(slug)-base", name)
                XCTAssertEqual(cue.layerAsset, "music-\(slug)-layer1", name)
            }
        }
    }

    func testDeeperCrystalLabLevelsCanDiffer() {
        let alternate = runCue(input(level: 9))
        let primary = runCue(input(level: 12))
        XCTAssertEqual(alternate.key, "biome/crystallab/explore_b")
        XCTAssertEqual(primary.key, "biome/crystallab/explore_a")
        XCTAssertEqual(primary.layerAsset, "music-crystallab-layer1")
    }

    func testSanctuaryPlaysHearth() {
        let cue = runCue(input(level: 3, inSanctuary: true))
        XCTAssertEqual(cue.key, "sanctuary/hearth")
        XCTAssertEqual(cue.baseAsset, "music-hearth")
        XCTAssertNil(cue.layerAsset)
    }

    func testStreamedRunAndUnknownBiomeAreSilent() {
        XCTAssertEqual(runCue(input(level: 1, isStreamed: true)), .silence)
        XCTAssertEqual(runCue(input(level: 1, inSanctuary: true, isStreamed: true)), .silence)
        // A streamed run publishes its band's roster name; the flag still wins.
        XCTAssertEqual(runCue(input(level: 1, biomeName: "Ember Shafts", isStreamed: true)), .silence)
        XCTAssertEqual(runCue(input(level: 1, biomeName: "No such biome")), .silence)
    }

    // MARK: - Run frames

    /// The sanctuary and streamed flags are read from the published bundle.
    func testBundleInputReadsSanctuaryAndStreamedState() {
        let shop = SanctuaryShopInventory(spellOffers: [], wandOffer: nil, generationSeed: 7)
        let sanctuary = MusicBundleInput(bundle(
            sanctuaryState: .inSanctuary(SanctuaryVisit(
                level: 2, shopInventory: shop, enteredAtTick: 5, perkChoice: .empty))))
        XCTAssertEqual(sanctuary, input(seed: 11, level: 2, inSanctuary: true))

        let level = MusicBundleInput(bundle(sanctuaryState: .notInSanctuary))
        XCTAssertEqual(level, input(seed: 11, level: 2))

        let streamed = MusicBundleInput(bundle(sanctuaryState: .notInSanctuary, residentChunks: []))
        XCTAssertEqual(streamed, input(seed: 11, level: 2, isStreamed: true))
    }

    /// A level-2 bundle of seed 11, otherwise `SnapshotBundle.empty`.
    private func bundle(sanctuaryState: SanctuaryState,
                        residentChunks: Set<ChunkPosition>? = nil) -> SnapshotBundle {
        let empty = SnapshotBundle.empty
        return SnapshotBundle(
            snapshot: empty.snapshot, character: empty.character, creatures: [], flask: empty.flask,
            health: empty.health, maxHealth: empty.maxHealth, levitationEnergy: empty.levitationEnergy,
            runGold: 0, runKills: 0, level: 2, biomeName: CaveBiomeRoster.biomeName(forLevel: 2),
            sanctuaryState: sanctuaryState, activePerks: [], activeWand: empty.activeWand,
            secondaryWand: nil, mana: 0, maxMana: 0, isCasting: false, isLevelComplete: false,
            tick: 0, outcome: .playing, causeOfDeath: nil, worldBounds: nil, worldSize: (0, 0),
            worldSpawnY: 0, worldSpawn: empty.worldSpawn,
            tickTimeUs: 0, publishTimeUs: 0, totalSteps: 0, simulatedToWallRatio: 1,
            seed: 11, runModifiers: .none, renderFrame: nil, residentChunks: residentChunks)
    }

    // MARK: - Screens

    func testTitleTrackFollowsTitleIndex() {
        var first = MusicDirector(titleIndex: 0)
        var second = MusicDirector(titleIndex: 1)
        XCTAssertEqual(cue(&first, .title).key, "title/main_theme")
        XCTAssertEqual(cue(&second, .title).key, "title/nocturne")
        XCTAssertEqual(cue(&second, .title).baseAsset, "music-title-b")
        for outOfRange in [5, -1] {
            var director = MusicDirector(titleIndex: outOfRange)
            XCTAssertEqual(cue(&director, .title).key, "title/main_theme", "titleIndex \(outOfRange)")
        }
    }

    func testLoadingOverridesTheRunUntilAFrameArrives() {
        var director = MusicDirector(titleIndex: 0)
        XCTAssertEqual(cue(&director, .title).key, "title/main_theme")
        XCTAssertEqual(cue(&director, .playing, isLoading: true).key, "loading/descent_hum")
        XCTAssertEqual(cue(&director, .playing, input: input(level: 1)).key, "biome/surface/explore_a")
    }

    func testPlayingWithoutAFrameKeepsThePreviousCue() {
        var director = MusicDirector(titleIndex: 0)
        let title = cue(&director, .title)
        XCTAssertEqual(cue(&director, .playing), title)
    }

    func testPauseAndSettingsKeepTheCue() {
        var director = MusicDirector(titleIndex: 0)
        let biome = cue(&director, .playing, input: input(level: 1))
        XCTAssertEqual(cue(&director, .paused, input: input(level: 1)), biome)
        XCTAssertEqual(cue(&director, .settings, input: input(level: 1)), biome)
    }

    func testSummaryTracksAlternatePerDeath() {
        var director = MusicDirector(titleIndex: 0)
        var summaries: [MusicCue] = []
        for _ in 0..<3 {
            _ = cue(&director, .playing, input: input(level: 1))
            summaries.append(cue(&director, .died, input: input(level: 1)))
            // Settings opened from the summary is not a second entry.
            XCTAssertEqual(cue(&director, .settings, input: input(level: 1)), summaries.last)
            XCTAssertEqual(cue(&director, .died, input: input(level: 1)), summaries.last)
        }
        XCTAssertEqual(summaries.map(\.key),
                       ["run_summary/aftermath", "run_summary/elegy", "run_summary/aftermath"])
        XCTAssertEqual(summaries.map(\.baseAsset),
                       ["music-summary-a", "music-summary-b", "music-summary-a"])
    }

    func testSandboxTracksAlternatePerVisit() {
        var director = MusicDirector(titleIndex: 0)
        var visits: [MusicCue] = []
        for _ in 0..<3 {
            _ = cue(&director, .title)
            visits.append(cue(&director, .sandboxList))
            // A scenario and its loading screen belong to the same visit.
            XCTAssertEqual(cue(&director, .sandbox, isLoading: true), visits.last)
            XCTAssertEqual(cue(&director, .sandbox), visits.last)
        }
        XCTAssertEqual(visits.map(\.key),
                       ["sandbox/workshop_a", "sandbox/workshop_b", "sandbox/workshop_a"])
        XCTAssertEqual(visits.map(\.baseAsset),
                       ["music-sandbox-a", "music-sandbox-b", "music-sandbox-a"])
    }

    // MARK: - Ambience bed

    private func bed(_ director: inout MusicDirector, _ screen: AppScreen, isLoading: Bool = false,
                     input: MusicBundleInput? = nil) -> String? {
        _ = director.cue(screen: screen, isLoading: isLoading, input: input)
        return director.bedSlug
    }

    func testEveryBiomeNameHasItsBed() {
        var director = MusicDirector(titleIndex: 0)
        for (index, slug) in slugs.enumerated() {
            let name = CaveBiomeRoster.biomeName(forLevel: index + 1)
            XCTAssertEqual(bed(&director, .playing, input: input(level: index + 1)), slug, name)
        }
    }

    func testOnlyABiomeRunHasABed() {
        let run = input(level: 1)
        let screens: [(screen: AppScreen, isLoading: Bool, input: MusicBundleInput?)] = [
            (.title, false, run),
            (.playing, true, run),
            // Loading wins over a run that has no frame yet.
            (.playing, true, nil),
            (.paused, true, run),
            (.playing, false, input(level: 1, inSanctuary: true)),
            (.playing, false, input(level: 1, isStreamed: true)),
            (.playing, false, input(level: 1, biomeName: "Ember Shafts", isStreamed: true)),
            (.playing, false, input(level: 1, biomeName: "No such biome")),
            (.died, false, run),
            (.sandboxList, false, run),
            (.sandbox, false, run),
        ]
        for (screen, isLoading, frame) in screens {
            var director = MusicDirector(titleIndex: 0)
            XCTAssertEqual(bed(&director, .playing, input: run), "surface")
            let label = "\(screen) loading: \(isLoading) input: \(String(describing: frame))"
            XCTAssertNil(bed(&director, screen, isLoading: isLoading, input: frame), label)
        }
    }

    /// A run without a frame keeps the bed, as it keeps the music; after a
    /// screen with no bed it has none.
    func testPauseSettingsAndAMissingFrameKeepTheBed() {
        var director = MusicDirector(titleIndex: 0)
        let run = input(level: 2)
        XCTAssertEqual(bed(&director, .playing, input: run), "mine")
        XCTAssertEqual(bed(&director, .paused, input: run), "mine")
        XCTAssertEqual(bed(&director, .settings, input: run), "mine")
        XCTAssertEqual(bed(&director, .playing), "mine")
        XCTAssertNil(bed(&director, .title))
        XCTAssertNil(bed(&director, .settings))
        XCTAssertNil(bed(&director, .playing))
    }

    // MARK: - Sandbox visits

    func testSettingsDoesNotEndASandboxVisit() {
        var director = MusicDirector(titleIndex: 0)
        XCTAssertEqual(cue(&director, .sandboxList).key, "sandbox/workshop_a")
        _ = cue(&director, .settings)
        XCTAssertEqual(cue(&director, .sandboxList).key, "sandbox/workshop_a")
        _ = cue(&director, .title)
        XCTAssertEqual(cue(&director, .sandboxList).key, "sandbox/workshop_b")
    }
}
