import XCTest
@testable import GamePresentation
@testable import SimulationCore

/// The figure pictures of all kinds, from joints as frames publish them.
final class CreatureFigureTests: XCTestCase {
    private typealias Pictures = CreatureFigurePictures

    private static let outline = SIMD3<UInt8>(12, 9, 17)

    private func published(_ kind: Creature.Kind, _ act: Pictures.Act, facing: Int) throws -> RenderCreature? {
        guard let creature = Pictures.creature(kind, act, facing: facing) else { return nil }
        return try XCTUnwrap(Pictures.published(Pictures.coiled(creature)), "\(kind) \(act)")
    }

    private func idle(_ kind: Creature.Kind, facing: Int = 1) throws -> RenderCreature {
        try XCTUnwrap(published(kind, .idle, facing: facing))
    }

    /// `creature` in the same pose in another state.
    private func copy(_ creature: RenderCreature, state: CreatureAnimationState? = nil, hitFlashTicks: UInt8 = 0,
                      joints: [FixedPoint]? = nil, isFrozen: Bool = false) -> RenderCreature {
        RenderCreature(id: creature.id, position: creature.position, kind: creature.kind,
                       animationState: state ?? creature.animationState, facing: creature.facing,
                       hitFlashTicks: hitFlashTicks, joints: joints ?? creature.joints, isFrozen: isFrozen,
                       windUpProgress: creature.windUpProgress)
    }

    // MARK: - Silhouettes

    /// The painted pixels, moved so that the lower corner of their bounds on the
    /// left (or the right) is the origin.
    private func mask(_ picture: Pictures.Picture, isAlignedRight: Bool = false,
                      isMirrored: Bool = false) -> Set<SIMD2<Int>> {
        let painted = picture.painted.map { SIMD2(isMirrored ? -$0.x : $0.x, $0.y) }
        let columns = painted.map(\.x), rows = painted.map(\.y)
        guard let left = columns.min(), let right = columns.max(), let bottom = rows.max() else { return [] }
        let corner = SIMD2(isAlignedRight ? right : left, bottom)
        return Set(painted.map { $0 &- corner })
    }

    /// The pixels that only one of two masks covers, per cent of the larger mask;
    /// the smaller of the values with the left and with the right bounds aligned.
    private func difference(_ first: (left: Set<SIMD2<Int>>, right: Set<SIMD2<Int>>),
                            _ second: (left: Set<SIMD2<Int>>, right: Set<SIMD2<Int>>)) -> Int {
        let area = max(first.left.count, second.left.count)
        let differing = min(first.left.symmetricDifference(second.left).count,
                            first.right.symmetricDifference(second.right).count)
        return 100 * differing / max(area, 1)
    }

    func testNoTwoKindsHaveTheSameSilhouette() throws {
        for facing in [1, -1] {
            let masks = try Creature.Kind.allCases.map { kind in
                let picture = Pictures.draw(try idle(kind, facing: facing))
                return (kind: kind, mask: (left: mask(picture), right: mask(picture, isAlignedRight: true)))
            }
            for (index, first) in masks.enumerated() {
                for second in masks[(index + 1)...] {
                    let share = difference(first.mask, second.mask)
                    XCTAssertGreaterThanOrEqual(share, 12, "\(first.kind) and \(second.kind), facing \(facing)")
                }
            }
        }
    }

    func testEveryKindIsOnePieceInEveryAct() throws {
        for kind in Creature.Kind.allCases {
            for act in Pictures.Act.allCases {
                for facing in [1, -1] {
                    guard let creature = try published(kind, act, facing: facing) else {
                        XCTAssertEqual(act, .windUp)
                        XCTAssertEqual(species(for: kind).windUpTicks, 0)
                        continue
                    }
                    let painted = Set(Pictures.draw(creature).painted)
                    var reached: Set<SIMD2<Int>> = []
                    var open = Array(painted.prefix(1))
                    while let pixel = open.popLast() {
                        guard painted.contains(pixel), reached.insert(pixel).inserted else { continue }
                        for step in [SIMD2(1, 0), SIMD2(-1, 0), SIMD2(0, 1), SIMD2(0, -1)] {
                            open.append(pixel &+ step)
                        }
                    }
                    XCTAssertGreaterThan(painted.count, 40, "\(kind) \(act) facing \(facing)")
                    XCTAssertEqual(reached.count, painted.count, "\(kind) \(act) facing \(facing) falls apart")
                }
            }
        }
    }

