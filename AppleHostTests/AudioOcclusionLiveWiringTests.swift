import XCTest
import GamePersistence
import GamePresentation
import InputAdapters
import SandboxScenarios
@testable import SimulationCore
@testable import Noirpx

/// The world view the worker hands the audio engine for occlusion: a provider
/// over a published snapshot, the engine seam that stores it, and the worker
/// that installs it for one tick at a time.
final class AudioOcclusionLiveWiringTests: XCTestCase {

    private static let seed: UInt64 = DailyWorld.seed
    /// The run that replaces it, on another seed so its world is told apart.
    private static let replacementSeed = DailyWorld.seeds[1]

    /// A provider a test assigns directly, to tell it from one the sink installs.
    private final class DirectProvider: WorldProvider {
        func material(at position: CellPosition) -> SimulationCore.Material? { .empty }
    }

    /// A snapshot of a started cave run with one solid and one cleared cell
    /// painted beside the character.
    private struct PaintedSnapshot {
        let provider: SnapshotWorldProvider
        let solid: CellPosition
        let cleared: CellPosition
        let character: CellPosition
    }

    private func makePaintedSnapshot() -> PaintedSnapshot {
        let worker = SimulationWorker(startingRunCache: hostTestStartingRunCache)
        worker.enqueueRunStart(.newRun(seed: Self.seed, modifiers: .none))
        worker.pump(steps: 0)
        worker.writeViewport(FixtureViewport(drawableWidth: 1600, drawableHeight: 900,
                                             center: worker.readFront().character.cameraCenter))
        let center = worker.readFront().character.cameraCenter
        let solid = CellPosition(x: center.x + 5, y: center.y - 16)
        let cleared = CellPosition(x: center.x + 6, y: center.y - 16)
        worker.enqueueCommand(.paint(at: solid, material: .solid), targetTick: 1)
        worker.enqueueCommand(.paint(at: cleared, material: .empty), targetTick: 1)
        worker.pump(steps: 1)
        let snapshot = worker.readFront().snapshot
        return PaintedSnapshot(provider: SnapshotWorldProvider(snapshot: snapshot),
                               solid: solid, cleared: cleared, character: center)
    }

    private func makeEngine(_ mode: AudioEngine.EngineStartMode) -> AudioEngine {
        AudioEngine(router: AudioRouter(storage: InMemoryAudioSettingsStorage()), engineStartMode: mode)
    }

    func testSnapshotProviderReturnsLiveMaterialInLoadedChunk() {
        let painted = makePaintedSnapshot()
        XCTAssertEqual(painted.provider.material(at: painted.solid), .solid)
        XCTAssertEqual(painted.provider.material(at: painted.cleared), .empty)
    }

    func testSnapshotProviderReadsUnloadedChunkAsOpen() {
        let painted = makePaintedSnapshot()
        let snapshot = painted.provider.snapshot
        let far = CellPosition(x: Simulation.coordinateBounds.upperBound - 1, y: painted.character.y)
        XCTAssertNil(snapshot.chunk(at: SimulationGrid.locate(far).0), "the far cell lies in a chunk the snapshot lacks")
        XCTAssertEqual(painted.provider.material(at: far), .empty)

        let farNegative = CellPosition(x: Simulation.coordinateBounds.lowerBound + 1, y: -5)
        XCTAssertNil(snapshot.chunk(at: SimulationGrid.locate(farNegative).0))
        XCTAssertEqual(painted.provider.material(at: farNegative), .empty,
                       "a negative cell inside the bounds is answered, and open when its chunk is absent")
    }

    func testSnapshotProviderReturnsNilOutsideCoordinateBounds() {
        let provider = makePaintedSnapshot().provider
        let bounds = Simulation.coordinateBounds
        XCTAssertNil(provider.material(at: CellPosition(x: bounds.upperBound + 1, y: 0)))
        XCTAssertNil(provider.material(at: CellPosition(x: bounds.lowerBound - 1, y: 0)))
        XCTAssertNil(provider.material(at: CellPosition(x: 0, y: bounds.upperBound + 1)))
        XCTAssertNil(provider.material(at: CellPosition(x: 0, y: bounds.lowerBound - 1)))
        XCTAssertNotNil(provider.material(at: CellPosition(x: bounds.upperBound, y: bounds.lowerBound)),
                        "the bound itself is inside")
    }

