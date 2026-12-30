@testable import GamePresentation
@testable import SimulationCore
import XCTest

/// The figure of a creature that winds up lights its outline and tints its body
/// toward yellow, more with every tick, and shows that beside every other state.
final class CreatureWindUpCueTests: XCTestCase {
    private typealias Pictures = CreatureFigurePictures

    private static let windUpKinds = Creature.Kind.allCases.filter { species(for: $0).windUpTicks > 0 }
    private static let cueColor = SIMD4<UInt8>(255, 224, 80, 0)
    private static let plainOutline = SIMD4<UInt8>(12, 9, 17, FigureCanvas.litAlpha)

    /// What the cue looks like on one tick: the outline, and the body's share of `cueColor`.
    private struct Look {
        let outline: SIMD4<UInt8>
        let bodyShare: Int
    }

    private static let lastLook = Look(outline: SIMD4(255, 224, 80, FigureCanvas.glowAlpha), bodyShare: 140)

    /// By length of the wind-up.
    private static let firstLooks = [
        3: Look(outline: SIMD4(173, 152, 59, FigureCanvas.glowAlpha), bodyShare: 73),
        4: Look(outline: SIMD4(164, 143, 56, FigureCanvas.glowAlpha), bodyShare: 65),
        8: Look(outline: SIMD4(149, 130, 52, FigureCanvas.glowAlpha), bodyShare: 52),
    ]

    // MARK: - Creatures

    private func source(_ kind: Creature.Kind, remaining: Int, facing: Int = 1) throws -> Creature {
        var creature = try XCTUnwrap(Pictures.creature(kind, .windUp, facing: facing))
        creature.windUpRemaining = remaining
        return creature
    }

    private func windingUp(_ kind: Creature.Kind, remaining: Int, facing: Int = 1) throws -> RenderCreature {
        try XCTUnwrap(Pictures.published(try source(kind, remaining: remaining, facing: facing)))
    }

    /// `creature` in the same pose with other colours.
    private func copy(_ creature: RenderCreature, windUpProgress: Int, hitFlashTicks: UInt8 = 0,
                      isFrozen: Bool = false) -> RenderCreature {
        RenderCreature(id: creature.id, position: creature.position, kind: creature.kind,
                       animationState: creature.animationState, facing: creature.facing,
                       hitFlashTicks: hitFlashTicks, joints: creature.joints, isFrozen: isFrozen,
                       windUpProgress: windUpProgress)
    }

    /// The pixels of the 16 by 16 cells round `creature`: the same ones for every
    /// creature at the same position.
    private func pixels(_ creature: RenderCreature) -> [SIMD4<UInt8>] {
        let bytes = Pictures.window(creature, origin: CellPosition(x: creature.position.x - 5, y: creature.position.y - 4))
        return stride(from: 0, to: bytes.count, by: 4).map {
            SIMD4(bytes[$0], bytes[$0 + 1], bytes[$0 + 2], bytes[$0 + 3])
        }
    }

    // MARK: - The look

    func testTheFirstAndTheLastTickDifferFromIdleAttackAndTheSamePoseWithoutTheCue() throws {
        XCTAssertFalse(Self.windUpKinds.isEmpty)
        for kind in Self.windUpKinds {
            for facing in [1, -1] {
                let idle = try XCTUnwrap(Pictures.published(try XCTUnwrap(Pictures.creature(kind, .idle, facing: facing))))
                let attack = try XCTUnwrap(Pictures.published(try XCTUnwrap(Pictures.creature(kind, .attack, facing: facing))))
                for remaining in [species(for: kind).windUpTicks, 1] {
                    let label = "\(kind) facing \(facing), \(remaining) left"
                    let creature = try windingUp(kind, remaining: remaining, facing: facing)
                    XCTAssertEqual([idle.position, attack.position], [creature.position, creature.position], label)
                    let drawn = pixels(creature)
                    XCTAssertNotEqual(drawn, pixels(idle), label)
                    XCTAssertNotEqual(drawn, pixels(attack), label)
                    XCTAssertNotEqual(drawn, pixels(copy(creature, windUpProgress: 0)), label)
                }
            }
        }
    }

    func testTheOutlineGlowsAndTheBodyIsTintedMoreTowardTheStrike() throws {
        for kind in Self.windUpKinds {
            let length = species(for: kind).windUpTicks
            let first = try XCTUnwrap(Self.firstLooks[length], "\(kind)")
            for (remaining, look) in [(length, first), (1, Self.lastLook)] {
                let creature = try windingUp(kind, remaining: remaining)
                let expected = pixels(copy(creature, windUpProgress: 0)).map { plain in
                    if plain == Self.plainOutline { return look.outline }
                    guard plain.w != FigureCanvas.emptyAlpha else { return plain }
                    return CreatureFigurePlan.mixed(plain, toward: Self.cueColor, share: look.bodyShare)
                }
                let drawn = pixels(creature)
                XCTAssertGreaterThan(drawn.filter { $0 == look.outline }.count, 20, "\(kind), \(remaining) left")
                XCTAssertTrue(drawn == expected, "\(kind), \(remaining) left")
            }
        }
    }

    // MARK: - Beside a hit and ice

