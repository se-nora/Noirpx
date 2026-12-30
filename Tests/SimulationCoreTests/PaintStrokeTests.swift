import WorldTestSupport
import XCTest
import GamePresentation
@testable import SimulationCore

/// Brush strokes queued as rows: applied whole on one tick, outside the spell
/// command budget.
final class PaintStrokeTests: XCTestCase {
    private func p(_ x: Int, _ y: Int) -> CellPosition { .init(x: x, y: y) }

    private func disk(center: CellPosition, radius: Int) -> [CellPosition] {
        var cells: [CellPosition] = []
        for dy in -radius...radius {
            for dx in -radius...radius where dx * dx + dy * dy < radius * radius {
                cells.append(p(center.x + dx, center.y + dy))
            }
        }
        return cells
    }

    func testLargeDabsAreWholeAfterOneTickInACaveRun() throws {
        for radius in [32, 128] {
            var run = try CaveRun(seed: DailyWorld.seed)
            let extents = run.world.extents
            let center = p((extents.minX + extents.maxX) / 2, (extents.minY + extents.maxY) / 2)
            // Rock around the disk, so nothing outside it (acid, magic liquid)
            // reacts with its rim in the tick that paints it.
            run.mutateSimulation { sim in
                for cell in disk(center: center, radius: radius + 3) {
                    let dx = cell.x - center.x, dy = cell.y - center.y
                    if dx * dx + dy * dy >= radius * radius { sim.set(.solid, at: cell, thermal: .zero) }
                }
            }
            try run.enqueuePaintStroke(from: center, to: center, radius: radius, material: .solid)
            try run.advance(horizontal: 0, jump: false)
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

    func testLargeDabsAreWholeAfterOneTickInAStreamedRun() throws {
        for radius in [32, 128] {
            var camera = StreamedRunCamera()
            var run = try StreamedRun(seed: DailyWorld.seed) { camera.residency(focus: $0) }
            // Low enough that the largest disk stays under the top of the world.
            let center = p(run.character.position.x, run.character.position.y - 88)
            try run.enqueuePaintStroke(from: center, to: center, radius: radius, material: .solid)
            try run.advance(horizontal: 0, jump: false) { camera.residency(focus: $0) }
            let body = run.character.bodyRect
            let missing = disk(center: center, radius: radius).filter {
                !body.contains($0) && run.world.simulation.material(at: $0) != .solid
            }
            XCTAssertEqual(missing.count, 0, "radius \(radius)")
        }
    }

    func testAFastStrokeLeavesEveryRowContiguous() throws {
        var sim = Simulation(seed: 1)
        try sim.enqueuePaintStroke(PaintStroke(from: p(0, 0), to: p(40, 17), radius: 32, material: .solid), tick: 1)
        try sim.advance()
        for y in -31...48 {
            let painted = (-40...80).filter { sim.material(at: p($0, y)) == .solid }
            let first = try XCTUnwrap(painted.first, "row \(y)")
            let last = try XCTUnwrap(painted.last)
            XCTAssertEqual(painted.count, last - first + 1, "row \(y)")
        }
    }

    func testASpellCommandOnTheSameTickWinsItsCell() throws {
        var sim = Simulation(seed: 1)
        try sim.enqueue(SimulationCommand(tick: 1, position: p(0, 0), material: .fire, isSpellCommand: true))
        try sim.enqueuePaintStroke(PaintStroke(from: p(0, 0), to: p(0, 0), radius: 4, material: .solid), tick: 1)
        try sim.advance()
        XCTAssertEqual(sim.material(at: p(0, 0)), .fire)
        XCTAssertEqual(sim.material(at: p(2, 0)), .solid)
    }

    func testAStrokeWritesNothingOutsideItsClip() throws {
        var sim = Simulation(seed: 1)
        let clip = ChunkRegion(x: 0...0, y: 0...0)
        try sim.enqueuePaintStroke(PaintStroke(from: p(0, 0), to: p(0, 0), radius: 8, material: .solid,
                                               clip: clip), tick: 1)
        try sim.advance()
        for cell in disk(center: p(0, 0), radius: 8) {
            XCTAssertEqual(sim.material(at: cell), cell.x >= 0 && cell.y >= 0 ? .solid : .empty, "\(cell)")
        }
    }

    func testOnlyBlockingMaterialSkipsTheCharacterBody() throws {
        let body = SimulationCore.CellRect(minX: -2, minY: -4, maxX: 2, maxY: 4)
        for material in [Material.solid, .water] {
            var sim = Simulation(seed: 1)
            try sim.enqueuePaintStroke(PaintStroke(from: p(0, 0), to: p(0, 0), radius: 8, material: material,
                                                   characterBody: body), tick: 1)
            try sim.advance()
            if material == .solid {
                for cell in disk(center: p(0, 0), radius: 8) {
                    XCTAssertEqual(sim.material(at: cell), body.contains(cell) ? .empty : .solid, "\(cell)")
                }
            } else {
                XCTAssertEqual(sim.material(at: p(0, 0)), .water)
            }
        }
    }

    func testBrushWorkIsAppliedOnItsOwnTick() throws {
        var sim = Simulation(seed: 1)
        try sim.enqueuePaintStroke(PaintStroke(from: p(0, 0), to: p(0, 0), radius: 2, material: .solid), tick: 2)
        XCTAssertTrue(sim.hasPendingBrushWork)
        try sim.advance()
        XCTAssertEqual(sim.material(at: p(0, 0)), .empty)
        try sim.advance()
        XCTAssertEqual(sim.material(at: p(0, 0)), .solid)
        XCTAssertFalse(sim.hasPendingBrushWork)
    }

    func testACompleteLevelQueuesNoBrushWork() throws {
        for modifiers: RunModifiers in [.none, .noSanctuary] {
            var run = try CaveRun(seed: DailyWorld.seed, modifiers: modifiers)
            XCTAssertTrue(run.requestLevelComplete())
            let center = run.character.position
            try run.enqueuePaintStroke(from: center, to: center, radius: 8, material: .solid)
            XCTAssertFalse(try run.enqueuePaintedBlast(center: center, radius: 8))
            XCTAssertFalse(run.simulation.hasPendingBrushWork)

            var next = try XCTUnwrap(run.nextLevel(unlockedSpellIds: []))
            if next.sanctuaryState != .notInSanctuary {
                next = try XCTUnwrap(next.exitSanctuary())
            }
            XCTAssertEqual(next.level, 2)
            XCTAssertFalse(next.simulation.hasPendingBrushWork)
        }
    }

    // MARK: Streamed world

    private let focus = CellPosition(x: 4_000, y: -3_000)

    private func streamedWorld() throws -> StreamedWorld {
        var world = try StreamedWorld(seed: DailyWorld.seed)
        _ = try world.recenter(on: focus)
        return world
    }

    func testStreamedWorldRejectsARecentreWhileBrushWorkIsQueued() throws {
        var stroke = try streamedWorld()
        try stroke.enqueuePaintStroke(from: focus, to: focus, radius: 4, material: .solid, tick: 1)
        var blast = try streamedWorld()
        XCTAssertTrue(try blast.enqueuePaintedBlast(center: focus, radius: 4, tick: 1))
        for var world in [stroke, blast] {
            XCTAssertThrowsError(try world.recenter(on: focus)) { error in
                XCTAssertEqual(error as? StreamedWorldError, .commandsPending)
            }
            _ = try world.advance(focus: focus)
            XCTAssertNoThrow(try world.recenter(on: focus))
        }
    }

    func testStreamedWorldBrushWritersCheckTickAndResidency() throws {
        var world = try streamedWorld()
        XCTAssertThrowsError(try world.enqueuePaintStroke(from: focus, to: focus, radius: 4,
                                                          material: .solid, tick: 2)) { error in
            XCTAssertEqual(error as? StreamedWorldError, .commandTickNotNext(2))
        }
        XCTAssertThrowsError(try world.enqueuePaintedBlast(center: focus, radius: 4, tick: 2)) { error in
            XCTAssertEqual(error as? StreamedWorldError, .commandTickNotNext(2))
        }
        let far = p(focus.x + 8_000, focus.y)
        XCTAssertThrowsError(try world.enqueuePaintedBlast(center: far, radius: 4, tick: 1)) { error in
            XCTAssertEqual(error as? StreamedWorldError, .positionNotResident(far))
        }
        var fresh = try StreamedWorld(seed: DailyWorld.seed)
        XCTAssertThrowsError(try fresh.enqueuePaintStroke(from: focus, to: focus, radius: 4,
                                                          material: .solid, tick: 1)) { error in
            XCTAssertEqual(error as? StreamedWorldError, .notStarted)
        }
        XCTAssertFalse(world.simulation.hasPendingBrushWork)
    }

    func testStreamedRunReportsABlastItCannotPlace() throws {
        var camera = StreamedRunCamera()
        var run = try StreamedRun(seed: DailyWorld.seed) { camera.residency(focus: $0) }
        let far = p(run.character.position.x + 8_000, run.character.position.y)
        XCTAssertFalse(try run.enqueuePaintedBlast(center: far, radius: 4))
        XCTAssertTrue(try run.enqueuePaintedBlast(center: run.character.position, radius: 4))
        XCTAssertFalse(try run.enqueuePaintedBlast(center: run.character.position, radius: 4))
    }
}
