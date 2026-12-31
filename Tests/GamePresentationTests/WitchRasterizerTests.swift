import XCTest
@testable import GamePresentation
@testable import SimulationCore

/// What holds for the witch's picture in any pose and place. The exact look is
/// pinned in `WitchRasterizerPinTests`.
final class WitchRasterizerTests: XCTestCase {
    private typealias Fixtures = WitchRasterizerFixtures

    private struct Pixel: Hashable {
        let column: Int
        let row: Int
    }

    private static let hatJoints: [WitchRig.Joint] = [.hatBase, .hatFront, .hatBack, .hatTip]
    private static let limits: [Int32] = [.min, .max]
    /// The cells from the picture's lower left cell to the one it is centered on.
    private static let middle = WitchRasterizer.width / WitchRasterizer.pixelsPerCell / 2

    // MARK: - Arguments decide the picture

    func testTheSameJointsGiveTheSameBytes() {
        let otherPose = Fixtures.worldJoints(Fixtures.lying)
        for position in [CellPosition(x: 0, y: 0), CellPosition(x: -40, y: -60), CellPosition(x: -2, y: -3)] {
            for facing in Fixtures.facings {
                let joints = Fixtures.worldJoints(Fixtures.reference, facing: facing, at: position)
                let first = Fixtures.draw(joints, facing: facing)

                var rasterizer = WitchRasterizer()
                var pixels = [UInt8](repeating: 0xAB, count: WitchRasterizer.byteCount)
                _ = rasterizer.rasterize(joints: otherPose, facing: .right, isHatWorn: true,
                                         isWandHeld: true, into: &pixels)
                pixels = [UInt8](repeating: 0xAB, count: WitchRasterizer.byteCount)
                let origin = rasterizer.rasterize(joints: joints, facing: facing, isHatWorn: true,
                                                  isWandHeld: true, into: &pixels)

                XCTAssertEqual(origin, first.origin, "\(position) \(facing)")
                XCTAssertTrue(pixels == first.pixels, "\(position) \(facing)")
            }
        }
    }

    func testAWholeCellMoveChangesOnlyTheOrigin() {
        for pose in Fixtures.all {
            let root = pose.joints[WitchRig.Joint.root.rawValue] + WitchRig.boxOrigin(at: CellPosition(x: 0, y: 0))
            // The box position that puts the root into cell 0 on both axes.
            let zero = CellPosition(x: -Int(root.x >> 8), y: -Int(root.y >> 8))
            for facing in Fixtures.facings {
                for start in [0, -1] {
                    let position = CellPosition(x: zero.x + start, y: zero.y + start)
                    let still = Fixtures.draw(Fixtures.worldJoints(pose, facing: facing, at: position), facing: facing)
                    XCTAssertEqual(still.origin, CellPosition(x: start - Self.middle, y: start - Self.middle), pose.name)
                    for (dx, dy) in [(1, 0), (-1, 0), (0, 1), (0, -1)] {
                        let moved = Fixtures.draw(
                            Fixtures.worldJoints(pose, facing: facing,
                                                 at: CellPosition(x: position.x + dx, y: position.y + dy)),
                            facing: facing)
                        let message = "\(pose.name) \(facing) from \(start) by \(dx), \(dy)"
                        XCTAssertEqual(moved.origin, CellPosition(x: still.origin.x + dx, y: still.origin.y + dy),
                                       message)
                        XCTAssertTrue(moved.pixels == still.pixels, message)
                    }
                }
            }
        }
    }

    // MARK: - Colours and glow

    func testEveryPixelIsEmptyOrAListedColor() {
        let listed = Set((Fixtures.glowColors + Fixtures.litColors).map(\.rgba))
        for pose in Fixtures.all {
            for facing in Fixtures.facings {
                for (isHatWorn, isWandHeld) in [(true, true), (true, false), (false, true), (false, false)] {
                    let picture = Fixtures.draw(Fixtures.worldJoints(pose, facing: facing), facing: facing,
                                                isHatWorn: isHatWorn, isWandHeld: isWandHeld)
                    var unlisted = Set<[UInt8]>()
                    for pixel in Self.allPixels {
                        let rgba = picture.rgba(column: pixel.column, row: pixel.row)
                        if rgba != [0, 0, 0, 0], !listed.contains(rgba) { unlisted.insert(rgba) }
                    }
                    XCTAssertEqual(unlisted, [], "\(pose.name) \(facing) hat \(isHatWorn) wand \(isWandHeld)")
                }
            }
        }
    }

    func testOnlyAHeldWandGlows() {
        for facing in Fixtures.facings {
            let joints = Fixtures.worldJoints(Fixtures.reference, facing: facing)
            XCTAssertEqual(Self.glow(in: Fixtures.draw(joints, facing: facing)).count, 25)
            XCTAssertEqual(Self.glow(in: Fixtures.draw(joints, facing: facing, isWandHeld: false)), [:])
        }
    }