    func testEngineSinkInstallsAndClearsInSkippedMode() {
        let provider = makePaintedSnapshot().provider
        let engine = makeEngine(.skipped)
        XCTAssertNil(engine.worldProvider)

        engine.setTickOcclusionWorld(provider)
        XCTAssertTrue((engine.worldProvider as? SnapshotWorldProvider) === provider)

        engine.setTickOcclusionWorld(nil)
        XCTAssertNil(engine.worldProvider)
    }

    func testEngineSinkNeitherReplacesNorClearsDirectProviderInDeterministicAndDisabledModes() {
        let other = makePaintedSnapshot().provider
        for mode in [AudioEngine.EngineStartMode.deterministic, .disabled] {
            let engine = makeEngine(mode)
            let direct = DirectProvider()
            engine.worldProvider = direct

            engine.setTickOcclusionWorld(other)
            XCTAssertTrue((engine.worldProvider as? DirectProvider) === direct, "\(mode) replaced the direct provider")

            engine.setTickOcclusionWorld(nil)
            XCTAssertTrue((engine.worldProvider as? DirectProvider) === direct, "\(mode) cleared the direct provider")
        }
    }

    // MARK: - Worker installs

    /// Records each world the worker installs, by the seed and tick of its
    /// snapshot, and each clear.
    private final class SpySink: AudioOcclusionWorldSink, @unchecked Sendable {
        enum Event: Equatable {
            case install(seed: UInt64, tick: UInt64)
            case clear
        }

        private let lock = NSLock()
        private var recorded: [Event] = []
        private var installed: SnapshotWorldProvider?

        var events: [Event] { lock.withLock { recorded } }
        var installedWorld: SnapshotWorldProvider? { lock.withLock { installed } }

        func reset() {
            lock.withLock { recorded = [] }
        }

        func setTickOcclusionWorld(_ world: (any WorldProvider)?) {
            lock.withLock {
                guard let world else {
                    installed = nil
                    recorded.append(.clear)
                    return
                }
                guard let provider = world as? SnapshotWorldProvider else {
                    preconditionFailure("the worker installs only snapshot providers")
                }
                installed = provider
                recorded.append(.install(seed: provider.snapshot.seed, tick: provider.snapshot.tick))
            }
        }
    }

    private func makeWorker(sink: (any AudioOcclusionWorldSink)? = nil,
                            playback: AudioPlayback? = nil,
                            startingRunCache: StartingRunCache? = hostTestStartingRunCache) -> SimulationWorker {
        let worker = SimulationWorker(startingRunCache: startingRunCache)
        worker.setAudioPlayback(playback)
        worker.setAudioOcclusionSink(sink)
        return worker
    }

    private func startCaveRun(_ worker: SimulationWorker, seed: UInt64 = AudioOcclusionLiveWiringTests.seed) {
        worker.enqueueRunStart(.newRun(seed: seed, modifiers: .none))
        worker.pump(steps: 0)
    }

    private func sandboxFixture() -> SandboxScenario {
        SandboxScenario(id: "fixture", title: "Fixture", summary: "A small valid scenario.",
                        durationTicks: 10, durationRationale: "Covers the scripted inputs.",
                        worldWidth: 32, worldHeight: 32, seed: 1,
                        layout: SandboxLayout(shapes: [SandboxShape(.solid, SandboxRect(x: 1, y: 1, width: 30, height: 5))],
                                              player: CellPosition(x: 10, y: 6), creatures: [], spells: []),
                        inputs: [],
                        camera: SandboxCamera(center: CellPosition(x: 16, y: 16), longEdgeCells: 32))
    }