    func testCueFlashIceAndTheirPairsAllDiffer() throws {
        for kind in Self.windUpKinds {
            for remaining in [species(for: kind).windUpTicks, 1] {
                let cue = try windingUp(kind, remaining: remaining)
                let looks = [
                    ("plain", pixels(copy(cue, windUpProgress: 0))),
                    ("cue", pixels(cue)),
                    ("flash", pixels(copy(cue, windUpProgress: 0, hitFlashTicks: 3))),
                    ("ice", pixels(copy(cue, windUpProgress: 0, isFrozen: true))),
                    ("cue and flash", pixels(copy(cue, windUpProgress: cue.windUpProgress, hitFlashTicks: 3))),
                    ("cue and ice", pixels(copy(cue, windUpProgress: cue.windUpProgress, isFrozen: true))),
                ]
                for (index, first) in looks.enumerated() {
                    for second in looks[(index + 1)...] {
                        XCTAssertFalse(first.1 == second.1, "\(kind), \(remaining) left: \(first.0) is \(second.0)")
                    }
                }
            }
        }
    }

    /// A hit or ice takes the body, never the warning round it.
    func testTheOutlineKeepsTheCueOverAFlashAndIce() throws {
        for kind in Self.windUpKinds {
            let cue = try windingUp(kind, remaining: 1)
            let plain = pixels(copy(cue, windUpProgress: 0))
            for (hitFlashTicks, isFrozen) in [(UInt8(3), false), (0, true), (3, true)] {
                let label = "\(kind), flash \(hitFlashTicks), frozen \(isFrozen)"
                let body = pixels(copy(cue, windUpProgress: 0, hitFlashTicks: hitFlashTicks, isFrozen: isFrozen))
                let both = pixels(copy(cue, windUpProgress: 256, hitFlashTicks: hitFlashTicks, isFrozen: isFrozen))
                let expected = zip(plain, body).map { $0 == Self.plainOutline ? Self.lastLook.outline : $1 }
                XCTAssertTrue(both == expected, label)
                if hitFlashTicks > 0 {
                    let white = SIMD4<UInt8>(255, 255, 255, FigureCanvas.litAlpha)
                    XCTAssertGreaterThan(both.filter { $0 == white }.count, 20, label)
                    XCTAssertTrue(both.allSatisfy {
                        $0.w == FigureCanvas.emptyAlpha || $0 == white || $0 == Self.lastLook.outline
                    }, label)
                }
            }
        }
    }

    // MARK: - From frame to frame

    func testTheCueStartsAndEndsOnItsTick() throws {
        for kind in Self.windUpKinds {
            let length = species(for: kind).windUpTicks
            let idle = try XCTUnwrap(Pictures.creature(kind, .idle, facing: 1))
            let attack = try XCTUnwrap(Pictures.creature(kind, .attack, facing: 1))
            var tracking = CreatureAnimationTracking()
            let before = CreatureFigureFixture.frame([idle], tick: 100, tracking: &tracking)
            let first = CreatureFigureFixture.frame([try source(kind, remaining: length)], tick: 101, tracking: &tracking)
            let last = CreatureFigureFixture.frame([try source(kind, remaining: 1)], tick: 102, tracking: &tracking)
            var after = [CreatureFigureFixture.frame([attack], tick: 103, tracking: &tracking)]
            tracking = CreatureAnimationTracking()
            _ = CreatureFigureFixture.frame([try source(kind, remaining: 1)], tick: 102, tracking: &tracking)
            after.append(CreatureFigureFixture.frame([idle], tick: 103, tracking: &tracking))

            for alpha: Float in [0, 0.5, 1] {
                let label = "\(kind), alpha \(alpha)"
                let started = try XCTUnwrap(first.drawnCreatures(previous: before, alpha: alpha).first)
                XCTAssertEqual(started.windUpProgress, 256 / length, label)
                XCTAssertTrue(pixels(started).contains(try XCTUnwrap(Self.firstLooks[length]).outline), label)
                let built = try XCTUnwrap(last.drawnCreatures(previous: first, alpha: alpha).first)
                XCTAssertEqual(built.windUpProgress, 256, label)
                for frame in after {
                    let ended = try XCTUnwrap(frame.drawnCreatures(previous: last, alpha: alpha).first)
                    XCTAssertEqual(ended.windUpProgress, 0, label)
                    let drawn = pixels(ended)
                    XCTAssertTrue(drawn.contains(Self.plainOutline), label)
                    XCTAssertFalse(drawn.contains(Self.lastLook.outline), label)
                }
            }
        }
    }

    /// `RenderCreature.animationState` hides a wind-up behind a hit; the progress does not.
    func testAHitCreatureStillPublishesItsProgress() throws {
        for kind in Self.windUpKinds {
            var creature = try source(kind, remaining: 1)
            creature.hitFlashTicksRemaining = Creature.hitFlashDurationTicks
            let published = try XCTUnwrap(Pictures.published(creature))
            XCTAssertEqual(published.animationState, .hurt)
            XCTAssertEqual(published.windUpProgress, 256, "\(kind)")
        }
    }

    func testEveryOtherStateHasNoCueAndTheColoursOfTheKind() throws {
        for kind in Creature.Kind.allCases {
            for act in Pictures.Act.allCases where act != .windUp {
                let creature = try XCTUnwrap(Pictures.published(try XCTUnwrap(Pictures.creature(kind, act, facing: 1))))
                XCTAssertEqual(creature.windUpProgress, 0, "\(kind) \(act)")
                guard ![.flash, .frozen].contains(act) else { continue }
                let own = Set(CreatureFigurePlan.plan(for: kind).normal)
                let picture = Pictures.draw(creature)
                XCTAssertTrue(picture.painted.allSatisfy { own.contains(picture.rgba(column: $0.x, row: $0.y)) },
                              "\(kind) \(act)")
            }
        }
    }
}
