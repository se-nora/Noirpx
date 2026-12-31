/// `SimBenchmark --thermal-idle`: a streamed run standing still for 600 ticks
/// on the spawn pad and in the guide corridor of the Frozen Vault band.
///
/// It prints two lines per spot, the phase changes, the acting-cell peak and the
/// encoded save size, then the work of the heat exchange pass, and exits 1 after
/// all lines when a peak is over the acting-cell budget.

import Foundation
import GamePresentation
import SimulationCore

enum ThermalIdleBenchmark {
    static let ticks = 600
    /// The Frozen Vault, the depth band of the corridor spot.
    static let corridorBand = 4

    /// Where a run idles.
    struct Spot {
        let name: String
        let start: StreamedRun.Start
    }

    /// The corridor spot sits halfway down its band's nominal depths.
    static let spots: [Spot] = {
        let depths = StreamedWorldGenerator.nominalDepths(band: corridorBand)
        return [Spot(name: "spawn_pad", start: .spawnPad),
                Spot(name: "corridor_band\(corridorBand)",
                     start: .corridor(depth: (depths.lowerBound + depths.upperBound) / 2))]
    }()

    struct Result {
        let spotName: String
        let band: Int
        let ticks: Int
        let phaseChanges: PhaseChangeCounts
        let actingCellsPeak: Int
        let saveBytes: Int
        let digest: UInt64
        var thermalExchange = ThermalExchangeCounts()

        var isWithinBudget: Bool { actingCellsPeak <= StreamedWorld.maxActingCellsInSimulatedRegion }

        var line: String {
            let changes = PhaseChangeKind.allCases.map { "\($0.rawValue):\(phaseChanges[$0])" }.joined(separator: ",")
            return "THERMAL_IDLE SPOT=\(spotName) BAND=\(band) TICKS=\(ticks) PHASE_CHANGES=\(changes) " +
                "ACTING_CELLS_PEAK=\(actingCellsPeak)/\(StreamedWorld.maxActingCellsInSimulatedRegion) " +
                "SAVE_BYTES=\(saveBytes) DIGEST=\(String(format: "%016llx", digest)) " +
                "VERDICT=\(isWithinBudget ? "pass" : "fail")"
        }

        var exchangeLine: String {
            "THERMAL_EXCHANGE SPOT=\(spotName) TILES_SCANNED=\(thermalExchange.tilesScanned) " +
                "TILES_VISITED=\(thermalExchange.tilesVisited) EXCHANGES=\(thermalExchange.exchanges) " +
                "AMBIENT_EXCHANGES=\(thermalExchange.ambientExchanges) " +
                "PHASE_CHANGES=\(thermalExchange.phaseChanges) " +
                "EXCHANGE_CAP_HITS=\(thermalExchange.exchangeCapHits) " +
                "PHASE_CHANGE_CAP_HITS=\(thermalExchange.phaseChangeCapHits)"
        }
    }

    /// Runs `spot` with no input for `ticks` ticks, on the shipped camera residency.
    static func measure(_ spot: Spot) throws -> Result {
        var camera = StreamedRunCamera()
        var run = try StreamedRun(seed: StreamingBenchmark.seed, start: spot.start,
                                  workers: StreamingBenchmark.workerCount) { camera.residency(focus: $0) }
        var peak = 0
        for _ in 0..<ticks {
            let report = try run.advance(horizontal: 0, jump: false) { camera.residency(focus: $0) }
            peak = max(peak, report.stats.actingCellsInSimulatedRegion)
        }
        let save = try StreamedRunCodec().encode(run, wands: WandController.streamedRunStart(seed: run.seed))
        return Result(spotName: spot.name, band: run.world.generator.band(at: run.spawn), ticks: ticks,
                      phaseChanges: run.world.phaseChangeCounts, actingCellsPeak: peak,
                      saveBytes: save.count, digest: run.stateDigest,
                      thermalExchange: run.world.thermalExchangeCounts)
    }
}

/// Prints both spots' lines; exits 1 when a peak is over the budget.
func runThermalIdleMode() throws {
    var overBudget: [String] = []
    for spot in ThermalIdleBenchmark.spots {
        let result = try ThermalIdleBenchmark.measure(spot)
        print(result.line)
        print(result.exchangeLine)
        if !result.isWithinBudget {
            overBudget.append(result.spotName)
        }
    }
    if !overBudget.isEmpty {
        let message = "Error: acting cells over budget at \(overBudget.joined(separator: ", "))\n"
        FileHandle.standardError.write(message.data(using: .utf8)!)
        exit(1)
    }
}
