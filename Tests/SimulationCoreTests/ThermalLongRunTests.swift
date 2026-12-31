import XCTest
import GamePresentation
@testable import SimulationCore

/// The thermal model over long runs: no cell flickers between phases, a played
/// world settles down, and it plays the same at every worker count.
final class ThermalLongRunTests: XCTestCase {
    private static let seed = DailySeed.seed(for: Date())
    private static let levels = [4, 5, 7]

    // MARK: - No oscillation

    /// One strip of cells a line, each closed in by rock rows: `#` rock, `i` ice,
    /// `w` water, `l` lava.
    private static let strips = [
        "iiiwww#wwwi#iiiiii#w#i",
        "lw#wl#llll#wl#lw#wl#ll",
        "wwwwww#iiiiii#llllll#w",
        "iwiwiw#wiiiiw#iwwwww#i",
        "lw#lw#lw#lw#lw#lw#lw#l"
    ]

    func testNoCellOscillatesAtTwentyDegrees() throws {
        try skipUnlessSlowTier()
        try assertNoOscillation(celsius: 20)
    }

    func testNoCellOscillatesAtTwelveDegrees() throws {
        try skipUnlessSlowTier()
        try assertNoOscillation(celsius: 12)
    }

    func testNoCellOscillatesAtMinusFiveDegrees() throws {
        try skipUnlessSlowTier()
        try assertNoOscillation(celsius: -5)
    }

    func testNoCellOscillatesAtThirtyFiveDegrees() throws {
        try skipUnlessSlowTier()
        try assertNoOscillation(celsius: 35)
    }

    /// The strips leave nothing a place to move to, so a change at a position is
    /// a change of that cell's phase. Checked on the layout: every row under a
    /// strip is rock, there is no empty cell, and lava has at most one water
    /// beside it, with no water on that one's far side to trade places with the
    /// steam it becomes.
    private func assertNothingCanMove(_ rows: [[Character]]) {
        for row in rows {
            for (x, symbol) in row.enumerated() where symbol == "l" {
                for side in [-1, 1] where row.indices.contains(x + side) && row[x + side] == "w" {
                    let other = row.indices.contains(x - side) ? row[x - side] : "#"
                    let beyond = row.indices.contains(x + 2 * side) ? row[x + 2 * side] : "#"
                    XCTAssertNotEqual(other, "w", "two waters beside one lava")
                    XCTAssertNotEqual(beyond, "w", "steam could trade places with water")
                }
            }
        }
    }

    private func assertNoOscillation(celsius: Int) throws {
        let rows = Self.strips.map(Array.init)
        assertNothingCanMove(rows)
        var simulation = Simulation(seed: 1)
        simulation.ambientField = .uniform(ThermalCellState.temperature(celsius: celsius))
        let width = rows.map(\.count).max() ?? 0
        for x in 9...(10 + width) {
            for y in 9...(9 + 2 * rows.count) { simulation.set(.solid, at: CellPosition(x: x, y: y)) }
        }
        let materials: [Character: Material] = ["#": .solid, "i": .ice, "w": .water, "l": .lava]
        var cells: [CellPosition] = []
        for (line, row) in rows.enumerated() {
            for (x, symbol) in row.enumerated() {
                let position = CellPosition(x: 10 + x, y: 10 + 2 * line)
                simulation.set(try XCTUnwrap(materials[symbol]), at: position)
                if symbol != "#" { cells.append(position) }
            }
        }
        var current = cells.map { simulation.material(at: $0) }
        var previous = current
        var changedAt = [Int](repeating: 0, count: cells.count)
        // The cell's temperature (1/16 °C from 20 °C) and latent heat before each change.
        var states = try cells.map { try simulation.thermalState(at: $0) }
        var changes = 0
        var flickers: [String] = []
        var settled = PhaseChangeCounts()
        for tick in 1...3_600 {
            try simulation.advance()
            for (index, position) in cells.enumerated() {
                let material = simulation.material(at: position)
                let state = try simulation.thermalState(at: position)
                let before = states[index]
                states[index] = state
                guard material != current[index] else { continue }
                // Consecutive turns of the exchange pass count as consecutive.
                if material == previous[index], tick - changedAt[index] <= ThermalExchangeRules.ticksPerTurn {
                    flickers.append("\(position) \(material) -> \(current[index]) -> \(material)"
                        + " at ticks \(changedAt[index]) and \(tick), T/latent \(before.temperature)/\(before.latentHeat)"
                        + " -> \(state.temperature)/\(state.latentHeat), neighbours "
                        + "\(FlameBehavior.neighborOffsets.map { simulation.material(at: CellPosition(x: position.x + $0.0, y: position.y + $0.1)) })")
                }
                previous[index] = current[index]
                current[index] = material
                changedAt[index] = tick
                changes += 1
            }
            if tick == 3_000 { settled = simulation.phaseChangeCounts }
        }
        XCTAssertEqual(flickers.count, 0, "\(celsius) °C: \(flickers.prefix(3))")
        XCTAssertEqual(simulation.phaseChangeCounts, settled, "\(celsius) °C: still changing phase")
        XCTAssertGreaterThan(changes, 10, "\(celsius) °C")
    }

