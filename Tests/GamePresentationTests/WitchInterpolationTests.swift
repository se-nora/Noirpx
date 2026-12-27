import XCTest
@testable import GamePresentation
import SimulationCore

/// The witch is blended between two ticks as one body: every joint, or none.
final class WitchInterpolationTests: XCTestCase {
    private static let alphas: [Float] = [0, 0.25, 0.5, 0.75, 1]
    private static let root = WitchRig.Joint.root.rawValue
    /// A joint that is not the root.
    private static let limb = WitchRig.Joint.allCases.last { $0 != .root }!.rawValue

    /// Left of and below the world origin, so every joint has negative coordinates.
    private let idle = RenderWitch(WitchBody(at: CellPosition(x: -40, y: -60)))

    func testHalfwayPutsEveryJointAtItsMidpoint() throws {
        // Four cells left and an odd distance up; one limb moves farther than the root.
        var previous = shifted(idle, x: 1024, y: -7)
        previous.joints[Self.limb] = FixedPoint(x: idle.joints[Self.limb].x + 1537,
                                                y: idle.joints[Self.limb].y + 3)
        XCTAssertTrue(idle.joints.allSatisfy { $0.x < 0 && $0.y < 0 })

        let drawn = try XCTUnwrap(draw(previous, idle, alpha: 0.5))

        XCTAssertEqual(drawn.joints.count, idle.joints.count)
        for index in idle.joints.indices where index != Self.limb {
            let from = previous.joints[index]
            XCTAssertEqual(drawn.joints[index], FixedPoint(x: from.x - 512, y: from.y + 4), "joint \(index)")
        }
        let limb = previous.joints[Self.limb]
        XCTAssertEqual(drawn.joints[Self.limb], FixedPoint(x: limb.x - 769, y: limb.y - 2),
                       "half a unit rounds away from zero")
    }

    func testAlphaOneDrawsTheCurrentJoints() {
        let previous = shifted(idle, x: 1024, y: -7)
        XCTAssertEqual(draw(previous, idle, alpha: 1), idle)
        XCTAssertEqual(EntityInterpolation.blendedWitch(previous: previous, current: idle, alpha: 1), idle)
    }

    func testRootMoveOver32CellsDrawsCurrentAtEveryAlpha() {
        let limit: Int32 = 32 * 256
        let atLimit: [(Int32, Int32)] = [(limit, 0), (-limit, 0), (0, limit), (0, -limit)]
        for (x, y) in atLimit {
            XCTAssertEqual(draw(shifted(idle, x: x, y: y), idle, alpha: 0.5), shifted(idle, x: x / 2, y: y / 2))
        }
        let overLimit: [(Int32, Int32)] = [(limit + 1, 0), (-limit - 1, 0), (0, limit + 1), (0, -limit - 1)]
        for (x, y) in overLimit {
            for alpha in Self.alphas {
                // Only the root is over the limit: the other joints must stay with it.
                var previous = shifted(idle, x: 256, y: 0)
                previous.joints[Self.root] = FixedPoint(x: idle.joints[Self.root].x + x,
                                                        y: idle.joints[Self.root].y + y)
                XCTAssertEqual(draw(previous, idle, alpha: alpha), idle, "\(x), \(y) at alpha \(alpha)")
            }
        }
        var lowest = idle
        lowest.joints[Self.root] = FixedPoint(x: .min, y: .min)
        var highest = idle
        highest.joints[Self.root] = FixedPoint(x: .max, y: .max)
        XCTAssertEqual(draw(lowest, highest, alpha: 0.5), highest)
    }

    func testLimbMoveOver32CellsStillBlendsWithTheRoot() {
        var previous = shifted(idle, x: 256, y: 0)
        previous.joints[Self.limb] = FixedPoint(x: idle.joints[Self.limb].x + 40 * 256,
                                                y: idle.joints[Self.limb].y)
        var expected = shifted(idle, x: 128, y: 0)
        expected.joints[Self.limb] = FixedPoint(x: idle.joints[Self.limb].x + 20 * 256,
                                                y: idle.joints[Self.limb].y)
        XCTAssertEqual(draw(previous, idle, alpha: 0.5), expected)
    }

    func testCounterChangeDrawsCurrentAtEveryAlpha() {
        var body = WitchBody(at: CellPosition(x: -39, y: -60))
        let previous = RenderWitch(body)
        body.place(at: CellPosition(x: -40, y: -60))
        let current = RenderWitch(body)
        XCTAssertNotEqual(previous.joints, current.joints)
        for alpha in Self.alphas {
            XCTAssertEqual(draw(previous, current, alpha: alpha), current, "alpha \(alpha)")
            XCTAssertEqual(draw(current, previous, alpha: alpha), previous, "alpha \(alpha), lower count")
        }
    }

    func testNoPreviousWitchDrawsCurrent() {
        for alpha in Self.alphas {
            XCTAssertEqual(draw(nil, idle, alpha: alpha), idle, "alpha \(alpha)")
            XCTAssertNil(draw(idle, nil, alpha: alpha), "alpha \(alpha)")
        }
        XCTAssertEqual(EntityInterpolation.blend(previous: nil, current: frame(idle, tick: 10), alpha: 0.5).witch, idle)
    }

