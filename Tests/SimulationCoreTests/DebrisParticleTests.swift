import XCTest
@testable import SimulationCore

/// The debris value types. What debris does in a world is covered by
/// `DebrisConservationTests` and `SimulationDebrisTests`.
final class DebrisParticleTests: XCTestCase {
    private func particle(id: UInt64 = 7, lifetimeTicks: UInt16 = 10,
                          origin: DebrisOrigin = .explosion) -> DebrisParticle {
        DebrisParticle(id: id, material: .sand, position: .fromCells(x: -3, y: 5),
                       velocity: FixedPoint(x: 256, y: -128), gravityFactor: 128, lifetimeTicks: lifetimeTicks,
                       origin: origin)
    }

    func testNewParticleKeepsItsValuesAndHasAgeZero() {
        let debris = particle()
        XCTAssertEqual(debris.id, 7)
        XCTAssertEqual(debris.material, .sand)
        XCTAssertEqual(debris.position.cell(), CellPosition(x: -3, y: 5))
        XCTAssertEqual(debris.velocity, FixedPoint(x: 256, y: -128))
        XCTAssertEqual(debris.gravityFactor, 128)
        XCTAssertEqual(debris.lifetimeTicks, 10)
        XCTAssertEqual(debris.age, 0)
    }

    func testParticlesDifferingInOneValueAreNotEqual() {
        XCTAssertEqual(particle(), particle())
        XCTAssertNotEqual(particle(), particle(id: 8))
        XCTAssertNotEqual(particle(), particle(lifetimeTicks: 0))
        var older = particle()
        older.age = 1
        XCTAssertNotEqual(particle(), older)
        XCTAssertNotEqual(particle(), particle(origin: .thrown))
    }

    func testOriginDefaultsToExplosionAndKeepsItsSavedValues() {
        let debris = DebrisParticle(id: 1, material: .sand, position: .zero, velocity: .zero,
                                    gravityFactor: debrisGravityFactor, lifetimeTicks: 1)
        XCTAssertEqual(debris.origin, .explosion)
        XCTAssertEqual(particle(origin: .thrown).origin, .thrown)
        XCTAssertEqual(DebrisOrigin.explosion.rawValue, 0)
        XCTAssertEqual(DebrisOrigin.thrown.rawValue, 1)
        XCTAssertEqual(ThrownMatter.liquid.rawValue, 0)
        XCTAssertEqual(ThrownMatter.sand.rawValue, 1)
    }

    func testSnapshotCopiesEveryValue() {
        var debris = particle()
        debris.age = 4
        let snapshot = debris.snapshot()
        XCTAssertEqual(snapshot.id, debris.id)
        XCTAssertEqual(snapshot.material, debris.material)
        XCTAssertEqual(snapshot.position, debris.position)
        XCTAssertEqual(snapshot.velocity, debris.velocity)
        XCTAssertEqual(snapshot.gravityFactor, debris.gravityFactor)
        XCTAssertEqual(snapshot.lifetimeTicks, debris.lifetimeTicks)
        XCTAssertEqual(snapshot.age, 4)
        XCTAssertEqual(snapshot.cell, CellPosition(x: -3, y: 5))
    }

    func testEmptyStateStartsAtIdOne() {
        let state = DebrisState()
        XCTAssertEqual(state.particles, [])
        XCTAssertEqual(state.nextId, 1)
        XCTAssertEqual(state, Simulation(seed: 1).debrisState)
    }

    func testRestoredStateReadsBackUnchanged() {
        let state = DebrisState(particles: [particle(), particle(id: 9, lifetimeTicks: 0)], nextId: 12)
        var sim = Simulation(seed: 1)
        sim.restoreDebris(state)
        XCTAssertEqual(sim.debrisState, state)
        XCTAssertEqual(sim.snapshot.debris, state.particles.map { $0.snapshot() })
    }

    func testDebrisConstants() {
        XCTAssertEqual(debrisLifetimeTicks, 120)
        XCTAssertEqual(debrisGravityFactor, 128)
        XCTAssertEqual(maxDebrisPerExplosion, 32)
        XCTAssertEqual(maxLiveDebris, 512)
        XCTAssertEqual(maxLiveThrownDebris, 64)
        XCTAssertEqual(maxLiveDebrisOfAllOrigins, 576)
        XCTAssertEqual(maxQueuedMaterialThrows, 4)
        XCTAssertEqual(maxThrowRectSide, 64)
        XCTAssertEqual(maxThrowImpulseX, 384)
        XCTAssertEqual(maxThrowImpulseY, 1_024)
        XCTAssertEqual(debrisSpawnChance, 40)
        XCTAssertEqual(debrisSearchRowsPerTick, 16_384)
    }
}