    /// The light stays on the upper left and pixels round by position, so only the
    /// covered area mirrors, and only up to its edge pixels.
    func testFacingLeftMirrorsTheCoveredArea() throws {
        for kind in Creature.Kind.allCases {
            let right = mask(Pictures.draw(try idle(kind)))
            let left = mask(Pictures.draw(try idle(kind, facing: -1)), isMirrored: true)
            let share = 100 * right.symmetricDifference(left).count / max(right.count, 1)
            XCTAssertLessThanOrEqual(share, 12, "\(kind)")
        }
    }

    // MARK: - Ground

    /// `kind` on the ground, over what lowers and tilts its body: what it is doing
    /// and for how long, the velocity of its last step, where it is in a stride,
    /// the steps up to a hop and the landing, the wind-up, a hit and the phase.
    private func standing(_ kind: Creature.Kind, facing: Int) -> [Creature] {
        let entry = species(for: kind)
        let anatomy = CreatureAnatomy.anatomy(for: kind)
        let isHopper = anatomy.plan == .hopper
        let columns = 60...(60 + (anatomy.manner.stride + 255) / 256)
        var creatures: [Creature] = []
        for state in Creature.State.allCases where state != .dead {
            guard state != .windingUp || entry.windUpTicks > 0 else { continue }
            var steps = (isHopper ? Array(0..<entry.moveInterval) : [0]).map { (velocity: SIMD2<Int32>.zero, step: $0) }
            // The velocity stays through a change of state.
            steps.append((SIMD2(Int32(facing), 0), 0))
            // A wind-up counts down as the state ticks count up.
            var times = [0, 1, 3, 4, 7, 40].map { (state: $0, windUp: 0) }
            if state == .windingUp {
                let length = entry.windUpTicks
                times = (0..<length).map { (state: $0, windUp: length - $0) }
            }
            for (velocity, step) in steps {
                for (stateTicks, windUp) in times {
                    for hitFlash in [0, Creature.hitFlashDurationTicks] {
                        for column in columns {
                            for phase in stride(from: 0, to: 256, by: 23) {
                                var creature = Creature(id: 1, kind: kind, position: CellPosition(x: column, y: 40),
                                                        direction: facing)
                                (creature.state, creature.stateTicks, creature.phase) = (state, stateTicks, phase)
                                (creature.velocity, creature.movementPhase) = (velocity, step)
                                (creature.windUpRemaining, creature.hitFlashTicksRemaining) = (windUp, hitFlash)
                                creatures.append(creature)
                            }
                        }
                    }
                }
            }
        }
        return creatures
    }

