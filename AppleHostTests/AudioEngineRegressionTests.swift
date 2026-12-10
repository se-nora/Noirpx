import AVFoundation
import SimulationCore
import XCTest
@testable import Noirpx

final class AudioEngineRegressionTests: XCTestCase {

    /// Takes are decoded on the preload queue. `audioQueue` mixes and must
    /// never wait for a file, neither at preload nor at play time.
    func testNoTakeIsLoadedOnTheAudioQueue() {
        let loader = QueueRecordingLoader()
        let engine = AudioEngine(
            router: AudioRouter(storage: InMemoryAudioSettingsStorage()),
            engineStartMode: .skipped,
            assetLoader: loader,
            preloadSynchronously: false
        )
        engine.waitForPreloadForTesting()
        XCTAssertEqual(deliver(engine, at: CellPosition(x: 0, y: 0), tick: 1), 1)

        XCTAssertFalse(loader.loadedResources.isEmpty, "preload must be observed")
        XCTAssertEqual(loader.resourcesLoadedOnAudioQueue, [])
    }

    func testCooldownSurvivesManyDrainBatches() {
        let engine = makeEngine()
        let origin = CellPosition(x: 0, y: 0)
        XCTAssertEqual(deliver(engine, at: origin, tick: 1), 1)
        for bucket in 1...70 {
            XCTAssertEqual(deliver(engine, at: CellPosition(x: bucket * 16, y: 0), tick: 1), 1)
        }
        XCTAssertEqual(deliver(engine, at: origin, tick: 4), 0, "3 ticks old, still cooling down")
        XCTAssertEqual(deliver(engine, at: origin, tick: 5), 1, "4 ticks old, expired")
    }

    func testCooldownDoesNotSilenceANewRunWhoseTicksRestart() {
        let engine = makeEngine()
        let origin = CellPosition(x: 0, y: 0)
        XCTAssertEqual(deliver(engine, at: origin, tick: 10_000), 1)
        XCTAssertEqual(deliver(engine, at: origin, tick: 5), 1, "earlier tick means a new run")
        XCTAssertEqual(deliver(engine, at: origin, tick: 6), 0, "new run has its own cooldown")
    }

    private func makeEngine(loader: AudioAssetLoading = AudioAssetLoader()) -> AudioEngine {
        AudioEngine(
            router: AudioRouter(storage: InMemoryAudioSettingsStorage()),
            engineStartMode: .skipped,
            assetLoader: loader
        )
    }

    /// Plays one contact event as its own drain batch; returns the sounds delivered.
    private func deliver(_ engine: AudioEngine, at position: CellPosition, tick: UInt64) -> Int {
        let counter = RegressionTraceCounter()
        engine.mixerSink = { _ in counter.increment() }
        engine.play(.materialContact(
            material: .solid, secondaryMaterial: .water,
            position: position, intensity: 255, tick: tick
        ))
        engine.drainPendingForTesting()
        return counter.value
    }
}

private final class RegressionTraceCounter: @unchecked Sendable {
    private let lock = NSLock()
    private var count = 0
    var value: Int { lock.withLock { count } }
    func increment() { lock.withLock { count += 1 } }
}

private final class QueueRecordingLoader: AudioAssetLoading, @unchecked Sendable {
    private let wrapped = AudioAssetLoader()
    private let lock = NSLock()
    private var all: Set<String> = []
    private var onAudioQueue: Set<String> = []
    var loadedResources: Set<String> { lock.withLock { all } }
    var resourcesLoadedOnAudioQueue: Set<String> { lock.withLock { onAudioQueue } }

    func load(named name: String) -> AVAudioPCMBuffer? {
        record(name)
        return wrapped.load(named: name)
    }

    func loadTake(_ take: SoundCatalog.Take, gain: Float) -> AVAudioPCMBuffer? {
        record(take.resource)
        return wrapped.loadTake(take, gain: gain)
    }

    private func record(_ resource: String) {
        let isAudioQueue = String(cString: __dispatch_queue_get_label(nil)) == "noirpx.audio.engine"
        lock.withLock {
            all.insert(resource)
            if isAudioQueue { onAudioQueue.insert(resource) }
        }
    }
}
