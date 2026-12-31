import XCTest
import SimulationCore
@testable import SimBenchmark

/// A streamed run left standing for 600 ticks stays inside the acting-cell
/// budget: phase changes must not fill the simulated region with acting cells.
final class StreamedIdleTransitionTests: XCTestCase {
    private func assertIdleStaysWithinBudget(_ spot: ThermalIdleBenchmark.Spot, band: Int) throws {
        let result = try ThermalIdleBenchmark.measure(spot)
        XCTAssertEqual(result.ticks, 600)
        XCTAssertEqual(result.band, band)
        XCTAssertGreaterThan(result.actingCellsPeak, 0, "the region holds no acting cell to measure")
        XCTAssertLessThanOrEqual(result.actingCellsPeak, 3_328, result.line)
        XCTAssertGreaterThan(result.saveBytes, 0)
    }

    func testIdlingOnTheSpawnPadStaysWithinTheActingBudget() throws {
        try assertIdleStaysWithinBudget(ThermalIdleBenchmark.spots[0], band: 0)
    }

    func testIdlingInTheFrozenVaultCorridorStaysWithinTheActingBudget() throws {
        try assertIdleStaysWithinBudget(ThermalIdleBenchmark.spots[1], band: 4)
        XCTAssertEqual(StreamedWorldGenerator.bandNames[4], "Frozen Vault")
    }

    func testLineReportsEveryKindAndTheVerdict() {
        func result(peak: Int) -> ThermalIdleBenchmark.Result {
            ThermalIdleBenchmark.Result(spotName: "spawn_pad", band: 0, ticks: 600, phaseChanges: PhaseChangeCounts(),
                                        actingCellsPeak: peak, saveBytes: 4_096, digest: 0xAB)
        }
        XCTAssertEqual(result(peak: 3_328).line,
                       "THERMAL_IDLE SPOT=spawn_pad BAND=0 TICKS=600 " +
                       "PHASE_CHANGES=melted:0,frozen:0,boiled:0,condensed:0,hardened:0,quenched:0 " +
                       "ACTING_CELLS_PEAK=3328/3328 SAVE_BYTES=4096 DIGEST=00000000000000ab VERDICT=pass")
        XCTAssertFalse(result(peak: 3_329).isWithinBudget)
        XCTAssertTrue(result(peak: 3_329).line.hasSuffix("VERDICT=fail"))
    }
}
