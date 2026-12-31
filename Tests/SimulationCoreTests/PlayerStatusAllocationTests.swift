import WorldTestSupport
import XCTest
@testable import SimBenchmark
@testable import SimulationCore

/// Ticking the player's statuses adds no heap allocation to a Cave Run tick.
final class PlayerStatusAllocationTests: XCTestCase {

    /// A playable run over a hand-placed floor: no creatures, no hazards.
    private func makeRun() throws -> CaveRun {
        let seed: UInt64 = DailyWorld.seed
        let world = CaveWorldGenerator(seed: seed, width: 128, height: 64).generate()
        var simulation = Simulation(seed: seed)
        for x in -30...30 {
            try simulation.enqueue(.init(tick: 1, position: .init(x: x, y: -2), material: .solid))
        }
        try simulation.advance()
        return CaveRun(
            seed: seed, size: CaveWorldSize(width: 128, height: 64),
            world: world, character: FixtureCharacter(position: .init(x: 0, y: -1)),
            outcome: .playing, simulation: simulation, fallLimit: -1_000
        )
    }

    private func applyDamagingStatuses(to run: inout CaveRun) {
        XCTAssertTrue(run.applyPlayerStatus(
            StatusEffect(status: .burning, remainingTicks: 10_000, source: .spell, potency: 5)))
        XCTAssertTrue(run.applyPlayerStatus(
            StatusEffect(status: .poisoned, remainingTicks: 10_000, source: .contact, potency: 3)))
    }

    private func advance(_ run: inout CaveRun, ticks: Int) throws {
        for _ in 0..<ticks {
            try run.advance(horizontal: 0, jump: false)
        }
    }

    func testStatusTicksAddNoAllocationToAdvance() throws {
        let meter = try AllocationMeter()
        defer { meter.remove() }
        var plain = try makeRun()
        var statused = try makeRun()
        applyDamagingStatuses(to: &statused)
        XCTAssertTrue(statused.applyPlayerStatus(
            StatusEffect(status: .wet, remainingTicks: 10_000, source: .materialWater, potency: 0)))
        try advance(&plain, ticks: 60)
        try advance(&statused, ticks: 60)

        let plainCount = try meter.count { try advance(&plain, ticks: 300) }
        let statusedCount = try meter.count { try advance(&statused, ticks: 300) }

        XCTAssertEqual(statusedCount.callingThread, plainCount.callingThread)
        // A dead run returns early and allocates less, which would pass vacuously.
        XCTAssertEqual(statused.outcome, .playing)
        XCTAssertEqual(statused.playerStatuses.count, 3)
        XCTAssertEqual(statused.healthThousandths, CaveRun.baseMaxHealth * 1000 - 133 * 360)
    }

    func testAdvancePlayerStatusesDoesNotAllocate() throws {
        let meter = try AllocationMeter()
        defer { meter.remove() }
        var run = try makeRun()
        applyDamagingStatuses(to: &run)

        // Counted code uses `while`, never `for`-in (see `CalibrationSink.fill`).
        let count = try meter.count {
            var tick = 0
            while tick < 600 {
                run.advancePlayerStatuses()
                tick += 1
            }
        }

        XCTAssertEqual(count.callingThread, 0)
        XCTAssertEqual(run.outcome, .playing)
        XCTAssertEqual(run.healthThousandths, CaveRun.baseMaxHealth * 1000 - 133 * 600)
    }
}
