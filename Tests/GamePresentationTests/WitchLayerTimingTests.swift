import Foundation
import XCTest
@testable import GamePresentation
@testable import SimulationCore

/// Prints how long one frame's witch takes on the CPU, without the composite.
final class WitchLayerTimingTests: XCTestCase {
    func testDrawAndCoverTiming() throws {
        guard ProcessInfo.processInfo.environment["NOIRPX_BENCHMARK"] == "1" else {
            throw XCTSkip("Set NOIRPX_BENCHMARK=1 to time the witch layer.")
        }
        let warmUpCalls = 200, timedCalls = 2001
        let columns = 509, rows = 286
        let player = CellPosition(x: 10, y: 10)
        let witch = RenderWitch(WitchBody(at: player))
        let camera = FixtureCharacter(position: player).cameraCenter

        // Burning pitch, smoke and a flash all over her, and the exit row through her.
        let cellCount = SimulationGrid.cellCount
        let world = SimulationSnapshot(
            tick: 4, seed: 1, randomState: 1,
            chunks: [ChunkSnapshot(position: ChunkPosition(x: 0, y: 0), cells: Array(repeating: .pitch, count: cellCount),
                                   thermalStates: Array(repeating: ThermalCellState(isBurning: true), count: cellCount))],
            blastFlash: BlastFlash(cells: [], tick: 0), projectiles: [], debris: [], rigidBodies: [])
        let empty = LayerOutput(pixels: [UInt8](repeating: 0, count: columns * rows * 4))
        let smoke = LayerOutput(pixels: [UInt8](repeating: 128, count: columns * rows * 4))
        let layers = [empty, empty, empty, smoke, empty, empty]
        let flashCells = (0..<128).map { CellPosition(x: player.x - 5 + $0 % 16, y: player.y - 2 + $0 / 16) }
        var cells = [UInt8](repeating: 0, count: columns * rows * 4)
        let coverage = FixturePixels.applyBlastFlash(BlastFlash(cells: flashCells, tick: 4), frameTick: 4, to: &cells,
                                                     columns: columns, rows: rows, cameraX: camera.x, cameraY: camera.y)
        XCTAssertNotNil(coverage)

        var layer = WitchLayer()
        var checksum = 0
        var nanoseconds: [UInt64] = []
        for call in 0..<(warmUpCalls + timedCalls) {
            let start = DispatchTime.now().uptimeNanoseconds
            layer.draw(witch, cameraX: camera.x, cameraY: camera.y, columns: columns, rows: rows)
            layer.hideHazardMarks(in: world, player: player)
            layer.applyDynamicLayers(layers)
            layer.applyFlash(coverage)
            layer.hideExitDashes(boundaryRow: player.y, tick: 4)
            let elapsed = DispatchTime.now().uptimeNanoseconds - start
            checksum &+= layer.column &+ Int(layer.pixels[4 * call + 3])
            if call >= warmUpCalls { nanoseconds.append(elapsed) }
        }
        nanoseconds.sort()
        let median = Double(nanoseconds[timedCalls / 2]) / 1_000
        let slow = Double(nanoseconds[timedCalls * 95 / 100]) / 1_000
        print("WITCH_LAYER_BENCH median_us=\(String(format: "%.1f", median))"
            + " p95_us=\(String(format: "%.1f", slow)) calls=\(timedCalls) checksum=\(checksum)")
    }
}
