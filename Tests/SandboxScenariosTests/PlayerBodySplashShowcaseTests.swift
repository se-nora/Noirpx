@testable import SandboxScenarios
@testable import SimulationCore
import XCTest

final class PlayerBodySplashShowcaseTests: XCTestCase {
    private let scenario = SandboxScenario.playerBodySplash
    /// The top row of the sand bed and of the pool.
    private let surfaceY = 14

    /// One splash as it was seen; ticks are completed ticks.
    private struct Splash: Equatable {
        var material: Material
        /// The tick whose move entered the pool or landed on the sand.
        var contactTick: Int
        var thrownCells: Int
        /// Thrown cells seen at least 4 cells above the surface.
        var highCells: Int
        /// The first tick on which all of it is back in the grid.
        var restTick: Int
    }

    /// Cells of `material` in the grid plus particles carrying it.
    private func amount(of material: Material, in snapshot: SimulationSnapshot) -> Int {
        snapshot.fullChunks.reduce(0) { $0 + $1.cells.count { $0 == material } }
            + snapshot.debris.count { $0.material == material }
    }

    /// The hard landing throws sand and the jump into the pool throws water,
    /// once each, on the measured ticks; both are back in the grid before the
    /// time box ends, and no tick changes the amount of sand or water.
    func testBothSplashesInsideTimeBox() throws {
        var runner = try SandboxRunner(scenario: scenario)
        let sand = amount(of: .sand, in: runner.run.simulation.snapshot)
        let water = amount(of: .water, in: runner.run.simulation.snapshot)
        var splashes: [Splash] = []
        var thrownIds: Set<UInt64> = []
        var highIds: Set<UInt64> = []
        while !runner.isFinished {
            try runner.step()
            let debris = runner.run.simulation.debrisState
            XCTAssertEqual(amount(of: .sand, in: runner.run.simulation.snapshot), sand, "sand, tick \(runner.tick)")
            XCTAssertEqual(amount(of: .water, in: runner.run.simulation.snapshot), water, "water, tick \(runner.tick)")

            for particle in debris.particles {
                XCTAssertEqual(particle.origin, .thrown)
                XCTAssertEqual(particle.material, splashes.last?.material, "tick \(runner.tick)")
                if thrownIds.insert(particle.id).inserted { splashes[splashes.count - 1].thrownCells += 1 }
                if particle.position.cell().y >= surfaceY + 4, highIds.insert(particle.id).inserted {
                    splashes[splashes.count - 1].highCells += 1
                }
            }
            if let last = splashes.last, last.restTick == 0, last.thrownCells > 0, debris.particles.isEmpty {
                splashes[splashes.count - 1].restTick = runner.tick
            }
            if let queued = debris.queuedThrows.first {
                splashes.append(Splash(material: queued.matter == .sand ? .sand : .water, contactTick: runner.tick,
                                       thrownCells: 0, highCells: 0, restTick: 0))
            }
        }

        XCTAssertEqual(splashes, [
            Splash(material: .sand, contactTick: 17, thrownCells: 8, highCells: 8, restTick: 29),
            Splash(material: .water, contactTick: 81, thrownCells: 12, highCells: 12, restTick: 97),
        ])
        XCTAssertLessThanOrEqual(scenario.durationTicks - (splashes.last?.restTick ?? 0), 10, "no idle tail")
        XCTAssertEqual(runner.run.outcome, .playing)
    }
}
