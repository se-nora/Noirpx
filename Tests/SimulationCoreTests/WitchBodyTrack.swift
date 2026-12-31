import XCTest
@testable import SimulationCore

/// A short course for the witch's body: a walk up a three-cell step, a turn, a
/// jump, levitation and a fall.
enum WitchBodyTrack {
    static let start = CellPosition(x: 10, y: 40)
    static let ticks = 120

    /// Ground below row 40, three cells higher from column 26 on.
    static let cells: [CellPosition: Material] = {
        var cells: [CellPosition: Material] = [:]
        for x in 0..<100 {
            for y in 38...39 { cells[CellPosition(x: x, y: y)] = .solid }
            guard x >= 26 else { continue }
            for y in 40...42 { cells[CellPosition(x: x, y: y)] = .solid }
        }
        return cells
    }()

    static func input(_ tick: Int) -> CharacterInput {
        let horizontal: Int
        switch tick {
        case 1...24, 55...80: horizontal = 1
        case 25...34: horizontal = -1
        default: horizontal = 0
        }
        return CharacterInput(horizontal: horizontal, jump: tick == 41, heldJump: (41...54).contains(tick))
    }

    /// What a character did over the ticks shown to `observe`.
    struct Events {
        private(set) var stepUps = 0
        private(set) var jumps = 0
        private(set) var levitatingTicks = 0
        private(set) var fallingTicks = 0

        mutating func observe(before: FixtureCharacter, after: FixtureCharacter) {
            let dy = after.position.y - before.position.y
            if before.grounded, after.grounded, dy == FixtureCharacter.maximumStepHeight { stepUps += 1 }
            if before.grounded, !after.grounded, dy > 0 { jumps += 1 }
            if after.levitationEnergy < before.levitationEnergy { levitatingTicks += 1 }
            if !after.grounded, dy < 0 { fallingTicks += 1 }
        }

        func assertAllHappened(file: StaticString = #filePath, line: UInt = #line) {
            XCTAssertGreaterThan(stepUps, 0, "step-ups", file: file, line: line)
            XCTAssertGreaterThan(jumps, 0, "jumps", file: file, line: line)
            XCTAssertGreaterThan(levitatingTicks, 0, "levitating ticks", file: file, line: line)
            XCTAssertGreaterThan(fallingTicks, 0, "falling ticks", file: file, line: line)
        }
    }
}

extension WitchBody {
    static let freeJoints = WitchRig.Joint.allCases.filter { !WitchRig.drivenJoints.contains($0) }

    func position(of joint: WitchRig.Joint) -> FixedPoint { positions[joint.rawValue] }

    /// The cells of the free joints.
    var freeJointCells: [CellPosition] {
        Self.freeJoints.map { joint in
            let position = position(of: joint)
            return CellPosition(x: RagdollCollision.cell(position.x), y: RagdollCollision.cell(position.y))
        }
    }

    /// Where the hair ends, seen from the root.
    var hairOffset: FixedPoint {
        let root = position(of: .root)
        let hair = position(of: .hairTip)
        return FixedPoint(x: hair.x - root.x, y: hair.y - root.y)
    }

    /// The root is at the centre of the box and 0 to 569 Q8 below its standing height.
    func assertRootFollows(_ character: FixtureCharacter, _ message: String = "",
                           file: StaticString = #filePath, line: UInt = #line) {
        let root = position(of: .root)
        let centerX = character.position.x * 256 + FixtureCharacter.width * 128
        let standingY = character.position.y * 256 + 1707
        XCTAssertEqual(Int(root.x), centerX, message, file: file, line: line)
        XCTAssertTrue((0...569).contains(standingY - Int(root.y)),
                      "root \(root.y), standing \(standingY) \(message)", file: file, line: line)
    }

    /// The idle pose facing right, at `position`.
    func assertIsPlaced(at position: CellPosition, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertEqual(positions, WitchBody(at: position).positions, file: file, line: line)
        XCTAssertEqual(facing, .right, file: file, line: line)
    }
}