    func testGlowIsClippedAtEveryEdge() {
        let last = WitchRasterizer.width - 1
        let inside = [Pixel(column: 0, row: 0), Pixel(column: last, row: 0),
                      Pixel(column: 0, row: last), Pixel(column: last, row: last)]
        let outside = [Pixel(column: -1, row: 20), Pixel(column: last + 1, row: 20),
                       Pixel(column: 20, row: -1), Pixel(column: 20, row: last + 1)]
        for center in inside + outside {
            let picture = Self.referenceWithWandTip(at: center, heightInPixel: 32)
            XCTAssertEqual(Self.glow(in: picture), Self.expectedGlow(around: center), "\(center)")
        }
        // Relative height 0 is the lower edge of the last row, not a row below it.
        let bottomEdge = Pixel(column: 20, row: last)
        XCTAssertEqual(Self.glow(in: Self.referenceWithWandTip(at: bottomEdge, heightInPixel: 0)),
                       Self.expectedGlow(around: bottomEdge))
    }

    func testGlowCentreLiesInTheWandTipCell() {
        for position in [CellPosition(x: 0, y: 0), CellPosition(x: 40, y: 30), CellPosition(x: -40, y: -60)] {
            for (dx, dy) in [(0, 0), (3, 2), (-3, 2), (3, -3), (-4, -4)] {
                var joints = Fixtures.worldJoints(Fixtures.reference, at: position)
                let root = joints[WitchRig.Joint.root.rawValue]
                let cell = CellPosition(x: Int(root.x >> 8) + dx, y: Int(root.y >> 8) + dy)
                joints[WitchRig.Joint.wandTip.rawValue] = .fromCells(x: cell.x, y: cell.y)
                let picture = Fixtures.draw(joints)
                let bright = Set(Self.glow(in: picture).filter { $0.value == Fixtures.glowColors[2].rgba }.keys)
                XCTAssertEqual(bright.count, 5)
                let centers = bright.filter { center in
                    [(1, 0), (-1, 0), (0, 1), (0, -1)].allSatisfy {
                        bright.contains(Pixel(column: center.column + $0.0, row: center.row + $0.1))
                    }
                }
                XCTAssertEqual(centers.map { Self.cell(of: $0, in: picture) }, [cell])
            }
        }
    }

    // MARK: - Hat and wand

    func testUnwornHatJointsDoNotAffectThePicture() {
        for facing in Fixtures.facings {
            let joints = Fixtures.worldJoints(Fixtures.reference, facing: facing)
            let hatless = Fixtures.draw(joints, facing: facing, isHatWorn: false)
            for moved in Self.hatJoints.map({ [$0] }) + [Self.hatJoints] {
                for joints in Self.moving(moved, in: joints) {
                    XCTAssertTrue(Fixtures.draw(joints, facing: facing, isHatWorn: false) == hatless, "\(moved)")
                }
            }

            let gathered = Self.gathering(Self.hatJoints, at: .root, in: joints)
            XCTAssertFalse(Fixtures.draw(gathered, facing: facing) == Fixtures.draw(joints, facing: facing))
        }
    }

    func testUnheldWandTipDoesNotAffectThePicture() {
        for facing in Fixtures.facings {
            let joints = Fixtures.worldJoints(Fixtures.reference, facing: facing)
            let wandless = Fixtures.draw(joints, facing: facing, isWandHeld: false)
            for joints in Self.moving([.wandTip], in: joints) {
                XCTAssertTrue(Fixtures.draw(joints, facing: facing, isWandHeld: false) == wandless)
            }

            let gathered = Self.gathering([.wandTip], at: .root, in: joints)
            XCTAssertFalse(Fixtures.draw(gathered, facing: facing) == Fixtures.draw(joints, facing: facing))
        }
    }

    func testAHatlessHeadIsFinished() throws {
        let hair = Set(Fixtures.litColors.filter { "hij".contains($0.character) }.map(\.rgba))
        for facing in Fixtures.facings {
            let picture = Fixtures.draw(Fixtures.worldJoints(Fixtures.reference, facing: facing), facing: facing,
                                        isHatWorn: false)
            XCTAssertEqual(Self.enclosedEmptyPixels(in: picture), [], "\(facing)")

            let outlineRow = try XCTUnwrap(Self.allPixels.first { !Self.isEmpty($0, in: picture) }).row
            let outline = Fixtures.litColors[0].rgba
            let top = (0..<WitchRasterizer.width).map { picture.rgba(column: $0, row: outlineRow + 1) }
                .filter { $0[3] != 0 && $0 != outline }
            XCTAssertFalse(top.isEmpty)
            XCTAssertTrue(top.allSatisfy(hair.contains), "\(facing)")
        }
    }

