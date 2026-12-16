import XCTest
import SimulationCore
@testable import Noirpx

/// `MixerTrace.tick` numbers the drain batches (1, 2, ...), not the event ticks.
final class DrainBatchingTests: XCTestCase {

    private func makeEngine() -> AudioEngine {
        let engine = AudioEngine(router: AudioRouter(storage: InMemoryAudioSettingsStorage()), engineStartMode: .skipped)
        engine.drainPendingForTesting() // let the asset preload on the audio queue finish first
        return engine
    }

    /// One contact event per 16x16 cell bucket, so the retrigger cooldown never applies.
    private func playBurst(_ engine: AudioEngine, count: Int, row: Int, tick: UInt64) {
        for i in 0..<count {
            engine.play(.materialContact(material: .solid, secondaryMaterial: .sand, position: CellPosition(x: i * 16, y: row * 16), intensity: 255, tick: tick))
        }
    }

    func testDrainScheduledOncePerTick() {
        let engine = makeEngine()
        let traces = TraceCounter()
        let audioQueueBusy = DispatchSemaphore(value: 0)
        let release = DispatchSemaphore(value: 0)
        engine.mixerSink = { trace in
            traces.record(trace.tick)
            // Stall the audio queue inside the first batch so the burst piles up behind it.
            if trace.tick == 1 {
                audioQueueBusy.signal()
                release.wait()
            }
        }

        playBurst(engine, count: 1, row: 1, tick: 0)
        XCTAssertEqual(audioQueueBusy.wait(timeout: .now() + hostTestHangLimit), .success)
        playBurst(engine, count: 100, row: 0, tick: 1)
        release.signal()
        engine.audioQueue.sync {} // waits for the drain play() scheduled, without draining itself

        XCTAssertEqual(traces.byBatch, [1: 1, 2: 100], "All 100 events should be in the single batch")
    }

    func testMultipleTicksDrainSeparately() {
        let engine = makeEngine()
        let traces = TraceCounter()
        engine.mixerSink = { traces.record($0.tick) }

        for (row, count) in [50, 30, 20].enumerated() {
            // Hold the audio queue so the whole burst is pending when its drain runs.
            let release = DispatchSemaphore(value: 0)
            engine.audioQueue.async { release.wait() }
            playBurst(engine, count: count, row: row, tick: UInt64(row + 1))
            release.signal()
            engine.audioQueue.sync {} // waits for the drain play() scheduled, without draining itself
        }

        XCTAssertEqual(traces.byBatch, [1: 50, 2: 30, 3: 20], "Events from different ticks should drain in separate batches")
    }

    func testEmptyQueueNoDrain() {
        let engine = makeEngine()
        let traces = TraceCounter()
        engine.mixerSink = { traces.record($0.tick) }

        engine.drainPendingForTesting()

        XCTAssertEqual(traces.byBatch, [:], "drainPending should not emit when queue is empty")
    }
}

/// Traces per drain batch. The sink runs on the audio queue, so access is locked.
final class TraceCounter: @unchecked Sendable {
    private let lock = NSLock()
    private var counts: [UInt64: Int] = [:]

    func record(_ batch: UInt64) {
        lock.withLock { counts[batch, default: 0] += 1 }
    }

    var byBatch: [UInt64: Int] {
        lock.withLock { counts }
    }

    var total: Int {
        byBatch.values.reduce(0, +)
    }
}