    func testEachTickInstallsThePublishedWorldAndClearsAfterwards() {
        let sink = SpySink()
        let worker = makeWorker(sink: sink)
        startCaveRun(worker)
        XCTAssertEqual(sink.events, [.install(seed: Self.seed, tick: worker.readFront().snapshot.tick), .clear],
                       "the run start's baseline is installed after the drain, then cleared")

        for _ in 0..<3 {
            let before = worker.readFront().snapshot.tick
            sink.reset()
            worker.pump(steps: 1)
            XCTAssertEqual(sink.events, [.install(seed: Self.seed, tick: before),
                                         .install(seed: Self.seed, tick: before), .clear],
                           "the pump's drain and the step read the bundle the previous tick published")
            XCTAssertNil(sink.installedWorld)
            XCTAssertGreaterThan(worker.readFront().snapshot.tick, before)
        }
    }

    func testPausedPumpInstallsForItsDrainAndClears() {
        let sink = SpySink()
        let worker = makeWorker(sink: sink)
        startCaveRun(worker)
        worker.pump(steps: 2)
        let tick = worker.readFront().snapshot.tick
        worker.setSimulationPaused(true)

        sink.reset()
        worker.pump(steps: 2)
        XCTAssertEqual(sink.events, [.install(seed: Self.seed, tick: tick), .clear])
        XCTAssertNil(sink.installedWorld)
        XCTAssertEqual(worker.readFront().snapshot.tick, tick)

        sink.reset()
        worker.enqueueRunStart(.newRun(seed: Self.replacementSeed, modifiers: .none))
        worker.pump(steps: 2)
        XCTAssertEqual(sink.events, [.install(seed: Self.seed, tick: tick),
                                     .install(seed: Self.replacementSeed, tick: worker.readFront().snapshot.tick), .clear],
                       "a run start in a paused pump hands over to the new run's world")
        XCTAssertEqual(worker.readFront().snapshot.seed, Self.replacementSeed)
        XCTAssertNil(sink.installedWorld)
    }

    func testDeadRunLeavesNoWorldInstalled() throws {
        let sink = SpySink()
        let worker = makeWorker(sink: sink)
        startCaveRun(worker)
        var run = try XCTUnwrap(worker.caveRunForTesting)
        run.killPlayer(cause: .lava)
        worker.caveRunForTesting = run
        XCTAssertEqual(worker.caveRunForTesting?.outcome, .died)

        sink.reset()
        worker.pump(steps: 2)
        XCTAssertNil(sink.installedWorld)
        XCTAssertEqual(sink.events.last, .clear)
        XCTAssertNotEqual(sink.events.first, .clear, "the pump installed a world for its drain")
        XCTAssertEqual(sink.events.filter { $0 == .clear }.count, 2, "each step's clear")
    }

    func testEmptyFrontBundleInstallsNothingUntilTheRunPublishes() {
        let sink = SpySink()
        let worker = makeWorker(sink: sink)
        startCaveRun(worker)
        // A failed run start publishes `.empty` while the old run stays.
        worker.publishForTesting(.empty)

        sink.reset()
        worker.pump(steps: 1)
        XCTAssertEqual(sink.events, [], "the empty bundle belongs to no run")
        XCTAssertNil(sink.installedWorld)

        let tick = worker.readFront().snapshot.tick
        XCTAssertGreaterThan(tick, 0, "the step published a bundle of the current run")
        worker.pump(steps: 1)
        XCTAssertEqual(sink.events, [.install(seed: Self.seed, tick: tick),
                                     .install(seed: Self.seed, tick: tick), .clear])
    }

    func testReplacementMidPumpInstallsTheNewRunsWorldOnly() {
        let sink = SpySink()
        let worker = makeWorker(sink: sink)
        startCaveRun(worker)
        worker.pump(steps: 3)
        let tick = worker.readFront().snapshot.tick

        sink.reset()
        worker.enqueueRunStart(.newRun(seed: Self.replacementSeed, modifiers: .none))
        worker.pump(steps: 2)
        let baseline = worker.readFront().snapshot.tick - 2
        XCTAssertEqual(worker.readFront().snapshot.seed, Self.replacementSeed)
        XCTAssertEqual(sink.events, [.install(seed: Self.seed, tick: tick),
                                     .install(seed: Self.replacementSeed, tick: baseline),
                                     .install(seed: Self.replacementSeed, tick: baseline), .clear,
                                     .install(seed: Self.replacementSeed, tick: baseline + 1), .clear],
                       "after the replacement no world of the old run is installed")
        XCTAssertNil(sink.installedWorld)
    }

