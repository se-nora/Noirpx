import Foundation
@testable import SimulationCore
import XCTest

/// Runs every scene of the detached terrain spike under every option: the same
/// ticks come out of a second run and of any worker count, and the scene's
/// piece comes free, falls and lands when the scene says.
final class DetachedTerrainSpikeDeterminismTests: XCTestCase {
    /// Below the smallest cap the spike considers, so every cap frees the same pieces.
    private let maximumScenePieceCells = 200

    private struct TickState: Equatable {
        let digest: UInt64
        let pieceStateHash: UInt64
    }

    func testLedgeStaysFloating() throws { try check(.ledge, .staysFloating) }
    func testLedgeCrumbles() throws { try check(.ledge, .crumbles) }
    func testLedgeFallsWhole() throws { try check(.ledge, .fallsWhole) }
    func testBoulderStaysFloating() throws { try check(.boulder, .staysFloating) }
    func testBoulderCrumbles() throws { try check(.boulder, .crumbles) }
    func testBoulderFallsWhole() throws { try check(.boulder, .fallsWhole) }
    func testBeamStaysFloating() throws { try check(.beam, .staysFloating) }
    func testBeamCrumbles() throws { try check(.beam, .crumbles) }
    func testBeamCrumblesToCoal() throws { try check(.beam, .crumblesWoodToCoal) }
    func testBeamFallsWhole() throws { try check(.beam, .fallsWhole) }

    private func check(_ scene: SpikeScene, _ option: SpikeOption, file: StaticString = #filePath,
                       line: UInt = #line) throws {
        let first = try checkedRun(scene, option, file: file, line: line)
        report(first, scene, option, workers: 1, run: 1)
        for (workers, run) in [(1, 2), (2, 1), (4, 1)] {
            var session = try session(scene, option, workers: workers, checksGrid: false)
            var states: [TickState] = []
            for _ in 0..<SpikeScene.ticks {
                _ = try session.step()
                states.append(state(of: session))
            }
            report(states, scene, option, workers: workers, run: run)
            let difference = zip(first, states).enumerated().first { $0.element.0 != $0.element.1 }
            XCTAssertNil(difference.map { "tick \($0.offset + 1)" }, "\(workers) workers, run \(run)",
                         file: file, line: line)
            XCTAssertEqual(first.count, states.count, file: file, line: line)
        }
    }

    /// The first run at one worker: checks the grid on every tick and what happens to the scene's piece.
    private func checkedRun(_ scene: SpikeScene, _ option: SpikeOption, file: StaticString,
                            line: UInt) throws -> [TickState] {
        var session = try session(scene, option, workers: 1, checksGrid: true)
        let anchor = Set(scene.anchorCells)
        var states: [TickState] = []
        var detached: [(tick: UInt64, cells: [CellPosition])] = []
        /// The last tick that ended with the scene's piece in flight.
        var lastFlightTick: UInt64?
        /// The last tick that changed any cell's material.
        var lastChangeTick: UInt64 = 0
        var grid = session.simulation.snapshot.fullChunks.map(\.cells)
        for _ in 0..<SpikeScene.ticks {
            let report = try session.step()
            states.append(state(of: session))
            for piece in report.search?.detached ?? [] { detached.append((report.tick, piece.cells.map(\.position))) }
            if session.pieces.contains(where: { $0.cells.count >= scene.pieceCells.count }) {
                lastFlightTick = report.tick
            }
            let newGrid = session.simulation.snapshot.fullChunks.map(\.cells)
            if newGrid != grid { lastChangeTick = report.tick }
            grid = newGrid
        }
        print("scene=\(scene.id) option=\(option.rawValue) detached=\(detached.map { "\($0.cells.count)@\($0.tick)" })",
              "landed=\(lastFlightTick.map { "\($0 + 1)" } ?? "-") lastChange=\(lastChangeTick)",
              "accounting=\(session.accounting)")

        guard option != .staysFloating else {
            XCTAssertEqual(session.accounting, SpikeAccounting(), file: file, line: line)
            XCTAssertTrue(scene.pieceCells.allSatisfy { session.simulation.material(at: $0) == scene.pieceMaterial },
                          "The piece still hangs where it was", file: file, line: line)
            return states
        }
        // Blast debris that stuck beside a removed cell can come free on the same tick, as a piece of its own.
        XCTAssertEqual(Set(detached.map(\.tick)), [scene.detachmentTick], file: file, line: line)
        XCTAssertEqual(detached.filter { Set($0.cells).isSuperset(of: scene.pieceCells) }.count, 1,
                       "The scene's cells come free as one piece", file: file, line: line)
        for piece in detached {
            XCTAssertLessThanOrEqual(piece.cells.count, maximumScenePieceCells, file: file, line: line)
            XCTAssertTrue(anchor.isDisjoint(with: piece.cells), file: file, line: line)
        }
        let accounting = session.accounting
        XCTAssertEqual(accounting.detached, detached.reduce(0) { $0 + $1.cells.count }, file: file, line: line)
        XCTAssertEqual(accounting.inFlight, 0, file: file, line: line)
        if option == .fallsWhole {
            XCTAssertEqual(accounting.stamped + accounting.unstampable, accounting.detached, file: file, line: line)
            XCTAssertEqual(lastFlightTick, scene.landingTick - 1, file: file, line: line)
        } else {
            XCTAssertEqual(accounting.converted + accounting.alreadyLoose, accounting.detached, file: file, line: line)
        }
        return states
    }

    private func session(_ scene: SpikeScene, _ option: SpikeOption, workers: Int,
                         checksGrid: Bool) throws -> SpikeSession {
        SpikeSession(simulation: scene.makeSimulation(schedule: try .phased(workers: workers)), option: option,
                     limits: .chosen, script: scene.script, checksGrid: checksGrid)
    }

    private func state(of session: SpikeSession) -> TickState {
        TickState(digest: session.simulation.snapshot.digest, pieceStateHash: session.pieceStateHash)
    }

    /// Prints one hash over every tick's digest and one over every tick's piece state.
    private func report(_ states: [TickState], _ scene: SpikeScene, _ option: SpikeOption, workers: Int, run: Int) {
        func hash(_ value: KeyPath<TickState, UInt64>) -> String {
            let folded = states.reduce(0xcbf29ce484222325) { fnv1aAppendWord($0, $1[keyPath: value]) }
            return String(format: "%016llx", folded)
        }
        print("determinism scene=\(scene.id) option=\(option.rawValue) workers=\(workers) run=\(run)",
              "ticks=\(states.count) digest=\(hash(\.digest)) pieces=\(hash(\.pieceStateHash))")
    }
}