    /// The outline is one pixel wide all round, so a body that reaches one pixel
    /// into the ground is outlined in the second.
    func testNoStandingFigureSinksIntoTheGround() {
        var rasterizer = CreatureFigureRasterizer()
        var pixels = [UInt8](repeating: 0, count: FigureCanvas.byteCount)
        let cellsBelow = 6
        let rowBytes = 4 * FigureCanvas.width
        for kind in Creature.Kind.allCases where CreatureAnatomy.anatomy(for: kind).plan != .worm {
            var deepest = (depth: Int.min, label: "")
            for facing in [1, -1] {
                // Many situations share a pose, and one picture of it is enough.
                var drawn: Set<[Int32]> = []
                for creature in standing(kind, facing: facing) {
                    let joints = CreatureFigureFixture.pose(creature)
                    let place = FixedPoint.fromCells(x: creature.position.x, y: creature.position.y)
                    let shape = joints.flatMap { [$0.x - place.x, $0.y - place.y] }
                    guard drawn.insert(shape).inserted else { continue }
                    let figure = RenderCreature(id: 1, position: creature.position, kind: kind, animationState: .idle,
                                                facing: facing, hitFlashTicks: 0, joints: joints, isFrozen: false,
                                                windUpProgress: 0)
                    let origin = CellPosition(x: creature.position.x - 8, y: creature.position.y - cellsBelow)
                    rasterizer.rasterize(figure, origin: origin, into: &pixels)
                    let lowest = (0..<FigureCanvas.height).last { row in
                        stride(from: row * rowBytes + 3, to: (row + 1) * rowBytes, by: 4).contains {
                            pixels[$0] != FigureCanvas.emptyAlpha
                        }
                    }
                    guard let lowest else { return XCTFail("\(kind) is not in its window") }
                    let outlined = lowest - (FigureCanvas.height - 1 - FigureCanvas.pixelsPerCell * cellsBelow)
                    if outlined - 1 > deepest.depth {
                        deepest = (outlined - 1, "\(creature.state) state tick \(creature.stateTicks) facing \(facing) "
                            + "x \(creature.position.x) phase \(creature.phase) step \(creature.movementPhase) "
                            + "velocity \(creature.velocity.x) wind-up \(creature.windUpRemaining) "
                            + "hit \(creature.hitFlashTicksRemaining)")
                    }
                }
            }
            XCTAssertLessThanOrEqual(deepest.depth, 1, "\(kind) \(deepest.label)")
        }
    }

    // MARK: - Colours

    private func colors(_ picture: Pictures.Picture) -> [SIMD3<UInt8>: Int] {
        var counts: [SIMD3<UInt8>: Int] = [:]
        for pixel in picture.painted {
            let rgba = picture.rgba(column: pixel.x, row: pixel.y)
            counts[SIMD3(rgba.x, rgba.y, rgba.z), default: 0] += 1
        }
        return counts
    }

    /// The outline does not count: round a small body it can cover more pixels
    /// than any colour inside.
    func testTheColourOfTheKindIsTheMostFrequentInsideTheOutline() throws {
        for kind in Creature.Kind.allCases {
            let packed = FixturePixels.creatureColor(kind: kind)
            let color = SIMD3(UInt8(packed & 255), UInt8(packed >> 8 & 255), UInt8(packed >> 16 & 255))
            for facing in [1, -1] {
                var counts = colors(Pictures.draw(try idle(kind, facing: facing)))
                XCTAssertNotNil(counts.removeValue(forKey: Self.outline), "\(kind)")
                let own = counts.removeValue(forKey: color) ?? 0
                let next = counts.max { $0.value < $1.value }
                XCTAssertGreaterThan(own, next?.value ?? 0, "\(kind) facing \(facing): more of \(String(describing: next))")
            }
        }
    }

    func testAHitFlashIsWhiteAndCoversIce() throws {
        for kind in Creature.Kind.allCases {
            let creature = try idle(kind)
            let normal = Pictures.draw(creature)
            for isFrozen in [false, true] {
                let flash = Pictures.draw(copy(creature, hitFlashTicks: 1, isFrozen: isFrozen))
                XCTAssertEqual(flash.painted, normal.painted, "\(kind)")
                XCTAssertTrue(flash.painted.allSatisfy {
                    flash.rgba(column: $0.x, row: $0.y) == SIMD4(255, 255, 255, FigureCanvas.litAlpha)
                }, "\(kind) frozen: \(isFrozen)")
            }
        }
    }

    func testADyingCreatureDoesNotFlash() throws {
        for kind in Creature.Kind.allCases {
            let dying = try XCTUnwrap(published(kind, .dying, facing: 1))
            XCTAssertEqual(dying.animationState, .death)
            XCTAssertEqual(Pictures.draw(copy(dying, hitFlashTicks: 5)), Pictures.draw(copy(dying)), "\(kind)")
        }
    }

