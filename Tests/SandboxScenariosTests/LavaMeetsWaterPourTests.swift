@testable import SandboxScenarios
@testable import SimulationCore
import XCTest

/// The size of the lava pour decides whether the water basin quenches it: the
/// shipped single drop hardens completely, a large pour does not.
final class LavaMeetsWaterPourTests: XCTestCase {
    private func lavaCount(_ snapshot: SimulationSnapshot) -> Int {
        snapshot.fullChunks.reduce(0) { total, chunk in total + chunk.cells.filter { $0 == .lava }.count }
    }

    private func solidCount(_ snapshot: SimulationSnapshot) -> Int {
        snapshot.fullChunks.reduce(0) { total, chunk in total + chunk.cells.filter { $0 == .solid }.count }
    }

    func testSingleDropHardensEveryLavaCellWithinTheTimeBox() throws {
        var runner = try SandboxRunner(scenario: .lavaMeetsWater)
        let initialSolid = solidCount(runner.run.simulation.snapshot)
        var lastLavaTick = 0
        while !runner.isFinished {
            try runner.step()
            if lavaCount(runner.run.simulation.snapshot) > 0 { lastLavaTick = runner.tick }
        }
        // Measured: the 3x3 drop is 9 lava cells and the last one hardens at
        // tick 285 of the 485-tick time box.
        let final = runner.run.simulation.snapshot
        XCTAssertEqual(lavaCount(final), 0, "no lava is left in the world")
        XCTAssertEqual(solidCount(final) - initialSolid, 9, "every one of the 9 lava cells hardened")
        XCTAssertLessThanOrEqual(lastLavaTick, 290, "the last lava hardens at tick 285")
    }

    /// Characterizes the current rule: a lava lid over the water cuts the lava
    /// below it off from water behind steam pockets, so a big pour stays molten.
    /// If the rule later lets such lava keep quenching, update this expectation
    /// deliberately.
    func testLargePourLeavesMoltenLavaOverTheWater() throws {
        let shipped = SandboxScenario.lavaMeetsWater
        guard case .cave(let cave) = shipped.world else { return XCTFail("lava-meets-water is a cave scenario") }
        let dropTicks = Array(stride(from: 0, through: 88, by: 4))
        XCTAssertEqual(dropTicks.count, 23)
        let pour = SandboxScenario(
            id: "lava-meets-water-large-pour",
            title: "Lava meets water, large pour",
            summary: "A pour of 23 lava drops over a water basin.",
            durationTicks: 600,
            durationRationale: "Test-only run: the molten lid is stable by tick 100 and the count is read at tick 600.",
            worldWidth: cave.worldWidth, worldHeight: cave.worldHeight, seed: shipped.seed,
            layout: cave.layout,
            inputs: dropTicks.map {
                SandboxInput(tick: $0, action: .paint(.lava, SandboxRect(x: 62, y: 58, width: 3, height: 3)))
            },
            camera: cave.camera
        )
        var runner = try SandboxRunner(scenario: pour)
        while !runner.isFinished { try runner.step() }
        // Measured: 23 drops place 207 lava cells and 205 are still molten at
        // tick 600; the margin keeps small physics changes from flapping this.
        let placed = dropTicks.count * 9
        XCTAssertGreaterThanOrEqual(lavaCount(runner.run.simulation.snapshot), placed / 2,
                                    "most of the lava is still molten at tick 600")
    }
}
