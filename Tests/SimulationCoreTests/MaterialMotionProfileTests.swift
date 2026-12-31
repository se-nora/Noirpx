import XCTest
@testable import SimulationCore

/// Pins which materials carry vertical motion, how the resolver moves them and
/// which stored values a save accepts. The literals are never read back from
/// the catalog.
final class MaterialMotionProfileTests: XCTestCase {
    private struct Row {
        let material: Material
        let gravityStepQ8: Int32
        let terminalVelocityQ8: Int32
        let maximumStepsPerTick: Int
        let acceptedVelocityQ8: ClosedRange<Int32>
    }

    /// Materials missing from this table carry no motion.
    private static let rows: [Row] = [
        Row(material: .sand, gravityStepQ8: -128, terminalVelocityQ8: -512,
            maximumStepsPerTick: 2, acceptedVelocityQ8: -512...0),
        Row(material: .water, gravityStepQ8: -128, terminalVelocityQ8: -768,
            maximumStepsPerTick: 3, acceptedVelocityQ8: -768...0),
        Row(material: .steam, gravityStepQ8: 128, terminalVelocityQ8: 1024,
            maximumStepsPerTick: 4, acceptedVelocityQ8: 0...1024)
    ]

    private static let source = CellPosition(x: 10, y: 10)

    private static func row(for material: Material) -> Row? {
        rows.first { $0.material == material }
    }

    /// Resolves one cell in an open column, hot enough that steam stays steam.
    private func resolve(
        _ material: Material, velocityY: Int32, remainder: Int32 = 0,
        fallbackAction: () -> MaterialAction = { MaterialAction() }
    ) -> MaterialAction {
        MaterialVelocityResolver.resolve(
            material: material,
            source: Self.source,
            velocity: MaterialMotionState(velocityYQ8: velocityY, travelRemainderQ8: remainder),
            destinations: [],
            fallbackAction: fallbackAction,
            direction: 1,
            maximumY: 100,
            canVisit: { _ in true },
            materialAt: { _ in .empty },
            verticalMaterialAt: { _ in .empty },
            moved: .empty,
            thermal: { _ in ThermalCellState(temperature: 1000) },
            rng: { false }
        )
    }

    private func assertSingleMotionWrite(
        _ action: MaterialAction, _ expected: MaterialMotionState,
        _ material: Material, file: StaticString = #filePath, line: UInt = #line
    ) {
        XCTAssertNil(action.verticalMove, "\(material)", file: file, line: line)
        XCTAssertEqual(action.motionWrites.map(\.0), [Self.source], "\(material)", file: file, line: line)
        XCTAssertEqual(action.motionWrites.map(\.1), [expected], "\(material)", file: file, line: line)
    }

    func testEveryProfileMatchesTheLiteralTable() {
        for material in Material.allCases {
            let profile = material.properties.motion
            guard let row = Self.row(for: material) else {
                XCTAssertNil(profile, "\(material)")
                continue
            }
            guard let profile else {
                XCTFail("\(material) has no motion profile")
                continue
            }
            XCTAssertEqual(profile.gravity.rawValue, Int(row.gravityStepQ8.signum()), "\(material)")
            XCTAssertEqual(profile.terminalVelocityQ8, row.terminalVelocityQ8, "\(material)")
            XCTAssertEqual(profile.maximumStepsPerTick, row.maximumStepsPerTick, "\(material)")
            XCTAssertEqual(profile.velocityRangeQ8, row.acceptedVelocityQ8, "\(material)")
            XCTAssertLessThanOrEqual(
                profile.maximumStepsPerTick, PhasedChunkTable.maximumReach, "\(material)")
        }
    }

    func testGravityAcceleratesACellAtRest() {
        for material in Material.allCases {
            guard let row = Self.row(for: material) else { continue }
            let action = resolve(material, velocityY: 0)
            assertSingleMotionWrite(
                action,
                MaterialMotionState(velocityYQ8: row.gravityStepQ8, travelRemainderQ8: row.gravityStepQ8),
                material)
        }
    }

    func testTerminalSpeedAndStepCapBoundOneTickOfTravel() {
        for material in Material.allCases {
            guard let row = Self.row(for: material) else { continue }
            let stepDirection = Int(row.gravityStepQ8.signum())
            // More than valid state holds: stored remainders never reach the cap.
            let action = resolve(
                material, velocityY: row.terminalVelocityQ8,
                remainder: row.gravityStepQ8.signum() * 1024)
            guard let move = action.verticalMove else {
                XCTFail("\(material) did not move")
                continue
            }
            XCTAssertEqual(move.stepCount, row.maximumStepsPerTick, "\(material)")
            XCTAssertEqual(move.direction, stepDirection, "\(material)")
            XCTAssertEqual(
                move.destination,
                CellPosition(x: Self.source.x, y: Self.source.y + stepDirection * row.maximumStepsPerTick),
                "\(material)")
            XCTAssertEqual(move.motion.velocityYQ8, row.terminalVelocityQ8, "\(material)")
        }
    }

    func testMaterialWithoutAProfileRunsOnlyItsFallback() {
        let marker = CellPosition(x: 7, y: 7)
        for material in Material.allCases where Self.row(for: material) == nil {
            var fallbackCalls = 0
            let action = resolve(material, velocityY: 0, fallbackAction: {
                fallbackCalls += 1
                return MaterialAction(moved: [marker])
            })
            XCTAssertEqual(fallbackCalls, 1, "\(material)")
            XCTAssertEqual(action.moved, [marker], "\(material)")
            XCTAssertNil(action.verticalMove, "\(material)")
            XCTAssertTrue(action.motionWrites.isEmpty, "\(material)")
        }
    }

    func testTerminalClampDoesNotPullAWrongSignVelocityToZero() {
        let cases: [(material: Material, velocity: Int32, expected: Int32)] = [
            (.sand, 300, 172), (.water, 300, 172), (.steam, -300, -172)
        ]
        for testCase in cases {
            let action = resolve(testCase.material, velocityY: testCase.velocity)
            assertSingleMotionWrite(
                action,
                MaterialMotionState(velocityYQ8: testCase.expected, travelRemainderQ8: testCase.expected),
                testCase.material)
        }
    }

    func testSaveBoundsMatchEachMaterial() {
        for material in Material.allCases {
            func accepts(_ velocity: Int32, _ remainder: Int32) -> Bool {
                SaveCodec.isValidMotion(material, velocity: velocity, remainder: remainder)
            }
            XCTAssertTrue(accepts(0, 0), "\(material)")
            guard let row = Self.row(for: material) else {
                for (velocity, remainder) in [(1, 0), (-1, 0), (0, 1), (0, -1)] {
                    XCTAssertFalse(
                        accepts(Int32(velocity), Int32(remainder)),
                        "\(material) \(velocity) \(remainder)")
                }
                continue
            }
            let velocities = row.acceptedVelocityQ8
            XCTAssertTrue(accepts(velocities.lowerBound, 0), "\(material)")
            XCTAssertTrue(accepts(velocities.upperBound, 0), "\(material)")
            XCTAssertFalse(accepts(velocities.lowerBound - 1, 0), "\(material)")
            XCTAssertFalse(accepts(velocities.upperBound + 1, 0), "\(material)")
            XCTAssertTrue(accepts(0, -255), "\(material)")
            XCTAssertTrue(accepts(0, 255), "\(material)")
            XCTAssertFalse(accepts(0, -256), "\(material)")
            XCTAssertFalse(accepts(0, 256), "\(material)")
        }
    }
}