    func testHatAndFaceDetailsPointForwardInBothFacings() throws {
        let buckle = try XCTUnwrap(Fixtures.litColors.first { $0.character == "B" }).rgba
        let nose = try XCTUnwrap(Fixtures.litColors.first { $0.character == "c" }).rgba
        var buckleColumns: [Set<Int>] = []
        for facing in Fixtures.facings {
            let joints = Fixtures.worldJoints(Fixtures.reference, facing: facing)
            let picture = Fixtures.draw(joints, facing: facing)
            func joint(_ name: WitchRig.Joint) -> (x: Int, y: Int) {
                (Int(joints[name.rawValue].x), Int(joints[name.rawValue].y))
            }
            let headRow = WitchRasterizer.height - 1 - (joint(.head).y - picture.origin.y * 256) >> 6

            let buckles = Self.allPixels.filter {
                $0.row < headRow && picture.rgba(column: $0.column, row: $0.row) == buckle
            }
            XCTAssertEqual(buckles.count, 4, "\(facing)")
            let center = try XCTUnwrap(Self.worldCenter(of: buckles, in: picture))
            let brim = (x: joint(.hatFront).x - joint(.hatBack).x, y: joint(.hatFront).y - joint(.hatBack).y)
            let forward = (center.x - joint(.hatBase).x) * brim.x + (center.y - joint(.hatBase).y) * brim.y
            XCTAssertGreaterThan(forward, 0, "\(facing)")
            buckleColumns.append(Set(buckles.map(\.column)))

            // Only the face: the near hand holds the same tone further down.
            let noses = Self.allPixels.filter {
                abs($0.row - headRow) <= 8 && picture.rgba(column: $0.column, row: $0.row) == nose
            }
            XCTAssertEqual(noses.count, 4, "\(facing)")
            let ahead = try XCTUnwrap(Self.worldCenter(of: noses, in: picture)).x - joint(.head).x
            XCTAssertGreaterThan(facing == .right ? ahead : -ahead, 0, "\(facing)")
        }
        // Her center line runs between columns 49 and 50.
        XCTAssertEqual(buckleColumns[1], Set(buckleColumns[0].map { 99 - $0 }))
    }

    func testATipBelowTheBrimTurnsTheBandAndBuckleOver() throws {
        let band = try XCTUnwrap(Fixtures.litColors.first { $0.character == "m" }).rgba
        let buckle = try XCTUnwrap(Fixtures.litColors.first { $0.character == "B" }).rgba
        for facing in Fixtures.facings {
            let (picture, brimY) = Self.hatBesideTheBody(facing: facing, tipAhead: 0, tipUp: -400)
            let bands = Self.worldHeights(of: band, besideTheBodyFacing: facing, in: picture)
            XCTAssertFalse(bands.isEmpty, "\(facing)")
            XCTAssertTrue(bands.allSatisfy { $0 < brimY }, "\(facing)")
            let buckles = Self.worldHeights(of: buckle, besideTheBodyFacing: facing, in: picture)
            XCTAssertEqual(buckles.count, 4, "\(facing)")
            XCTAssertTrue(buckles.allSatisfy { $0 < brimY }, "\(facing)")
        }
    }

    func testATipOnTheBrimLineKeepsTheHatUpright() throws {
        let buckle = try XCTUnwrap(Fixtures.litColors.first { $0.character == "B" }).rgba
        for facing in Fixtures.facings {
            let (picture, brimY) = Self.hatBesideTheBody(facing: facing, tipAhead: -300, tipUp: 0)
            let buckles = Self.worldHeights(of: buckle, besideTheBodyFacing: facing, in: picture)
            XCTAssertEqual(buckles.count, 4, "\(facing)")
            XCTAssertTrue(buckles.allSatisfy { $0 > brimY }, "\(facing)")
        }
    }

    // MARK: - The hat alone

    func testTheHatAloneIsDrawnInTheListedColors() throws {
        let listed = Set(Fixtures.litColors.map(\.rgba))
        let buckle = try XCTUnwrap(Fixtures.litColors.first { $0.character == "B" }).rgba
        for pose in Fixtures.all {
            for facing in Fixtures.facings {
                let hat = Self.hatAlone(Fixtures.worldJoints(pose, facing: facing), facing: facing)
                let drawn = Self.allPixels.filter { !Self.isEmpty($0, in: hat) }
                    .map { hat.rgba(column: $0.column, row: $0.row) }
                XCTAssertGreaterThan(drawn.count, 150, "\(pose.name) \(facing)")
                XCTAssertTrue(drawn.allSatisfy(listed.contains), "\(pose.name) \(facing)")
                XCTAssertEqual(drawn.filter { $0 == buckle }.count, 4, "\(pose.name) \(facing)")
            }
        }
    }

