import XCTest
import GamePersistence
@testable import GamePresentation
import InputAdapters
@testable import SimulationCore
@testable import Noirpx

// The two controllers below are copies of the SwiftPM `StreamedRunTests`
// controllers: this test target cannot import that test module.

/// Walks toward the guide corridor's center one row below the character and
/// falls down it; jumps when a sideways move has been blocked for four ticks.
private struct DescentController {
    let generator: StreamedWorldGenerator
    private var lastX: Int?
    private var lastHorizontal = 0
    private var blockedTicks = 0

    init(generator: StreamedWorldGenerator) {
        self.generator = generator
    }

    mutating func input(for character: FixtureCharacter) -> (horizontal: Int, jump: Bool) {
        let position = character.position
        blockedTicks = lastHorizontal != 0 && position.x == lastX ? blockedTicks + 1 : 0
        let offset = generator.corridorCenterX(atY: position.y - 1) - FixtureCharacter.width / 2 - position.x
        let horizontal = abs(offset) <= 1 ? 0 : offset.signum()
        lastX = position.x
        lastHorizontal = horizontal
        return (horizontal, character.grounded && horizontal != 0 && blockedTicks >= 4)
    }
}

/// Walks one way along a gallery; jumps after four blocked ticks and holds
/// the jump (levitates) after twelve. Still grounded after eight blocked
/// ticks means the jump hit an overhang at the foot of the wall: it backs
/// off 8, 12, 16 or 4 ticks, then takes a running jump held until it lands.
private struct GalleryController {
    private enum Phase {
        case walk
        case retreat(ticks: Int)
        case leap(jumped: Bool)
    }

    let direction: Int
    private var lastX: Int?
    private var blockedTicks = 0
    private var phase = Phase.walk
    private var retreats = 0

    init(direction: Int) {
        self.direction = direction
    }

    mutating func input(for character: FixtureCharacter) -> (horizontal: Int, jump: Bool, heldJump: Bool) {
        blockedTicks = character.position.x == lastX ? blockedTicks + 1 : 0
        lastX = character.position.x
        switch phase {
        case .retreat(let ticks):
            phase = ticks > 1 ? .retreat(ticks: ticks - 1) : .leap(jumped: false)
            return (-direction, false, false)
        case .leap(let jumped):
            if !jumped {
                phase = .leap(jumped: true)
                return (direction, character.grounded, true)
            }
            if !character.grounded {
                return (direction, false, true)
            }
            phase = .walk
            blockedTicks = 0
        case .walk:
            break
        }
        if character.grounded && blockedTicks >= 8 {
            retreats += 1
            phase = .retreat(ticks: 4 * (1 + retreats % 4))
            blockedTicks = 0
            return (-direction, false, false)
        }
        return (direction, character.grounded && blockedTicks >= 4, blockedTicks >= 12)
    }
}

/// Host side of the streamed run: the `SnapshotBundle` it publishes.
final class StreamedRunHostTests: XCTestCase {

    private static let seed: UInt64 = 7

    private func makeWandController(seed: UInt64) -> WandController {
        let wand = WandFactory.startingWand(seed: seed)
        return WandController(
            wand: wand,
            manaPool: ManaPool(maximum: wand.manaMax, regenerationPerTick: wand.manaRegenPerTick, startingMana: wand.manaMax),
            seed: seed,
            wandIndex: 0
        )
    }

    func testStreamedBundleCarriesMaskBoundsAndCaveOnlyNeutralFields() throws {
        var camera = StreamedRunCamera()
        var run = try StreamedRun(seed: Self.seed) { camera.residency(focus: $0) }
        for _ in 0..<3 {
            try run.advance(horizontal: 0, jump: false) { camera.residency(focus: $0) }
        }
        run.testSetHealth(37)
        let wandController = makeWandController(seed: Self.seed)
        var animationTracking = CreatureAnimationTracking()
        let bundle = SnapshotBundle.from(
            streamed: run,
            wandController: wandController,
            totalSteps: 3,
            simulatedToWallRatio: 1.0,
            animationTracking: &animationTracking,
            runGeneration: 0
        )

        // Residency mask: the run's resident set, a superset of the published
        // chunks. It holds the in-world chunks of the view and its critical
        // border; a chunk on the focus row one past the load gap of the view
        // is never installed by a run that stands still, so it is in neither.
        let mask = try XCTUnwrap(bundle.residentChunks)
        XCTAssertEqual(mask, run.residentChunks)
        let fullKeys = bundle.snapshot.chunks.fullKeys
        XCTAssertFalse(fullKeys.isEmpty)
        XCTAssertTrue(fullKeys.isSubset(of: mask))
        let focusChunk = ChunkPosition(cell: run.focus)
        let visible = StreamedRunCamera.visibleChunks(focus: run.focus)
        let border = ChunkRegion(x: (visible.x.lowerBound - 1)...(visible.x.upperBound + 1),
                                 y: (visible.y.lowerBound - 1)...(visible.y.upperBound + 1))
        XCTAssertTrue(Set(border.positions.filter(StreamedWorld.worldChunks.contains)).isSubset(of: mask))
        let beyond = ChunkPosition(x: visible.x.upperBound + StreamedWorld.priorityLoadGap + 1, y: focusChunk.y)
        XCTAssertFalse(mask.contains(beyond))
        XCTAssertFalse(fullKeys.contains(beyond))
        let incremental = try XCTUnwrap(bundle.incrementalSnapshot)
        XCTAssertEqual(incremental.allKeys, fullKeys)

        // Run state and bounds of the streamed world (negative y).
        XCTAssertEqual(bundle.snapshot.digest, run.snapshot.digest)
        XCTAssertEqual(bundle.character, run.character)
        XCTAssertEqual(bundle.creatures.map(\.id), run.creatures.map(\.id))
        XCTAssertEqual(bundle.tick, run.currentTick)
        XCTAssertEqual(bundle.seed, Self.seed)
        XCTAssertEqual(bundle.worldBounds, FixtureViewport.CellRange(x: 0...16_383, y: -32_768...(-1)))
        XCTAssertEqual(bundle.worldSize.width, 16_384)
        XCTAssertEqual(bundle.worldSize.height, 32_768)
        XCTAssertEqual(bundle.worldSpawnY, -1)
        XCTAssertEqual(bundle.worldSpawn, run.spawn)
        XCTAssertNil(bundle.cellsToExit)
        XCTAssertNotNil(bundle.renderFrame)
        XCTAssertEqual(bundle.totalSteps, 3)
        // The spawn pad lies in band 0.
        XCTAssertEqual(bundle.biomeName, "Mossy Surface")

        // The run's vitals.
        XCTAssertEqual(bundle.health, 37)
        XCTAssertEqual(bundle.maxHealth, 100)
        XCTAssertEqual(bundle.outcome, .playing)
        XCTAssertNil(bundle.causeOfDeath)

        // Neutral Cave Run-only fields.
        XCTAssertEqual(bundle.level, 1)
        XCTAssertTrue(bundle.activePerks.isEmpty)
        XCTAssertEqual(bundle.flask, Flask())
        XCTAssertEqual(bundle.runKills, 0)
        XCTAssertEqual(bundle.sanctuaryState, .notInSanctuary)
        XCTAssertFalse(bundle.isLevelComplete)
        XCTAssertEqual(bundle.runStartTick, 0)
        XCTAssertEqual(bundle.runModifiers, .none)

        // Wand fields come from the controller, as for a Cave Run.
        XCTAssertEqual(bundle.activeWand, wandController.wand)
        XCTAssertNil(bundle.secondaryWand)
        XCTAssertEqual(bundle.mana, Int(wandController.manaPool.current))
        XCTAssertEqual(bundle.maxMana, Int(wandController.manaPool.maximum))
        XCTAssertFalse(bundle.isCasting)
    }

    private func bundle(of run: StreamedRun) -> SnapshotBundle {
        var animationTracking = CreatureAnimationTracking()
        return SnapshotBundle.from(
            streamed: run,
            wandController: makeWandController(seed: run.seed),
            totalSteps: run.currentTick,
            simulatedToWallRatio: 1.0,
            animationTracking: &animationTracking,
            runGeneration: 0
        )
    }

