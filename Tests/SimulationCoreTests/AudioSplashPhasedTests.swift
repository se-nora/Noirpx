import XCTest
@testable import SimulationCore

/// Splash audio across the phased pass's workers and tile seams: the same sequence
/// at every worker count, no splash in mid-air where an upper tile acts before the
/// one below it, and splash buffers that cost nothing without a sink.
final class AudioSplashPhasedTests: XCTestCase {
    private let workerCounts = [1, 2, 4]

    private func p(_ x: Int, _ y: Int) -> CellPosition { .init(x: x, y: y) }

    private final class Recorder: AudioPlayback, @unchecked Sendable {
        private var _events: [AudioEvent] = []
        private let lock = NSLock()
        var events: [AudioEvent] {
            lock.lock()
            defer { lock.unlock() }
            return _events
        }
        func play(_ event: AudioEvent) {
            lock.lock()
            _events.append(event)
            lock.unlock()
        }
    }

    private struct Splash: Equatable, CustomStringConvertible {
        let tick: UInt64
        let faller: Material
        let liquid: Material?
        let position: CellPosition
        let intensity: UInt8

        var description: String {
            "[\(tick): \(faller)+\(liquid.map { "\($0)" } ?? "-") (\(position.x), \(position.y)) \(intensity)]"
        }
    }

    private func splashes(_ recorder: Recorder) -> [Splash] {
        recorder.events.compactMap { event in
            guard case .materialContact(let faller, let liquid, let position, let intensity, let tick) = event else {
                return nil
            }
            return Splash(tick: tick, faller: faller, liquid: liquid, position: position, intensity: intensity)
        }
    }

    private func sink(_ sim: inout Simulation) -> Recorder {
        let recorder = Recorder()
        sim.audioPlayback = recorder
        return recorder
    }

    private func fill(_ sim: inout Simulation, _ material: Material, x: ClosedRange<Int>, y: ClosedRange<Int>) {
        for cellY in y {
            for cellX in x {
                sim.set(material, at: p(cellX, cellY))
            }
        }
    }

    /// A water pool on a solid floor at `floor`, walled two cells above its surface.
    private func pool(_ sim: inout Simulation, x: ClosedRange<Int>, floor: Int, depth: Int) {
        let walls = (x.lowerBound - 1, x.upperBound + 1)
        fill(&sim, .solid, x: walls.0...walls.1, y: floor...floor)
        fill(&sim, .solid, x: walls.0...walls.0, y: (floor + 1)...(floor + depth + 2))
        fill(&sim, .solid, x: walls.1...walls.1, y: (floor + 1)...(floor + depth + 2))
        fill(&sim, .water, x: x, y: (floor + 1)...(floor + depth))
    }

    // MARK: - Worker-count invariance

    /// 24 one-cell pools in each of tile rows 0 and 1, over 12 tiles, with sand and
    /// water dropped into them from 5 to 12 cells up, and a sand block of eight
    /// tiles that falls into a pool as wide.
    private func manyTileScene(workers: Int) throws -> Simulation {
        var sim = Simulation(seed: 11, schedule: try .phased(workers: workers))
        for index in 0..<24 {
            for y in [2, 34] {
                let x = 16 * index + 4
                pool(&sim, x: x...x, floor: y, depth: 1)
                sim.set(index.isMultiple(of: 2) ? .sand : .water, at: p(x, y + 7 + index % 8))
            }
        }
        pool(&sim, x: -190...(-66), floor: -10, depth: 6)
        fill(&sim, .sand, x: -180...(-70), y: 20...44)
        return sim
    }

    private func manyTileSequence(workers: Int) throws -> [Splash] {
        var sim = try manyTileScene(workers: workers)
        let recorder = sink(&sim)
        for _ in 0..<60 {
            try sim.advance(characterPosition: p(150, 30))
        }
        return splashes(recorder)
    }

