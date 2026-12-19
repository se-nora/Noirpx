import XCTest
@testable import SimulationCore

/// Pins the exact commands `enqueueCharacterContactImpulse` produces, so the shared
/// overlap and away-from-center helpers can be refactored without changing behavior.
final class CharacterContactImpulseTests: XCTestCase {
    func testContactImpulseCommandsArePinned() throws {
        var sim = Simulation(seed: 0x1234)
        sim.rigidBodies = [
            RigidBodyEntity(id: 1, width: 3, height: 3, position: .fromCells(x: 4, y: 0)),
            RigidBodyEntity(id: 2, width: 2, height: 2, position: .fromCells(x: -1, y: 7)),
            RigidBodyEntity(id: 3, width: 1, height: 1, position: .fromCells(x: 2, y: 4)),
            // Center is exactly the character center (512, 1024): distance 0, skipped.
            RigidBodyEntity(id: 4, width: 1, height: 1, position: FixedPoint(x: 384, y: 896)),
            RigidBodyEntity(id: 5, width: 1, height: 1, position: .fromCells(x: 5, y: 0)),
            RigidBodyEntity(id: 6, width: 2, height: 1, position: .fromCells(x: -1, y: 0))
        ]
        let nextTick = sim.currentTick + 1

        try sim.enqueueCharacterContactImpulse(
            rectMin: CellPosition(x: 0, y: 0),
            width: 5,
            height: 9,
            nextTick: nextTick
        )

        XCTAssertEqual(sim.entityCommands[nextTick], [
            .applyImpulse(id: 1, impulse: FixedPoint(x: 256, y: -365), worldPoint: FixedPoint(x: 1408, y: 384)),
            .applyImpulse(id: 2, impulse: FixedPoint(x: -127, y: 512), worldPoint: FixedPoint(x: 0, y: 2048)),
            .applyImpulse(id: 3, impulse: FixedPoint(x: 256, y: 512), worldPoint: FixedPoint(x: 640, y: 1152)),
            .applyImpulse(id: 6, impulse: FixedPoint(x: -145, y: -511), worldPoint: FixedPoint(x: 0, y: 128))
        ])
    }

    func testContactImpulseEnqueuesNothingWithoutOverlap() throws {
        var sim = Simulation(seed: 0x1234)
        sim.rigidBodies = [
            RigidBodyEntity(id: 1, width: 3, height: 3, position: .fromCells(x: 4, y: 0))
        ]
        let nextTick = sim.currentTick + 1

        try sim.enqueueCharacterContactImpulse(
            rectMin: CellPosition(x: 20, y: 20),
            width: 5,
            height: 9,
            nextTick: nextTick
        )

        XCTAssertNil(sim.entityCommands[nextTick])
    }
}
