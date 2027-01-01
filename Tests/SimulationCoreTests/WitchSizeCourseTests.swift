@testable import SimulationCore
import XCTest

/// What the size of the witch's body costs her and what it leaves alone: the
/// damage of a fixed course, and her walk and jump, which stay the same.
final class WitchSizeCourseTests: XCTestCase {
    private static let upperFloorTop = 40
    private static let lowerFloorTop = 10
    private static let ledgeEnd = 140
    private static let start = CellPosition(x: 5, y: 41)

    /// Walks right through a one-row strip of lava, one of acid, a crawler held
    /// in place, and off a ledge 30 cells high. Prints her health after each.
    func testDamageInTheFixedCourse() throws {
        var cells = Self.floor(width: 200, top: Self.lowerFloorTop)
        for x in 0..<Self.ledgeEnd {
            for y in 0...Self.upperFloorTop { cells[CellPosition(x: x, y: y)] = .solid }
        }
        for x in 30..<40 { cells[CellPosition(x: x, y: Self.upperFloorTop)] = .lava }
        for x in 70..<80 { cells[CellPosition(x: x, y: Self.upperFloorTop)] = .acid }
        var run = try CaveRun.authored(seed: 7, width: 200, height: 80, cells: cells, playerPosition: Self.start)
        let crawlerPosition = CellPosition(x: 105, y: Self.upperFloorTop + 1)
        XCTAssertNotNil(run.addCreature(kind: .crawler, at: crawlerPosition))

        let events = [(name: "lava", tick: 55), (name: "acid", tick: 90), (name: "contact", tick: 125),
                      (name: "fall", tick: 165)]
        var health = [run.healthThousandths]
        var traceHash: UInt64 = 0
        for tick in 1...165 {
            if let index = run.creatures.firstIndex(where: { $0.kind == .crawler }) {
                run.testMutateCreature(at: index) { $0.position = crawlerPosition }
            }
            try run.advance(horizontal: 1, jump: false)
            XCTAssertEqual(run.character.position.x, Self.start.x + tick, "tick \(tick)")
            traceHash = fnv1aAppendWord(traceHash, UInt64(run.character.position.x))
            if events.contains(where: { $0.tick == tick }) { health.append(run.healthThousandths) }
        }
        XCTAssertEqual(run.outcome, .playing)
        XCTAssertEqual(run.character.position.y, Self.lowerFloorTop + 1)
        // The count starts once she falls faster than a safe landing, 2 rows down.
        XCTAssertEqual(run.character.lastLandingFallDistance, 28)
        XCTAssertEqual(health.count, events.count + 1)
        for (index, event) in events.enumerated() {
            XCTAssertLessThan(health[index + 1], health[index], event.name)
            print("WITCH_COURSE \(event.name) lost=\(health[index] - health[index + 1]) health=\(health[index + 1])")
        }
        print("WITCH_COURSE x_trace=\(traceHash)")
    }

    /// The peak of a full jump, in cells.
    func testJumpRiseOnFlatGround() throws {
        var run = try CaveRun.authored(seed: 7, width: 64, height: 80, cells: Self.floor(width: 64, top: 10),
                                       playerPosition: CellPosition(x: 30, y: 11))
        try run.advance(horizontal: 0, jump: false)
        XCTAssertTrue(run.character.grounded)
        let floor = run.character.position.y
        var peak = floor
        var landed = false
        for tick in 0..<60 {
            try run.advance(horizontal: 0, jump: tick == 0)
            peak = max(peak, run.character.position.y)
            landed = landed || run.character.landedThisTick
        }
        XCTAssertTrue(landed)
        XCTAssertEqual(run.character.position.y, floor)
        XCTAssertEqual(peak - floor, 19)
        print("WITCH_JUMP rise=\(peak - floor)")
    }

    private static func floor(width: Int, top: Int) -> [CellPosition: Material] {
        var cells: [CellPosition: Material] = [:]
        for x in 0..<width {
            for y in 0...top { cells[CellPosition(x: x, y: y)] = .solid }
        }
        return cells
    }
}