    func testSplashSequenceIdenticalAcrossWorkerCounts() throws {
        let reference = try manyTileSequence(workers: 1)
        XCTAssertEqual(Set(reference.map(\.faller)), [.sand, .water])
        XCTAssertEqual(Set(reference.filter { $0.position.x > 0 }.map { $0.position.y < 32 }), [true, false],
                       "both tile rows splash")
        XCTAssertTrue(reference.contains { $0.position.x < 0 }, "the sand block splashes")
        XCTAssertEqual(try manyTileSequence(workers: 1), reference, "same seed")
        for workers in workerCounts.dropFirst() {
            XCTAssertEqual(try manyTileSequence(workers: workers), reference, "workers \(workers)")
        }
    }

    // MARK: - Tile seams

    /// Rows at which the upper tile acts before the lower one: a falling body's cell
    /// above the seam meets water that has not moved yet this tick.
    private let upperFirstSeams = [64, 0]

    /// The rows splashes can land on in `poolBelow`: from its surface row up,
    /// the mound a pour piles up included.
    private func surfaceBand(seam: Int) -> ClosedRange<Int> { (seam - 41)...(seam - 28) }

    /// A pool whose surface row is 40 rows below `seam`.
    private func poolBelow(_ seam: Int, workers: Int) throws -> Simulation {
        var sim = Simulation(seed: 3, schedule: try .phased(workers: workers))
        pool(&sim, x: -40...40, floor: seam - 50, depth: 10)
        return sim
    }

    /// Runs `ticks` ticks on the pool below `seam` at every worker count and checks
    /// that the splashes are the same and all lie at its surface.
    private func assertSplashesOnlyAtSurface(seam: Int, ticks: Int, _ label: String,
                                             beforeTick: (inout Simulation, Int) -> Void) throws {
        var reference: [Splash]?
        for workers in workerCounts {
            var sim = try poolBelow(seam, workers: workers)
            let recorder = sink(&sim)
            for tick in 0..<ticks {
                beforeTick(&sim, tick)
                try sim.advance()
            }
            let all = splashes(recorder)
            XCTAssertFalse(all.isEmpty, "\(label) seam \(seam): no landing")
            let midAir = all.filter { !surfaceBand(seam: seam).contains($0.position.y) }
            XCTAssertEqual(midAir, [], "\(label) seam \(seam) workers \(workers)")
            XCTAssertEqual(all, reference ?? all, "\(label) seam \(seam) workers \(workers)")
            reference = all
        }
    }

    func testNoMidAirSplashAtUpperFirstSeams() throws {
        for seam in upperFirstSeams {
            for width in [1, 3, 5] {
                for alternates in [false, true] {
                    let columns = (-width / 2)...(width / 2)
                    try assertSplashesOnlyAtSurface(
                        seam: seam, ticks: 90, "\(alternates ? "sand and water" : "water") stream \(width) wide"
                    ) { sim, tick in
                        guard tick < 60 else { return }
                        let material: Material = alternates && tick.isMultiple(of: 2) ? .sand : .water
                        self.fill(&sim, material, x: columns, y: (seam + 40)...(seam + 40))
                    }
                }
            }
        }
    }

    func testNoMidAirSplashInAWaterBlockAcrossSeams() throws {
        for seam in upperFirstSeams {
            try assertSplashesOnlyAtSurface(seam: seam, ticks: 90, "block") { sim, tick in
                guard tick == 0 else { return }
                self.fill(&sim, .water, x: -1...1, y: (seam + 30)...(seam + 70))
            }
        }
    }

    // MARK: - The cost without a sink

    func testNoSinkNeverReservesSplashBuffersAndDigestsMatch() throws {
        for workers in workerCounts {
            var withSink = try manyTileScene(workers: workers)
            var withoutSink = try manyTileScene(workers: workers)
            let recorder = sink(&withSink)
            for tick in 1...60 {
                try withSink.advance()
                try withoutSink.advance()
                XCTAssertEqual(withSink.snapshot.digest, withoutSink.snapshot.digest, "workers \(workers) tick \(tick)")
            }
            XCTAssertFalse(splashes(recorder).isEmpty)
            XCTAssertEqual(withoutSink.phasedSplashCapacities, Array(repeating: 0, count: 2 * workers))
            XCTAssertEqual(withoutSink.splashCandidates.capacity, 0)
            XCTAssertEqual(withoutSink.inPlaceStops.capacity, 0)
            XCTAssertTrue(withSink.phasedSplashCapacities.contains { $0 > 0 }, "the hook reads the buffers in use")
        }
    }
}
