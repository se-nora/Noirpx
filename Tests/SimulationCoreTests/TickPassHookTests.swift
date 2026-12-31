/// Tests for `Simulation.tickPassHook` (which boundaries a tick reports, in
/// what order and on which thread) and for `SimBenchmark --tick-passes`, which
/// turns them into rows. Times come from fake clocks; nothing here depends on
/// how fast the machine is.
import Foundation
import WorldTestSupport
import XCTest
@testable import SimBenchmark
@testable import SimulationCore

final class TickPassHookTests: XCTestCase {
    /// The passes after the material pass, in order.
    private static let passesAfterMaterial: [TickPass] = [
        .flowAndContacts, .thermalExchange, .explosions, .projectiles, .debris, .rigidBodies, .flashRetention,
        .chunkSleep,
    ]

    /// What one `Simulation.advance` reports when `phases` phases have units.
    private static func simulationPasses(phases: Int) -> [TickPass] {
        let phasePasses = (0..<phases).flatMap { _ in [TickPass.materialSetup, .materialWorkers, .materialMerge] }
        return [.prelude] + phasePasses + [.materialSetup, .tableCommit] + passesAfterMaterial
    }

    /// A sand block over several chunks, placed on tick 1 and still falling.
    private func denseSimulation() throws -> Simulation {
        var simulation = Simulation(seed: 1005, schedule: try .phased(workers: 4))
        for y in -64..<64 {
            for x in -64..<64 {
                try simulation.enqueue(SimulationCommand(tick: 1, position: CellPosition(x: x, y: y), material: .sand))
            }
        }
        try simulation.advance()
        return simulation
    }

    // MARK: - Boundaries

    func testHookIsAbsentByDefault() throws {
        XCTAssertNil(Simulation(seed: 1).tickPassHook)

        var run = try CaveRun(seed: DailyWorld.seed, width: 128, height: 64)
        XCTAssertNil(run.simulation.tickPassHook)
        var calls = 0
        run.setTickPassHook { _ in calls += 1 }
        try run.advance(horizontal: 0, jump: false)
        XCTAssertGreaterThan(calls, 0)

        calls = 0
        run.setTickPassHook(nil)
        try run.advance(horizontal: 0, jump: false)
        XCTAssertEqual(calls, 0)
    }

    func testDenseTickReportsPassesInOrder() throws {
        var simulation = try denseSimulation()
        var passes: [TickPass] = []
        simulation.tickPassHook = { passes.append($0) }
        try simulation.advance()

        XCTAssertTrue(simulation.phasedDiagnostics.unitsPerPhase.allSatisfy { $0 > 0 },
                      "\(simulation.phasedDiagnostics.unitsPerPhase)")
        XCTAssertEqual(passes, Self.simulationPasses(phases: 4))
    }

    func testEmptyWorldTickReportsNoWorkerPass() throws {
        var simulation = Simulation(seed: 1, schedule: try .phased(workers: 4))
        var passes: [TickPass] = []
        simulation.tickPassHook = { passes.append($0) }
        try simulation.advance()

        XCTAssertEqual(passes, Self.simulationPasses(phases: 0))
        XCTAssertFalse(passes.contains(.materialWorkers))
    }

    func testCaveTickWrapsSimulationPasses() throws {
        var run = try CaveRun(seed: DailyWorld.seed, width: 256, height: 128, schedule: .phased(workers: 4))
        var passes: [TickPass] = []
        run.setTickPassHook { passes.append($0) }
        try run.advance(horizontal: 0, jump: false)

        let phases = run.simulation.phasedDiagnostics.unitsPerPhase.count { $0 > 0 }
        XCTAssertGreaterThan(phases, 0)
        XCTAssertEqual(passes, [.runLogic] + Self.simulationPasses(phases: phases)
            + [.runLogic, .snapshotAssembly, .runLogic])
    }

    func testFrozenCaveRunReportsNoPass() throws {
        var over = try CaveRun(seed: DailyWorld.seed, width: 128, height: 64)
        over.damagePlayer(thousandths: 1_000_000, cause: .lava)
        XCTAssertNotEqual(over.outcome, .playing)
        var levelComplete = try CaveRun(seed: DailyWorld.seed, width: 128, height: 64)
        XCTAssertTrue(levelComplete.requestLevelComplete())

        for var run in [over, levelComplete] {
            let recorder = TickPassRecorder(clock: { 0 })
            var calls = 0
            run.setTickPassHook {
                calls += 1
                recorder.record($0)
            }
            recorder.beginTick()
            try run.advance(horizontal: 0, jump: false)

            XCTAssertEqual(calls, 0)
            XCTAssertThrowsError(try recorder.endTick()) { error in
                XCTAssertEqual(error as? TickPassError, .noBoundary)
            }
        }
    }

