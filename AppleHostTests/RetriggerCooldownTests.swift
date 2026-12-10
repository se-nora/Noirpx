import XCTest
import SimulationCore
@testable import Noirpx

final class RetriggerCooldownTests: XCTestCase {

    private let traces = TraceCounter()

    private func makeEngine() -> AudioEngine {
        let engine = AudioEngine(router: AudioRouter(storage: InMemoryAudioSettingsStorage()), engineStartMode: .skipped)
        engine.drainPendingForTesting() // let the asset preload on the audio queue finish first
        engine.mixerSink = { [traces] in traces.record($0.tick) }
        return engine
    }

    /// Plays the events as one drain batch and returns how many were not suppressed.
    private func deliver(_ engine: AudioEngine, at positions: [CellPosition], tick: UInt64) -> Int {
        let before = traces.total
        engine.setDrainEnabled(false)
        for position in positions {
            engine.play(.materialContact(material: .solid, secondaryMaterial: .water, position: position, intensity: 255, tick: tick))
        }
        engine.setDrainEnabled(true)
        engine.drainPendingForTesting()
        return traces.total - before
    }

    func testRetriggerCooldownSameBucket() {
        let engine = makeEngine()
        let position = CellPosition(x: 10, y: 10)

        let played = (1...5).map { deliver(engine, at: [position], tick: UInt64($0)) }

        XCTAssertEqual(engine.soundKeyForTesting(.materialContact(material: .solid, secondaryMaterial: .water,
                                                                  position: position, intensity: 255, tick: 1)),
                       "impact-water")
        XCTAssertEqual(played, [1, 0, 0, 0, 1], "Ticks 2-4 are suppressed; the cooldown expires at tick 5")
    }

    func testRetriggerCooldownDifferentBucket() {
        let engine = makeEngine()

        let played = deliver(engine, at: [CellPosition(x: 10, y: 10), CellPosition(x: 26, y: 10), CellPosition(x: 10, y: 26)], tick: 1)

        XCTAssertEqual(played, 3, "All three different buckets should play at tick 1")
    }

    func testRetriggerCooldownNegativeCoords() {
        let engine = makeEngine()
        let position = CellPosition(x: -10, y: -10)

        let played = [1, 2, 5].map { deliver(engine, at: [position], tick: $0) }

        XCTAssertEqual(played, [1, 0, 1])
    }

    func testCooldownCleanup() {
        let engine = makeEngine()

        let first = deliver(engine, at: (0..<100).map { CellPosition(x: $0 * 16, y: 0) }, tick: 1)
        let later = deliver(engine, at: [CellPosition(x: 0, y: 0)], tick: 100)

        XCTAssertEqual(first, 100)
        XCTAssertEqual(later, 1)
    }

    func testCooldownCapTriggersClear() {
        let engine = makeEngine()

        // 5000 distinct buckets (over the 4096 cap), in batches that fit the pending queue.
        let positions = (0..<5000).map { CellPosition(x: ($0 % 100) * 16, y: ($0 / 100) * 16) }
        for start in stride(from: 0, to: positions.count, by: 200) {
            XCTAssertEqual(deliver(engine, at: Array(positions[start..<start + 200]), tick: 1), 200)
        }

        // Tick 2 is inside the first bucket's cooldown, so it plays only if the table was cleared.
        XCTAssertEqual(deliver(engine, at: [positions[0]], tick: 2), 1)
    }
}
