import XCTest
@testable import SimBenchmark
@testable import SimulationCore

/// Posing a creature into a caller-owned buffer creates no array, and the pose
/// code stays integer and self-contained.
final class CreatureMotionAllocationTests: XCTestCase {
    /// Every kind in every state, moving, hopping and hit.
    private static func creatures() -> [Creature] {
        Creature.Kind.allCases.flatMap { kind in
            Creature.State.allCases.flatMap { state in
                (0..<8).map { index in
                    var creature = CreaturePoseSupport.creature(kind, state, direction: index % 2 == 0 ? 1 : -1)
                    (creature.phase, creature.movementPhase) = (7 * index, index - 5)
                    creature.velocity = SIMD2(Int32(creature.direction), 0)
                    creature.windUpRemaining = index
                    creature.hitFlashTicksRemaining = index % 3
                    return creature
                }
            }
        }
    }

    /// The measured calls. `while` rather than `for ... in`, which can allocate
    /// per iteration in Debug.
    private static func run(_ creatures: [Creature], into buffers: inout [[FixedPoint]]) {
        var index = 0
        while index < creatures.count {
            CreatureMotion.writeWorldPose(of: creatures[index], into: &buffers[index])
            index += 1
        }
    }

    func testWriteWorldPoseDoesNotAllocate() throws {
        let meter = try AllocationMeter()
        defer { meter.remove() }
        let creatures = Self.creatures()
        let empty = creatures.map {
            [FixedPoint](repeating: .zero, count: CreatureAnatomy.anatomy(for: $0.kind).joints.count)
        }
        var warmUp = empty.map { $0.map { $0 } }
        Self.run(creatures, into: &warmUp)

        var buffers = empty.map { $0.map { $0 } }
        let count = try meter.count { Self.run(creatures, into: &buffers) }

        XCTAssertEqual(count.callingThread, 0)
        XCTAssertEqual(buffers, warmUp)
        XCTAssertFalse(buffers.contains { $0.allSatisfy { $0 == .zero } })
    }

    func testPoseSourcesUseOnlyIntegers() throws {
        let entities = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Sources/SimulationCore/Entities")
        for file in ["CreatureAnatomy", "CreatureAnatomyBuilder", "CreatureBodyPlan", "CreatureFigure", "CreatureGait",
                     "CreatureGlide", "CreatureLeg", "CreatureLimb", "CreatureManner", "CreatureMotion", "CreaturePartRole",
                     "CreaturePoseRule", "CreaturePosture", "CreatureStrength", "IntegerAngle"] {
            let source = try String(contentsOf: entities.appendingPathComponent("\(file).swift"),
                                    encoding: .utf8)
            for word in ["Float", "Double", "CGFloat", "Date", "random", "import "] {
                XCTAssertFalse(source.contains(word), "\(file).swift contains '\(word)'")
            }
        }
    }
}