    /// The bundle's frame carries the witch of the run at its tick, also while a dead run's collapses.
    func testStreamedBundleCarriesTheWitch() throws {
        var camera = StreamedRunCamera()
        var run = try StreamedRun(seed: Self.seed) { camera.residency(focus: $0) }
        XCTAssertEqual(bundle(of: run).renderFrame?.witch, RenderWitch(run.witchBody))
        for _ in 0..<5 {
            try run.advance(horizontal: -1, jump: false) { camera.residency(focus: $0) }
        }
        let walked = RenderWitch(run.witchBody)
        XCTAssertNotEqual(walked, RenderWitch(WitchBody(at: run.character.position)), "she has walked")
        XCTAssertEqual(bundle(of: run).renderFrame?.witch, walked)

        run.testDamage(1_000, cause: .explosion)
        XCTAssertEqual(run.vitals.outcome, .died)
        try run.advance(horizontal: 1, jump: false) { camera.residency(focus: $0) }
        let collapsing = RenderWitch(run.witchBody)
        XCTAssertNotEqual(collapsing, walked, "she has started to collapse")
        XCTAssertEqual(bundle(of: run).renderFrame?.witch, collapsing)
    }

    /// `run` rebuilt with a gold total and uncollected pickups.
    private func withGold(_ run: StreamedRun, total: Int, pickups: [PickupEntity] = []) throws -> StreamedRun {
        try StreamedRun(
            restoring: run.start, world: run.world, character: run.character, vitals: run.vitals,
            usedSanctuaries: run.usedSanctuaries,
            gold: StreamedGold(total: total, pickups: pickups, nextPickupId: UInt64(pickups.count) + 1))
    }

    /// The bundle carries the run's gold total and pickups, and the pickups
    /// reach the render frame.
    func testStreamedBundleCarriesGoldAndPickups() throws {
        var camera = StreamedRunCamera()
        let run = try StreamedRun(seed: Self.seed) { camera.residency(focus: $0) }
        let position = CellPosition(x: run.character.position.x + 40, y: run.character.position.y)
        let pickup = PickupEntity(id: 1, drop: .gold(amount: 5), position: position)
        let bundle = bundle(of: try withGold(run, total: 37, pickups: [pickup]))
        XCTAssertEqual(bundle.runGold, 37)
        let frame = try XCTUnwrap(bundle.renderFrame)
        XCTAssertEqual(frame.pickups.map(\.id), [1])
        XCTAssertEqual(frame.pickups.map(\.position), [position])
        XCTAssertEqual(frame.pickups.map(\.kind), [.gold])
    }

    func testStreamedBundlePublishesTheGalleryBandName() throws {
        func galleryRun(band: Int) throws -> StreamedRun {
            var camera = StreamedRunCamera()
            return try StreamedRun(seed: Self.seed, start: .gallery(band: band)) { camera.residency(focus: $0) }
        }
        XCTAssertEqual(bundle(of: try galleryRun(band: 0)).biomeName, "Mossy Surface")
        XCTAssertEqual(bundle(of: try galleryRun(band: 7)).biomeName, "Crystal Lab")
    }

    /// The spawn pad of the SwiftPM `StreamedRunTests.seed` has planned
    /// creatures in its simulated chunks: the bundle and its render frame
    /// carry the run's creatures.
    func testStreamedBundlePublishesTheRunsCreatures() throws {
        var camera = StreamedRunCamera()
        var run = try StreamedRun(seed: 0x5717_EA3D_0000_0011) { camera.residency(focus: $0) }
        for _ in 0..<3 {
            try run.advance(horizontal: 0, jump: false) { camera.residency(focus: $0) }
        }
        XCTAssertFalse(run.creatures.isEmpty, "planned spawns near the spawn pad")
        let bundle = bundle(of: run)
        XCTAssertEqual(bundle.creatures.map(\.id), run.creatures.map(\.id))
        XCTAssertEqual(bundle.creatures.map(\.position), run.creatures.map(\.position))
        let frame = try XCTUnwrap(bundle.renderFrame)
        XCTAssertEqual(frame.creatures.map(\.id), run.creatures.filter(\.alive).map(\.id))
    }

    /// From a corridor start above boundary 1 the character falls down the
    /// guide corridor (steering to its center, jumping when blocked; in the
    /// sanctuary to the exit hole from hall rows and to the undercroft floor's
    /// opening below them) until its center's band changes; the published name
    /// follows it.
    func testStreamedBundleNameFollowsTheCharacterAcrossBoundaryOne() throws {
        var camera = StreamedRunCamera()
        var run = try StreamedRun(seed: Self.seed, start: .corridor(depth: 4_000)) { camera.residency(focus: $0) }
        let generator = run.world.generator
        XCTAssertEqual(bundle(of: run).biomeName, "Mossy Surface")
        var lastX = run.character.position.x
        var blockedTicks = 0
        while run.biomeName == "Mossy Surface", run.currentTick < 1_200 {
            let position = run.character.position
            let depth = -1 - position.y
            var targetX = generator.corridorCenterX(atY: position.y - 1)
            if let room = generator.sanctuaries.first(where: {
                ($0.crossingDepth - 30)...($0.crossingDepth + 33) ~= depth
            }) {
                targetX = depth <= room.crossingDepth + 13 ? room.exitX : room.undercroftExitX
            }
            let offset = targetX - FixtureCharacter.width / 2 - position.x
            let horizontal = abs(offset) <= 1 ? 0 : offset.signum()
            let jump = run.character.grounded && horizontal != 0 && blockedTicks >= 4
            try run.advance(horizontal: horizontal, jump: jump) { camera.residency(focus: $0) }
            blockedTicks = horizontal != 0 && run.character.position.x == lastX ? blockedTicks + 1 : 0
            lastX = run.character.position.x
        }
        XCTAssertEqual(bundle(of: run).biomeName, "Collapsed Mine",
                       "tick \(run.currentTick), depth \(-1 - run.character.cameraCenter.y)")
    }

    func testCaveRunBundleHasNilMask() throws {
        var run = try CaveRun(seed: Self.seed, width: 256, height: 128, level: 1)
        for _ in 0..<3 {
            try run.advance(horizontal: 0, jump: false)
        }
        let wandController = makeWandController(seed: run.seed)
        let snapshot = run.simulation.snapshot
        let incremental = run.incrementalSnapshot
        var animationTracking = CreatureAnimationTracking()
        let steady = SnapshotBundle.fromIncremental(
            run,
            wandController: wandController,
            snapshot: snapshot,
            incrementalSnapshot: incremental,
            totalSteps: 3,
            simulatedToWallRatio: 1.0,
            worldBounds: nil,
            previousSnapshot: nil,
            animationTracking: &animationTracking
        )
        XCTAssertNil(steady.residentChunks)

        let baseline = SnapshotBundle.from(
            &run,
            wandController: wandController,
            totalSteps: 3,
            simulatedToWallRatio: 1.0,
            worldBounds: nil,
            previousSnapshot: nil,
            animationTracking: &animationTracking,
            runGeneration: 0
        )
        XCTAssertNil(baseline.residentChunks)
        XCTAssertNil(SnapshotBundle.empty.residentChunks)
    }

    /// Both cave bundle builders publish the witch of the run, dead or alive.
    func testCaveBundlesCarryTheWitch() throws {
        var run = try CaveRun(seed: Self.seed, width: 256, height: 128, level: 1)
        for _ in 0..<5 {
            try run.advance(horizontal: -1, jump: false)
        }
        let walked = RenderWitch(run.witchBody)
        XCTAssertNotEqual(walked, RenderWitch(WitchBody(at: run.character.position)), "she has walked")
        try assertCaveBundles(of: run, carry: walked)

        run.damagePlayer(thousandths: 1_000_000, cause: .explosion)
        XCTAssertEqual(run.outcome, .died)
        try run.advance(horizontal: 1, jump: false)
        let collapsing = RenderWitch(run.witchBody)
        XCTAssertNotEqual(collapsing, walked, "she has started to collapse")
        try assertCaveBundles(of: run, carry: collapsing)
    }