    func testSanctuaryReturnStillReportsRunLogicLast() throws {
        var run = try CaveRun(seed: DailyWorld.seed, width: 128, height: 64)
        XCTAssertTrue(run.requestLevelComplete())
        var sanctuary = try XCTUnwrap(run.nextLevel(unlockedSpellIds: []))
        guard case .inSanctuary = sanctuary.sanctuaryState else {
            XCTFail("Should be in sanctuary state")
            return
        }
        var passes: [TickPass] = []
        sanctuary.setTickPassHook { passes.append($0) }
        try sanctuary.advance(horizontal: 0, jump: false)

        XCTAssertEqual(passes.suffix(3), [.runLogic, .snapshotAssembly, .runLogic])
    }

    func testHazardDeathReturnStillReportsRunLogicLast() throws {
        var run = try CaveRun(seed: DailyWorld.seed, width: 128, height: 64)
        let body = run.character.position
        run.biomeHazards = [BiomeHazard(id: 100, kind: .fallingIce,
                                        position: CellPosition(x: body.x + 2, y: body.y + FixtureCharacter.height),
                                        size: CellPosition(x: 1, y: 1), fallSpeed: 1, damage: 1_000)]
        var passes: [TickPass] = []
        run.setTickPassHook { passes.append($0) }
        try run.advance(horizontal: 0, jump: false)

        XCTAssertNotEqual(run.outcome, .playing)
        XCTAssertEqual(passes.suffix(2), [.chunkSleep, .runLogic])
        XCTAssertFalse(passes.contains(.snapshotAssembly), "the tick ended before the character's move")
    }

    func testHookRunsOnTickThread() throws {
        var simulation = try denseSimulation()
        var threads: [mach_port_t] = []
        simulation.tickPassHook = { _ in threads.append(pthread_mach_thread_np(pthread_self())) }
        for _ in 0..<10 {
            try simulation.advance()
        }

        XCTAssertEqual(threads.count, 10 * Self.simulationPasses(phases: 4).count)
        XCTAssertEqual(Set(threads), [pthread_mach_thread_np(pthread_self())])
    }

    // MARK: - Rows

    func testRowsAddUpToTickTotal() throws {
        var readings: [UInt64] = [100, 107, 110, 150, 153, 160, 171, 175, 176, 190, 195, 300, 301, 303]
        let recorder = TickPassRecorder(clock: { readings.removeFirst() })

        recorder.beginTick()
        for pass: TickPass in [.prelude, .materialSetup, .materialWorkers, .materialMerge,
                               .materialSetup, .materialWorkers, .materialMerge, .materialSetup, .tableCommit] {
            recorder.record(pass)
        }
        let first = try recorder.endTick()

        var expected = [UInt64](repeating: 0, count: TickPass.allCases.count)
        expected[TickPass.prelude.rawValue] = 7
        expected[TickPass.materialSetup.rawValue] = 3 + 7 + 1
        expected[TickPass.materialWorkers.rawValue] = 40 + 11
        expected[TickPass.materialMerge.rawValue] = 3 + 4
        expected[TickPass.tableCommit.rawValue] = 14 + 5 // the tail after the last boundary
        XCTAssertEqual(first, TickPassSample(perPass: expected, total: 95))
        XCTAssertEqual(first.perPass.reduce(0, +), first.total)
        XCTAssertEqual(first.serial, 95 - 51)

        recorder.beginTick()
        recorder.record(.prelude)
        let second = try recorder.endTick()
        var expectedSecond = [UInt64](repeating: 0, count: TickPass.allCases.count)
        expectedSecond[TickPass.prelude.rawValue] = 3
        XCTAssertEqual(second, TickPassSample(perPass: expectedSecond, total: 3))
        XCTAssertEqual(first.perPass, expected)
        XCTAssertTrue(readings.isEmpty)
    }

    func testCaveSceneRowsAddUpToTickTotal() throws {
        let scene = try IdleCaveScene(schedule: .phased(workers: 4))
        var now: UInt64 = 0
        let run = try runTickPassScene(scene, measuredTicks: 10, hooked: true,
                                       audioPlayback: CountingAudioPlayback(),
                                       clock: { now += 1; return now })

        XCTAssertEqual(run.samples.count, 10)
        XCTAssertEqual(run.tickTotals, run.samples.map(\.total))
        for sample in run.samples {
            XCTAssertEqual(sample.perPass.reduce(0, +), sample.total)
            for pass in TickPass.allCases where pass != .materialWorkers && pass != .materialMerge {
                XCTAssertGreaterThan(sample.perPass[pass.rawValue], 0, "\(pass)")
            }
        }
    }

