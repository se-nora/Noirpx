import GamePresentation
import SandboxScenarios
import XCTest
@testable import SimulationCore
@testable import Noirpx

extension SnapshotPublisher {
    /// The bundle a publisher of its own shows after one timed publish of `run`.
    static func publishedBundle(of run: Run, totalSteps: UInt64, runGeneration: UInt64) -> SnapshotBundle {
        let publisher = SnapshotPublisher(timingClock: { 0 })
        publisher.publish(run, totalSteps: totalSteps, simulatedToWallRatio: 1.0,
                          runGeneration: runGeneration, tickMicroseconds: 0)
        return publisher.readFront()
    }
}

/// `SnapshotPublisher` on its own: what a publish does to the run, the order of
/// its steps, and which publishes are timed.
final class SnapshotPublisherTests: XCTestCase {
    /// A flat world with a grain of sand that falls out of an otherwise empty
    /// chunk. The floor keeps the player above the exit band, where the level
    /// would complete and ticks would do nothing.
    private func fallingSandRun() throws -> CaveRun {
        var cells: [CellPosition: Material] = [CellPosition(x: 100, y: 66): .sand]
        for x in 1...126 {
            for y in 1...20 { cells[CellPosition(x: x, y: y)] = .solid }
        }
        return try CaveRun.authored(seed: 1, width: 128, height: 128, cells: cells,
                                    playerPosition: CellPosition(x: 20, y: 21))
    }

    /// A streamed run, with the camera its every step needs.
    private func streamedRun(_ camera: inout StreamedRunCamera) throws -> StreamedRun {
        try StreamedRun(seed: DailyWorld.seed, start: .spawnPad, workers: 1) { camera.residency(focus: $0) }
    }

    /// A flat 32x32 scenario with one living crawler.
    private func sandboxRunner() throws -> SandboxRunner {
        try SandboxRunner(scenario: SandboxScenario(
            id: "fixture", title: "Fixture", summary: "A small scenario with one creature.",
            durationTicks: 10, durationRationale: "Covers the stepped ticks.",
            worldWidth: 32, worldHeight: 32, seed: 1,
            layout: SandboxLayout(shapes: [SandboxShape(.solid, SandboxRect(x: 1, y: 1, width: 30, height: 5))],
                                  player: CellPosition(x: 10, y: 6),
                                  creatures: [SandboxCreature(kind: .crawler, position: CellPosition(x: 2, y: 6), direction: 1)],
                                  spells: []),
            inputs: [],
            camera: SandboxCamera(center: CellPosition(x: 16, y: 16), longEdgeCells: 32)
        ))
    }

    private func cave(_ run: CaveRun) -> SnapshotPublisher.Run {
        .cave(run, wandController: WandController(), worldBounds: nil)
    }

    private func streamed(_ run: StreamedRun) -> SnapshotPublisher.Run {
        .streamed(run, wandController: WandController(), grantedPerks: [])
    }

    private func drain(_ publisher: SnapshotPublisher) -> WorkerTimingDrain {
        var drain = WorkerTimingDrain()
        publisher.drainTimingSamples(into: &drain)
        return drain
    }

    // MARK: - The run

    func testPublishingATickedCaveRunLeavesItsIncrementalSnapshotAndDigestUnchanged() throws {
        var run = try fallingSandRun()
        for _ in 0..<60 where run.incrementalSnapshot.removed.isEmpty {
            try run.advance(horizontal: 0, jump: false)
        }
        let incremental = run.incrementalSnapshot
        let digest = run.sessionDigest
        XCTAssertFalse(incremental.dirty.isEmpty, "the sand moved in the last tick")
        XCTAssertFalse(incremental.removed.isEmpty, "the sand left its chunk in the last tick")

        let bundle = SnapshotPublisher.publishedBundle(of: cave(run), totalSteps: 1, runGeneration: 1)

        for (name, after) in [("run", run.incrementalSnapshot),
                              ("bundle", try XCTUnwrap(bundle.incrementalSnapshot))] {
            XCTAssertEqual(after.dirty, incremental.dirty, name)
            XCTAssertEqual(after.removed, incremental.removed, name)
            XCTAssertEqual(after.allKeys, incremental.allKeys, name)
        }
        XCTAssertEqual(run.sessionDigest, digest)
    }

    /// A kept copy would make the next tick copy the world's chunk storage.
    func testPublisherDoesNotKeepTheRun() throws {
        let publisher = SnapshotPublisher(timingClock: { 0 })
        func publish(_ run: SnapshotPublisher.Run) {
            publisher.publish(run, totalSteps: 1, simulatedToWallRatio: 1.0, runGeneration: 1, tickMicroseconds: 0)
        }

        var caveRun = try fallingSandRun()
        let caveCopies = caveRun.simulation.storageCopyCount
        publisher.publishBaseline(cave(caveRun), simulatedToWallRatio: 1.0, runGeneration: 1)
        try caveRun.advance(horizontal: 0, jump: false)
        publish(cave(caveRun))
        try caveRun.advance(horizontal: 0, jump: false)
        XCTAssertEqual(caveRun.simulation.storageCopyCount, caveCopies)

        var camera = StreamedRunCamera()
        var streamedRun = try streamedRun(&camera)
        let streamedCopies = streamedRun.world.simulation.storageCopyCount
        publish(streamed(streamedRun))
        try streamedRun.advance(horizontal: 0, jump: false) { camera.residency(focus: $0) }
        XCTAssertEqual(streamedRun.world.simulation.storageCopyCount, streamedCopies)

        var runner = try sandboxRunner()
        let sandboxCopies = runner.run.simulation.storageCopyCount
        publish(.sandbox(runner))
        try runner.step()
        XCTAssertEqual(runner.run.simulation.storageCopyCount, sandboxCopies)

        // Control: the count does rise when something holds the run.
        let held = cave(caveRun)
        try caveRun.advance(horizontal: 0, jump: false)
        withExtendedLifetime(held) {}
        XCTAssertEqual(caveRun.simulation.storageCopyCount, caveCopies + 1)
    }