    private func assertCaveBundles(of run: CaveRun, carry witch: RenderWitch) throws {
        var run = run
        let wandController = makeWandController(seed: run.seed)
        var animationTracking = CreatureAnimationTracking()
        let steady = SnapshotBundle.fromIncremental(
            run,
            wandController: wandController,
            snapshot: run.simulation.snapshot,
            incrementalSnapshot: run.incrementalSnapshot,
            totalSteps: 5,
            simulatedToWallRatio: 1.0,
            worldBounds: nil,
            previousSnapshot: nil,
            animationTracking: &animationTracking
        )
        XCTAssertEqual(try XCTUnwrap(steady.renderFrame).witch, witch)

        let baseline = SnapshotBundle.from(
            &run,
            wandController: wandController,
            totalSteps: 5,
            simulatedToWallRatio: 1.0,
            worldBounds: nil,
            previousSnapshot: nil,
            animationTracking: &animationTracking,
            runGeneration: 0
        )
        XCTAssertEqual(try XCTUnwrap(baseline.renderFrame).witch, witch)
    }

    // MARK: - Worker and entry setting

    private static let streamedBounds = FixtureViewport.CellRange(x: 0...16_383, y: -32_768...(-1))
    private static let settingKey = "noirpx.settings.debug.streamedRun"

    /// Polls `condition` every 10 ms until it holds or `hostTestHangLimit` elapses.
    private func poll(_ condition: () -> Bool) -> Bool {
        let deadline = Date().addingTimeInterval(hostTestHangLimit)
        while Date() < deadline {
            if condition() { return true }
            Thread.sleep(forTimeInterval: 0.01)
        }
        return condition()
    }

    /// Starts `worker` with a run start and waits until it is applied.
    private func startRun(_ worker: SimulationWorker, newSeed seed: UInt64, streamed: Bool = true) -> SnapshotBundle {
        let command: Noirpx.SimulationCommand = streamed
            ? .newStreamedRun(seed: seed, start: .spawnPad)
            : .newRun(seed: seed, modifiers: .none)
        let request = worker.enqueueRunStart(command)
        XCTAssertTrue(poll { worker.runStartsApplied() >= request }, "run start never applied")
        return worker.readFront()
    }

    func testWorkerStartsStreamedRunAndMovesCharacter() throws {
        let worker = SimulationWorker()
        worker.start()
        defer { worker.stop() }
        worker.setSimulationPaused(false)

        _ = startRun(worker, newSeed: Self.seed)
        XCTAssertTrue(poll { worker.readFront().tick > 0 }, "streamed run never ticked")
        let bundle = worker.readFront()
        XCTAssertEqual(bundle.seed, Self.seed)
        let mask = try XCTUnwrap(bundle.residentChunks)
        XCTAssertFalse(mask.isEmpty)
        XCTAssertEqual(bundle.worldBounds, Self.streamedBounds)

        // Walk toward the guide corridor below the spawn room.
        let shaftX = StreamedWorldGenerator(seed: Self.seed).corridorCenterX(atY: -80) - 2
        let startX = bundle.character.position.x
        let direction = shaftX < startX ? -1 : 1
        worker.writeInput(InputSnapshot(horizontal: Int8(clamping: direction)))
        XCTAssertTrue(poll { worker.readFront().character.position.x != startX }, "character never moved")
        let moved = worker.readFront()
        XCTAssertEqual((moved.character.position.x - startX).signum(), direction)
        XCTAssertNotNil(moved.residentChunks)
    }

    func testDefaultWorkerStartsCaveRun() {
        let worker = SimulationWorker()
        worker.start()
        defer { worker.stop() }
        worker.setSimulationPaused(true)

        let bundle = startRun(worker, newSeed: Self.seed, streamed: false)
        XCTAssertEqual(bundle.seed, Self.seed)
        XCTAssertNil(bundle.residentChunks)
        XCTAssertNotNil(bundle.worldBounds)
        XCTAssertNotEqual(bundle.worldBounds, Self.streamedBounds)
    }

    func testStreamedRestartKeepsSessionSeed() {
        let worker = SimulationWorker()
        worker.start()
        defer { worker.stop() }
        worker.setSimulationPaused(true)

        XCTAssertEqual(startRun(worker, newSeed: Self.seed).seed, Self.seed)
        let request = worker.enqueueRunStart(.restart(newSeed: false))
        XCTAssertTrue(poll { worker.runStartsApplied() >= request }, "restart never applied")
        let bundle = worker.readFront()
        XCTAssertEqual(bundle.seed, Self.seed)
        XCTAssertNotNil(bundle.residentChunks)
    }

    func testStreamedRestartWithNewSeedAdvancesSessionSeed() {
        let worker = SimulationWorker()
        worker.start()
        defer { worker.stop() }
        worker.setSimulationPaused(true)

        XCTAssertEqual(startRun(worker, newSeed: Self.seed).seed, Self.seed)
        let request = worker.enqueueRunStart(.restart(newSeed: true))
        XCTAssertTrue(poll { worker.runStartsApplied() >= request }, "restart never applied")
        let bundle = worker.readFront()
        let advanced = Self.seed &+ 0x9e3779b97f4a7c15
        XCTAssertEqual(bundle.seed, advanced)
        XCTAssertNotNil(bundle.residentChunks)

        // The advanced seed is stored back: a plain restart keeps it.
        let again = worker.enqueueRunStart(.restart(newSeed: false))
        XCTAssertTrue(poll { worker.runStartsApplied() >= again }, "restart never applied")
        XCTAssertEqual(worker.readFront().seed, advanced)
    }

    /// Pumps `update(at:)` and the main run loop until the loading screen is
    /// dismissed or `hostTestHangLimit` elapses.
    @MainActor
    private func pumpUntilLoaded(_ model: GameModel) {
        let deadline = Date().addingTimeInterval(hostTestHangLimit)
        while model.loadingProgress != nil, Date() < deadline {
            model.update(at: ProcessInfo.processInfo.systemUptime)
            RunLoop.main.run(until: Date().addingTimeInterval(0.01))
        }
        XCTAssertNil(model.loadingProgress, "Loading screen never dismissed")
    }

    @MainActor
    func testGameModelSettingSelectsStreamedRun() throws {
        let storage = InMemorySettingsStorage()
        storage.set("spawn", forKey: Self.settingKey)
        let model = GameModel(settingsStorage: storage)
        XCTAssertEqual(model.settingsStore.streamedRunStart, .spawnPad)

        model.startTitleRun(seed: Self.seed)
        pumpUntilLoaded(model)
        model.update(at: ProcessInfo.processInfo.systemUptime)

        let bundle = try XCTUnwrap(model.currentBundle)
        XCTAssertEqual(bundle.seed, Self.seed)
        let mask = try XCTUnwrap(bundle.residentChunks)
        XCTAssertFalse(mask.isEmpty)
        XCTAssertEqual(bundle.worldBounds, Self.streamedBounds)
        XCTAssertNil(model.worldMap)
    }

    @MainActor
    func testTitleEntryStartsStreamedRunAndOnlyInGameStartsKeepIt() throws {
        let model = GameModel(settingsStorage: InMemorySettingsStorage())
        func loadedBundle() throws -> SnapshotBundle {
            pumpUntilLoaded(model)
            model.update(at: ProcessInfo.processInfo.systemUptime)
            return try XCTUnwrap(model.currentBundle)
        }

        model.handleActionTag(.titleStreamedRun)
        XCTAssertNotNil(try loadedBundle().residentChunks)
        XCTAssertEqual(model.displayState?.worldKind, .streamed)
        model.newRun()
        XCTAssertNotNil(try loadedBundle().residentChunks)
        model.restart()
        XCTAssertNotNil(try loadedBundle().residentChunks)

        model.returnToTitle()
        model.startTitleRun(seed: Self.seed)
        XCTAssertNil(try loadedBundle().residentChunks)
        XCTAssertEqual(model.displayState?.worldKind, .cave)
        model.restart()
        XCTAssertNil(try loadedBundle().residentChunks)
    }

    @MainActor
    func testGameModelDefaultIsCaveRun() throws {
        let model = GameModel(settingsStorage: InMemorySettingsStorage())
        XCTAssertNil(model.settingsStore.streamedRunStart)

        model.startTitleRun(seed: Self.seed)
        pumpUntilLoaded(model)

        let bundle = try XCTUnwrap(model.currentBundle)
        XCTAssertEqual(bundle.seed, Self.seed)
        XCTAssertNil(bundle.residentChunks)
        XCTAssertNotNil(model.worldMap)
    }

    // MARK: - Streamed map and depth

