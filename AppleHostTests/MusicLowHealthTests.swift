import GamePersistence
import GamePresentation
import XCTest
@testable import SimulationCore
@testable import Noirpx

/// The low-health music: `MusicDirector`'s thresholds and what clears them, then
/// the cue `GameModel` asks of a `.skipped` audio engine on never-started workers.
@MainActor
final class MusicLowHealthTests: XCTestCase {

    private static let seed: UInt64 = DailyWorld.seed
    private static let biome = "biome/surface/explore_"
        + (MusicVariant.usesAlternate(seed: seed, level: 1) ? "b" : "a")
    private static let low = "state/low_health"
    private static let loading = "loading/descent_hum"

    override func setUp() async throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("noirpx_test_\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: directory) }
        SaveStore.setSharedForTesting(SaveStore(directory: directory))
    }

    override func tearDown() async throws {
        SaveStore.setSharedForTesting(nil)
    }

    // MARK: - Helpers

    private func input(_ health: Int, of maxHealth: Int = 100, biomeName: String? = nil,
                       inSanctuary: Bool = false, isStreamed: Bool = false) -> MusicBundleInput {
        MusicBundleInput(seed: Self.seed, level: 1,
                         biomeName: biomeName ?? CaveBiomeRoster.biomeName(forLevel: 1),
                         inSanctuary: inSanctuary, isStreamed: isStreamed,
                         health: health, maxHealth: maxHealth)
    }

    /// The cue key of an accepted run frame.
    private func play(_ director: inout MusicDirector, _ input: MusicBundleInput) -> String {
        director.cue(screen: .playing, isLoading: false, input: input).key
    }

    /// A director that already plays the low-health cue.
    private func lowDirector(file: StaticString = #filePath, line: UInt = #line) -> MusicDirector {
        var director = MusicDirector(titleIndex: 0)
        XCTAssertEqual(play(&director, input(30)), Self.low, file: file, line: line)
        return director
    }

    private func makeModel() -> (model: GameModel, engine: AudioEngine) {
        let engine = AudioEngine(router: AudioRouter(storage: InMemoryAudioSettingsStorage()),
                                 engineStartMode: .skipped)
        let model = GameModel(settingsStorage: InMemorySettingsStorage(), audioEngine: engine,
                              startsSimulationThread: false)
        return (model, engine)
    }

    private func log(_ engine: AudioEngine) -> [String] {
        engine.flushMusicForTesting()
        return engine.musicChangeLogForTesting
    }

    /// Starts a Cave Run from the title screen and takes its first frame.
    private func startRun(_ model: GameModel) {
        model.startTitleRun(seed: Self.seed)
        model.simulationWorker.pump(steps: 0)
        model.update(at: ProcessInfo.processInfo.systemUptime)
        XCTAssertNil(model.loadingProgress)
    }

    /// Pumps the worker once and waits, without a frame, for the pending save or
    /// load to settle as `event`.
    private func settle(_ model: GameModel, as event: GameModel.RunRequestEvent) async {
        let settled = expectation(description: "\(event)")
        model.onRunRequestSettled = { if $0 == event { settled.fulfill() } }
        model.simulationWorker.pump(steps: 0)
        await fulfillment(of: [settled], timeout: hostTestHangLimit)
        model.onRunRequestSettled = nil
    }

    /// Writes a Cave Run into `slot` of the shared store with its bytes from
    /// index 24 on set to 0xFF: header and sidecar stay valid, the worker's
    /// decode rejects it as damaged content.
    private func writeDamagedCaveSave(slot: Int) throws {
        var run = try CaveRun(seed: Self.seed, width: 256, height: 128, level: 1)
        for _ in 0..<10 {
            try run.advance(horizontal: 0, jump: false)
        }
        let wand = run.wands[0]
        let controller = WandController(
            wand: wand,
            manaPool: ManaPool(maximum: wand.manaMax, regenerationPerTick: wand.manaRegenPerTick,
                               startingMana: wand.manaMax),
            seed: run.seed,
            wandIndex: 0
        )
        var bytes = try SaveCodec().encodeRun(
            try RunSavePreparation.saveState(run: run, wandController: controller)
        )
        let metadata = SaveSlotMetadataExtraction().metadata(from: run, slot: slot, date: Date(),
                                                             fileSize: bytes.count)
        for index in 24..<bytes.count { bytes[index] = 0xFF }
        try SaveStore.effectiveShared.save(slot: slot, runBytes: bytes, metadata: metadata)
    }

