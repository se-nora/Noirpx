import GamePersistence
import GamePresentation
import SimulationCore
import XCTest
@testable import Noirpx

/// Publishing a bundle must keep neither the bundle nor the model alive, however
/// far the main actor falls behind. Every test is synchronous, so the main actor
/// gets no turn between two publishes.
@MainActor
final class PublishedBundleRetentionTests: XCTestCase {

    /// A tagged copy is held only by what the publish callback keeps. The double
    /// buffer's two slots hold the two newest originals (untagged, sharing
    /// storage), so bundle storage stays at two whatever the tick count.
    private static let bound = 0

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

    private func makeModel() -> GameModel {
        let engine = AudioEngine(router: AudioRouter(storage: InMemoryAudioSettingsStorage()),
                                 engineStartMode: .skipped)
        return GameModel(settingsStorage: InMemorySettingsStorage(), audioEngine: engine,
                         startsSimulationThread: false)
    }

    private static func bundle(generation: UInt64, tick: UInt64, center: SIMD2<Float>,
                               events: [CameraEvent]) -> SnapshotBundle {
        let base = SnapshotBundle.empty
        let frame = RenderFrame(
            materialDirtyRects: [], creatures: [], particleEmitters: [], lightSources: [],
            camera: CameraData(targetCenter: center, zoom: 2, events: events), tick: tick
        )
        return SnapshotBundle(
            snapshot: base.snapshot, character: base.character, creatures: base.creatures,
            flask: base.flask, health: base.health, maxHealth: base.maxHealth,
            levitationEnergy: base.levitationEnergy, runGold: base.runGold, runKills: base.runKills,
            level: base.level, biomeName: base.biomeName, sanctuaryState: base.sanctuaryState,
            activePerks: base.activePerks, activeWand: base.activeWand,
            nextWandSlotIndex: base.nextWandSlotIndex, secondaryWand: base.secondaryWand,
            mana: base.mana, maxMana: base.maxMana, isCasting: base.isCasting,
            isLevelComplete: base.isLevelComplete, tick: tick, runStartTick: base.runStartTick,
            outcome: base.outcome, causeOfDeath: base.causeOfDeath, worldBounds: base.worldBounds,
            worldSize: base.worldSize, worldSpawnY: base.worldSpawnY, worldSpawn: base.worldSpawn,
            cellsToExit: base.cellsToExit, tickTimeUs: base.tickTimeUs,
            publishTimeUs: base.publishTimeUs, totalSteps: base.totalSteps,
            simulatedToWallRatio: base.simulatedToWallRatio, seed: base.seed,
            runModifiers: base.runModifiers, renderFrame: frame,
            incrementalSnapshot: base.incrementalSnapshot, residentChunks: base.residentChunks,
            runGeneration: generation, sandbox: base.sandbox
        )
    }

    // MARK: - Tests

    func testPumpedBundlesDoNotOutliveThePublishCallback() throws {
        let model = makeModel()
        let probe = PublishProbe()
        try probe.install(on: model.simulationWorker)
        model.startTitleRun(seed: 42)
        model.simulationWorker.pump(steps: 0)
        model.setViewport(try XCTUnwrap(FixtureViewport(drawableWidth: 1343, drawableHeight: 767)))

        let ticks = 300
        var pumped = 0
        var history: [String] = []
        var failedCheckpoints = 0
        while pumped < ticks {
            model.simulationWorker.pump(steps: 1)
            pumped += 1
            guard pumped.isMultiple(of: 25) else { continue }
            let live = probe.live
            history.append("tick \(pumped): \(live) live")
            if live > Self.bound {
                failedCheckpoints += 1
                // Stopping early keeps a failing run from holding hundreds of bundles.
                if failedCheckpoints == 2 { break }
            }
        }

        XCTAssertEqual(failedCheckpoints, 0, "more than \(Self.bound) bundles outlived publishing: \(history)")
        XCTAssertEqual(pumped, ticks)
        XCTAssertGreaterThanOrEqual(probe.published, pumped)
    }

    func testModelIsFreedAfterPublishCallbacksFire() throws {
        weak var weakModel: GameModel?
        try autoreleasepool {
            let model = makeModel()
            let probe = PublishProbe()
            try probe.install(on: model.simulationWorker)
            weakModel = model
            model.startTitleRun(seed: 42)
            model.simulationWorker.pump(steps: 0)
            for _ in 0..<60 {
                model.simulationWorker.pump(steps: 1)
            }
            XCTAssertGreaterThanOrEqual(probe.published, 61)
        }
        XCTAssertNil(weakModel)
    }

    func testPublishedCameraEventsDrainInPublishOrderWithoutAHop() throws {
        let model = makeModel()
        let probe = PublishProbe()
        try probe.install(on: model.simulationWorker)
        let publish = try XCTUnwrap(model.simulationWorker.onBundlePublished)
        let generation: UInt64 = 0xC0FFEE

        func explosion(_ radius: Float, tick: UInt64) -> CameraEvent {
            CameraEvent(kind: .explosion(radius: radius, center: SIMD2<Float>(radius, 0)), tick: tick)
        }
        let first = [explosion(10, tick: 10)]
        let otherRun = [explosion(11, tick: 11)]
        let second = [explosion(13, tick: 13), explosion(14, tick: 13)]
        publish(Self.bundle(generation: generation, tick: 10, center: SIMD2<Float>(1, 2), events: first))
        publish(Self.bundle(generation: generation + 1, tick: 11, center: SIMD2<Float>(3, 4), events: otherRun))
        publish(Self.bundle(generation: generation, tick: 12, center: SIMD2<Float>(5, 6), events: []))
        publish(Self.bundle(generation: generation, tick: 13, center: SIMD2<Float>(7, 8), events: second))
        publish(Self.bundle(generation: generation + 2, tick: 14, center: SIMD2<Float>(9, 10), events: []))

        let drained = model.drainPendingCameraEvents(for: generation)
        XCTAssertEqual(drained.map(\.tick), [10, 13])
        XCTAssertEqual(drained.map(\.events), [first, second])
        XCTAssertEqual(drained.map(\.targetCenter), [SIMD2<Float>(1, 2), SIMD2<Float>(7, 8)])
        XCTAssertEqual(drained.map(\.zoom), [2, 2])
        XCTAssertTrue(model.drainPendingCameraEvents(for: generation).isEmpty)

        let other = model.drainPendingCameraEvents(for: generation + 1)
        XCTAssertEqual(other.map(\.tick), [11])
        XCTAssertEqual(other.map(\.events), [otherRun])
        XCTAssertTrue(model.drainPendingCameraEvents(for: generation + 2).isEmpty)

        XCTAssertEqual(probe.live, 0)
        XCTAssertEqual(probe.published, 5)
    }
}

private final class LifetimeToken: Sendable {}

private struct WeakToken {
    weak var token: LifetimeToken?
}

/// Stands between the worker and the host's publish callback: hands the callback
/// a tagged copy of each bundle and counts the copies still alive. It detects a
/// retained bundle value, not a retained `bundle.snapshot` or `bundle.renderFrame`.
private final class PublishProbe {
    private(set) var published = 0
    private var tokens: [WeakToken] = []

    var live: Int { tokens.filter { $0.token != nil }.count }

    func install(on worker: SimulationWorker) throws {
        let production = try XCTUnwrap(worker.onBundlePublished)
        worker.onBundlePublished = { bundle in
            self.published += 1
            var copy = bundle
            let token = LifetimeToken()
            copy.lifetimeProbeForTesting = token
            self.tokens.append(WeakToken(token: token))
            production(copy)
        }
    }
}
