import Foundation
import XCTest
@testable import GamePresentation
@testable import SimulationCore

/// Prints how long one frame's creatures take on the CPU, without the composite,
/// when as many are in view as a run can hold.
final class CreatureFigureLayerTimingTests: XCTestCase {
    func testDrawAndCoverTiming() throws {
        guard ProcessInfo.processInfo.environment["NOIRPX_BENCHMARK"] == "1" else {
            throw XCTSkip("Set NOIRPX_BENCHMARK=1 to time the creature figure layer.")
        }
        let warmUpCalls = 50, timedCalls = 501
        let columns = FixtureViewport.longEdgeCells, rows = columns * 9 / 16
        let camera = CellPosition(x: 10, y: 10)
        let kinds = Creature.Kind.allCases
        // 18 by 9 places, 23 by 26 cells apart, so that even a worm is in view.
        let creatures = try (0..<StreamedCreatures.maxLiveCreatures).map { index in
            let position = CellPosition(x: camera.x - 196 + 23 * (index % 18), y: camera.y - 104 + 26 * (index / 18))
            let source = try XCTUnwrap(CreatureFigurePictures.creature(kinds[index % kinds.count], .walk,
                                                                       facing: index.isMultiple(of: 2) ? 1 : -1,
                                                                       at: position))
            let published = try XCTUnwrap(CreatureFigurePictures.published(source))
            return RenderCreature(id: UInt64(index), position: published.position, kind: published.kind,
                                  velocity: published.velocity, animationState: published.animationState,
                                  animationEntryTick: published.animationEntryTick, facing: published.facing,
                                  hitFlashTicks: published.hitFlashTicks, joints: published.joints,
                                  isFrozen: published.isFrozen)
        }
        // Every tenth cell hidden, twice, a flash over everything and the exit row through the middle.
        let front = LayerOutput(pixels: (0..<columns * rows).flatMap { [9, 9, 9, $0.isMultiple(of: 10) ? 255 : 0] })
        let coverage = BlastFlashCoverage(bits: [UInt64](repeating: .max, count: (columns * rows + 63) / 64),
                                          columns: columns, rows: rows, alpha: 128)

        var layer = CreatureFigureLayer()
        var checksum = 0
        var nanoseconds: [UInt64] = []
        for call in 0..<(warmUpCalls + timedCalls) {
            let start = DispatchTime.now().uptimeNanoseconds
            layer.draw(creatures, cameraX: camera.x, cameraY: camera.y, columns: columns, rows: rows)
            layer.hideOpaqueCells(of: front)
            layer.applyFlash(coverage)
            layer.hideExitDashes(boundaryRow: camera.y, tick: 4)
            layer.hideOpaqueCells(of: front)
            let elapsed = DispatchTime.now().uptimeNanoseconds - start
            checksum = layer.pixels(slot: call % layer.windows.count).reduce(checksum) { $0 &+ Int($1) }
            if call >= warmUpCalls { nanoseconds.append(elapsed) }
        }
        XCTAssertGreaterThanOrEqual(layer.windows.count, creatures.count)
        XCTAssertGreaterThan(checksum, 0)
        nanoseconds.sort()
        let median = Double(nanoseconds[timedCalls / 2]) / 1_000_000
        let slow = Double(nanoseconds[timedCalls * 95 / 100]) / 1_000_000
        print("CREATURE_FIGURE_LAYER_BENCH median_ms=\(String(format: "%.2f", median))"
            + " p95_ms=\(String(format: "%.2f", slow)) windows=\(layer.windows.count)"
            + " creatures=\(creatures.count) calls=\(timedCalls) checksum=\(checksum)")
    }
}