    /// A model on a never-started worker (every tick and frame is the test's),
    /// with `streamedStart` as the streamed-run setting and a temporary save store.
    @MainActor
    private func makePumpedModel(streamedStart: String?) -> GameModel {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("noirpx_streamed_map_\(UUID().uuidString)")
        SaveStore.setSharedForTesting(SaveStore(directory: directory))
        addTeardownBlock {
            SaveStore.setSharedForTesting(nil)
            try? FileManager.default.removeItem(at: directory)
        }
        let storage = InMemorySettingsStorage()
        if let streamedStart { storage.set(streamedStart, forKey: Self.settingKey) }
        return GameModel(settingsStorage: storage, startsSimulationThread: false)
    }

    /// One worker tick and one frame at a time until the loading screen is dismissed.
    @MainActor
    private func pumpRunStart(_ model: GameModel) {
        let deadline = Date().addingTimeInterval(hostTestHangLimit)
        while model.loadingProgress != nil, Date() < deadline {
            model.simulationWorker.pump(steps: 1)
            model.update(at: ProcessInfo.processInfo.systemUptime)
            RunLoop.main.run(until: Date().addingTimeInterval(0.01))
        }
        XCTAssertNil(model.loadingProgress, "Loading screen never dismissed")
    }

    /// Pumps the worker and frames until the model settles its pending save or
    /// load; returns how it settled.
    @MainActor
    private func pumpUntilSettled(_ model: GameModel) -> GameModel.RunRequestEvent? {
        var settled: GameModel.RunRequestEvent?
        model.onRunRequestSettled = { settled = $0 }
        defer { model.onRunRequestSettled = nil }
        let deadline = Date().addingTimeInterval(hostTestHangLimit)
        while settled == nil, Date() < deadline {
            model.simulationWorker.pump(steps: 0)
            model.update(at: ProcessInfo.processInfo.systemUptime)
            RunLoop.main.run(until: Date().addingTimeInterval(0.01))
        }
        model.update(at: ProcessInfo.processInfo.systemUptime)
        return settled
    }

    /// A 1920 x 1080 drawable: 509 x 286 cells.
    private static func landscapeViewport() throws -> FixtureViewport {
        try XCTUnwrap(FixtureViewport(drawableWidth: 1_920, drawableHeight: 1_080))
    }

    @MainActor
    func testStreamedBundleCreatesMapAndToggleOpensCloses() throws {
        let model = makePumpedModel(streamedStart: "spawn")
        let viewport = try Self.landscapeViewport()
        model.setViewport(viewport)
        model.startTitleRun(seed: Self.seed)
        pumpRunStart(model)

        let bundle = try XCTUnwrap(model.currentBundle)
        XCTAssertNotNil(bundle.residentChunks)
        let map = try XCTUnwrap(model.streamedWorldMap)
        XCTAssertEqual(map.spawn, bundle.worldSpawn)
        XCTAssertEqual(model.streamedMapTracker.generation, bundle.runGeneration)
        XCTAssertNil(model.worldMap)
        // Revealed from the camera view clamped to the world's top edge.
        let view = try XCTUnwrap(StreamedWorldMap.visibleCells(
            center: bundle.character.cameraCenter, columns: viewport.columns, rows: viewport.rows,
            worldBounds: Self.streamedBounds))
        XCTAssertEqual(view.y.upperBound, -1)
        for x in [view.x.lowerBound, view.x.upperBound] {
            for y in [view.y.lowerBound, view.y.upperBound] {
                XCTAssertTrue(map.isExplored(column: StreamedWorldMap.column(forWorldX: x),
                                             row: StreamedWorldMap.row(forWorldY: y)), "(\(x), \(y))")
            }
        }
        XCTAssertFalse(map.isExplored(column: 0, row: StreamedWorldMap.rows - 1))

        let closed = try XCTUnwrap(model.displayState)
        XCTAssertFalse(closed.worldMapOpen)
        XCTAssertEqual(closed.streamedWorldMap, map)

        model.handleActionTag(.toggleWorldMap)
        model.update(at: ProcessInfo.processInfo.systemUptime)
        let open = try XCTUnwrap(model.displayState)
        XCTAssertTrue(open.worldMapOpen)
        XCTAssertEqual(open.streamedWorldMap, model.streamedWorldMap)
        XCTAssertNil(open.worldMap)

        model.handleActionTag(.toggleWorldMap)
        XCTAssertEqual(model.displayState?.worldMapOpen, false)
    }

    @MainActor
    func testMapViewToggleKeepsMapOpenAndResetsPerRun() throws {
        let model = makePumpedModel(streamedStart: "spawn")
        model.setViewport(try Self.landscapeViewport())
        model.startTitleRun(seed: Self.seed)
        pumpRunStart(model)
        XCTAssertEqual(model.worldMapView, .local)

        model.handleActionTag(.toggleWorldMap)
        model.handleActionTag(.toggleWorldMapView)
        XCTAssertTrue(model.showWorldMap, "the view button leaves the map open")
        XCTAssertEqual(model.displayState?.streamedWorldMapView, .world)

        model.handleActionTag(.toggleWorldMap)
        XCTAssertFalse(model.showWorldMap)
        model.handleActionTag(.toggleWorldMap)
        XCTAssertEqual(model.displayState?.streamedWorldMapView, .world, "the run keeps the choice")

        model.restart()
        pumpRunStart(model)
        XCTAssertEqual(model.worldMapView, .local, "Restart")

        model.handleActionTag(.toggleWorldMap)
        model.handleActionTag(.toggleWorldMapView)
        XCTAssertEqual(model.worldMapView, .world)
        model.newRun()
        pumpRunStart(model)
        XCTAssertEqual(model.worldMapView, .local, "New Run")

        model.saveRun(slot: 1)
        XCTAssertEqual(pumpUntilSettled(model), .saveCompleted)
        model.handleActionTag(.toggleWorldMap)
        model.handleActionTag(.toggleWorldMapView)
        model.returnToTitle()
        try model.loadRun(slot: 1)
        XCTAssertEqual(model.worldMapView, .world, "the choice holds until the load completes")
        XCTAssertEqual(pumpUntilSettled(model), .loadCompleted)
        XCTAssertEqual(model.worldMapView, .local, "Load")

        model.handleActionTag(.toggleWorldMap)
        model.handleActionTag(.toggleWorldMapView)
        model.returnToTitle()
        XCTAssertEqual(model.worldMapView, .world)
        model.handleActionTag(.titleSandbox)
        model.handleActionTag(.sandboxScenario(0))
        XCTAssertEqual(model.appScreen, .sandbox)
        XCTAssertEqual(model.worldMapView, .local, "scenario start")
    }

    @MainActor
    func testRestartSameSeedClearsMap() throws {
        let model = makePumpedModel(streamedStart: "spawn")
        let wide = try Self.landscapeViewport()
        model.setViewport(wide)
        model.startTitleRun(seed: Self.seed)
        pumpRunStart(model)
        let first = try XCTUnwrap(model.currentBundle)
        let wideMap = try XCTUnwrap(model.streamedWorldMap)
        let wideView = try XCTUnwrap(StreamedWorldMap.visibleCells(
            center: first.character.cameraCenter, columns: wide.columns, rows: wide.rows,
            worldBounds: Self.streamedBounds))
        let farCorner = (column: StreamedWorldMap.column(forWorldX: wideView.x.lowerBound),
                         row: StreamedWorldMap.row(forWorldY: wideView.y.lowerBound))
        XCTAssertTrue(wideMap.isExplored(column: farCorner.column, row: farCorner.row))

        model.restart()
        XCTAssertNil(model.streamedWorldMap)
        XCTAssertNil(model.displayState?.streamedWorldMap)

        // A 64 x 36 view after the restart cannot reach the wide view's corner.
        model.setViewport(try XCTUnwrap(FixtureViewport(drawableWidth: 640, drawableHeight: 360, longEdgeCells: 64)))
        pumpRunStart(model)
        let second = try XCTUnwrap(model.currentBundle)
        XCTAssertEqual(second.seed, first.seed)
        XCTAssertEqual(second.worldSpawn, first.worldSpawn)
        XCTAssertGreaterThan(second.runGeneration, first.runGeneration)
        XCTAssertEqual(model.streamedMapTracker.generation, second.runGeneration)
        let map = try XCTUnwrap(model.streamedWorldMap)
        XCTAssertEqual(map.spawn, second.worldSpawn)
        XCTAssertFalse(map.isExplored(column: farCorner.column, row: farCorner.row))
        XCTAssertLessThan(map.exploredCount, wideMap.exploredCount)
    }

