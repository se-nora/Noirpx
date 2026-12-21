import SimulationCore
import XCTest
@testable import Noirpx

/// The edges of `MusicMomentDetector`: which frame sequences play which stinger.
final class MusicMomentDetectorTests: XCTestCase {

    // MARK: - Helpers

    private func frame(level: Int = 1, perks: Int = 0,
                       inSanctuary: Bool = false, streamed: Bool = false, sandbox: Bool = false,
                       died: Bool = false, bestBefore: Int = 0, bestAfter: Int = 0) -> MusicMomentFrame {
        MusicMomentFrame(level: level, perkCount: perks,
                         inSanctuary: inSanctuary, isStreamed: streamed, isSandbox: sandbox,
                         showsDeathScreen: died, bestDepthBefore: bestBefore, bestDepthAfter: bestAfter)
    }

    /// The moments of `frames` fed in order to a fresh detector.
    private func moments(_ frames: [MusicMomentFrame]) -> [MusicMoment?] {
        var detector = MusicMomentDetector()
        return frames.map { detector.observe($0) }
    }

    // MARK: - Run start

    func testFirstLevelOneFramePlaysRunStart() {
        XCTAssertEqual(moments([frame()]), [.runStart])
    }

    func testDeathThenResetThenLevelOnePlaysRunStart() {
        var detector = MusicMomentDetector()
        XCTAssertEqual(detector.observe(frame(level: 3, died: true)), .death)
        detector.reset()
        XCTAssertEqual(detector.observe(frame(level: 1)), .runStart)
    }

    func testLevelOneFrameAfterAnyFrameIsNotRunStart() {
        XCTAssertEqual(moments([frame(level: 3), frame(level: 1)]), [nil, nil])
    }

    func testFirstSanctuaryFrameIsNotRunStart() {
        XCTAssertEqual(moments([frame(level: 1, inSanctuary: true)]), [nil])
    }

    func testLevelOneFramesAfterFirstPlayNothing() {
        XCTAssertEqual(moments([frame(), frame(), frame()]), [.runStart, nil, nil])
    }

    func testLevelOneThenTwoPlaysRunStartThenLevelComplete() {
        XCTAssertEqual(moments([frame(level: 1), frame(level: 2)]),
                       [.runStart, .levelComplete])
    }

    func testSanctuaryFrameAtLevelOneIsNotRunStart() {
        XCTAssertEqual(moments([frame(level: 1), frame(level: 1, inSanctuary: true)]),
                       [.runStart, nil])
    }

    // MARK: - Level complete

    func testSanctuaryExitPlaysLevelComplete() {
        XCTAssertEqual(moments([frame(level: 1, inSanctuary: true),
                                frame(level: 2)]),
                       [nil, .levelComplete])
    }

    func testLevelRisePlaysLevelComplete() {
        XCTAssertEqual(moments([frame(level: 1), frame(level: 2)]), [.runStart, .levelComplete])
    }

    func testLevelDropPlaysNothing() {
        XCTAssertEqual(moments([frame(level: 3), frame(level: 2)]),
                       [nil, nil])
    }

    // MARK: - Perk

    func testPerkCountRisePlaysPerkTaken() {
        XCTAssertEqual(moments([frame(perks: 0), frame(perks: 1)]), [.runStart, .perkTaken])
    }

    func testEqualOrLowerPerkCountPlaysNothing() {
        XCTAssertEqual(moments([frame(perks: 2), frame(perks: 2), frame(perks: 1)]),
                       [.runStart, nil, nil])
    }

    func testSanctuaryPerkPlaysPerkTaken() {
        XCTAssertEqual(moments([frame(level: 1, perks: 0, inSanctuary: true),
                                frame(level: 1, perks: 1, inSanctuary: true)]),
                       [nil, .perkTaken])
    }

    // MARK: - Death

    func testDeathEdgePlaysDeathOnce() {
        XCTAssertEqual(moments([frame(), frame(died: true), frame(died: true)]),
                       [.runStart, .death, nil])
    }

    func testHigherBestPlaysNewBestInsteadOfDeath() {
        XCTAssertEqual(moments([frame(), frame(died: true, bestBefore: 10, bestAfter: 20)]),
                       [.runStart, .newBest])
    }

    func testFirstBestPlaysDeath() {
        XCTAssertEqual(moments([frame(), frame(died: true, bestBefore: 0, bestAfter: 20)]),
                       [.runStart, .death])
    }

    func testUnchangedBestPlaysDeath() {
        XCTAssertEqual(moments([frame(), frame(died: true, bestBefore: 20, bestAfter: 20)]),
                       [.runStart, .death])
    }

    // MARK: - Priority

    func testFirstFrameDeathBeatsRunStart() {
        XCTAssertEqual(moments([frame(died: true)]), [.death])
    }

    func testDeathBeatsLevelAndPerk() {
        XCTAssertEqual(moments([frame(level: 1, perks: 0), frame(level: 2, perks: 1, died: true)]),
                       [.runStart, .death])
    }

    func testLevelCompleteBeatsPerkTaken() {
        XCTAssertEqual(moments([frame(level: 1, perks: 0), frame(level: 2, perks: 1)]),
                       [.runStart, .levelComplete])
    }

    // MARK: - Baseline and reset

