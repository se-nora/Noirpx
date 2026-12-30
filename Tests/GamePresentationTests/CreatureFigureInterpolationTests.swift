import XCTest
@testable import GamePresentation
@testable import SimulationCore

/// A creature's joints are blended between two ticks as one body: every joint, or none.
final class CreatureFigureInterpolationTests: XCTestCase {
    private static let position = CellPosition(x: -40, y: -60)

    func testHalfwayPutsEveryJointAtItsMidpoint() {
        for kind in Creature.Kind.allCases {
            let previous = creature(kind, at: Self.position)
            let current = creature(kind, at: CellPosition(x: -37, y: -61))
            let drawn = draw([previous], [current], alpha: 0.5)[0]
            XCTAssertEqual(drawn.joints, previous.joints.map { $0 + FixedPoint(x: 384, y: -128) }, "\(kind)")
            XCTAssertEqual(drawn.position, current.position, "only the joints are blended")
        }
    }

    func testTheEndsAreThePublishedPoses() {
        let previous = creature(.crawler, at: Self.position)
        let current = creature(.crawler, at: CellPosition(x: -37, y: -61))
        XCTAssertEqual(draw([previous], [current], alpha: 0)[0].joints, previous.joints)
        for alpha: Float in [1, .nan, 2] {
            XCTAssertEqual(draw([previous], [current], alpha: alpha), [current])
        }
    }

    func testATurnDrawsTheCurrentPoseExceptForAWorm() {
        for kind in Creature.Kind.allCases {
            let previous = creature(kind, at: Self.position, facing: 1)
            let current = creature(kind, at: CellPosition(x: -42, y: -60), facing: -1)
            let drawn = draw([previous], [current], alpha: 0.5)[0]
            if CreatureAnatomy.anatomy(for: kind).plan == .worm {
                let midpoints = zip(previous.joints, current.joints).map {
                    FixedPoint(x: ($0.x + $1.x) / 2, y: ($0.y + $1.y) / 2)
                }
                XCTAssertEqual(drawn.joints, midpoints, "\(kind)")
                XCTAssertNotEqual(drawn.joints, current.joints, "\(kind)")
            } else {
                XCTAssertEqual(drawn, current, "\(kind)")
            }
        }
    }

    func testARootJumpOver32CellsDrawsTheCurrentPose() {
        for kind in [Creature.Kind.crawler, .smallWorm] {
            for (x, y) in [(32, 0), (-32, 0), (0, 32), (0, -32)] {
                let current = creature(kind, at: Self.position)
                let near = creature(kind, at: CellPosition(x: Self.position.x + x, y: Self.position.y + y))
                XCTAssertEqual(draw([near], [current], alpha: 0.5)[0].joints,
                               current.joints.map { $0 + FixedPoint(x: Int32(128 * x), y: Int32(128 * y)) })
                let far = creature(kind, at: CellPosition(x: Self.position.x + x + x.signum(),
                                                          y: Self.position.y + y + y.signum()))
                XCTAssertEqual(draw([far], [current], alpha: 0.5), [current])
            }
        }
    }

    func testCreaturesAreMatchedByIdAndKind() {
        let moved = CellPosition(x: -38, y: -60)
        let previous = [creature(.crawler, id: 2, at: Self.position), creature(.crawler, id: 4, at: Self.position),
                        creature(.crawler, id: 7, at: Self.position), creature(.crawler, id: 9, at: Self.position)]
        let current = [creature(.crawler, id: 1, at: moved), creature(.crawler, id: 4, at: moved),
                       creature(.basher, id: 7, at: moved), creature(.crawler, id: 8, at: moved),
                       creature(.crawler, id: 9, at: moved)]
        let drawn = draw(previous, current, alpha: 0.5)
        XCTAssertEqual(drawn.map(\.id), [1, 4, 7, 8, 9])
        for index in [0, 2, 3] { XCTAssertEqual(drawn[index], current[index]) }
        for index in [1, 4] {
            XCTAssertEqual(drawn[index].joints, current[index].joints.map { $0 + FixedPoint(x: -256, y: 0) })
        }
    }

    func testAnotherJointCountDrawsTheCurrentPose() {
        var previous = creature(.crawler, at: Self.position)
        previous.joints.removeLast()
        let current = creature(.crawler, at: CellPosition(x: -38, y: -60))
        XCTAssertEqual(draw([previous], [current], alpha: 0.5), [current])
    }

    func testWithoutAnOlderFrameTheCurrentPosesAreDrawn() {
        let current = frame([creature(.crawler, at: Self.position)], tick: 10)
        let other = [creature(.crawler, at: CellPosition(x: -38, y: -60))]
        XCTAssertEqual(current.drawnCreatures(previous: nil, alpha: 0.5), current.creatures)
        for tick in [UInt64(10), 11] {
            XCTAssertEqual(current.drawnCreatures(previous: frame(other, tick: tick), alpha: 0.5), current.creatures)
        }
    }

    func testTheBuilderPublishesPoseFacingAndFrost() {
        for kind in Creature.Kind.allCases {
            var frozen = Creature(id: 1, kind: kind, position: Self.position, direction: -1)
            frozen.statuses[.frozen] = StatusEffect(status: .frozen, remainingTicks: 30, source: .materialIce, potency: 1)
            var walking = Creature(id: 2, kind: kind, position: Self.position, direction: 1)
            walking.state = .chase
            walking.velocity = SIMD2(1, 0)
            var tracking = CreatureAnimationTracking()
            let creatures = CreatureFigureFixture.frame([walking, frozen], tick: 5, tracking: &tracking).creatures
            XCTAssertEqual(creatures.map(\.joints), [frozen, walking].map(CreatureFigureFixture.pose), "\(kind)")
            XCTAssertEqual(creatures.map(\.facing), [-1, 1])
            XCTAssertEqual(creatures.map(\.isFrozen), [true, false])
        }
    }

    // MARK: - Helpers

    private func creature(_ kind: Creature.Kind, id: UInt64 = 1, at position: CellPosition,
                          facing: Int = 1) -> RenderCreature {
        RenderCreature(id: id, position: position, kind: kind, velocity: .zero, animationState: .idle,
                       animationEntryTick: 0, facing: facing, hitFlashTicks: 0,
                       joints: CreatureFigureFixture.restingJoints(of: kind, at: position, facing: facing),
                       isFrozen: false)
    }

    private func frame(_ creatures: [RenderCreature], tick: UInt64) -> RenderFrame {
        RenderFrame(creatures: creatures, particleEmitters: [], lightSources: [],
                    camera: CameraData(targetCenter: .zero), tick: tick, projectiles: [], debris: [],
                    blastFlash: BlastFlash(cells: [], tick: 0))
    }

    private func draw(_ previous: [RenderCreature], _ current: [RenderCreature], alpha: Float) -> [RenderCreature] {
        frame(current, tick: 11).drawnCreatures(previous: frame(previous, tick: 10), alpha: alpha)
    }
}
