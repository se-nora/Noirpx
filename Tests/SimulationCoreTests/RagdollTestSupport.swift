import XCTest
@testable import SimulationCore

/// A ragdoll rig with its reference pose, for the ragdoll test suites.
struct RagdollFixture {
    let rig: RagdollRig
    /// Q8 reference pose, facing right.
    let pose: [FixedPoint]

    /// The reference pose moved by whole cells plus a Q8 offset.
    func pose(cellX: Int, cellY: Int, offsetX: Int32 = 0, offsetY: Int32 = 0) -> [FixedPoint] {
        let shift = FixedPoint.fromCells(x: cellX, y: cellY) + FixedPoint(x: offsetX, y: offsetY)
        return pose.map { $0 + shift }
    }

    func index(_ name: String) throws -> Int {
        try XCTUnwrap(rig.jointIndex(named: name))
    }

    private init(joints: [RagdollRig.JointDefinition], rods: [(String, String)],
                 bendLimits: [RagdollRig.BendLimitDefinition] = [], tuning: RagdollTuning) throws {
        rig = try RagdollRig(
            joints: joints,
            rods: rods.map { .init(from: $0.0, to: $0.1, stiffness: 256) },
            bendLimits: bendLimits, tuning: tuning)
        pose = joints.map(\.referencePosition)
    }

    /// Gravity and damping off: a joint keeps its velocity exactly.
    static let driftTuning = RagdollTuning(gravity: 0, damping: 0)

    /// One joint at the centre of cell (0, 0).
    static func single(groundRadius: Int32 = 0, tuning: RagdollTuning = driftTuning) throws -> RagdollFixture {
        try RagdollFixture(joints: [joint("point", 128, 128, groundRadius)], rods: [], tuning: tuning)
    }

    /// Two joints 4 cells apart, lying along x.
    static func wand(groundRadius: Int32 = 64, tuning: RagdollTuning = .init()) throws -> RagdollFixture {
        try RagdollFixture(
            joints: [joint("grip", 0, 0, groundRadius), joint("tip", 1024, 0, groundRadius)],
            rods: [("grip", "tip")], tuning: tuning)
    }

    /// Four joints with rods between all pairs. Two ground radii.
    static func hat(tuning: RagdollTuning = .init()) throws -> RagdollFixture {
        try RagdollFixture(
            joints: [joint("base", 0, 0, 64), joint("front", 768, 0, 96),
                     joint("back", -768, 0, 96), joint("tip", 0, 1024, 64)],
            rods: [("base", "front"), ("base", "back"), ("base", "tip"),
                   ("front", "back"), ("front", "tip"), ("back", "tip")],
            tuning: tuning)
    }

    static let hangingBendLimits: [RagdollRig.BendLimitDefinition] = [
        .init(upper: "hip", middle: "nearKnee", lower: "nearFoot", direction: .forward, minimumSpan: 384),
        .init(upper: "hip", middle: "farKnee", lower: "farFoot", direction: .forward, minimumSpan: 384),
        .init(upper: "neck", middle: "nearElbow", lower: "nearHand", direction: .backward, minimumSpan: 320),
        .init(upper: "neck", middle: "farElbow", lower: "farHand", direction: .backward, minimumSpan: 320),
    ]

    /// A figure 9 cells tall with two arms and two legs, to hang by its crown.
    static func hanging(bendLimits: [RagdollRig.BendLimitDefinition] = hangingBendLimits,
                        tuning: RagdollTuning = .init()) throws -> RagdollFixture {
        try RagdollFixture(
            joints: [joint("crown", 0, 2304, 96), joint("neck", 0, 1920, 64), joint("hip", 0, 1088, 96),
                     joint("nearKnee", 64, 576, 64), joint("nearFoot", 0, 64, 64),
                     joint("farKnee", 64, 576, 64), joint("farFoot", 0, 64, 64),
                     joint("nearElbow", -64, 1472, 64), joint("nearHand", 0, 1024, 64),
                     joint("farElbow", -64, 1472, 64), joint("farHand", 0, 1024, 64)],
            rods: [("crown", "neck"), ("neck", "hip"),
                   ("hip", "nearKnee"), ("nearKnee", "nearFoot"), ("hip", "farKnee"), ("farKnee", "farFoot"),
                   ("neck", "nearElbow"), ("nearElbow", "nearHand"), ("neck", "farElbow"), ("farElbow", "farHand")],
            bendLimits: bendLimits, tuning: tuning)
    }

    private static func joint(_ name: String, _ x: Int32, _ y: Int32,
                              _ groundRadius: Int32) -> RagdollRig.JointDefinition {
        .init(name: name, referencePosition: FixedPoint(x: x, y: y), inverseMass: 1, groundRadius: groundRadius)
    }
}

/// Static rough ground and four throws onto it.
struct RagdollRoughThrow {
    let round: Int
    let impulse: FixedPoint

    static let all = [FixedPoint(x: 0, y: 0), FixedPoint(x: 1500, y: -600), FixedPoint(x: -3000, y: 900),
                      FixedPoint(x: 700, y: -4000)].enumerated().map { RagdollRoughThrow(round: $0, impulse: $1) }

    /// Hills and, above them, slopes of cells that touch only at their corners,
    /// between two walls.
    static func isBlocked(_ cell: CellPosition) -> Bool {
        if abs(cell.x) > 40 { return true }
        let column = (cell.x * 37 + 11) & 15
        if cell.y < column % 5 { return true }
        return cell.y < 26 && (cell.x &* 73 ^ cell.y &* 151) & 31 == 0
    }

