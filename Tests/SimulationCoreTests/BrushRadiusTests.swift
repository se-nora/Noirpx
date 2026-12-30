import WorldTestSupport
import XCTest
@testable import SimulationCore
@testable import GamePresentation

/// Deterministic replay and blocking-guard coverage for the adjustable brush radius.
/// Radius is host-owned input; the simulation only receives enqueued commands, so the
/// painted result must be a pure function of the input sequence.
final class BrushRadiusTests: XCTestCase {

    // MARK: - Deterministic replay

    /// The same input sequence (centers + radii) produces the same snapshot.
    func testSameInputSequenceYieldsSameSnapshot() throws {
        let inputs: [(CellPosition, Int)] = [
            (.init(x: 0, y: 0), 1),
            (.init(x: 3, y: -2), 2),
            (.init(x: -1, y: 4), 3),
            (.init(x: 0, y: 0), 2),
        ]
        let snapshots = try inputs.map { input -> SimulationSnapshot in
            var run = try CaveRun(seed: DailyWorld.seed, width: 256, height: 128)
            for (center, radius) in [input] {
                let cells = BrushFootprint.cells(center: center, radius: radius)
                for cell in cells {
                    try run.paint(.sand, at: cell)
                }
            }
            try run.advance(horizontal: 0, jump: false)
            return run.simulation.snapshot
        }
        // Run the full sequence twice; results must match.
        func runSequence() throws -> SimulationSnapshot {
            var run = try CaveRun(seed: DailyWorld.seed, width: 256, height: 128)
            for (center, radius) in inputs {
                let cells = BrushFootprint.cells(center: center, radius: radius)
                for cell in cells {
                    try run.paint(.sand, at: cell)
                }
                try run.advance(horizontal: 0, jump: false)
            }
            return run.simulation.snapshot
        }
        XCTAssertEqual(try runSequence(), try runSequence(), "deterministic replay must match")
        XCTAssertEqual(snapshots.count, inputs.count)
    }

    /// Radius 1 paints exactly one cell (the center), identical to single-cell paint.
    func testRadius1IsSingleCell() throws {
        var run = try CaveRun(seed: DailyWorld.seed, width: 256, height: 128)
        let center = CellPosition(x: 5, y: 5)
        try run.paint(.sand, at: center)
        try run.advance(horizontal: 0, jump: false)
        let singleCellSnapshot = run.simulation.snapshot

        var run2 = try CaveRun(seed: DailyWorld.seed, width: 256, height: 128)
        let footprint = BrushFootprint.cells(center: center, radius: 1)
        XCTAssertEqual(footprint, [center])
        for cell in footprint {
            try run2.paint(.sand, at: cell)
        }
        try run2.advance(horizontal: 0, jump: false)
        XCTAssertEqual(singleCellSnapshot, run2.simulation.snapshot)
    }

    // MARK: - Blocking-material body guard

    /// A blocking material must not be painted into the character body.
    func testBlockingMaterialNotPaintedIntoCharacterBody() throws {
        var run = try CaveRun(seed: DailyWorld.seed, width: 256, height: 128)
        // Advance a few ticks so the character settles at spawn.
        for _ in 0..<10 { try run.advance(horizontal: 0, jump: false) }
        let character = run.character
        let bodyCells = character.bodyCells

        // Paint a blocking material (.solid) over the character body with radius 2.
        let center = character.position
        let footprint = BrushFootprint.cells(center: center, radius: 2)
        let bodyTargets = footprint.filter { bodyCells.contains($0) }
        let targetCells = bodyTargets.isEmpty ? [center] : bodyTargets
        for cell in targetCells {
            try run.paint(.solid, at: cell)
        }
        try run.advance(horizontal: 0, jump: false)

        // The character body cells must remain empty (no solid placed inside the body).
        for cell in bodyCells {
            XCTAssertEqual(try run.simulation.snapshot.material(at: cell), .empty,
                           "cell \(cell) inside character body must stay empty")
        }
    }
}
