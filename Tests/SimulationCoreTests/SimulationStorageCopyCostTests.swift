import WorldTestSupport
import XCTest
import GamePresentation
@testable import SimulationCore

/// Separating the chunk storage of value copies costs a copy only when one of
/// them is mutated: an uncopied simulation or run never copies, a copy that
/// both sides advance copies once, and a copy that dies before the original
/// mutates costs nothing. Every test runs with one worker and with two.
final class SimulationStorageCopyCostTests: XCTestCase {
    private static func schedules() throws -> [(name: String, schedule: SimulationSchedule)] {
        [("single worker", .singleWorker), ("phased(2)", try .phased(workers: 2))]
    }

    /// A sand and water command for `tick`, alternating across a few columns.
    private static func paint(tick: UInt64) -> [SimulationCommand] {
        [SimulationCommand(tick: tick, position: CellPosition(x: 10 + Int(tick % 8), y: 40), material: .sand),
         SimulationCommand(tick: tick, position: CellPosition(x: 70 + Int(tick % 8), y: 40), material: .water)]
    }

    private func floored(_ schedule: SimulationSchedule) -> Simulation {
        var simulation = Simulation(seed: 7, schedule: schedule)
        for x in -10...100 { simulation.set(.solid, at: CellPosition(x: x, y: 0)) }
        return simulation
    }

    private func step(_ simulation: inout Simulation) throws {
        for command in Self.paint(tick: simulation.currentTick + 1) { try simulation.enqueue(command) }
        try simulation.advance()
    }

    private func publish(_ simulation: inout Simulation) {
        _ = simulation.snapshot
        _ = simulation.incrementalSnapshot
        _ = simulation.takeDirtyChunks()
        _ = simulation.takeRemovedChunks()
    }

    // MARK: - C1

    func testAnUncopiedSimulationNeverCopiesItsStorage() throws {
        for (name, schedule) in try Self.schedules() {
            var simulation = floored(schedule)
            for _ in 0..<60 {
                try step(&simulation)
                publish(&simulation)
                simulation.set(.solid, at: CellPosition(x: 40, y: 20 + Int(simulation.currentTick % 10)))
            }
            XCTAssertEqual(simulation.storageCopyCount, 0, name)
        }
    }

    func testAnUncopiedCaveRunNeverCopiesItsStorage() throws {
        for (name, schedule) in try Self.schedules() {
            var run = try CaveRun(seed: DailyWorld.seed, width: 256, height: 128, schedule: schedule)
            _ = run.flask.collect(material: .water, cells: 10)
            var pours = 0
            for index in 0..<60 {
                if index % 10 == 0, let target = pourTarget(in: run), run.pourFluid(at: target) {
                    pours += 1
                }
                try run.advance(horizontal: index % 20 < 10 ? 1 : -1, jump: index % 15 == 0)
                _ = run.simulation.snapshot
                _ = run.incrementalSnapshot
                _ = run.takeDirtyChunks()
                _ = run.takeRemovedChunks()
            }
            XCTAssertGreaterThan(pours, 0, "\(name): no fluid was poured")
            XCTAssertEqual(run.simulation.storageCopyCount, 0, name)
        }
    }

    /// A streamed descent that installs chunks and evicts chunks with cells
    /// writes its world's storage in place, also while streaming.
    func testAnUncopiedStreamedRunNeverCopiesItsStorage() throws {
        for workers in [1, 2] {
            var camera = StreamedRunCamera()
            var run = try StreamedRun(seed: StreamedRunTests.seed, start: .corridor(depth: 2_048),
                                      workers: workers) { camera.residency(focus: $0) }
            run.testSetHealth(100_000) // measures streaming, not survival
            var controller = DescentController(generator: run.world.generator)
            var sawInstall = false
            var sawRemoval = false
            var ticksAfterBoth = 0
            for tick in 1...600 where ticksAfterBoth < 10 {
                if sawInstall, sawRemoval { ticksAfterBoth += 1 }
                let input = controller.input(for: run.character)
                try run.advance(horizontal: input.horizontal, jump: input.jump, heldJump: input.heldJump) { camera.residency(focus: $0) }
                _ = run.world.simulation.snapshot
                let removed = run.incrementalSnapshot.removed
                if !run.lastReport.installed.isEmpty { sawInstall = true }
                if run.lastReport.evicted.contains(where: removed.contains) { sawRemoval = true }
                XCTAssertEqual(run.world.simulation.storageCopyCount, 0, "\(workers) workers: tick \(tick)")
            }
            XCTAssertTrue(sawInstall, "\(workers) workers: no chunk was installed within 600 ticks")
            XCTAssertTrue(sawRemoval, "\(workers) workers: no evicted chunk was published as removed within 600 ticks")
            XCTAssertEqual(ticksAfterBoth, 10, "\(workers) workers: ticks after both events")
        }
    }

    /// An empty cell next to the character's centre, outside its body.
    private func pourTarget(in run: CaveRun) -> CellPosition? {
        let center = CellPosition(x: run.character.position.x + FixtureCharacter.width / 2,
                                  y: run.character.position.y + FixtureCharacter.height / 2)
        for dy in -CaveRun.flaskReach...CaveRun.flaskReach {
            for dx in -CaveRun.flaskReach...CaveRun.flaskReach {
                let cell = CellPosition(x: center.x + dx, y: center.y + dy)
                if run.simulation.material(at: cell) == .empty, !run.character.contains(cell) { return cell }
            }
        }
        return nil
    }

    // MARK: - C2

    func testACopyThatBothSidesAdvanceCopiesOnce() throws {
        for (name, schedule) in try Self.schedules() {
            var original = floored(schedule)
            for _ in 0..<10 {
                try step(&original)
                publish(&original)
            }
            var copy = original
            for _ in 0..<10 {
                try step(&original)
                publish(&original)
                try step(&copy)
                publish(&copy)
            }
            XCTAssertEqual(original.storageCopyCount + copy.storageCopyCount, 1, name)
        }
    }

    // MARK: - C3

    func testACopyThatDiesUnmutatedCostsNothing() throws {
        for (name, schedule) in try Self.schedules() {
            var simulation = floored(schedule)
            for _ in 0..<10 {
                try step(&simulation)
                publish(&simulation)
            }
            do {
                let copy = simulation
                _ = copy.snapshot
            }
            try step(&simulation)
            simulation.set(.solid, at: CellPosition(x: 40, y: 30))
            publish(&simulation)
            XCTAssertEqual(simulation.storageCopyCount, 0, name)
        }
    }
}