    func testTheSameHatGivesTheSameBytes() {
        for facing in Fixtures.facings {
            let joints = Fixtures.worldJoints(Fixtures.reference, facing: facing, at: CellPosition(x: -40, y: -60))
            let first = Self.hatAlone(joints, facing: facing)

            // After her and another hat, over a dirty buffer.
            var rasterizer = WitchRasterizer()
            var pixels = [UInt8](repeating: 0xAB, count: WitchRasterizer.byteCount)
            _ = rasterizer.rasterize(joints: joints, facing: facing, isHatWorn: true, isWandHeld: true, into: &pixels)
            _ = rasterizer.rasterizeHat(joints: Self.hatJoints.map { Fixtures.worldJoints(Fixtures.lying)[$0.rawValue] },
                                        facing: .right, into: &pixels)
            pixels = [UInt8](repeating: 0xAB, count: WitchRasterizer.byteCount)
            let origin = rasterizer.rasterizeHat(joints: Self.hatJoints.map { joints[$0.rawValue] }, facing: facing,
                                                 into: &pixels)
            XCTAssertEqual(origin, first.origin, "\(facing)")
            XCTAssertTrue(pixels == first.pixels, "\(facing)")
        }
    }

    func testTheHatsPictureIsCenteredOnItsBase() {
        for facing in Fixtures.facings {
            for position in [CellPosition(x: 40, y: 30), CellPosition(x: 0, y: 0), CellPosition(x: -40, y: -60)] {
                let joints = Fixtures.worldJoints(Fixtures.reference, facing: facing, at: position)
                let base = joints[WitchRig.Joint.hatBase.rawValue]
                let hat = Self.hatAlone(joints, facing: facing)
                XCTAssertEqual(hat.origin, CellPosition(x: Int(base.x >> 8) - Self.middle,
                                                        y: Int(base.y >> 8) - Self.middle))
                for (dx, dy) in [(1, 0), (-1, 0), (0, 1), (0, -1)] {
                    let moved = Self.hatAlone(
                        Fixtures.worldJoints(Fixtures.reference, facing: facing,
                                             at: CellPosition(x: position.x + dx, y: position.y + dy)),
                        facing: facing)
                    XCTAssertEqual(moved.origin, CellPosition(x: hat.origin.x + dx, y: hat.origin.y + dy))
                    XCTAssertTrue(moved.pixels == hat.pixels, "\(position) \(facing) by \(dx), \(dy)")
                }
            }
        }
    }

    // MARK: - Place in the buffer

    func testSolesStandOnTheBoxBottom() {
        for facing in Fixtures.facings {
            let picture = Fixtures.draw(Fixtures.worldJoints(Fixtures.reference, facing: facing), facing: facing)
            XCTAssertEqual(picture.origin.y, -6)
            // The box bottom, y 0, is the upper edge of row 72.
            XCTAssertEqual(Self.lowestRow(of: picture), 71, "\(facing)")
        }
    }

    /// From her soles to the tip of her hat she is as tall as her box and, but
    /// for the wand she holds out, no wider.
    func testStandingWitchMeasuresSixteenCells() throws {
        for facing in Fixtures.facings {
            let picture = Fixtures.draw(Fixtures.worldJoints(Fixtures.reference, facing: facing), facing: facing,
                                        isWandHeld: false)
            let drawn = Self.allPixels.filter { !Self.isEmpty($0, in: picture) }
            let rows = Set(drawn.map(\.row)), columns = Set(drawn.map(\.column))
            XCTAssertEqual([rows.min(), rows.max()], [8, 71], "\(facing)")
            XCTAssertEqual(rows.count, 4 * FixtureCharacter.height, "\(facing)")
            XCTAssertGreaterThanOrEqual(try XCTUnwrap(columns.min()), 36, "\(facing)")
            XCTAssertLessThanOrEqual(try XCTUnwrap(columns.max()), 63, "\(facing)")
        }
    }

