/// The layer is drawn every frame, so once its pool has grown a draw must not
/// allocate. Counted with SimBenchmark's heap-allocation meter.
import XCTest
@testable import GamePresentation
@testable import SimulationCore
@testable import SimBenchmark

final class CreatureFigureLayerAllocationTests: XCTestCase {
    /// Four of every kind, worms included, in descending order of their ids.
    private static let creatures: [RenderCreature] = (0..<(4 * Creature.Kind.allCases.count)).map { index in
        let kind = Creature.Kind.allCases[index % Creature.Kind.allCases.count]
        let position = FixedPoint.fromCells(x: 24 * (index % 12) - 130, y: 16 * (index / 12) - 60)
        return RenderCreature(id: UInt64(1000 - index), position: CellPosition(x: 0, y: 0), kind: kind,
                              velocity: .zero, animationState: .idle, animationEntryTick: 0, facing: 1,
                              hitFlashTicks: 0,
                              joints: CreatureAnatomy.anatomy(for: kind).joints.map { position + $0.referencePosition },
                              isFrozen: false)
    }

    private static let columns = 320
    private static let rows = 180

    private static func draw(_ creatures: [RenderCreature], into layer: inout CreatureFigureLayer,
                             flash: BlastFlashCoverage, front: LayerOutput) {
        layer.draw(creatures, cameraX: 0, cameraY: 0, columns: columns, rows: rows)
        layer.applyFlash(flash)
        layer.hideExitDashes(boundaryRow: 0, tick: 0)
        layer.hideOpaqueCells(of: front)
    }

    func testDrawDoesNotAllocateAfterWarmUp() throws {
        let meter = try AllocationMeter()
        defer { meter.remove() }
        let creatures = Self.creatures
        let few = Array(creatures.prefix(5))
        let front = LayerOutput(pixels: [UInt8](repeating: 255, count: Self.columns * Self.rows * 4))
        let flash = BlastFlashCoverage(bits: [UInt64](repeating: .max, count: (Self.columns * Self.rows + 63) / 64),
                                       columns: Self.columns, rows: Self.rows, alpha: 128)
        var layer = CreatureFigureLayer()
        // One uncounted frame first: it builds the plans and grows the pool.
        Self.draw(creatures, into: &layer, flash: flash, front: front)
        let expected = layer.windows.count

        var fewest = 0
        let counted = try meter.count {
            Self.draw(few, into: &layer, flash: flash, front: front)
            fewest = layer.windows.count
            Self.draw(creatures, into: &layer, flash: flash, front: front)
        }

        XCTAssertEqual(counted.callingThread, 0)
        XCTAssertGreaterThan(expected, creatures.count, "a worm takes several windows")
        XCTAssertLessThan(fewest, expected)
        XCTAssertEqual(layer.windows.count, expected)
    }
}