    func testTickWithoutBoundaryThrows() {
        let recorder = TickPassRecorder(clock: { 0 })
        recorder.beginTick()
        XCTAssertThrowsError(try recorder.endTick()) { error in
            XCTAssertEqual(error as? TickPassError, .noBoundary)
        }
    }

    // MARK: - Unchanged results

    func testHookLeavesDigestUnchanged() throws {
        let schedule = try SimulationSchedule.phased(workers: 4)
        let makeScenes: [() throws -> any TickPassTimedScene] = [
            { try SandAvalancheScene(columnHeight: 64, schedule: schedule) },
            { try IdleCaveScene(schedule: schedule) },
        ]
        for makeScene in makeScenes {
            let plain = try makeScene()
            let hooked = try makeScene()
            var calls = 0
            hooked.setTickPassHook { _ in calls += 1 }
            try plain.prepare()
            try hooked.prepare()
            for tick in 0..<30 {
                for scene in [plain, hooked] {
                    let region = scene.activeChunks(for: try scene.currentViewport())
                    try scene.advanceTick(horizontal: 0, jump: false, activeChunks: region)
                }
                XCTAssertEqual(hooked.finalDigest, plain.finalDigest, "\(plain.name) tick \(tick)")
            }
            XCTAssertGreaterThan(calls, 0)
        }
    }

    func testTickPassRunMatchesRunScene() throws {
        let schedule = try SimulationSchedule.phased(workers: 4)
        let cases: [(ticks: Int, makeScene: () throws -> any TickPassTimedScene)] = [
            (120, { try SandAvalancheScene(columnHeight: 64, schedule: schedule) }),
            (60, { try CaveRun512x256Scene(schedule: schedule) }),
        ]
        for (ticks, makeScene) in cases {
            let timed = try makeScene()
            let timedSink = CountingAudioPlayback()
            _ = try runScene(timed, measuredTicks: ticks, audioPlayback: timedSink)

            for hooked in [false, true] {
                let scene = try makeScene()
                let sink = CountingAudioPlayback()
                var now: UInt64 = 0
                let run = try runTickPassScene(scene, measuredTicks: ticks, hooked: hooked, audioPlayback: sink,
                                               clock: { now += 1; return now })
                let label = "\(scene.name) hooked \(hooked)"
                XCTAssertEqual(run.digest, timed.finalDigest, label)
                XCTAssertEqual(scene.finalDigest, timed.finalDigest, label)
                XCTAssertEqual(scene.character, timed.character, label)
                XCTAssertEqual(run.audioEvents, timedSink.eventCount, label)
                XCTAssertEqual(run.audioEvents, sink.eventCount, label)
                XCTAssertEqual(run.tickTotals.count, ticks, label)
                XCTAssertEqual(run.publication.count, ticks, label)
                XCTAssertEqual(run.samples.count, hooked ? ticks : 0, label)
            }
        }
    }

    // MARK: - Report

    func testTickPassesCoversTheFivePhasedScenesOnFourWorkers() throws {
        let schedule = try SimulationSchedule.phased(workers: tickPassWorkerCount)
        let names = try tickPassBenchmarkScenes.map { try $0(schedule).name }

        XCTAssertEqual(tickPassWorkerCount, 4)
        XCTAssertEqual(names, ["sand_avalanche", "water_oil_pool", "fire_oil_burn",
                               "idle_cave", "cave_run_512x256"])
    }

    func testFlashSourceClassification() {
        let cases: [(flash: Int, projectiles: Int, rigidBodies: Int, expected: TickPassWorkTicks.FlashSource)] = [
            (0, 0, 0, .none),
            (0, 3, 0, .none),
            (0, 0, 3, .none),
            (0, 3, 3, .none),
            (2, 0, 0, .explosions),
            (2, 3, 0, .undistinguished),
            (2, 0, 3, .undistinguished),
            (2, 3, 3, .undistinguished),
        ]
        for testCase in cases {
            XCTAssertEqual(TickPassWorkTicks.flashSource(flashTicks: testCase.flash,
                                                         projectileTicks: testCase.projectiles,
                                                         rigidBodyTicks: testCase.rigidBodies),
                           testCase.expected, "\(testCase)")
        }
    }

    func testFlashTickCountsOnlyNewFlashes() {
        let cells = [CellPosition(x: 1, y: 2)]
        XCTAssertTrue(TickPassWorkTicks.isNewFlash(BlastFlash(cells: cells, tick: 9), at: 9))
        XCTAssertFalse(TickPassWorkTicks.isNewFlash(BlastFlash(cells: cells, tick: 8), at: 9), "retained")
        XCTAssertFalse(TickPassWorkTicks.isNewFlash(BlastFlash(cells: [], tick: 9), at: 9), "expired")
    }