    func testPumpEndingOnAStreamedRunClearsTheWorld() {
        let sink = SpySink()
        let worker = makeWorker(sink: sink)
        startCaveRun(worker)
        let tick = worker.readFront().snapshot.tick

        sink.reset()
        worker.enqueueRunStart(.newStreamedRun(seed: Self.seed, start: .spawnPad))
        worker.pump(steps: 2)
        XCTAssertNotNil(worker.streamedRunForTesting)
        XCTAssertEqual(sink.events, [.install(seed: Self.seed, tick: tick), .clear])
        XCTAssertNil(sink.installedWorld)

        sink.reset()
        worker.pump(steps: 1)
        XCTAssertEqual(sink.events, [], "a streamed run has no world to install")
    }

    func testPumpEndingOnASandboxClearsTheWorld() {
        let sink = SpySink()
        let worker = makeWorker(sink: sink)
        startCaveRun(worker)
        let tick = worker.readFront().snapshot.tick

        sink.reset()
        worker.enqueueRunStart(.startSandbox(sandboxFixture()))
        worker.pump(steps: 2)
        XCTAssertNil(worker.caveRunForTesting)
        XCTAssertEqual(sink.events, [.install(seed: Self.seed, tick: tick), .clear])
        XCTAssertNil(sink.installedWorld)

        sink.reset()
        worker.pump(steps: 1)
        XCTAssertEqual(sink.events, [], "a sandbox has no world to install")
    }

    // MARK: - Explosions through the worker

    /// A worker over a real (`.skipped`) engine as playback and, unless
    /// `installsWorld` is false, as occlusion sink; one medium explosion at
    /// `blastCell`, with `wallCells` cells of `wallMaterial` on the straight row
    /// between it and the listener.
    private struct Blast {
        let worker: SimulationWorker
        /// The queued volume of the explosion.
        let volume: Float
        /// Router volume times spatial gain: the volume with a clear line.
        let unoccluded: Float
    }

    private func blastScenario(wallCells: Int, wallMaterial: Material = .solid,
                               installsWorld: Bool = true,
                               startingRunCache: StartingRunCache? = hostTestStartingRunCache) throws -> Blast {
        let engine = makeEngine(.skipped)
        engine.setDrainEnabled(false)
        engine.router.setMasterVolume(1.0)
        engine.router.setSfxVolume(1.0)
        let worker = makeWorker(sink: installsWorld ? engine : nil, playback: engine,
                                startingRunCache: startingRunCache)
        startCaveRun(worker)
        let front = worker.readFront().character
        worker.writeViewport(FixtureViewport(drawableWidth: 1600, drawableHeight: 900, center: front.cameraCenter))

        let row = front.position.y - 64
        let listener = CellPosition(x: front.position.x - 20, y: row)
        let blastCell = CellPosition(x: front.position.x + 10, y: row)
        worker.enqueueCommand(.paintStroke(from: listener, to: CellPosition(x: front.position.x + 19, y: row),
                                           radius: 32, material: .empty), targetTick: 1)
        worker.pump(steps: 1)
        for index in 0..<wallCells {
            worker.enqueueCommand(.paint(at: CellPosition(x: front.position.x - 8 - index, y: row),
                                         material: wallMaterial), targetTick: 2)
        }
        if wallCells > 0 {
            // A solid floor one cell wider than the wall each side keeps a
            // falling wall material (gold, ice) in place; it is off the ray.
            for x in (front.position.x - 8 - wallCells)...(front.position.x - 7) {
                worker.enqueueCommand(.paint(at: CellPosition(x: x, y: row - 1), material: .solid), targetTick: 2)
            }
        }
        worker.pump(steps: 1)
        let painted = SnapshotWorldProvider(snapshot: worker.readFront().snapshot)
        for index in 0..<wallCells {
            let cell = CellPosition(x: front.position.x - 8 - index, y: row)
            XCTAssertEqual(painted.material(at: cell), wallMaterial, "the \(wallMaterial) wall cell \(index) is still in place")
        }

        engine.listenerPosition = listener
        worker.writeInput(InputSnapshot(brushRadius: 8, explosionBrushSelected: true,
                                        paintPressed: true, paintPressCell: blastCell))
        worker.pump(steps: 3)

        let explosions = engine.pendingItems.filter { $0.soundID == .explosionMedium }
        XCTAssertEqual(explosions.count, 1)
        let explosion = try XCTUnwrap(explosions.first)
        let unoccluded = engine.router.effectiveVolume(for: .explosionMedium)
            * SpatialAudio.mix(eventPos: blastCell, listenerPos: listener).gain
        return Blast(worker: worker, volume: explosion.volume, unoccluded: unoccluded)
    }

