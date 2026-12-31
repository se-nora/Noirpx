import SimulationCore
import XCTest
@testable import Noirpx

/// Runs one tick with the rows under the character's body emptied, and one
/// column either side, as the worker's exit-shaft job does: the character falls
/// through whatever lies there on that tick. A shaft emptied in advance does not
/// stay empty, since a creature can die in it and leave its remains.
///
/// Only the worker is pumped; the model takes no frame update here.
@MainActor
func fallOneTick(_ model: GameModel, file: StaticString = #filePath, line: UInt = #line) throws {
    // `position` is the body's lowest, leftmost cell.
    let position = try XCTUnwrap(model.currentBundle, file: file, line: line).character.position
    for y in (position.y - SimulationWorker.exitShaftRowsPerTick)..<position.y {
        for x in (position.x - 1)...(position.x + FixtureCharacter.width) {
            model.simulationWorker.enqueueCommand(.paint(at: CellPosition(x: x, y: y), material: .empty),
                                                  targetTick: 0)
        }
    }
    model.simulationWorker.pump(steps: 1)
}