    @MainActor
    func testStreamedToCaveLeavesNoStaleMap() throws {
        let model = makePumpedModel(streamedStart: nil)
        model.setViewport(try Self.landscapeViewport())
        model.handleActionTag(.titleStreamedRun)
        pumpRunStart(model)
        XCTAssertNotNil(model.currentBundle?.residentChunks)
        XCTAssertNotNil(model.streamedWorldMap)

        // A Cave Run frame alone drops the streamed map.
        var cave = try CaveRun(seed: Self.seed, width: 256, height: 128, level: 1)
        var animationTracking = CreatureAnimationTracking()
        let caveBundle = SnapshotBundle.from(
            &cave,
            wandController: makeWandController(seed: Self.seed),
            totalSteps: 0,
            simulatedToWallRatio: 1.0,
            worldBounds: nil,
            previousSnapshot: nil,
            animationTracking: &animationTracking,
            runGeneration: try XCTUnwrap(model.currentBundle).runGeneration
        )
        model.simulationWorker.publishForTesting(caveBundle)
        model.update(at: ProcessInfo.processInfo.systemUptime)
        XCTAssertNil(model.streamedWorldMap)
        XCTAssertNil(model.displayState?.streamedWorldMap)

        model.returnToTitle()
        model.startTitleRun(seed: Self.seed)
        pumpRunStart(model)
        XCTAssertNil(model.currentBundle?.residentChunks)
        XCTAssertNil(model.streamedWorldMap)
        XCTAssertNil(model.displayState?.streamedWorldMap)
        XCTAssertNotNil(model.worldMap)
    }

    @MainActor
    func testCaveToStreamedLeavesNoStaleMap() throws {
        let model = makePumpedModel(streamedStart: nil)
        model.setViewport(try Self.landscapeViewport())
        model.startTitleRun(seed: Self.seed)
        pumpRunStart(model)
        XCTAssertNil(model.currentBundle?.residentChunks)
        XCTAssertNotNil(model.worldMap)
        XCTAssertNil(model.streamedWorldMap)

        model.returnToTitle()
        model.handleActionTag(.titleStreamedRun)
        pumpRunStart(model)
        let bundle = try XCTUnwrap(model.currentBundle)
        XCTAssertNotNil(bundle.residentChunks)
        XCTAssertNil(model.worldMap)
        XCTAssertNil(model.displayState?.worldMap)
        let map = try XCTUnwrap(model.streamedWorldMap)
        XCTAssertEqual(map.spawn, bundle.worldSpawn)
        XCTAssertEqual(model.streamedMapTracker.generation, bundle.runGeneration)
        XCTAssertEqual(model.displayState?.streamedWorldMap, map)
    }

    /// The published depth is `-1 - y` (cells below the world's top row) on
    /// every frame of a fall down the guide corridor, from two depths.
    @MainActor
    func testDisplayDepthIsMinusOneMinusY() throws {
        for startDepth in [600, 2_400] {
            let model = makePumpedModel(streamedStart: "corridor:\(startDepth)")
            model.startTitleRun(seed: Self.seed)
            pumpRunStart(model)
            var depths: [Int] = []
            for _ in 0..<60 {
                model.simulationWorker.pump(steps: 1)
                model.update(at: ProcessInfo.processInfo.systemUptime)
                let bundle = try XCTUnwrap(model.currentBundle)
                XCTAssertEqual(bundle.worldSpawnY, -1)
                let state = try XCTUnwrap(model.displayState)
                XCTAssertEqual(state.worldKind, .streamed)
                let depth = try XCTUnwrap(state.depth)
                XCTAssertEqual(depth, StreamedWorldMap.depth(forWorldY: bundle.character.position.y))
                XCTAssertEqual(depth, -1 - bundle.character.position.y)
                depths.append(depth)
            }
            XCTAssertGreaterThanOrEqual(try XCTUnwrap(depths.min()), startDepth, "start \(startDepth)")
            XCTAssertGreaterThan(try XCTUnwrap(depths.last), try XCTUnwrap(depths.first),
                                 "start \(startDepth): the character falls")
        }
        XCTAssertEqual(StreamedWorldMap.depth(forWorldY: -1), 0)
        XCTAssertEqual(StreamedWorldMap.depth(forWorldY: -32_768), 32_767)
    }

    /// A streamed frame's sanctuary flag reaches the HUD: a start at room 1's
    /// crossing depth stands in its hall and reads "Sanctuary"; a start above
    /// the room reads the biome name.
    @MainActor
    func testHudReadoutNamesTheSanctuaryOnlyInsideIt() throws {
        let crossing = StreamedWorldGenerator(seed: Self.seed).sanctuaries[0].crossingDepth
        for (startDepth, inSanctuary) in [(crossing, true), (600, false)] {
            let model = makePumpedModel(streamedStart: "corridor:\(startDepth)")
            model.startTitleRun(seed: Self.seed)
            pumpRunStart(model)
            model.updateHUDCanvas(width: 480, height: 270, safeAreaInsets: .zero)
            let bundle = try XCTUnwrap(model.currentBundle)
            XCTAssertEqual(bundle.inStreamedSanctuary, inSanctuary, "start \(startDepth)")
            let state = try XCTUnwrap(model.displayState)
            XCTAssertEqual(state.inStreamedSanctuary, inSanctuary, "start \(startDepth)")

            let canvas = try XCTUnwrap(HUDCanvas(destinationWidth: 1_920, destinationHeight: 1_080))
            var ui = GameUI.standard(canvas: canvas)
            let texts = ui.displayList(state: state).items.compactMap { item -> String? in
                if case .text(_, let runs, _) = item { return runs.map(\.text).joined() }
                return nil
            }
            XCTAssertEqual(texts.contains("Sanctuary"), inSanctuary, "start \(startDepth): \(texts)")
            XCTAssertEqual(texts.contains("Mossy Surface"), !inSanctuary, "start \(startDepth): \(texts)")
        }
    }

    /// `bundle` carrying scenario playback state, as a sandbox frame does.
    private static func withSandbox(_ bundle: SnapshotBundle) -> SnapshotBundle {
        SnapshotBundle(
            snapshot: bundle.snapshot, character: bundle.character, creatures: bundle.creatures,
            flask: bundle.flask, health: bundle.health, maxHealth: bundle.maxHealth,
            levitationEnergy: bundle.levitationEnergy, runGold: bundle.runGold, runKills: bundle.runKills,
            level: bundle.level, biomeName: bundle.biomeName, sanctuaryState: bundle.sanctuaryState,
            activePerks: bundle.activePerks, activeWand: bundle.activeWand,
            nextWandSlotIndex: bundle.nextWandSlotIndex, secondaryWand: bundle.secondaryWand,
            mana: bundle.mana, maxMana: bundle.maxMana, isCasting: bundle.isCasting,
            isLevelComplete: bundle.isLevelComplete, tick: bundle.tick, runStartTick: bundle.runStartTick,
            outcome: bundle.outcome, causeOfDeath: bundle.causeOfDeath, worldBounds: bundle.worldBounds,
            worldSize: bundle.worldSize, worldSpawnY: bundle.worldSpawnY, worldSpawn: bundle.worldSpawn,
            cellsToExit: bundle.cellsToExit, totalSteps: bundle.totalSteps,
            simulatedToWallRatio: bundle.simulatedToWallRatio, seed: bundle.seed,
            runModifiers: bundle.runModifiers, renderFrame: bundle.renderFrame,
            incrementalSnapshot: bundle.incrementalSnapshot, residentChunks: bundle.residentChunks,
            runGeneration: bundle.runGeneration,
            sandbox: SandboxPlaybackState(scenarioId: "streamed-scenario", cameraCenter: bundle.worldSpawn,
                                          cameraLongEdgeCells: 128, completedTicks: 0, durationTicks: 60)
        )
    }