    func testLineFormats() {
        func sample(prelude: UInt64, workers: UInt64, sleep: UInt64) -> TickPassSample {
            var perPass = [UInt64](repeating: 0, count: TickPass.allCases.count)
            perPass[TickPass.prelude.rawValue] = prelude
            perPass[TickPass.materialWorkers.rawValue] = workers
            perPass[TickPass.chunkSleep.rawValue] = sleep
            return TickPassSample(perPass: perPass, total: prelude + workers + sleep)
        }
        let samples = [
            sample(prelude: 1_000, workers: 5_000, sleep: 2_000),
            sample(prelude: 1_500, workers: 6_000, sleep: 2_500),
            sample(prelude: 2_000, workers: 15_000, sleep: 3_000),
        ]
        func report(unhookedDigest: UInt64) -> TickPassReport {
            TickPassReport(
                sceneName: "sand_avalanche",
                unhooked: TickPassRun(tickTotals: [7_000, 8_000, 9_000], samples: [], publication: [1, 1, 1],
                                      digest: unhookedDigest, audioEvents: 7, workTicks: TickPassWorkTicks()),
                hooked: TickPassRun(tickTotals: samples.map(\.total), samples: samples,
                                    publication: [200, 250, 300], digest: 0x0BCDEF0123456789, audioEvents: 7,
                                    workTicks: TickPassWorkTicks(flash: 1, projectiles: 2, debris: 3, rigidBodies: 4)))
        }

        let lines = report(unhookedDigest: 0x0BCDEF0123456789).lines
        let row = "SCENE=sand_avalanche MODE=tick-passes WORKERS=4 PASS="
        XCTAssertEqual(lines, [
            "\(row)prelude KIND=serial P50_US=1.50 P95_US=2.00 SHARE_P50=15.0%",
            "\(row)materialSetup KIND=serial P50_US=0.00 P95_US=0.00 SHARE_P50=0.0%",
            "\(row)materialWorkers KIND=parallel P50_US=6.00 P95_US=15.00 SHARE_P50=60.0%",
            "\(row)materialMerge KIND=serial P50_US=0.00 P95_US=0.00 SHARE_P50=0.0%",
            "\(row)tableCommit KIND=serial P50_US=0.00 P95_US=0.00 SHARE_P50=0.0%",
            "\(row)flowAndContacts KIND=serial P50_US=0.00 P95_US=0.00 SHARE_P50=0.0%",
            "\(row)thermalExchange KIND=mixed P50_US=0.00 P95_US=0.00 SHARE_P50=0.0%",
            "\(row)explosions KIND=serial P50_US=0.00 P95_US=0.00 SHARE_P50=0.0%",
            "\(row)projectiles KIND=serial P50_US=0.00 P95_US=0.00 SHARE_P50=0.0%",
            "\(row)debris KIND=serial P50_US=0.00 P95_US=0.00 SHARE_P50=0.0%",
            "\(row)rigidBodies KIND=serial P50_US=0.00 P95_US=0.00 SHARE_P50=0.0%",
            "\(row)flashRetention KIND=serial P50_US=0.00 P95_US=0.00 SHARE_P50=0.0%",
            "\(row)chunkSleep KIND=serial P50_US=2.50 P95_US=3.00 SHARE_P50=25.0%",
            "\(row)snapshotAssembly KIND=serial P50_US=0.00 P95_US=0.00 SHARE_P50=0.0%",
            "\(row)runLogic KIND=serial P50_US=0.00 P95_US=0.00 SHARE_P50=0.0%",
            "\(row)publication KIND=outside P50_US=0.25 P95_US=0.30 SHARE_P50=2.5%",
            "SCENE=sand_avalanche MODE=tick-passes WORKERS=4 TICKS=3 P50_TICK_US=10.00 P95_TICK_US=20.00 "
                + "P50_SERIAL_US=4.00 P95_SERIAL_US=5.00 SERIAL_SHARE_P50=40.0% UNHOOKED_P50_TICK_US=8.00 "
                + "HOOK_OVERHEAD=1.25 AUDIO_EVENTS=7 DIGEST=0bcdef0123456789 DIGEST_MATCH=yes",
            "SCENE=sand_avalanche MODE=tick-passes WORK_TICKS FLASH=1 PROJECTILES=2 DEBRIS=3 RIGID_BODIES=4 "
                + "FLASH_SOURCE=undistinguished",
        ])
        XCTAssertTrue(report(unhookedDigest: 1).totalLine.hasSuffix(" DIGEST_MATCH=no"))
    }
}