    func testIceMixesEveryColourMoreThanHalfWayAndPutsOutTheGlow() throws {
        let ice = SIMD3<Double>(170, 220, 255)
        for kind in Creature.Kind.allCases {
            let creature = try idle(kind)
            let normal = Pictures.draw(creature)
            let frozen = Pictures.draw(copy(creature, isFrozen: true))
            XCTAssertEqual(frozen.painted, normal.painted, "\(kind)")
            var farthest = 0.0
            for pixel in normal.painted {
                let from = normal.rgba(column: pixel.x, row: pixel.y), to = frozen.rgba(column: pixel.x, row: pixel.y)
                XCTAssertEqual(to.w, FigureCanvas.litAlpha, "\(kind)")
                for channel in 0..<3 {
                    let expected = 0.45 * Double(from[channel]) + 0.55 * ice[channel]
                    farthest = max(farthest, abs(expected - Double(to[channel])))
                }
            }
            XCTAssertLessThanOrEqual(farthest, 1, "\(kind)")
        }
    }

    // MARK: - Windows

    /// Away from the margin of one cell the pixels do not depend on the window.
    func testWindowsAgreeWhereTheyOverlap() throws {
        let scale = FigureCanvas.pixelsPerCell
        for kind in Creature.Kind.allCases {
            for facing in [1, -1] {
                let creature = try idle(kind, facing: facing)
                let reach = CreatureFigurePlan.plan(for: kind).cells(around: creature.joints)
                let origin = CellPosition(x: (reach.minX + reach.maxX) / 2 - 8, y: (reach.minY + reach.maxY) / 2 - 8)
                let first = Pictures.window(creature, origin: origin)
                for offset in [SIMD2(1, 0), SIMD2(0, 1), SIMD2(5, -3), SIMD2(-3, 4)] {
                    let second = Pictures.window(creature, origin: CellPosition(x: origin.x + offset.x,
                                                                                y: origin.y + offset.y))
                    var painted = 0, differing = 0
                    let columns = scale..<(FigureCanvas.width - scale), rows = scale..<(FigureCanvas.height - scale)
                    for row in rows {
                        for column in columns {
                            let other = (column: column - scale * offset.x, row: row + scale * offset.y)
                            guard columns.contains(other.column), rows.contains(other.row) else { continue }
                            let start = 4 * (row * FigureCanvas.width + column)
                            let otherStart = 4 * (other.row * FigureCanvas.width + other.column)
                            if first[start + 3] != FigureCanvas.emptyAlpha { painted += 1 }
                            if first[start..<(start + 4)] != second[otherStart..<(otherStart + 4)] { differing += 1 }
                        }
                    }
                    XCTAssertGreaterThan(painted, 0, "\(kind) \(offset)")
                    XCTAssertEqual(differing, 0, "\(kind) \(offset)")
                }
            }
        }
    }

    func testNothingIsPaintedBeyondTheReach() throws {
        let margin = 3, scale = FigureCanvas.pixelsPerCell
        for kind in Creature.Kind.allCases {
            for act in Pictures.Act.allCases {
                for facing in [1, -1] {
                    guard let creature = try published(kind, act, facing: facing) else { continue }
                    let picture = Pictures.draw(creature, margin: margin)
                    let columns = (scale * margin)..<(picture.width - scale * margin)
                    let rows = (scale * margin)..<(picture.height - scale * margin)
                    XCTAssertTrue(picture.painted.allSatisfy { columns.contains($0.x) && rows.contains($0.y) },
                                  "\(kind) \(act) facing \(facing)")
                }
            }
        }
    }

    // MARK: - Repetition

    func testAPictureDependsOnlyOnTheCall() throws {
        var rasterizer = CreatureFigureRasterizer()
        for kind in Creature.Kind.allCases {
            let creature = try idle(kind)
            let origin = CellPosition(x: creature.position.x - 5, y: creature.position.y - 5)
            var pixels = [UInt8](repeating: 9, count: FigureCanvas.byteCount)
            // The rasterizer still holds the kind before.
            rasterizer.rasterize(creature, origin: origin, into: &pixels)
            XCTAssertEqual(pixels, Pictures.window(creature, origin: origin), "\(kind)")
            let first = pixels
            rasterizer.rasterize(creature, origin: origin, into: &pixels)
            XCTAssertEqual(pixels, first, "\(kind)")
        }
    }
}