    @MainActor
    func testStreamedSandboxBundleLeavesStreamedMapNil() throws {
        let model = makePumpedModel(streamedStart: "spawn")
        model.setViewport(try Self.landscapeViewport())
        model.startTitleRun(seed: Self.seed)
        model.simulationWorker.pump(steps: 0)
        let streamed = try XCTUnwrap(model.currentBundle)
        XCTAssertNotNil(streamed.residentChunks)

        model.simulationWorker.publishForTesting(Self.withSandbox(streamed))
        model.update(at: ProcessInfo.processInfo.systemUptime)
        XCTAssertNil(model.streamedWorldMap)

        // The same frame without playback state makes the map.
        model.simulationWorker.publishForTesting(streamed)
        model.update(at: ProcessInfo.processInfo.systemUptime)
        XCTAssertEqual(model.streamedWorldMap?.spawn, streamed.worldSpawn)
    }

    // MARK: - Worker camera residency

    /// The SwiftPM `StreamedRunTests` fixture seed, whose guide corridor and
    /// band-0 gallery the controllers above walk.
    private static let residencySeed: UInt64 = 0x5717_EA3D_0000_0011
    /// Cells the drawn camera may lag the focus by on each axis.
    private static let cameraLagCells = 16

    /// A guide-corridor descent from depth 2,048 and a band-0 gallery
    /// traverse to the right.
    private enum ResidencyScript: CaseIterable {
        case descent
        case traverse

        var start: StreamedRun.Start {
            switch self {
            case .descent: return .corridor(depth: 2_048)
            case .traverse: return .gallery(band: 0)
            }
        }

        var ticks: Int {
            switch self {
            case .descent: return 300
            case .traverse: return 400
            }
        }
    }

    /// The input of a `ResidencyScript`: `DescentController` or
    /// `GalleryController(direction: 1)`.
    private struct ScriptDriver {
        private var descent: DescentController?
        private var gallery: GalleryController?

        init(_ script: ResidencyScript, generator: StreamedWorldGenerator) {
            switch script {
            case .descent: descent = DescentController(generator: generator)
            case .traverse: gallery = GalleryController(direction: 1)
            }
        }

        mutating func input(for character: FixtureCharacter) -> (horizontal: Int, jump: Bool, heldJump: Bool) {
            if var controller = descent {
                let input = controller.input(for: character)
                descent = controller
                return (input.horizontal, input.jump, false)
            }
            guard var controller = gallery else { preconditionFailure("a driver has one controller") }
            let input = controller.input(for: character)
            gallery = controller
            return input
        }
    }

    private static func focus(of bundle: SnapshotBundle) -> CellPosition {
        StreamedRun.focus(forCameraCenter: bundle.character.cameraCenter)
    }

    /// The in-world chunks of the 509-cell view centered on `focus` grown by
    /// `cameraLagCells` on each side.
    private func grownView(focus: CellPosition) -> [ChunkPosition] {
        let view = StreamedRunCamera.viewport(focus: focus).visibleCellRange
        let lag = Self.cameraLagCells
        let low = ChunkPosition(cell: CellPosition(x: view.x.lowerBound - lag, y: view.y.lowerBound - lag))
        let high = ChunkPosition(cell: CellPosition(x: view.x.upperBound + lag, y: view.y.upperBound + lag))
        return ChunkRegion(x: low.x...high.x, y: low.y...high.y).positions.filter(StreamedWorld.worldChunks.contains)
    }

    /// Starts a `residencySeed` streamed run at `start` on a never-started
    /// worker and returns its baseline bundle.
    private func startResidencyRun(_ worker: SimulationWorker, start: StreamedRun.Start) -> SnapshotBundle {
        worker.enqueueRunStart(.newStreamedRun(seed: Self.residencySeed, start: start))
        worker.pump(steps: 0)
        return worker.readFront()
    }

    /// Gives `worker`'s streamed run 100,000 hit points, more than any fall
    /// of a scripted descent costs, so the run keeps ticking.
    private func keepAlive(_ worker: SimulationWorker) {
        guard var run = worker.streamedRunForTesting else {
            return XCTFail("no streamed run to keep alive")
        }
        run.testSetHealth(100_000)
        worker.streamedRunForTesting = run
    }

    /// One worker tick with `input`; returns the bundle it published.
    private func step(_ worker: SimulationWorker,
                      _ input: (horizontal: Int, jump: Bool, heldJump: Bool)) -> SnapshotBundle {
        worker.writeInput(InputSnapshot(
            horizontal: Int8(clamping: input.horizontal),
            heldJump: input.heldJump,
            jump: input.jump
        ))
        worker.pump(steps: 1)
        return worker.readFront()
    }

    /// Runs `ticks` descent ticks on `worker`'s current run, asserting each
    /// published tick, and returns the last bundle.
    private func descend(_ worker: SimulationWorker, from bundle: SnapshotBundle, ticks: Int,
                         file: StaticString = #filePath, line: UInt = #line) -> SnapshotBundle {
        var driver = ScriptDriver(.descent, generator: StreamedWorldGenerator(seed: Self.residencySeed))
        var current = bundle
        for _ in 0..<ticks {
            let expectedTick = current.tick + 1
            current = step(worker, driver.input(for: current.character))
            XCTAssertEqual(current.tick, expectedTick, file: file, line: line)
        }
        return current
    }

    /// The worker drives the run with its camera: on both scripts every tick
    /// is published, every chunk of the view grown by the camera lag is
    /// resident, and residency stays within the keep band of a 509-cell view
    /// (19 × 19 chunks at most).
    func testWorkerKeepsGrownViewResidentOnDescentAndTraverse() throws {
        for script in ResidencyScript.allCases {
            let worker = SimulationWorker()
            let baseline = startResidencyRun(worker, start: script.start)
            // Measures streaming, not survival: the descent's falls would kill.
            keepAlive(worker)
            XCTAssertEqual(baseline.seed, Self.residencySeed, "\(script)")
            XCTAssertEqual(baseline.tick, 0, "\(script)")
            var peak = try XCTUnwrap(baseline.residentChunks, "\(script)").count
            var driver = ScriptDriver(script, generator: StreamedWorldGenerator(seed: Self.residencySeed))
            var bundle = baseline
            for tick in 1...script.ticks {
                bundle = step(worker, driver.input(for: bundle.character))
                XCTAssertEqual(bundle.tick, UInt64(tick), "\(script)")
                let resident = try XCTUnwrap(bundle.residentChunks, "\(script) tick \(tick)")
                let missing = grownView(focus: Self.focus(of: bundle)).filter { !resident.contains($0) }
                XCTAssertTrue(missing.isEmpty, "\(script) tick \(tick): \(missing.count) grown-view chunks not "
                              + "resident, e.g. \(missing.prefix(1))")
                XCTAssertLessThanOrEqual(resident.count, 361, "\(script) tick \(tick)")
                peak = max(peak, resident.count)
            }
            let start = baseline.character.position
            let end = bundle.character.position
            switch script {
            case .descent:
                XCTAssertGreaterThanOrEqual(start.y - end.y, 128, "descent moved \(start.y - end.y) cells down")
            case .traverse:
                XCTAssertGreaterThanOrEqual(end.x - start.x, 128, "traverse moved \(end.x - start.x) cells across")
            }
            print("worker \(script): peak resident \(peak), moved from \(start) to \(end)")
        }
    }

    /// The worker steps, publishes and streams its run in place, so it never
    /// copies the chunk storage it already owns.
    func testStreamedStepsMutateTheRunWithoutCopyingItsStorage() throws {
        let worker = SimulationWorker()
        var bundle = startResidencyRun(worker, start: ResidencyScript.descent.start)
        // Measures streaming, not survival: the descent's falls would kill.
        keepAlive(worker)
        var driver = ScriptDriver(.descent, generator: StreamedWorldGenerator(seed: Self.residencySeed))
        // Read the count alone: a run held across a step would share the
        // worker's storage and force the copy this test counts.
        XCTAssertEqual(worker.streamedRunForTesting?.world.simulation.storageCopyCount, 0, "before the first step")
        var sawInstall = false
        var sawRemoval = false
        var ticksAfterBoth = 0
        for tick in 1...600 where ticksAfterBoth < 10 {
            if sawInstall, sawRemoval { ticksAfterBoth += 1 }
            let before = try XCTUnwrap(bundle.residentChunks, "tick \(tick)")
            bundle = step(worker, driver.input(for: bundle.character))
            XCTAssertEqual(bundle.tick, UInt64(tick))
            let after = try XCTUnwrap(bundle.residentChunks, "tick \(tick)")
            let removed = try XCTUnwrap(bundle.incrementalSnapshot, "tick \(tick)").removed
            if !after.isSubset(of: before) { sawInstall = true }
            if !before.subtracting(after).isDisjoint(with: removed) { sawRemoval = true }
            XCTAssertEqual(worker.streamedRunForTesting?.world.simulation.storageCopyCount, 0, "tick \(tick)")
        }
        XCTAssertTrue(sawInstall, "no chunk was installed within 600 ticks")
        XCTAssertTrue(sawRemoval, "no evicted chunk was published as removed within 600 ticks")
        XCTAssertEqual(ticksAfterBoth, 10, "ticks after both events")
    }