    // MARK: - Streamed runs

    private struct Play {
        var digests: [UInt64] = []
        /// Phase changes in each 600 ticks.
        var changes: [Int] = []
        var peakActingEarly = 0
        var acting = 0
    }

    private func play(level: Int, ticks: Int, workers: Int, countsActing: Bool) throws -> Play {
        var camera = StreamedRunCamera()
        var run = try StreamedRun(seed: Self.seed, start: .gallery(band: level - 1), workers: workers) {
            camera.residency(focus: $0)
        }
        run.testDisableCreatures()
        var play = Play()
        var counted = 0
        for tick in 1...ticks {
            try run.advance(horizontal: 0, jump: false) { camera.residency(focus: $0) }
            if countsActing, tick <= 600 || tick == ticks, tick % 10 == 0 {
                let acting = run.world.simulation.actingCellCount(in: run.world.simulatedRegion)
                if tick <= 600 { play.peakActingEarly = max(play.peakActingEarly, acting) }
                if tick == ticks { play.acting = acting }
            }
            if tick % 300 == 0 { play.digests.append(run.snapshot.digest) }
            if tick % 600 == 0 {
                let counts = run.world.simulation.phaseChangeCounts
                let total = PhaseChangeKind.allCases.reduce(0) { $0 + counts[$1] }
                play.changes.append(total - counted)
                counted = total
            }
        }
        return play
    }

    func testStreamedRunsOfTheColdAndHotLevelsSettle() throws {
        try skipUnlessSlowTier()
        for level in Self.levels {
            let play = try play(level: level, ticks: 3_600, workers: 4, countsActing: true)
            let report = "level \(level) seed \(Self.seed): phase changes per 600 ticks \(play.changes),"
                + " acting \(play.acting), early peak \(play.peakActingEarly)"
            XCTAssertLessThanOrEqual(play.changes.last ?? 0, play.changes.dropLast().max() ?? 0, report)
            XCTAssertLessThanOrEqual(play.acting, play.peakActingEarly, report)
        }
    }

    func testStreamedRunsReplayTheSameAtEveryWorkerCount() throws {
        try skipUnlessSlowTier()
        for level in Self.levels {
            let serial = try play(level: level, ticks: 1_200, workers: 1, countsActing: false)
            XCTAssertEqual(serial.digests.count, 4)
            for workers in [4, 16, 64] {
                XCTAssertEqual(try play(level: level, ticks: 1_200, workers: workers, countsActing: false).digests,
                               serial.digests, "level \(level), \(workers) workers, seed \(Self.seed)")
            }
        }
    }
}