    func testBaselineFramePlaysNothingAndBecomesPrevious() {
        var detector = MusicMomentDetector()
        detector.markNextFrameAsBaseline()
        XCTAssertNil(detector.observe(frame(level: 1)))
        XCTAssertNil(detector.observe(frame(level: 1)))
        XCTAssertEqual(detector.observe(frame(level: 2)), .levelComplete)
    }

    func testBaselineThenPerkRisePlaysPerkTaken() {
        var detector = MusicMomentDetector()
        detector.markNextFrameAsBaseline()
        XCTAssertNil(detector.observe(frame(level: 3, perks: 2)))
        XCTAssertEqual(detector.observe(frame(level: 3, perks: 3)), .perkTaken)
    }

    func testResetForgetsPreviousFrame() {
        var detector = MusicMomentDetector()
        XCTAssertEqual(detector.observe(frame(level: 1)), .runStart)
        detector.reset()
        XCTAssertEqual(detector.observe(frame(level: 1)), .runStart)
    }

    func testResetClearsBaselineMark() {
        var detector = MusicMomentDetector()
        detector.markNextFrameAsBaseline()
        detector.reset()
        XCTAssertEqual(detector.observe(frame(level: 1)), .runStart)
    }

    // MARK: - Streamed and sandbox

    func testStreamedFramesPlayNothing() {
        XCTAssertEqual(moments([frame(streamed: true),
                                frame(streamed: true),
                                frame(perks: 1, streamed: true),
                                frame(perks: 1, streamed: true, died: true,
                                      bestBefore: 5, bestAfter: 9)]),
                       [nil, nil, nil, nil])
    }

    func testStreamedFrameStillBecomesPrevious() {
        XCTAssertEqual(moments([frame(level: 1, streamed: true),
                                frame(level: 1)]),
                       [nil, nil])
    }

    func testSandboxFramesPlayNothing() {
        XCTAssertEqual(moments([frame(sandbox: true),
                                frame(level: 2, perks: 1, sandbox: true),
                                frame(level: 2, perks: 1, sandbox: true, died: true)]),
                       [nil, nil, nil])
    }

    // MARK: - Mapping and catalog

    func testFrameMapsSnapshotBundleFields() {
        let shop = SanctuaryShopInventory(offers: [], generationSeed: 7)
        let visit = SanctuaryVisit(level: 2, shopInventory: shop, enteredAtTick: 5, perkChoice: .empty)
        let mapped = MusicMomentFrame(
            bundle(sanctuaryState: .inSanctuary(visit), residentChunks: [],
                   activePerks: [.maxHealth, .quickHands]),
            showsDeathScreen: true, bestDepthBefore: 7, bestDepthAfter: 9)
        XCTAssertEqual(mapped, frame(level: 2, perks: 2, inSanctuary: true,
                                     streamed: true, sandbox: false, died: true,
                                     bestBefore: 7, bestAfter: 9))

        let plain = MusicMomentFrame(bundle(sanctuaryState: .notInSanctuary, residentChunks: nil, activePerks: []),
                                     showsDeathScreen: false, bestDepthBefore: 0, bestDepthAfter: 0)
        XCTAssertEqual(plain, frame(level: 2))
    }

    func testEveryMomentKeyPlaysFromCatalog() {
        XCTAssertEqual(MusicMoment.allCases.count, 5)
        for moment in MusicMoment.allCases {
            let engine = AudioEngine(router: AudioRouter(storage: InMemoryAudioSettingsStorage()),
                                     engineStartMode: .skipped)
            let lines = LineCollector()
            engine.setStingerLogSinkForTesting { lines.append($0) }
            engine.playStinger(moment.rawValue)
            engine.flushMusicForTesting()
            XCTAssertTrue(lines.all.contains("stinger start \(moment.rawValue)"),
                          "\(moment.rawValue): \(lines.all)")
        }
    }

    /// A level-2 bundle, otherwise `SnapshotBundle.empty`.
    private func bundle(sanctuaryState: SanctuaryState, residentChunks: Set<ChunkPosition>?,
                        activePerks: Set<PerkType>) -> SnapshotBundle {
        let empty = SnapshotBundle.empty
        return SnapshotBundle(
            snapshot: empty.snapshot, character: empty.character, creatures: [], flask: empty.flask,
            health: empty.health, maxHealth: empty.maxHealth, levitationEnergy: empty.levitationEnergy,
            runGold: 0, runKills: 0, level: 2, biomeName: CaveBiomeRoster.biomeName(forLevel: 2),
            sanctuaryState: sanctuaryState, activePerks: activePerks, activeWand: empty.activeWand,
            secondaryWand: nil, mana: 0, maxMana: 0, isCasting: false, isLevelComplete: false,
            tick: 0, outcome: .playing, causeOfDeath: nil, worldBounds: nil, worldSize: (0, 0),
            worldSpawnY: 0, worldSpawn: empty.worldSpawn,
            totalSteps: 0, simulatedToWallRatio: 1,
            seed: 11, runModifiers: .none, renderFrame: nil, residentChunks: residentChunks,
            runGeneration: 4)
    }
}

private final class LineCollector: @unchecked Sendable {
    private let lock = NSLock()
    private var lines: [String] = []
    var all: [String] { lock.withLock { lines } }
    func append(_ line: String) { lock.withLock { lines.append(line) } }
}
