import XCTest
@testable import SimulationCore

/// `WitchMotion` driven by a real `FixtureCharacter` in a test world.
final class WitchMotionCharacterTests: XCTestCase {
    private struct Walk {
        var character: FixtureCharacter
        var motion = WitchMotion()

        @discardableResult
        mutating func tick(_ snapshot: SimulationSnapshot, horizontal: Int) throws -> WitchMotionInput {
            let before = character
            try character.advance(snapshot: snapshot, horizontal: horizontal, jump: false)
            let input = WitchMotionInput(before: before, after: character, horizontal: horizontal)
            motion.advance(input)
            return input
        }
    }

    private func world(solid cells: [CellPosition]) throws -> SimulationSnapshot {
        var simulation = Simulation(seed: 42)
        for cell in cells {
            try simulation.enqueue(.init(tick: 1, position: cell, material: .solid))
        }
        try simulation.advance(activeChunks: ChunkRegion(x: 100...100, y: 100...100))
        return simulation.snapshot
    }

    private func row(_ xRange: ClosedRange<Int>, y: Int) -> [CellPosition] {
        xRange.map { CellPosition(x: $0, y: y) }
    }

    /// A walk standing still on the ground at `position`.
    private func standing(at position: CellPosition, in snapshot: SimulationSnapshot) throws -> Walk {
        var walk = Walk(character: FixtureCharacter(position: position))
        for _ in 0..<10 {
            try walk.tick(snapshot, horizontal: 0)
        }
        XCTAssertEqual(walk.character.position, position)
        XCTAssertTrue(walk.character.grounded)
        XCTAssertEqual(walk.motion.state, .idle)
        return walk
    }

    func testDescendingStairsNeverShowFalling() throws {
        let drops = [1, 1, 1, 1, 3, 3, 3, 3]
        var cells = row(0...11, y: 39)
        var y = 39
        for (index, drop) in drops.enumerated() {
            y -= drop
            cells += row(12 * (index + 1)...12 * (index + 1) + 11, y: y)
        }
        let snapshot = try world(solid: cells)
        var walk = try standing(at: CellPosition(x: 0, y: 40), in: snapshot)
        var airborneTicks = 0
        var spells: [Int] = []
        while walk.character.position.x < 12 * drops.count + 6 {
            try walk.tick(snapshot, horizontal: 1)
            XCTAssertEqual(walk.motion.state, .run, "x \(walk.character.position.x)")
            if !walk.character.grounded {
                airborneTicks += 1
            } else if airborneTicks > 0 {
                XCTAssertTrue(walk.character.landedThisTick)
                spells.append(airborneTicks)
                airborneTicks = 0
            }
        }
        XCTAssertEqual(spells, [2, 2, 2, 2, 4, 4, 4, 4])
    }

    func testWalkingOffALedgeFallsOnTheFifthAirborneTick() throws {
        let snapshot = try world(solid: row(0...11, y: 39) + row(0...60, y: 29))
        var walk = try standing(at: CellPosition(x: 0, y: 40), in: snapshot)
        var groundedTicks = 0
        while true {
            let phase = walk.motion.phase
            try walk.tick(snapshot, horizontal: 1)
            if !walk.character.grounded { break }
            XCTAssertEqual(walk.motion.state, .run)
            XCTAssertNotEqual(walk.motion.phase, phase)
            groundedTicks += 1
        }
        XCTAssertEqual(groundedTicks, 11)
        for airborneTick in 1...6 {
            if airborneTick > 1 { try walk.tick(snapshot, horizontal: 1) }
            XCTAssertFalse(walk.character.grounded)
            XCTAssertEqual(walk.motion.state, airborneTick < 5 ? .run : .falling, "tick \(airborneTick)")
        }
    }

    func testStepUpsDipAndRecover() throws {
        for cells in 1...3 {
            var block: [CellPosition] = []
            for y in 0..<cells {
                block += row(12...40, y: y)
            }
            let snapshot = try world(solid: row(0...40, y: -1) + block)
            var walk = try standing(at: CellPosition(x: 0, y: 0), in: snapshot)
            var input = try walk.tick(snapshot, horizontal: 1)
            while input.dy == 0 {
                XCTAssertLessThan(walk.character.position.x, 12)
                input = try walk.tick(snapshot, horizontal: 1)
            }
            XCTAssertEqual(input.stepUpCells, cells)
            XCTAssertEqual(walk.motion.impulseDip, cells == 1 ? 144 : 220)
            for _ in 0..<6 {
                try walk.tick(snapshot, horizontal: 1)
            }
            XCTAssertEqual(walk.motion.impulseDip, 0)
            for idleTick in 1...20 {
                try walk.tick(snapshot, horizontal: 0)
                if idleTick >= 6 { XCTAssertEqual(walk.motion.rootDip, 0, "cells \(cells) tick \(idleTick)") }
            }
        }
    }
}