    // MARK: - Order and timing

    /// For each run kind, the callback finds its own bundle in the front buffer
    /// and the publish's timing sample in the log; the build hook, before them,
    /// still finds the previous bundle and no sample.
    func testCallbackSeesTheBundleInTheBufferAndItsTimingSample() throws {
        var camera = StreamedRunCamera()
        let kinds: [(name: String, run: SnapshotPublisher.Run, tickMicroseconds: UInt64?)] = [
            ("cave", cave(try fallingSandRun()), 21),
            ("streamed", streamed(try streamedRun(&camera)), 22),
            ("sandbox", .sandbox(try sandboxRunner()), 23),
            ("sandbox reset", .sandbox(try sandboxRunner()), nil),
        ]
        let clock = SteppingClock()
        let publisher = SnapshotPublisher(timingClock: { clock.read() })
        var previousSteps: UInt64 = 0

        for (index, kind) in kinds.enumerated() {
            let totalSteps = UInt64(100 + index)
            var events: [String] = []
            publisher.onPublishBuildForTesting = {
                events.append("built")
                XCTAssertEqual(publisher.readFront().totalSteps, previousSteps, kind.name)
                let samples = self.drain(publisher)
                XCTAssertEqual(samples.publishes, [], kind.name)
                XCTAssertEqual(samples.ticks, [], kind.name)
            }
            publisher.onBundlePublished = { bundle in
                events.append("published")
                let front = publisher.readFront()
                for published in [bundle, front] {
                    XCTAssertEqual(published.totalSteps, totalSteps, kind.name)
                    XCTAssertEqual(published.runGeneration, 9, kind.name)
                    XCTAssertEqual(published.residentChunks != nil, kind.name == "streamed", kind.name)
                    XCTAssertEqual(published.sandbox != nil, kind.name.hasPrefix("sandbox"), kind.name)
                }
                let samples = self.drain(publisher)
                XCTAssertEqual(samples.publishes, [clock.step], kind.name)
                XCTAssertEqual(samples.ticks, kind.tickMicroseconds.map { [$0] } ?? [], kind.name)
            }
            publisher.publish(kind.run, totalSteps: totalSteps, simulatedToWallRatio: 1.0,
                              runGeneration: 9, tickMicroseconds: kind.tickMicroseconds)
            XCTAssertEqual(events, ["built", "published"], kind.name)
            previousSteps = totalSteps
        }
        publisher.onPublishBuildForTesting = nil
        publisher.onBundlePublished = nil
    }

    func testBaselineAndEmptyPublishesNotifyWithoutATimingSample() throws {
        var camera = StreamedRunCamera()
        let clock = SteppingClock()
        let publisher = SnapshotPublisher(timingClock: { clock.read() })
        let caveRun = cave(try fallingSandRun())
        let streamedRun = streamed(try streamedRun(&camera))
        let publishes: [(name: String, runGeneration: UInt64, publish: () -> Void)] = [
            ("cave baseline", 4, { publisher.publishBaseline(caveRun, simulatedToWallRatio: 1.0, runGeneration: 4) }),
            ("streamed baseline", 5, { publisher.publishBaseline(streamedRun, simulatedToWallRatio: 1.0, runGeneration: 5) }),
            ("empty", SnapshotBundle.empty.runGeneration, { publisher.publishEmpty() }),
        ]
        publisher.onPublishBuildForTesting = { XCTFail("the build hook belongs to timed publishes") }
        let clockBefore = clock.read()

        for (name, runGeneration, publish) in publishes {
            var notified = 0
            publisher.onBundlePublished = { bundle in
                notified += 1
                for published in [bundle, publisher.readFront()] {
                    XCTAssertEqual(published.runGeneration, runGeneration, name)
                    XCTAssertEqual(published.totalSteps, 0, name)
                    XCTAssertEqual(published.incrementalSnapshot == nil, name == "empty", name)
                }
            }
            publish()
            XCTAssertEqual(notified, 1, name)
            let samples = drain(publisher)
            XCTAssertEqual(samples.publishes, [], name)
            XCTAssertEqual(samples.ticks, [], name)
        }
        XCTAssertEqual(clock.read(), clockBefore + clock.step, "no publish read the clock")
        publisher.onPublishBuildForTesting = nil
        publisher.onBundlePublished = nil
    }

    func testBeginRunGenerationDropsSamplesAndResetsAnimationTracking() throws {
        let clock = SteppingClock()
        let publisher = SnapshotPublisher(timingClock: { clock.read() })
        let runner = try sandboxRunner()
        func publish() {
            publisher.publish(.sandbox(runner), totalSteps: 3, simulatedToWallRatio: 1.0,
                              runGeneration: 1, tickMicroseconds: 5)
        }
        publish()
        XCTAssertEqual(drain(publisher).publishes.count, 1, "a publish leaves a sample")
        publish()
        XCTAssertNotEqual(publisher.creatureAnimationTracking, .runStart)

        publisher.onBundlePublished = { _ in XCTFail("starting a generation publishes nothing") }
        publisher.beginRunGeneration()

        let samples = drain(publisher)
        XCTAssertEqual(samples.publishes, [])
        XCTAssertEqual(samples.ticks, [])
        XCTAssertEqual(publisher.creatureAnimationTracking, .runStart)
        XCTAssertEqual(publisher.readFront().totalSteps, 3, "the front bundle stays")
    }
}