    /// `WitchBody(at:)` faces right; facing left she has walked there and stopped.
    func testStandingWitchFitsHerHitBox() throws {
        let spawn = CellPosition(x: 0, y: 0)
        let spawned = WitchBody(at: spawn)
        let figures = [
            WitchWalk.Figure(name: "spawned", facing: spawned.facing, joints: spawned.positions, position: spawn,
                             isOnFloor: true),
            try WitchWalk.standing(.right).figure("right"),
            try WitchWalk.standing(.left).figure("left"),
        ]
        XCTAssertEqual(figures.map(\.facing), [.right, .right, .left])
        // Cloth, leather and the satchel, which covers the skirt's back edge once she has walked.
        let bodyColors = Set(Fixtures.litColors.filter { "01234lmnfF".contains($0.character) }.map(\.rgba))
        for figure in figures {
            let picture = Fixtures.draw(figure.joints, facing: figure.facing)
            let box = figure.position
            let firstColumn = 4 * (box.x - picture.origin.x)
            XCTAssertEqual(firstColumn...(firstColumn + 4 * FixtureCharacter.width - 1), 36...63, figure.name)
            let rows = picture.firstRow(below: box.y + FixtureCharacter.height)...(picture.firstRow(below: box.y) - 1)
            XCTAssertEqual(rows, 8...71, figure.name)

            XCTAssertEqual(Self.lowestRow(of: picture), 71, figure.name)
            XCTAssertTrue((0..<WitchRasterizer.width).allSatisfy { picture.isEmpty(column: $0, row: 72) }, figure.name)

            // Below the chest these are the torso and legs, not the hat, hair or hand.
            let chest = Int(figure.joints[WitchRig.Joint.chest.rawValue].y)
            let columns = Self.allPixels.filter {
                Self.worldCenter(of: $0, in: picture).y < chest
                    && bodyColors.contains(picture.rgba(column: $0.column, row: $0.row))
            }.map(\.column)
            let first = try XCTUnwrap(columns.min()), last = try XCTUnwrap(columns.max())
            // Twice the way from the line between columns 49 and 50 to the middle of the span. The
            // skirt leans forward by 1 sub-pixel on the 9 cell figure the drawing is written for;
            // at 16/9 that is 1.78, in whole sub-pixels 2.
            XCTAssertLessThanOrEqual(abs(first + last + 1 - 2 * 50), 2 * 2, "\(figure.name) \(first)...\(last)")
        }
    }

    func testFacingShowsAndHoldsAfterStopping() throws {
        var pictures: [Fixtures.Picture] = []
        for facing in Fixtures.facings {
            var walk = try WitchWalk.standing(facing == .right ? .left : .right)
            for _ in 0..<8 { try walk.tick(horizontal: facing == .right ? 1 : -1) }
            for tick in 1...60 {
                try walk.tick()
                XCTAssertEqual(walk.body.facing, facing, "tick \(tick) after stopping")
            }
            pictures.append(Fixtures.draw(walk.body.positions, facing: walk.body.facing))
        }
        XCTAssertFalse(pictures[0].pixels == pictures[1].pixels)
    }

    /// A run has a flight in each half of its cycle, both feet off the ground
    /// between two steps. The picture shows exactly that lift, and no gap in a step.
    func testBootsFollowTheAnklesThroughTheRun() throws {
        for facing in Fixtures.facings {
            let cycle = try WitchWalk.runCycle(facing)
            XCTAssertEqual(cycle.count, 16)
            let planted = Int(WitchRig.referencePose[WitchRig.Joint.footNear.rawValue].y)
            for (phase, figure) in cycle {
                let picture = Fixtures.draw(figure.joints, facing: facing)
                let ankles = [WitchRig.Joint.footNear, .footFar].map {
                    Int(figure.joints[$0.rawValue].y) - 256 * figure.position.y
                }
                // A sub-pixel is 64 Q8.
                let lift = try XCTUnwrap(ankles.min()) - planted
                let gap = picture.firstRow(below: figure.position.y) - 1
                    - (try XCTUnwrap(Self.lowestRow(of: picture)))
                let message = "\(facing) phase \(phase) ankles \(ankles) gap \(gap)"
                XCTAssertTrue(figure.isOnFloor, message)
                XCTAssertEqual(lift > 0, phase % 2048 > 1024, message)
                if lift == 0 {
                    XCTAssertEqual(gap, 0, message)
                } else {
                    XCTAssertLessThanOrEqual(abs(64 * gap - lift), 64, message)
                }
            }
        }
    }

    /// The pouch under her reaches deepest: 1.05 sub-pixels on the 9 cell figure the drawing
    /// is written for, 1.86 at 16/9, so 2 rows of it and the outline, which does not scale.
    func testLyingOnHerPouchReachesThreeSubPixelsIntoTheFloor() {
        for facing in Fixtures.facings {
            let picture = Fixtures.draw(Fixtures.worldJoints(Fixtures.lying, facing: facing), facing: facing)
            XCTAssertEqual(picture.origin.y, -11)
            // The floor, y 0, is the upper edge of row 52.
            XCTAssertEqual(Self.lowestRow(of: picture), 54, "\(facing)")
        }
    }

    func testRestingAfterACollapseReachesAtMostTwoSubPixelsIntoTheFloor() throws {
        for facing in Fixtures.facings {
            let figure = try WitchWalk.lying(facing)
            let picture = Fixtures.draw(figure.joints, facing: facing)
            let floorRow = picture.firstRow(below: figure.position.y)
            XCTAssertLessThanOrEqual(try XCTUnwrap(Self.lowestRow(of: picture)) - floorRow + 1, 2, "\(facing)")
        }
    }