    /// Every streamed run start gives the run a fresh camera: a second start
    /// after the first run's view has settled (past `ViewportTracker`'s
    /// 30-update still limit) prioritizes like a camera that has seen only
    /// the new start, and the run then plays out as on a fresh worker.
    func testSecondRunStartGetsFreshTracker() throws {
        let worker = SimulationWorker()
        _ = startResidencyRun(worker, start: .spawnPad)
        var focuses: [CellPosition] = []
        for tick in 1...60 {
            let bundle = step(worker, (0, false, false))
            XCTAssertEqual(bundle.tick, UInt64(tick))
            focuses.append(Self.focus(of: bundle))
        }
        // Precondition: the focus held still on each of the last 31 ticks,
        // so the first run's camera has settled.
        let still = focuses.suffix(32)
        XCTAssertTrue(still.allSatisfy { $0 == still.last }, "focus moved in the last 31 ticks: \(Array(still))")

        let second = startResidencyRun(worker, start: .spawnPad)
        // Measures streaming, not survival: a death would stop the descent.
        keepAlive(worker)
        XCTAssertEqual(second.tick, 0)
        let focus = Self.focus(of: worker.readFront())

        // The worker's camera prioritizes like one that has seen only `focus`.
        var observed = worker.streamedRunCamera
        var expected = StreamedRunCamera()
        _ = expected.residency(focus: focus)
        let expectedPriorities = expected.residency(focus: focus).priorities
        XCTAssertEqual(observed.residency(focus: focus).priorities, expectedPriorities)

        // Sensitivity: a camera that kept the settled view freezes the chunks
        // one past the load gap that a fresh camera still lists as `.low`.
        var settled = StreamedRunCamera()
        for _ in 0..<31 {
            _ = settled.residency(focus: focus)
        }
        let settledPriorities = settled.residency(focus: focus).priorities
        let visible = StreamedRunCamera.visibleChunks(focus: focus)
        let flipped = expectedPriorities.filter { position, priority in
            StreamedWorld.chunkGap(position, to: visible) == StreamedWorld.priorityKeepGap
                && priority == .low && settledPriorities[position] == .frozen
        }
        XCTAssertFalse(flipped.isEmpty, "a settled camera prioritizes the start like a fresh one")
        XCTAssertNotEqual(settledPriorities, expectedPriorities)

        // Outcome: the second run descends exactly as the same run on a fresh worker.
        let fresh = SimulationWorker()
        let freshStart = startResidencyRun(fresh, start: .spawnPad)
        // Measures streaming, not survival: a death would stop the descent.
        keepAlive(fresh)
        XCTAssertEqual(freshStart.snapshot.digest, second.snapshot.digest)
        let reused = descend(worker, from: second, ticks: 150)
        let reference = descend(fresh, from: freshStart, ticks: 150)
        XCTAssertEqual(reused.tick, reference.tick)
        XCTAssertEqual(reused.character, reference.character)
        XCTAssertEqual(reused.snapshot.digest, reference.snapshot.digest)
        XCTAssertEqual(reused.residentChunks, reference.residentChunks)
        let endFocus = Self.focus(of: reused)
        var reusedCamera = worker.streamedRunCamera
        var referenceCamera = fresh.streamedRunCamera
        XCTAssertEqual(reusedCamera.residency(focus: endFocus).priorities,
                       referenceCamera.residency(focus: endFocus).priorities)
        print("second run descent moved from \(second.character.position) to \(reused.character.position)")
    }

    // MARK: - Worker vitals

    /// Paints, for the worker's next tick, lava into the character's 5 × 9 body
    /// and a solid ring around it (77 cells, as `StreamedRunVitalsTests` does):
    /// 45 lava cells cost 45 × 142 thousandths a tick.
    private func paintLavaPocket(_ worker: SimulationWorker, around character: FixtureCharacter) {
        let origin = character.position
        for y in (origin.y - 1)...(origin.y + FixtureCharacter.height) {
            for x in (origin.x - 1)...(origin.x + FixtureCharacter.width) {
                let cell = CellPosition(x: x, y: y)
                let material: Material = character.contains(cell) ? .lava : .solid
                worker.enqueueCommand(.paint(at: cell, material: material), targetTick: 0)
            }
        }
    }

    /// Paints, for the worker's next tick, the shaft of `StreamedRunVitalsTests`
    /// under `spawn`: solid walls at `spawn.x - 3` and `spawn.x + width + 2`,
    /// empty inside, and an 11-cell solid slab `slabDepth` rows down.
    private func paintSlabShaft(_ worker: SimulationWorker, spawn: CellPosition, slabDepth: Int) {
        let slabY = spawn.y - slabDepth
        let left = spawn.x - 3
        let right = spawn.x + FixtureCharacter.width + 2
        for y in slabY..<spawn.y {
            for x in left...right {
                let wall = y == slabY || x == left || x == right
                worker.enqueueCommand(.paint(at: CellPosition(x: x, y: y), material: wall ? .solid : .empty),
                                      targetTick: 0)
            }
        }
    }

    /// Starts a `residencySeed` spawn-pad run on a never-started worker at
    /// 1 hit point, without creatures, with a lava pocket painted around the
    /// character: the first step kills it. Returns the baseline bundle.
    private func startDoomedRun(_ worker: SimulationWorker) throws -> SnapshotBundle {
        let baseline = startResidencyRun(worker, start: .spawnPad)
        var run = try XCTUnwrap(worker.streamedRunForTesting)
        run.testSetHealth(1)
        run.testDisableCreatures()
        worker.streamedRunForTesting = run
        paintLavaPocket(worker, around: run.character)
        return baseline
    }

    /// The worker publishes the run's vitals: a 34-cell fall onto a painted
    /// slab costs 2 hit points, a tick in lava 6.39 more, and the lava then
    /// kills with its cause.
    func testWorkerPublishesFallThenLavaDamage() throws {
        let worker = SimulationWorker()
        _ = startResidencyRun(worker, start: .corridor(depth: 1_000))
        var run = try XCTUnwrap(worker.streamedRunForTesting)
        run.testDisableCreatures()
        worker.streamedRunForTesting = run
        paintSlabShaft(worker, spawn: run.spawn, slabDepth: 37)
        for _ in 0..<120 where !worker.readFront().character.landedThisTick {
            worker.pump(steps: 1)
        }
        let landed = worker.readFront()
        XCTAssertTrue(landed.character.landedThisTick, "lands within 120 ticks")
        XCTAssertEqual(landed.character.lastLandingFallDistance, 34, "slab depth 37 - 3")
        XCTAssertGreaterThan(34, PlayerVitals.safeFallCells)
        XCTAssertEqual(PlayerVitals.fallDamage(fallDistanceCells: 34), 2)
        XCTAssertEqual(landed.health, 100 - PlayerVitals.fallDamage(fallDistanceCells: 34))
        XCTAssertEqual(landed.maxHealth, 100)
        XCTAssertEqual(landed.outcome, .playing)
        XCTAssertNil(landed.causeOfDeath)

        // 98,000 - 45 × 142 = 91,610 thousandths, shown rounded up.
        paintLavaPocket(worker, around: landed.character)
        worker.pump(steps: 1)
        let burnt = worker.readFront()
        XCTAssertEqual(burnt.tick, landed.tick + 1)
        XCTAssertEqual(burnt.health, 92)
        XCTAssertEqual(burnt.outcome, .playing)

        for _ in 0..<20 where worker.readFront().outcome != .died {
            worker.pump(steps: 1)
        }
        let dead = worker.readFront()
        XCTAssertEqual(dead.outcome, .died, "lava kills within 20 ticks")
        XCTAssertEqual(dead.health, 0)
        XCTAssertEqual(dead.causeOfDeath, .lava)
    }