    var facing: RagdollFacing { round & 1 == 0 ? .right : .left }

    func start(_ fixture: RagdollFixture) -> [FixedPoint] {
        fixture.pose(cellX: round * 9 - 14, cellY: 30)
    }
}

/// Geometry written without the production sweep, to check it.
enum RagdollGeometry {
    static func floorDivide(_ dividend: Int, _ divisor: Int) -> Int {
        let quotient = dividend / divisor
        return dividend % divisor < 0 ? quotient - 1 : quotient
    }

    static func cell(_ position: FixedPoint) -> CellPosition {
        CellPosition(x: floorDivide(Int(position.x), 256), y: floorDivide(Int(position.y), 256))
    }

    /// Every cell a straight segment touches, from exact fractions: the cells of
    /// both ends, the cell at the middle of each stretch between two boundary
    /// crossings, and the four cells around a corner it runs through.
    static func touchedCells(from start: FixedPoint, to end: FixedPoint) -> Set<CellPosition> {
        let (startX, startY) = (Int(start.x), Int(start.y))
        let (deltaX, deltaY) = (Int(end.x) - startX, Int(end.y) - startY)
        let (first, last) = (cell(start), cell(end))
        // Times are fractions of `scale`, exact for both axes.
        let scaleX = max(abs(deltaX), 1)
        let scaleY = max(abs(deltaY), 1)
        let scale = scaleX * scaleY
        func lines(_ low: Int, _ high: Int) -> [Int] { low < high ? Array(low + 1...high) : [] }
        var linesX: [Int: Int] = [:]
        for line in lines(min(first.x, last.x), max(first.x, last.x)) {
            linesX[abs(line * 256 - startX) * scaleY] = line
        }
        var linesY: [Int: Int] = [:]
        for line in lines(min(first.y, last.y), max(first.y, last.y)) {
            linesY[abs(line * 256 - startY) * scaleX] = line
        }

        var cells: Set<CellPosition> = [first, last]
        let times = Set(linesX.keys).union(linesY.keys).union([0, scale]).sorted()
        for (time, next) in zip(times, times.dropFirst()) {
            let doubled = time + next
            cells.insert(CellPosition(
                x: floorDivide(startX * 2 * scale + deltaX * doubled, 512 * scale),
                y: floorDivide(startY * 2 * scale + deltaY * doubled, 512 * scale)))
        }
        for (time, lineX) in linesX {
            guard let lineY = linesY[time] else { continue }
            for x in lineX - 1...lineX {
                for y in lineY - 1...lineY {
                    cells.insert(CellPosition(x: x, y: y))
                }
            }
        }
        return cells
    }

    static func distance(_ first: FixedPoint, _ second: FixedPoint) -> Double {
        let x = Double(second.x) - Double(first.x)
        let y = Double(second.y) - Double(first.y)
        return (x * x + y * y).squareRoot()
    }

    /// Q8 distance of `middle` to the left (positive) or right of the line from
    /// `upper` to `lower`.
    static func side(upper: FixedPoint, middle: FixedPoint, lower: FixedPoint) -> Double {
        let line = (x: Double(lower.x) - Double(upper.x), y: Double(lower.y) - Double(upper.y))
        let bend = (x: Double(middle.x) - Double(upper.x), y: Double(middle.y) - Double(upper.y))
        return (line.x * bend.y - line.y * bend.x) / distance(upper, lower)
    }
}

/// A small seeded generator (SplitMix64) for reproducible test data.
struct RagdollTestRandom {
    private var state: UInt64

    init(seed: UInt64) { state = seed }

    mutating func next(in range: ClosedRange<Int>) -> Int {
        state &+= 0x9E37_79B9_7F4A_7C15
        var mixed = state
        mixed = (mixed ^ (mixed >> 30)) &* 0xBF58_476D_1CE4_E5B9
        mixed = (mixed ^ (mixed >> 27)) &* 0x94D0_49BB_1331_11EB
        mixed ^= mixed >> 31
        return range.lowerBound + Int(mixed % UInt64(range.count))
    }
}

extension RagdollBody {
    /// Drives every joint to `pose`, then releases from `anchor` or the cell of
    /// joint 0.
    mutating func launch(from pose: [FixedPoint], anchor: CellPosition? = nil, impulse: FixedPoint,
                         isBlocked: (CellPosition) -> Bool) throws {
        for index in pose.indices { try drive(joint: index, to: pose[index]) }
        try release(from: anchor ?? RagdollGeometry.cell(pose[0]), impulse: impulse, isBlocked: isBlocked)
    }
}

/// Fails when a joint is in a blocked cell. Returns false on failure so callers
/// can stop at the first bad tick.
func assertJointsAreFree(_ body: RagdollBody, _ message: @autoclosure () -> String,
                         isBlocked: (CellPosition) -> Bool,
                         file: StaticString = #filePath, line: UInt = #line) -> Bool {
    for index in body.positions.indices where isBlocked(RagdollGeometry.cell(body.positions[index])) {
        XCTFail("joint \(body.rig.jointNames[index]) at \(body.positions[index]) is in a blocked cell: \(message())",
                file: file, line: line)
        return false
    }
    return true
}