    func testStandingAndLyingLeaveTheEdgesEmpty() {
        let last = WitchRasterizer.width - 1
        for pose in [Fixtures.reference, Fixtures.lying] {
            for facing in Fixtures.facings {
                let picture = Fixtures.draw(Fixtures.worldJoints(pose, facing: facing), facing: facing)
                let touching = Self.allPixels.filter {
                    ([0, last].contains($0.column) || [0, last].contains($0.row)) && !Self.isEmpty($0, in: picture)
                }
                XCTAssertEqual(touching, [], "\(pose.name) \(facing)")
            }
        }
    }

    /// Stretched out from the root, the most a body can reach: her torso, hat and
    /// wand arm along one direction and her legs along the opposite one.
    func testFullLengthFitsInEightDirections() {
        let last = WitchRasterizer.width - 1
        for eighth in 0..<8 {
            for facing in Fixtures.facings {
                let joints = Self.stretched(along: Double(eighth) * .pi / 4)
                let picture = Fixtures.draw(joints, facing: facing)
                let touching = Self.allPixels.filter {
                    ([0, last].contains($0.column) || [0, last].contains($0.row)) && !Self.isEmpty($0, in: picture)
                }
                XCTAssertEqual(touching, [], "\(45 * eighth) degrees \(facing)")
            }
        }
    }

    // MARK: - Broken bodies

    /// The outline beyond the right edge must not appear on the left one.
    func testAFigureCutByTheRightEdgeLeavesTheLeftOneEmpty() {
        var joints = Fixtures.worldJoints(Fixtures.reference)
        let root = joints[WitchRig.Joint.root.rawValue]
        for joint in [WitchRig.Joint.elbowNear, .handNear, .wandTip] {
            joints[joint.rawValue] = FixedPoint(x: root.x + 40 * 256, y: joints[joint.rawValue].y)
        }
        let picture = Fixtures.draw(joints)
        let last = WitchRasterizer.width - 1
        XCTAssertTrue((0..<WitchRasterizer.height).contains { !picture.isEmpty(column: last, row: $0) })
        XCTAssertTrue((0..<WitchRasterizer.height).allSatisfy { picture.isEmpty(column: 0, row: $0) })
    }

    func testFarJointsAreClipped() {
        let joints = Fixtures.worldJoints(Fixtures.reference)
        let origin = Fixtures.draw(joints).origin
        let others = WitchRig.Joint.allCases.filter { $0 != .root }
        for moved in others.map({ [$0] }) + [others] {
            for distance in [13 * 256, -13 * 256, 1000 * 256, -1000 * 256] as [Int32] {
                for offset in [FixedPoint(x: distance, y: 0), FixedPoint(x: 0, y: distance),
                               FixedPoint(x: distance, y: distance)] {
                    var far = joints
                    for joint in moved { far[joint.rawValue] += offset }
                    checkBothFacings(far, origin: origin)
                }
            }
            for x in Self.limits {
                for y in Self.limits {
                    var far = joints
                    for joint in moved { far[joint.rawValue] = FixedPoint(x: x, y: y) }
                    checkBothFacings(far, origin: origin)
                }
            }
        }
    }

    func testARootAtTheLimitsOfTheCoordinatesIsDrawn() {
        for x in Self.limits {
            for y in Self.limits {
                var joints = Fixtures.worldJoints(Fixtures.reference)
                let origin = CellPosition(x: Int(x >> 8) - Self.middle, y: Int(y >> 8) - Self.middle)
                joints[WitchRig.Joint.root.rawValue] = FixedPoint(x: x, y: y)
                checkBothFacings(joints, origin: origin)
                checkBothFacings(joints.map { _ in FixedPoint(x: x, y: y) }, origin: origin)
            }
        }
    }

    func testCoincidentJointsAreDrawn() {
        let joints = Fixtures.worldJoints(Fixtures.reference)
        let origin = Fixtures.draw(joints).origin
        checkBothFacings(Self.gathering(WitchRig.Joint.allCases, at: .root, in: joints), origin: origin)
        for rod in WitchRig.rig.rods {
            var collapsed = joints
            // The root stays, as the origin hangs on it.
            if rod.to == WitchRig.Joint.root.rawValue {
                collapsed[rod.from] = joints[rod.to]
            } else {
                collapsed[rod.to] = joints[rod.from]
            }
            checkBothFacings(collapsed, origin: origin)
        }
    }

    // MARK: - Helpers

    private static let allPixels = (0..<WitchRasterizer.height).flatMap { row in
        (0..<WitchRasterizer.width).map { Pixel(column: $0, row: row) }
    }

