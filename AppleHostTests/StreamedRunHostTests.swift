import XCTest
import GamePersistence
import GamePresentation
import SimulationCore
@testable import Noirpx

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

    func testStreamedBundleCarriesMaskBoundsAndNeutralFields() throws {
        var run = try StreamedRun(seed: Self.seed)
        for _ in 0..<3 {
            try run.advance(horizontal: 0, jump: false)
        }
        let wandController = makeWandController(seed: Self.seed)
        let bundle = SnapshotBundle.from(
            streamed: run,
            wandController: wandController,
            tickTimeUs: 11,
            publishTimeUs: 22,
            totalSteps: 3,
            simulatedToWallRatio: 1.0,
            runGeneration: 0
        )

        // Residency mask: the run's resident set, a superset of the published
        // chunks; a chunk beyond the keep radius is in neither.
        let mask = try XCTUnwrap(bundle.residentChunks)
        XCTAssertEqual(mask, run.residentChunks)
        let fullKeys = bundle.snapshot.chunks.fullKeys
        XCTAssertFalse(fullKeys.isEmpty)
        XCTAssertTrue(fullKeys.isSubset(of: mask))
        let focusChunk = ChunkPosition(cell: run.focus)
        let window = StreamedWorld.chunkWindow(around: run.focus, radius: StreamedWorld.visibleRadius)
        XCTAssertTrue(Set(window.positions).isSubset(of: mask))
        let beyond = ChunkPosition(x: focusChunk.x + StreamedWorld.keepRadius + 1, y: focusChunk.y)
        XCTAssertFalse(mask.contains(beyond))
        XCTAssertFalse(fullKeys.contains(beyond))
        let incremental = try XCTUnwrap(bundle.incrementalSnapshot)
        XCTAssertEqual(incremental.allKeys, fullKeys)

        // Run state and bounds of the streamed world (negative y).
        XCTAssertEqual(bundle.snapshot.digest, run.snapshot.digest)
        XCTAssertEqual(bundle.character, run.character)
        XCTAssertEqual(bundle.tick, run.currentTick)
        XCTAssertEqual(bundle.seed, Self.seed)
        XCTAssertEqual(bundle.worldBounds, FixtureViewport.CellRange(x: 0...16_383, y: -32_768...(-1)))
        XCTAssertEqual(bundle.worldSize.width, 16_384)
        XCTAssertEqual(bundle.worldSize.height, 32_768)
        XCTAssertEqual(bundle.worldSpawnY, -1)
        XCTAssertEqual(bundle.worldSpawn, run.spawn)
        XCTAssertNil(bundle.cellsToExit)
        XCTAssertNotNil(bundle.renderFrame)
        XCTAssertEqual(bundle.tickTimeUs, 11)
        XCTAssertEqual(bundle.publishTimeUs, 22)
        XCTAssertEqual(bundle.totalSteps, 3)
        // The spawn pad lies in band 0.
        XCTAssertEqual(bundle.biomeName, "Mossy Surface")

        // Neutral Cave Run-only fields.
        XCTAssertEqual(bundle.health, CaveRun.baseMaxHealth)
        XCTAssertEqual(bundle.maxHealth, CaveRun.baseMaxHealth)
        XCTAssertEqual(bundle.level, 1)
        XCTAssertTrue(bundle.creatures.isEmpty)
        XCTAssertTrue(bundle.activePerks.isEmpty)
        XCTAssertEqual(bundle.flask, Flask())
        XCTAssertEqual(bundle.runGold, 0)
        XCTAssertEqual(bundle.runKills, 0)
        XCTAssertEqual(bundle.sanctuaryState, .notInSanctuary)
        XCTAssertEqual(bundle.outcome, .playing)
        XCTAssertNil(bundle.causeOfDeath)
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
        SnapshotBundle.from(
            streamed: run,
            wandController: makeWandController(seed: run.seed),
            tickTimeUs: 0,
            publishTimeUs: 0,
            totalSteps: run.currentTick,
            simulatedToWallRatio: 1.0,
            runGeneration: 0
        )
    }

    func testStreamedBundlePublishesTheGalleryBandName() throws {
        XCTAssertEqual(bundle(of: try StreamedRun(seed: Self.seed, start: .gallery(band: 0))).biomeName,
                       "Mossy Surface")
        XCTAssertEqual(bundle(of: try StreamedRun(seed: Self.seed, start: .gallery(band: 7))).biomeName,
                       "Crystal Lab")
    }

    /// From a corridor start above boundary 1 the character falls down the
    /// guide corridor (steering to its center, jumping when blocked) until
    /// its center's band changes; the published name follows it.
    func testStreamedBundleNameFollowsTheCharacterAcrossBoundaryOne() throws {
        var run = try StreamedRun(seed: Self.seed, start: .corridor(depth: 4_000))
        let generator = run.world.generator
        XCTAssertEqual(bundle(of: run).biomeName, "Mossy Surface")
        var lastX = run.character.position.x
        var blockedTicks = 0
        while run.biomeName == "Mossy Surface", run.currentTick < 1_200 {
            let position = run.character.position
            let offset = generator.corridorCenterX(atY: position.y - 1) - FixtureCharacter.width / 2 - position.x
            let horizontal = abs(offset) <= 1 ? 0 : offset.signum()
            let jump = run.character.grounded && horizontal != 0 && blockedTicks >= 4
            try run.advance(horizontal: horizontal, jump: jump)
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
        let steady = SnapshotBundle.fromIncremental(
            run,
            wandController: wandController,
            snapshot: snapshot,
            incrementalSnapshot: incremental,
            tickTimeUs: 0,
            publishTimeUs: 0,
            totalSteps: 3,
            simulatedToWallRatio: 1.0,
            worldBounds: nil,
            previousSnapshot: nil
        )
        XCTAssertNil(steady.residentChunks)

        let baseline = SnapshotBundle.from(
            &run,
            wandController: wandController,
            tickTimeUs: 0,
            publishTimeUs: 0,
            totalSteps: 3,
            simulatedToWallRatio: 1.0,
            worldBounds: nil,
            previousSnapshot: nil,
            runGeneration: 0
        )
        XCTAssertNil(baseline.residentChunks)
        XCTAssertNil(SnapshotBundle.empty.residentChunks)
    }

    // MARK: - Worker and entry setting

    /// Generous poll limit: run starts generate worlds in Debug test builds.
    private static let pollTimeout: TimeInterval = 60
    private static let streamedBounds = FixtureViewport.CellRange(x: 0...16_383, y: -32_768...(-1))
    private static let settingKey = "noirpx.settings.debug.streamedRun"

    /// Polls `condition` every 10 ms until it holds or `pollTimeout` elapses.
    private func poll(_ condition: () -> Bool) -> Bool {
        let deadline = Date().addingTimeInterval(Self.pollTimeout)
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
        var payload = InputPayload()
        payload.controls = GameplayInputResult(horizontal: direction, jump: false, heldJump: false)
        worker.writeInput(payload)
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
    /// dismissed or `pollTimeout` elapses.
    @MainActor
    private func pumpUntilLoaded(_ model: GameModel) {
        let deadline = Date().addingTimeInterval(Self.pollTimeout)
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
        let deadline = Date().addingTimeInterval(Self.pollTimeout)
        while model.loadingProgress != nil, Date() < deadline {
            model.simulationWorker.pump(steps: 1)
            model.update(at: ProcessInfo.processInfo.systemUptime)
            RunLoop.main.run(until: Date().addingTimeInterval(0.01))
        }
        XCTAssertNil(model.loadingProgress, "Loading screen never dismissed")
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
        let caveBundle = SnapshotBundle.from(
            &cave,
            wandController: makeWandController(seed: Self.seed),
            tickTimeUs: 0,
            publishTimeUs: 0,
            totalSteps: 0,
            simulatedToWallRatio: 1.0,
            worldBounds: nil,
            previousSnapshot: nil,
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
            cellsToExit: bundle.cellsToExit, tickTimeUs: bundle.tickTimeUs,
            publishTimeUs: bundle.publishTimeUs, totalSteps: bundle.totalSteps,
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
}
