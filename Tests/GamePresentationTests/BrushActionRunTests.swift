import WorldTestSupport
import XCTest
@testable import SimulationCore
@testable import GamePresentation

/// The app worker's path: `HeldInput.brushAction`, then the run's brush queue,
/// then one tick.
final class BrushActionRunTests: XCTestCase {
    private func p(_ x: Int, _ y: Int) -> CellPosition { .init(x: x, y: y) }

    private struct Stroke {
        let from: CellPosition
        let to: CellPosition
        let radius: Int
        let material: SimulationCore.Material
    }

    private func solidStroke(at cell: CellPosition, radius: Int) throws -> Stroke {
        var held = HeldInput()
        held.setBrushRadius(radius)
        held.setPaintHeld(true, cell: cell)
        var trail = PaintedBlastTrail()
        let action = try XCTUnwrap(held.brushAction(explosionSelected: false, material: .solid, trail: &trail))
        guard case .stroke(let from, let to, let radius, let material) = action else {
            preconditionFailure("a material brush gave \(action)")
        }
        return Stroke(from: from, to: to, radius: radius, material: material)
    }

    private func disk(center: CellPosition, radius: Int) -> [CellPosition] {
        var cells: [CellPosition] = []
        for dy in -radius...radius {
            for dx in -radius...radius where dx * dx + dy * dy < radius * radius {
                cells.append(p(center.x + dx, center.y + dy))
            }
        }
        return cells
    }

    func testALargeSolidFootprintIsWholeAfterOneTickInACaveRun() throws {
        for radius in [32, 128] {
            var run = try CaveRun(seed: DailyWorld.seed)
            // The brush footprint is under test, not creatures crushed in it.
            run.creatures.removeAll()
            let extents = run.world.extents
            let center = p((extents.minX + extents.maxX) / 2, (extents.minY + extents.maxY) / 2)
            let clip = try XCTUnwrap(FixtureViewport(drawableWidth: 1_600, drawableHeight: 900,
                                                     center: center)).activeChunks
            let stroke = try solidStroke(at: center, radius: radius)
            // The footprint must be painted into empty space, not onto cave rock.
            try run.enqueuePaintStroke(from: stroke.from, to: stroke.to, radius: stroke.radius,
                                       material: .empty, clip: clip)
            try run.advance(horizontal: 0, jump: false, activeChunks: clip)
            var rock = 0
            run.mutateSimulation { sim in
                rock = disk(center: center, radius: radius).filter { sim.material(at: $0) == .solid }.count
            }
            XCTAssertEqual(rock, 0, "radius \(radius): not cleared")
            try run.enqueuePaintStroke(from: stroke.from, to: stroke.to, radius: stroke.radius,
                                       material: stroke.material, clip: clip)
            try run.advance(horizontal: 0, jump: false, activeChunks: clip)
            let body = run.character.bodyRect
            var missing = 0
            run.mutateSimulation { sim in
                for cell in disk(center: center, radius: radius) where !body.contains(cell) {
                    if sim.material(at: cell) != .solid { missing += 1 }
                }
            }
            XCTAssertEqual(missing, 0, "radius \(radius)")
        }
    }

    func testALargeSolidFootprintIsWholeAfterOneTickInAStreamedRun() throws {
        for radius in [32, 128] {
            var camera = StreamedRunCamera()
            var run = try StreamedRun(seed: DailyWorld.seed) { camera.residency(focus: $0) }
            // The brush footprint is under test, not creatures standing in it.
            run.testDisableCreatures()
            // Low enough that the largest disk stays under the top of the world.
            let center = p(run.character.position.x, run.character.position.y - 88)
            let stroke = try solidStroke(at: center, radius: radius)
            try run.enqueuePaintStroke(from: stroke.from, to: stroke.to, radius: stroke.radius,
                                       material: .empty)
            try run.advance(horizontal: 0, jump: false) { camera.residency(focus: $0) }
            let rock = disk(center: center, radius: radius)
                .filter { run.world.simulation.material(at: $0) == .solid }
            XCTAssertEqual(rock.count, 0, "radius \(radius): not cleared")
            try run.enqueuePaintStroke(from: stroke.from, to: stroke.to, radius: stroke.radius,
                                       material: stroke.material)
            try run.advance(horizontal: 0, jump: false) { camera.residency(focus: $0) }
            let body = run.character.bodyRect
            let missing = disk(center: center, radius: radius).filter {
                !body.contains($0) && run.world.simulation.material(at: $0) != .solid
            }
            XCTAssertEqual(missing.count, 0, "radius \(radius)")
        }
    }
}