    /// The hat of a whole body, drawn without her.
    private static func hatAlone(_ joints: [FixedPoint], facing: RagdollFacing) -> Fixtures.Picture {
        var rasterizer = WitchRasterizer()
        var pixels = [UInt8](repeating: 0, count: WitchRasterizer.byteCount)
        let origin = rasterizer.rasterizeHat(joints: hatJoints.map { joints[$0.rawValue] }, facing: facing,
                                             into: &pixels)
        return Fixtures.Picture(pixels: pixels, origin: origin)
    }

    private func checkBothFacings(_ joints: [FixedPoint], origin: CellPosition, line: UInt = #line) {
        for facing in Fixtures.facings {
            let picture = Fixtures.draw(joints, facing: facing)
            XCTAssertEqual(picture.origin, origin, line: line)
            XCTAssertTrue(picture.pixels.contains { $0 != 0 }, "nothing is drawn", line: line)
        }
    }

    private static func isEmpty(_ pixel: Pixel, in picture: Fixtures.Picture) -> Bool {
        picture.isEmpty(column: pixel.column, row: pixel.row)
    }

    private static func lowestRow(of picture: Fixtures.Picture) -> Int? {
        allPixels.last { !isEmpty($0, in: picture) }?.row
    }

    private static func glow(in picture: Fixtures.Picture) -> [Pixel: [UInt8]] {
        var glow: [Pixel: [UInt8]] = [:]
        for pixel in allPixels {
            let rgba = picture.rgba(column: pixel.column, row: pixel.row)
            if rgba[3] == 128 { glow[pixel] = rgba }
        }
        return glow
    }

    private static func expectedGlow(around center: Pixel) -> [Pixel: [UInt8]] {
        let tones = [[0, 0, 1, 0, 0], [0, 1, 2, 1, 0], [1, 2, 2, 2, 1], [0, 1, 2, 1, 0], [0, 0, 1, 0, 0]]
        var glow: [Pixel: [UInt8]] = [:]
        for (rowOffset, row) in tones.enumerated() {
            for (columnOffset, tone) in row.enumerated() {
                let pixel = Pixel(column: center.column + columnOffset - 2, row: center.row + rowOffset - 2)
                guard (0..<WitchRasterizer.width).contains(pixel.column),
                      (0..<WitchRasterizer.height).contains(pixel.row) else { continue }
                glow[pixel] = Fixtures.glowColors[tone].rgba
            }
        }
        return glow
    }

    /// The reference pose with its wand tip in the middle of a pixel's width,
    /// `heightInPixel` Q8 above that pixel's lower edge.
    private static func referenceWithWandTip(at pixel: Pixel, heightInPixel: Int) -> Fixtures.Picture {
        var joints = Fixtures.worldJoints(Fixtures.reference)
        let origin = Fixtures.draw(joints).origin
        joints[WitchRig.Joint.wandTip.rawValue] = FixedPoint(
            x: Int32(origin.x * 256 + pixel.column * 64 + 32),
            y: Int32(origin.y * 256 + (WitchRasterizer.height - 1 - pixel.row) * 64 + heightInPixel))
        return Fixtures.draw(joints)
    }

    /// The reference pose with a level brim well behind the root, clear of the
    /// body. The tip is placed from the hat's base, forward and up, in the units
    /// of `WitchRig.referenceHeight`.
    private static func hatBesideTheBody(facing: RagdollFacing, tipAhead: Int32,
                                         tipUp: Int32) -> (picture: Fixtures.Picture, brimY: Int) {
        var joints = Fixtures.worldJoints(Fixtures.reference, facing: facing)
        let ahead: Int32 = facing == .right ? 1 : -1
        let root = joints[WitchRig.Joint.root.rawValue]
        let base = FixedPoint(x: root.x - WitchRig.scaled(1200) * ahead, y: root.y)
        let brim = WitchRig.scaled(200)
        joints[WitchRig.Joint.hatBase.rawValue] = base
        joints[WitchRig.Joint.hatFront.rawValue] = FixedPoint(x: base.x + brim * ahead, y: base.y)
        joints[WitchRig.Joint.hatBack.rawValue] = FixedPoint(x: base.x - brim * ahead, y: base.y)
        joints[WitchRig.Joint.hatTip.rawValue] = FixedPoint(x: base.x + WitchRig.scaled(tipAhead) * ahead,
                                                                y: base.y + WitchRig.scaled(tipUp))
        return (Fixtures.draw(joints, facing: facing, isWandHeld: false), Int(base.y))
    }

    /// The world heights of the pixels of one colour around that hat.
    private static func worldHeights(of rgba: [UInt8], besideTheBodyFacing facing: RagdollFacing,
                                     in picture: Fixtures.Picture) -> [Int] {
        let columns = facing == .right ? 0..<27 : 69..<WitchRasterizer.width
        return allPixels.filter {
            columns.contains($0.column) && picture.rgba(column: $0.column, row: $0.row) == rgba
        }.map { worldCenter(of: $0, in: picture).y }
    }