    func testExplosionBehindTwoWallCellsIsAttenuatedByHalfPerCell() throws {
        let blast = try blastScenario(wallCells: 2)
        XCTAssertGreaterThan(blast.unoccluded, 0)
        XCTAssertEqual(blast.volume, blast.unoccluded * Float(pow(0.5, 2.0)), accuracy: 1e-6)
    }

    func testExplosionBehindTwoWallCellsOfEachOccludingMaterialIsAttenuated() throws {
        for material in [Material.solid, .sanctuaryWall, .crystal, .gold] {
            let blast = try blastScenario(wallCells: 2, wallMaterial: material)
            XCTAssertGreaterThan(blast.unoccluded, 0, "\(material)")
            XCTAssertEqual(blast.volume, blast.unoccluded * Float(pow(0.5, 2.0)), accuracy: 1e-6,
                           "two \(material) cells attenuate by half per cell")
        }
    }

    /// Ice is a non-occluding material (`SpatialAudio.occludesAudio` is false
    /// for it), held on the ray by the support floor under the wall, like gold.
    func testExplosionBehindTwoIceCellsIsNotAttenuated() throws {
        XCTAssertFalse(SpatialAudio.occludesAudio(.ice))
        let blast = try blastScenario(wallCells: 2, wallMaterial: .ice)
        XCTAssertGreaterThan(blast.unoccluded, 0)
        XCTAssertEqual(blast.volume, blast.unoccluded, accuracy: 1e-6)
    }

    func testExplosionOnAClearLineIsNotAttenuated() throws {
        let blast = try blastScenario(wallCells: 0)
        XCTAssertGreaterThan(blast.unoccluded, 0)
        XCTAssertEqual(blast.volume, blast.unoccluded * Float(pow(0.5, 0.0)), accuracy: 1e-6)
    }

    func testOcclusionSinkDoesNotChangeTheRunState() throws {
        // No starting run cache: the test compares two runs of the same inputs.
        let withSink = try blastScenario(wallCells: 2, startingRunCache: nil)
        let withoutSink = try blastScenario(wallCells: 2, installsWorld: false, startingRunCache: nil)
        XCTAssertEqual(withoutSink.volume, withoutSink.unoccluded, accuracy: 1e-6,
                       "without the sink the engine reads no world")
        XCTAssertLessThan(withSink.volume, withoutSink.volume)

        XCTAssertEqual(try XCTUnwrap(withSink.worker.caveRunForTesting).sessionDigest,
                       try XCTUnwrap(withoutSink.worker.caveRunForTesting).sessionDigest)
        XCTAssertEqual(withSink.worker.readFront().snapshot.digest, withoutSink.worker.readFront().snapshot.digest)
        XCTAssertEqual(withSink.worker.readFront().snapshot.tick, withoutSink.worker.readFront().snapshot.tick)
        XCTAssertGreaterThan(withSink.worker.readFront().snapshot.tick, 0)
    }
}