    /// A level-1 bundle with these vitals, otherwise `SnapshotBundle.empty`.
    private func bundle(health: Int, maxHealth: Int) -> SnapshotBundle {
        let empty = SnapshotBundle.empty
        return SnapshotBundle(
            snapshot: empty.snapshot, character: empty.character, creatures: [], flask: empty.flask,
            health: health, maxHealth: maxHealth, levitationEnergy: empty.levitationEnergy,
            runGold: 0, runKills: 0, level: 1, biomeName: CaveBiomeRoster.biomeName(forLevel: 1),
            sanctuaryState: .notInSanctuary, activePerks: [], activeWand: empty.activeWand,
            secondaryWand: nil, mana: 0, maxMana: 0, isCasting: false, isLevelComplete: false,
            tick: 0, outcome: .playing, causeOfDeath: nil, worldBounds: nil, worldSize: (0, 0),
            worldSpawnY: 0, worldSpawn: empty.worldSpawn,
            totalSteps: 0, simulatedToWallRatio: 1,
            seed: Self.seed, runModifiers: .none, renderFrame: nil, residentChunks: nil)
    }

    // MARK: - Thresholds

    func testHysteresisAtMaxHealth100() {
        var director = MusicDirector(titleIndex: 0)
        let keys = [100, 30, 40, 45, 31].map { play(&director, input($0)) }
        XCTAssertEqual(keys, [Self.biome, Self.low, Self.low, Self.biome, Self.biome])
    }

    func testHysteresisAtMaxHealth130() {
        var director = MusicDirector(titleIndex: 0)
        let keys = [40, 39, 58, 59].map { play(&director, input($0, of: 130)) }
        XCTAssertEqual(keys, [Self.biome, Self.low, Self.low, Self.biome])
    }

    func testZeroMaxHealthIsNotLow() {
        var director = MusicDirector(titleIndex: 0)
        XCTAssertEqual(play(&director, input(0, of: 0)), Self.biome, "unlatched")
        var latched = lowDirector()
        XCTAssertEqual(play(&latched, input(0, of: 0)), Self.biome, "after a latch")
    }

    /// Hardcore starts at 1 of 100 HP: the plain ratio makes that low health.
    func testHardcoreStartPlaysLowHealthUntilHealed() {
        var director = MusicDirector(titleIndex: 0)
        XCTAssertEqual(play(&director, input(1)), Self.low)
        XCTAssertEqual(play(&director, input(100)), Self.biome)
    }

    // MARK: - Where it plays

    func testLowHealthOnlyInABiomeLevel() {
        let shown: [(name: String, screen: AppScreen, isLoading: Bool, input: MusicBundleInput)] = [
            ("title", .title, false, input(10)),
            ("loading", .playing, true, input(10)),
            ("death summary", .died, false, input(10)),
            ("sandbox list", .sandboxList, false, input(10)),
            ("sandbox", .sandbox, false, input(10)),
            ("sanctuary", .playing, false, input(10, inSanctuary: true)),
            ("streamed", .playing, false, input(10, isStreamed: true)),
            ("unknown biome", .playing, false, input(10, biomeName: "No such biome")),
        ]
        for (name, screen, isLoading, input) in shown {
            var director = MusicDirector(titleIndex: 0)
            let cue = director.cue(screen: screen, isLoading: isLoading, input: input)
            XCTAssertNotEqual(cue.key, Self.low, name)
        }
    }

    func testScreensThatClearTheLatch() {
        let visits: [(name: String, screen: AppScreen, isLoading: Bool, input: MusicBundleInput)] = [
            ("sanctuary", .playing, false, input(30, inSanctuary: true)),
            ("death summary", .died, false, input(30)),
            ("title", .title, false, input(30)),
            ("loading", .playing, true, input(30)),
            ("sandbox", .sandbox, false, input(30)),
        ]
        for (name, screen, isLoading, visit) in visits {
            var director = lowDirector()
            _ = director.cue(screen: screen, isLoading: isLoading, input: visit)
            XCTAssertEqual(play(&director, input(40)), Self.biome, name)
        }
    }

    func testPauseAndSettingsKeepLowHealth() {
        var director = lowDirector()
        for screen in [AppScreen.paused, .settings, .paused] {
            XCTAssertEqual(director.cue(screen: screen, isLoading: false, input: input(30)).key, Self.low)
        }
        XCTAssertEqual(play(&director, input(40)), Self.low)
    }