    func testFlagsAndFacingComeFromCurrent() {
        let previous = shifted(idle, x: 512, y: 0)
        let current = RenderWitch(joints: idle.joints, facing: .left, isHatWorn: false, isWandHeld: false,
                                  discontinuityCount: idle.discontinuityCount)
        XCTAssertEqual(previous.facing, .right)
        XCTAssertTrue(previous.isHatWorn && previous.isWandHeld)

        let expected = RenderWitch(joints: shifted(idle, x: 256, y: 0).joints, facing: .left, isHatWorn: false,
                                   isWandHeld: false, discontinuityCount: idle.discontinuityCount)
        XCTAssertEqual(draw(previous, current, alpha: 0.5), expected, "a turn still blends")
    }

    // MARK: - The hat off her head

    func testAFlyingHatIsBlendedOnItsOwn() throws {
        // The hat moves while she stands still.
        let previous = hatless(hat(x: 2560, y: 1024))
        let current = hatless(hat(x: 3584, y: 1024 - 7))
        let drawn = try XCTUnwrap(draw(previous, current, alpha: 0.5))
        XCTAssertEqual(drawn.joints, idle.joints)
        XCTAssertEqual(drawn.freeHat, hat(x: 3072, y: 1024 - 4), "half a unit rounds away from zero")
        XCTAssertEqual(draw(previous, current, alpha: 0)?.freeHat, previous.freeHat)
        XCTAssertEqual(draw(previous, current, alpha: 1), current)
    }

    func testAHatThatComesOffIsBlendedFromHerHead() throws {
        // She moves too, so her head's place in the previous tick is the start.
        let previous = shifted(idle, x: -512, y: 0)
        let current = hatless(hat(x: 512, y: 256))
        let drawn = try XCTUnwrap(draw(previous, current, alpha: 0.25)?.freeHat)
        XCTAssertEqual(drawn, hat(x: -256, y: 64))
        XCTAssertEqual(draw(previous, current, alpha: 0)?.freeHat?.joints,
                       WitchRig.hatJoints.map { previous.joints[$0.rawValue] })
        XCTAssertEqual(draw(previous, current, alpha: 1), current)
    }

    /// Without a common flight, no hat is drawn between the two places.
    func testAHatIsNotBlendedAcrossADiscontinuity() {
        let far = hat(x: 5120, y: 2048)
        let replacedHat = hatless(hat(x: 512, y: 256, count: 2))
        let movedWitch = RenderWitch(joints: idle.joints, facing: .right, isHatWorn: false, isWandHeld: true,
                                     discontinuityCount: idle.discontinuityCount + 1, freeHat: hat(x: 512, y: 256))
        for alpha in Self.alphas {
            XCTAssertEqual(draw(hatless(far), idle, alpha: alpha), idle, "put back, alpha \(alpha)")
            XCTAssertEqual(draw(hatless(far), replacedHat, alpha: alpha), replacedHat, "off anew, alpha \(alpha)")
            XCTAssertEqual(draw(hatless(far), movedWitch, alpha: alpha), movedWitch, "she was placed, alpha \(alpha)")
            XCTAssertEqual(draw(hatless(nil), hatless(far), alpha: alpha), hatless(far), "from no hat, alpha \(alpha)")
        }
    }

    // MARK: - Helpers

    /// Her worn hat moved by (`x`, `y`) Q8, as a hat of its own.
    private func hat(x: Int32, y: Int32, count: UInt64 = 1) -> RenderFreeHat {
        RenderFreeHat(joints: WitchRig.hatJoints.map {
            FixedPoint(x: idle.joints[$0.rawValue].x + x, y: idle.joints[$0.rawValue].y + y)
        }, facing: .right, discontinuityCount: count)
    }

    private func hatless(_ hat: RenderFreeHat?) -> RenderWitch {
        RenderWitch(joints: idle.joints, facing: .right, isHatWorn: false, isWandHeld: true,
                    discontinuityCount: idle.discontinuityCount, freeHat: hat)
    }

    private func shifted(_ witch: RenderWitch, x: Int32, y: Int32) -> RenderWitch {
        var copy = witch
        copy.joints = witch.joints.map { FixedPoint(x: $0.x + x, y: $0.y + y) }
        return copy
    }

    private func frame(_ witch: RenderWitch?, tick: UInt64) -> RenderFrame {
        RenderFrame(materialDirtyRects: [], creatures: [], particleEmitters: [], lightSources: [],
                    camera: CameraData(targetCenter: .zero), tick: tick, witch: witch)
    }

    /// The witch of the frame drawn between two consecutive ticks.
    private func draw(_ previous: RenderWitch?, _ current: RenderWitch?, alpha: Float) -> RenderWitch? {
        EntityInterpolation.blend(previous: frame(previous, tick: 9), current: frame(current, tick: 10),
                                  alpha: alpha).witch
    }
}
