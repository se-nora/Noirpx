/// Every creature on screen is drawn every frame, so a call must not allocate.
/// Counted with SimBenchmark's heap-allocation meter.
import XCTest
@testable import GamePresentation
@testable import SimulationCore
@testable import SimBenchmark

final class CreatureFigureRasterizerAllocationTests: XCTestCase {
    /// Every kind in its reference pose: both facings, plain, flashing and frozen,
    /// each also winding up.
    private static let creatures: [RenderCreature] = Creature.Kind.allCases.flatMap { kind in
        [1, -1].flatMap { facing in
            [(flash: UInt8(0), isFrozen: false, windUpProgress: 0), (3, false, 0), (0, true, 0),
             (0, false, 85), (3, false, 170), (0, true, 256)].map { state in
                RenderCreature(id: 1, position: CellPosition(x: 0, y: 0), kind: kind,
                               animationState: .idle, facing: facing,
                               hitFlashTicks: state.flash,
                               joints: CreatureAnatomy.anatomy(for: kind).joints.map {
                                   FixedPoint(x: Int32(facing) * $0.referencePosition.x, y: $0.referencePosition.y)
                               },
                               isFrozen: state.isFrozen, windUpProgress: state.windUpProgress)
            }
        }
    }

    /// The measured calls, returning the number of pixels drawn. `while` rather
    /// than `for ... in`, which can allocate per iteration in Debug.
    private static func drawAll(_ rasterizer: inout CreatureFigureRasterizer, _ creatures: [RenderCreature],
                                into pixels: inout [UInt8]) -> Int {
        var drawn = 0
        var index = 0
        while index < creatures.count {
            rasterizer.rasterize(creatures[index], origin: CellPosition(x: -8, y: -4), into: &pixels)
            var alpha = 3
            while alpha < pixels.count {
                if pixels[alpha] != FigureCanvas.emptyAlpha { drawn += 1 }
                alpha += 4
            }
            index += 1
        }
        return drawn
    }

    func testRasterizeDoesNotAllocate() throws {
        let meter = try AllocationMeter()
        defer { meter.remove() }
        let creatures = Self.creatures
        var rasterizer = CreatureFigureRasterizer()
        var pixels = [UInt8](repeating: 0, count: FigureCanvas.byteCount)
        // One uncounted round first: it builds the plans and grows the scratch.
        let expected = Self.drawAll(&rasterizer, creatures, into: &pixels)

        var drawn = 0
        let counted = try meter.count {
            drawn = Self.drawAll(&rasterizer, creatures, into: &pixels)
        }

        XCTAssertEqual(counted.callingThread, 0)
        XCTAssertGreaterThan(drawn, 0)
        XCTAssertEqual(drawn, expected)
    }
}