    func testNewRunClearsTheLatch() {
        var director = lowDirector()
        XCTAssertEqual(play(&director, input(40)), Self.low)
        director.startNewRun()
        XCTAssertEqual(play(&director, input(40)), Self.biome)
    }

    /// A failed load shows the director the pause and resume without a frame.
    func testRunWithoutFrameKeepsTheLatch() {
        var director = lowDirector()
        _ = director.cue(screen: .paused, isLoading: false, input: nil)
        _ = director.cue(screen: .playing, isLoading: false, input: nil)
        XCTAssertEqual(play(&director, input(40)), Self.low)
    }

    /// `update(at:)` accepts the dead frame before it shows the death screen.
    func testDeadFrameDoesNotChangeTheCue() {
        var healthy = MusicDirector(titleIndex: 0)
        XCTAssertEqual(play(&healthy, input(50)), Self.biome)
        XCTAssertEqual(play(&healthy, input(0)), Self.biome)

        var director = lowDirector()
        XCTAssertEqual(play(&director, input(0)), Self.low)
        XCTAssertEqual(director.cue(screen: .died, isLoading: false, input: input(0)).key,
                       "run_summary/aftermath")
    }

    func testBedUnchangedByLowHealth() {
        var director = MusicDirector(titleIndex: 0)
        for health in [100, 30, 45] {
            _ = play(&director, input(health))
            XCTAssertEqual(director.bedSlug, "surface", "health \(health)")
        }
    }

    func testLowHealthCueHasOneFile() {
        var director = MusicDirector(titleIndex: 0)
        let cue = director.cue(screen: .playing, isLoading: false, input: input(30))
        XCTAssertEqual(cue.baseAsset, "music-state-low-health")
        XCTAssertNil(cue.layerAsset)
    }

    func testBundleInputCarriesHealth() {
        let carried = MusicBundleInput(bundle(health: 37, maxHealth: 130))
        XCTAssertEqual(carried.health, 37)
        XCTAssertEqual(carried.maxHealth, 130)
    }

    // MARK: - GameModel

    func testLowHealthFramesCrossfade() {
        let (model, engine) = makeModel()
        model.startTitleRun(seed: Self.seed)
        var beds: [String?] = []
        for health in [100, 30, 45] {
            model.acceptRunFrameForTesting(input(health))
            engine.flushMusicForTesting()
            beds.append(engine.ambienceBedStateForTesting.key)
        }
        XCTAssertEqual(Array(log(engine).suffix(3)), [Self.biome, Self.low, Self.biome])
        XCTAssertEqual(beds, Array(repeating: "ambientBed-surface", count: 3))
    }

    func testCompletedLoadStartsWithoutLowHealth() async throws {
        let (model, engine) = makeModel()
        startRun(model)
        model.saveRun(slot: 1)
        await settle(model, as: .saveCompleted)

        model.acceptRunFrameForTesting(input(30))
        XCTAssertEqual(log(engine).last, Self.low)
        model.pause()
        try model.loadRun(slot: 1)
        await settle(model, as: .loadCompleted)
        XCTAssertEqual(model.appScreen, .playing)
        XCTAssertEqual(log(engine).last, Self.low, "no frame of the loaded run yet")

        model.acceptRunFrameForTesting(input(40))
        XCTAssertEqual(log(engine).last, Self.biome)
    }

    func testFailedLoadKeepsLowHealth() async throws {
        let (model, engine) = makeModel()
        startRun(model)
        try writeDamagedCaveSave(slot: 1)

        model.acceptRunFrameForTesting(input(30))
        XCTAssertEqual(log(engine).last, Self.low)
        model.pause()
        try model.loadRun(slot: 1)
        await settle(model, as: .loadFailed)
        model.resume()
        XCTAssertEqual(model.appScreen, .playing)

        model.acceptRunFrameForTesting(input(40))
        XCTAssertEqual(log(engine).last, Self.low)
    }

    func testRestartWithSameSeedStartsWithoutLowHealth() {
        let (model, engine) = makeModel()
        startRun(model)
        model.acceptRunFrameForTesting(input(30))
        XCTAssertEqual(log(engine).last, Self.low)

        model.restart()
        model.acceptRunFrameForTesting(input(40))
        XCTAssertEqual(Array(log(engine).suffix(3)), [Self.low, Self.loading, Self.biome])
    }
}