    /// Q8 world position of a pixel's centre.
    private static func worldCenter(of pixel: Pixel, in picture: Fixtures.Picture) -> (x: Int, y: Int) {
        (picture.origin.x * 256 + pixel.column * 64 + 32,
         picture.origin.y * 256 + (WitchRasterizer.height - 1 - pixel.row) * 64 + 32)
    }

    /// The mean of the world positions of `pixels`' centres, or nil without any.
    private static func worldCenter(of pixels: [Pixel], in picture: Fixtures.Picture) -> (x: Int, y: Int)? {
        guard !pixels.isEmpty else { return nil }
        let centers = pixels.map { worldCenter(of: $0, in: picture) }
        return (centers.map(\.x).reduce(0, +) / pixels.count, centers.map(\.y).reduce(0, +) / pixels.count)
    }

    /// Her joints on one line through the root at rod length from each other.
    /// `angle` is the direction of her hat, counterclockwise from the right.
    private static func stretched(along angle: Double) -> [FixedPoint] {
        var joints = Fixtures.worldJoints(Fixtures.reference)
        func place(_ joint: WitchRig.Joint, from start: WitchRig.Joint, forward: Double = 1) {
            let first = WitchRig.referencePose[start.rawValue], second = WitchRig.referencePose[joint.rawValue]
            let length = forward * hypot(Double(second.x - first.x), Double(second.y - first.y))
            joints[joint.rawValue] = joints[start.rawValue]
                + FixedPoint(x: Int32((length * cos(angle)).rounded()), y: Int32((length * sin(angle)).rounded()))
        }
        for (start, joint) in [(.root, .chest), (.chest, .head), (.head, .hatBase), (.hatBase, .hatTip),
                               (.chest, .elbowNear), (.elbowNear, .handNear), (.handNear, .wandTip),
                               (.chest, .elbowFar), (.elbowFar, .handFar)] as [(WitchRig.Joint, WitchRig.Joint)] {
            place(joint, from: start)
        }
        for (start, joint) in [(.root, .kneeNear), (.kneeNear, .footNear), (.root, .kneeFar), (.kneeFar, .footFar),
                               (.root, .hemFront), (.root, .hemBack), (.head, .hairTip)]
            as [(WitchRig.Joint, WitchRig.Joint)] {
            place(joint, from: start, forward: -1)
        }
        // The brim stays square to her.
        let brim = Double(WitchRig.scaled(272))
        for (joint, side) in [(WitchRig.Joint.hatFront, -1.0), (.hatBack, 1.0)] {
            joints[joint.rawValue] = joints[WitchRig.Joint.hatBase.rawValue]
                + FixedPoint(x: Int32((-side * brim * sin(angle)).rounded()),
                             y: Int32((side * brim * cos(angle)).rounded()))
        }
        return joints
    }

    private static func cell(of pixel: Pixel, in picture: Fixtures.Picture) -> CellPosition {
        CellPosition(x: picture.origin.x + pixel.column / 4,
                     y: picture.origin.y + (WitchRasterizer.height - 1 - pixel.row) / 4)
    }

    /// Copies of `joints` with the named ones moved a little, to the root and to
    /// the limits of the coordinates.
    private static func moving(_ names: [WitchRig.Joint], in joints: [FixedPoint]) -> [[FixedPoint]] {
        var shifted = joints
        for name in names { shifted[name.rawValue] += FixedPoint(x: 3000, y: -2000) }
        let extremes = limits.map { limit in
            var extreme = joints
            for name in names { extreme[name.rawValue] = FixedPoint(x: limit, y: limit) }
            return extreme
        }
        return [shifted, gathering(names, at: .root, in: joints)] + extremes
    }

    private static func gathering(_ names: [WitchRig.Joint], at target: WitchRig.Joint,
                                  in joints: [FixedPoint]) -> [FixedPoint] {
        var gathered = joints
        for name in names { gathered[name.rawValue] = joints[target.rawValue] }
        return gathered
    }

    /// Empty pixels that no path over empty pixels joins to the border.
    private static func enclosedEmptyPixels(in picture: Fixtures.Picture) -> [Pixel] {
        let last = WitchRasterizer.width - 1
        var pending = allPixels.filter {
            ([0, last].contains($0.column) || [0, last].contains($0.row)) && isEmpty($0, in: picture)
        }
        var reached = Set(pending)
        while let pixel = pending.popLast() {
            for (dx, dy) in [(1, 0), (-1, 0), (0, 1), (0, -1)] {
                let next = Pixel(column: pixel.column + dx, row: pixel.row + dy)
                guard (0...last).contains(next.column), (0...last).contains(next.row),
                      isEmpty(next, in: picture), reached.insert(next).inserted else { continue }
                pending.append(next)
            }
        }
        return allPixels.filter { isEmpty($0, in: picture) && !reached.contains($0) }
    }
}