    /// A dead streamed run publishes its died bundle once and then holds it:
    /// later steps neither tick the run nor count steps nor publish.
    func testDeadStreamedRunPublishesDiedOnceAndHolds() throws {
        let worker = SimulationWorker()
        _ = try startDoomedRun(worker)
        var diedPublishes = 0
        let production = worker.onBundlePublished
        worker.onBundlePublished = { bundle in
            if bundle.outcome == .died { diedPublishes += 1 }
            production?(bundle)
        }

        worker.pump(steps: 1)
        let died = worker.readFront()
        XCTAssertEqual(died.outcome, .died)
        XCTAssertEqual(died.causeOfDeath, .lava)
        XCTAssertEqual(died.health, 0)
        XCTAssertNotNil(died.renderFrame)
        let deadTick = try XCTUnwrap(worker.streamedRunForTesting).currentTick

        for _ in 0..<30 {
            worker.pump(steps: 1)
        }
        let held = worker.readFront()
        XCTAssertEqual(diedPublishes, 1)
        XCTAssertEqual(held.tick, died.tick)
        XCTAssertEqual(held.totalSteps, died.totalSteps)
        XCTAssertEqual(held.character.position, died.character.position)
        XCTAssertEqual(worker.streamedRunForTesting?.currentTick, deadTick)
    }

    /// Restart from a dead streamed run publishes the new run's full vitals,
    /// and the new run ticks on the next step.
    func testRestartFromDeadStreamedRunPublishesFreshVitals() throws {
        let worker = SimulationWorker()
        _ = try startDoomedRun(worker)
        worker.pump(steps: 1)
        XCTAssertEqual(worker.readFront().outcome, .died)

        worker.enqueueRunStart(.restart(newSeed: false))
        worker.pump(steps: 0)
        let baseline = worker.readFront()
        let restarted = try XCTUnwrap(worker.streamedRunForTesting)
        XCTAssertEqual(baseline.health, 100)
        XCTAssertEqual(baseline.maxHealth, 100)
        XCTAssertEqual(baseline.outcome, .playing)
        XCTAssertNil(baseline.causeOfDeath)
        XCTAssertEqual(baseline.character.position, restarted.spawn)
        XCTAssertEqual(baseline.totalSteps, 0)
        XCTAssertEqual(baseline.seed, Self.residencySeed)

        worker.pump(steps: 1)
        let first = worker.readFront()
        XCTAssertEqual(first.tick, 1)
        XCTAssertEqual(first.totalSteps, 1)
    }

    /// A streamed death switches the model to the death screen, which shows
    /// the streamed depth (`-1 - y`), the gold total and the cause; the run
    /// then stands still. The debug panel of the run shows its total.
    @MainActor
    func testStreamedDeathShowsDeathScreenWithStreamedDepthAndCause() throws {
        let model = makePumpedModel(streamedStart: "corridor:600")
        model.startTitleRun(seed: Self.seed)
        pumpRunStart(model)
        let worker = model.simulationWorker
        var run = try withGold(try XCTUnwrap(worker.streamedRunForTesting), total: 37)
        run.testDisableCreatures()
        worker.streamedRunForTesting = run
        worker.pump(steps: 1)
        model.update(at: ProcessInfo.processInfo.systemUptime)
        model.toggleDebugPanel()
        let playing = try XCTUnwrap(model.displayState)
        XCTAssertGreaterThanOrEqual(playing.runGold, 37)
        XCTAssertTrue(DebugPanelComponent.lines(state: playing).contains(.plain("Gold \(playing.runGold)")))

        run = try XCTUnwrap(worker.streamedRunForTesting)
        run.testSetHealth(1)
        worker.streamedRunForTesting = run
        paintLavaPocket(worker, around: run.character)

        for _ in 0..<5 where model.appScreen != .died {
            worker.pump(steps: 1)
            model.update(at: ProcessInfo.processInfo.systemUptime)
        }
        XCTAssertEqual(model.appScreen, .died)
        let bundle = try XCTUnwrap(model.currentBundle)
        let state = try XCTUnwrap(model.displayState)
        XCTAssertEqual(state.worldKind, .streamed)
        XCTAssertEqual(state.depth, -1 - bundle.character.position.y)
        XCTAssertEqual(state.causeOfDeath, "lava")
        XCTAssertEqual(state.health, 0)
        XCTAssertEqual(state.level, 1)
        XCTAssertGreaterThanOrEqual(state.runGold, 37)
        XCTAssertEqual(state.runGold, worker.streamedRunForTesting?.runGold)
        XCTAssertEqual(state.kills, 0)
        let canvas = try XCTUnwrap(HUDCanvas(destinationWidth: 1_920, destinationHeight: 1_080))
        var ui = GameUI.standard(canvas: canvas)
        let texts = ui.displayList(state: state).items.compactMap { item -> String? in
            if case .text(_, let runs, _) = item { return runs.map(\.text).joined() }
            return nil
        }
        XCTAssertTrue(texts.contains("Gold \(state.runGold)"), "\(texts)")

        worker.pump(steps: 1)
        model.update(at: ProcessInfo.processInfo.systemUptime)
        XCTAssertEqual(model.currentBundle?.tick, bundle.tick)
    }

    /// Kills the streamed run where it stands in a lava pocket and returns the
    /// published depth of the death (`-1 - y`).
    @MainActor
    private func killStreamedRun(_ model: GameModel, file: StaticString = #filePath, line: UInt = #line) throws -> Int {
        let worker = model.simulationWorker
        var run = try XCTUnwrap(worker.streamedRunForTesting, file: file, line: line)
        run.testSetHealth(1)
        run.testDisableCreatures()
        worker.streamedRunForTesting = run
        for _ in 0..<5 where model.appScreen != .died {
            let character = try XCTUnwrap(worker.streamedRunForTesting, file: file, line: line).character
            paintLavaPocket(worker, around: character)
            worker.pump(steps: 1)
            model.update(at: ProcessInfo.processInfo.systemUptime)
        }
        XCTAssertEqual(model.appScreen, .died, file: file, line: line)
        let bundle = try XCTUnwrap(model.currentBundle, file: file, line: line)
        return -1 - bundle.character.position.y
    }

    /// Restarts the dead streamed run and waits for the new run's first frame.
    @MainActor
    private func restartAfterStreamedDeath(_ model: GameModel, file: StaticString = #filePath, line: UInt = #line) {
        let deadGeneration = model.simulationWorker.readFront().runGeneration
        model.restart()
        pumpRunStart(model)
        let front = model.simulationWorker.readFront()
        XCTAssertGreaterThan(front.runGeneration, deadGeneration, file: file, line: line)
        XCTAssertEqual(front.outcome, .playing, file: file, line: line)
    }

    /// Every streamed death counts for the session best: a deeper second death
    /// raises it, a shallower third one keeps it.
    @MainActor
    func testSessionBestDepthFollowsEveryStreamedDeath() throws {
        let model = makePumpedModel(streamedStart: "corridor:600")
        model.startTitleRun(seed: Self.seed)
        pumpRunStart(model)
        let first = try killStreamedRun(model)
        XCTAssertGreaterThan(first, 0)
        XCTAssertEqual(model.sessionBestDepth, first)

        restartAfterStreamedDeath(model)
        var reached = first
        for _ in 0..<120 where reached < first + 8 {
            model.simulationWorker.pump(steps: 1)
            model.update(at: ProcessInfo.processInfo.systemUptime)
            reached = -1 - model.simulationWorker.readFront().character.position.y
        }
        XCTAssertGreaterThanOrEqual(reached, first + 8, "the second life never fell deeper")
        let second = try killStreamedRun(model)
        XCTAssertGreaterThan(second, first)
        XCTAssertEqual(model.sessionBestDepth, second, "a deeper second death raises the best")

        restartAfterStreamedDeath(model)
        let third = try killStreamedRun(model)
        XCTAssertLessThan(third, second)
        XCTAssertEqual(model.sessionBestDepth, second, "a shallower death keeps the best")
    }
}
