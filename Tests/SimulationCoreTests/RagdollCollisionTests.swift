import XCTest
@testable import SimulationCore

/// Free joints and rods stop at blocked cells on every path: flight, solver,
/// release and push-out.
final class RagdollCollisionTests: XCTestCase {

    private let openSpace: (CellPosition) -> Bool = { _ in false }

    // MARK: - Sweeps

    func testSpeedCapNeverCrossesOneCellWall() throws {
        let fixture = try RagdollFixture.single()
        let directions: [(x: Int32, y: Int32)] = [
            (1, 0), (-1, 0), (0, 1), (0, -1), (1, 1), (1, -1), (-1, 1), (-1, -1),
        ]
        let offsets: [Int32] = [0, 1, 127, 128, 254, 255]

        /// The coordinate a joint has right in front of the wall.
        func face(_ wall: Int, _ direction: Int32) -> Int32 {
            direction > 0 ? Int32(wall) * 256 - 1 : (Int32(wall) + 1) * 256
        }

        for direction in directions {
            for wallDistance in 5...8 {
                for wallIsVertical in [true, false] {
                    let sign = wallIsVertical ? direction.x : direction.y
                    guard sign != 0 else { continue }
                    let wall = Int(sign) * wallDistance
                    let isBlocked: (CellPosition) -> Bool = { (wallIsVertical ? $0.x : $0.y) == wall }
                    for offsetX in offsets {
                        for offsetY in offsets {
                            let start = [FixedPoint(x: offsetX, y: offsetY)]
                            var body = try RagdollBody(rig: fixture.rig, pose: start, facing: .right)
                            try body.launch(from: start, impulse: FixedPoint(x: direction.x * 4096, y: direction.y * 4096),
                                            isBlocked: isBlocked)
                            let scene = "\(direction), wall \(wall), from \(start[0])"
                            for tick in 1...6 {
                                body.step(isBlocked: isBlocked)
                                let position = body.positions[0]
                                XCTAssertEqual(wallIsVertical ? position.x : position.y, face(wall, sign),
                                               "\(scene), tick \(tick)")
                                // Along the wall the joint keeps its speed.
                                let along = wallIsVertical ? position.y - offsetY : position.x - offsetX
                                let alongSign = wallIsVertical ? direction.y : direction.x
                                XCTAssertGreaterThanOrEqual(along * alongSign, abs(alongSign) * Int32(tick) * 2800,
                                                            "\(scene), tick \(tick)")
                            }
                        }
                    }
                }
            }
        }
    }

    /// Cells in a diagonal line touch only at corners, and still make a wall.
    func testNoPassBetweenCornerTouchingCells() throws {
        let single = try RagdollFixture.single()
        for mirror: Int32 in [1, -1] {
            // The wall runs through (1, 0) and (0, 1), or their mirror images
            // (-1, 0) and (0, 1); the corner between them is at (256, 256) or
            // (0, 256).
            let isBlocked: (CellPosition) -> Bool = { mirror > 0 ? $0.x + $0.y == 1 : $0.y - $0.x == 1 }
            let cornerX: Int32 = mirror > 0 ? 256 : 0
            var cornerHits = 0
            for miss in Int32(-40)...40 {
                for distance: Int32 in [1, 60, 128, 200] {
                    let start = FixedPoint(x: cornerX - mirror * distance + miss, y: 256 - distance)
                    let end = FixedPoint(x: cornerX + mirror * (distance + 256) + miss, y: 256 + distance + 256)
                    guard !isBlocked(RagdollGeometry.cell(start)), !isBlocked(RagdollGeometry.cell(end)) else {
                        continue
                    }
                    if miss == 0 { cornerHits += 1 }
                    XCTAssertFalse(RagdollCollision.isClear(from: start, to: end, isBlocked: isBlocked))
                    XCTAssertFalse(RagdollCollision.isClear(from: end, to: start, isBlocked: isBlocked))

                    var body = try RagdollBody(rig: single.rig, pose: [start], facing: .right)
                    try body.launch(from: [start], impulse: FixedPoint(x: mirror * 4096, y: 4096), isBlocked: isBlocked)
                    for _ in 0..<4 {
                        body.step(isBlocked: isBlocked)
                        let cell = RagdollGeometry.cell(body.positions[0])
                        XCTAssertLessThan(mirror > 0 ? cell.x + cell.y : cell.y - cell.x, 1,
                                          "from \(start), mirror \(mirror)")
                    }
                }
            }
            XCTAssertGreaterThanOrEqual(cornerHits, 3, "segments exactly through the corner")

            // Only the two touching cells: a rod flying lengthwise at the gap.
            let gap: Set<CellPosition> = mirror > 0
                ? [CellPosition(x: 1, y: 0), CellPosition(x: 0, y: 1)]
                : [CellPosition(x: -1, y: 0), CellPosition(x: 0, y: 1)]
            let wand = try RagdollFixture.wand(tuning: RagdollFixture.driftTuning)
            let tip = FixedPoint(x: cornerX - mirror * 100, y: 156)
            let pose = [tip - FixedPoint(x: mirror * 724, y: 724), tip]
            var body = try RagdollBody(rig: wand.rig, pose: pose, facing: .right)
            try body.launch(from: pose, impulse: FixedPoint(x: mirror * 200, y: 200), isBlocked: gap.contains)
            for tick in 0..<60 {
                body.step(isBlocked: gap.contains)
                XCTAssertTrue(RagdollCollision.isClear(from: body.positions[0], to: body.positions[1],
                                                       isBlocked: gap.contains), "tick \(tick)")
            }
        }
    }

    func testTraversalMatchesBruteForce() {
        var random = RagdollTestRandom(seed: 7)
        var corners = 0
        for round in 0..<6_000 {
            // A coarse lattice makes exact corners and boundary starts common.
            let lattice = [1, 64, 128, 256][round % 4]
            func coordinate() -> Int32 { Int32(random.next(in: -(1500 / lattice)...(1500 / lattice)) * lattice) }
            let start = FixedPoint(x: coordinate(), y: coordinate())
            let end = FixedPoint(x: coordinate(), y: coordinate())
            let touched = RagdollGeometry.touchedCells(from: start, to: end)
            let (first, last) = (RagdollGeometry.cell(start), RagdollGeometry.cell(end))
            // More cells than crossings only happens around an exact corner.
            if touched.count > abs(first.x - last.x) + abs(first.y - last.y) + 1 { corners += 1 }

            for x in min(first.x, last.x) - 1...max(first.x, last.x) + 1 {
                for y in min(first.y, last.y) - 1...max(first.y, last.y) + 1 {
                    let blocked = CellPosition(x: x, y: y)
                    let isClear = RagdollCollision.isClear(from: start, to: end) { $0 == blocked }
                    let isReversedClear = RagdollCollision.isClear(from: end, to: start) { $0 == blocked }
                    guard isClear == !touched.contains(blocked), isReversedClear == isClear else {
                        return XCTFail("\(start) to \(end) with \(blocked): \(isClear), reversed \(isReversedClear)")
                    }
                }
            }

            // The stop point of a joint sweep lies on a clear path.
            let wall = CellPosition(x: random.next(in: -5...5), y: random.next(in: -5...5))
            guard wall != first else { continue }
            let sweep = RagdollCollision.sweep(from: start, by: RagdollVector(from: start, to: end)) { $0 == wall }
            XCTAssertEqual(sweep.stop == .none, !touched.contains(wall))
            XCTAssertNotEqual(RagdollGeometry.cell(sweep.position), wall)
            XCTAssertTrue(touched.contains(RagdollGeometry.cell(sweep.position)), "\(start) to \(end)")
            if sweep.stop == .none { XCTAssertEqual(sweep.position, end) }
        }
        XCTAssertGreaterThan(corners, 300, "segments through an exact corner")
    }

    // MARK: - Contact

    func testRodRestsAcrossPost() throws {
        let fixture = try RagdollFixture.wand()
        let posts: [(name: String, isBlocked: (CellPosition) -> Bool)] = [
            ("standing", { ($0.x == 2 && $0.y < 0) || $0.y < -20 }),
            ("floating", { $0 == CellPosition(x: 2, y: -1) || $0.y < -20 }),
        ]
        for (name, isBlocked) in posts {
            // Centred over the post, whose top is at y = 0.
            let start = fixture.pose.map { $0 + FixedPoint(x: 128, y: 448) }
            var body = try RagdollBody(rig: fixture.rig, pose: start, facing: .right)
            var highestSpeed = 0.0
            for tick in 1...660 {
                let before = body.positions
                body.step(isBlocked: isBlocked)
                for index in before.indices {
                    highestSpeed = max(highestSpeed, RagdollGeometry.distance(before[index], body.positions[index]))
                }
                XCTAssertTrue(RagdollCollision.isClear(from: body.positions[0], to: body.positions[1],
                                                       isBlocked: isBlocked), "\(name), tick \(tick)")
                if tick > 600 {
                    XCTAssertTrue(body.isResting, "\(name), tick \(tick)")
                    XCTAssertEqual(body.positions, before, "\(name), tick \(tick)")
                }
            }
            XCTAssertLessThan(highestSpeed, 256, name)
            XCTAssertGreaterThan(highestSpeed, 128, "\(name): the wand dropped")
            // It lies on the post, one end on each side, far above the floor.
            XCTAssertLessThan(body.positions[0].x, 512, name)
            XCTAssertGreaterThanOrEqual(body.positions[1].x, 768, name)
            for position in body.positions { XCTAssertGreaterThan(position.y, -1024, name) }
            XCTAssertLessThan(min(body.positions[0].y, body.positions[1].y), 64, name)
        }
    }

    /// A rod flying sideways at just under 1 cell per tick catches on a standing
    /// post: no cell of the post ever changes from one side of the rod to the
    /// other.
    func testSidewaysRodNeverCrossesStandingPost() throws {
        let fixture = try RagdollFixture.wand(tuning: RagdollFixture.driftTuning)
        for direction: Int32 in [1, -1] {
            let postX = Int(direction) * 5
            let isBlocked: (CellPosition) -> Bool = { $0.x == postX && $0.y < 0 }
            let postCentres = (-12 ... -1).map {
                FixedPoint(x: Int32(postX * 256 + 128), y: Int32($0 * 256 + 128))
            }
            var hits = 0
            // The post's top is at y = 0; the rod reaches from below it to
            // near or above it, upright or leaning.
            for lowY in stride(from: Int32(-1000), through: -10, by: 45) {
                for lean: Int32 in [-600, -250, 0, 250, 600] {
                    let height = Int32(IntegerMath.isqrt(UInt64(1024 * 1024 - Int64(lean) * Int64(lean))))
                    let pose = [FixedPoint(x: 128, y: lowY), FixedPoint(x: 128 + lean, y: lowY + height)]
                    var body = try RagdollBody(rig: fixture.rig, pose: pose, facing: .right)
                    // 63 Q8 per sub-step: 252 Q8 per tick.
                    try body.launch(from: pose, impulse: FixedPoint(x: direction * 252, y: 0), isBlocked: isBlocked)
                    let scene = "direction \(direction), lowY \(lowY), lean \(lean)"
                    for tick in 1...60 {
                        let before = body.positions
                        body.step { cell in
                            let answer = isBlocked(cell)
                            if answer { hits += 1 }
                            return answer
                        }
                        XCTAssertTrue(RagdollCollision.isClear(from: body.positions[0], to: body.positions[1],
                                                               isBlocked: isBlocked), "\(scene), tick \(tick)")
                        for centre in postCentres {
                            guard let was = side(of: centre, rod: before),
                                  let now = side(of: centre, rod: body.positions) else { continue }
                            guard was == now else {
                                return XCTFail("\(scene), tick \(tick): the rod passed \(centre), "
                                    + "\(before) to \(body.positions)")
                            }
                        }
                    }
                }
            }
            XCTAssertGreaterThan(hits, 0)
        }
    }

    /// Which side of the rod `point` is on; nil when it lies beyond an end.
    private func side(of point: FixedPoint, rod: [FixedPoint]) -> Bool? {
        let (x, y) = (Int(rod[1].x - rod[0].x), Int(rod[1].y - rod[0].y))
        let (toX, toY) = (Int(point.x - rod[0].x), Int(point.y - rod[0].y))
        let along = toX * x + toY * y
        guard along > 0, along < x * x + y * y else { return nil }
        return x * toY - y * toX > 0
    }

    func testFreeJointsStayOutOfBlockingCells() throws {
        let rough = RagdollRoughThrow.isBlocked
        let flat: (CellPosition) -> Bool = { $0.y < 0 }
        for (name, fixture) in [("hat", try RagdollFixture.hat()), ("figure", try RagdollFixture.hanging())] {
            XCTAssertEqual(Set(fixture.rig.joints.map(\.groundRadius)), [64, 96])
            var stoodOnGround = false
            for roughThrow in RagdollRoughThrow.all {
                let (round, impulse) = (roughThrow.round, roughThrow.impulse)
                let start = roughThrow.start(fixture)
                var body = try RagdollBody(rig: fixture.rig, pose: start, facing: roughThrow.facing)
                try body.launch(from: start, impulse: impulse, isBlocked: rough)
                var hits = 0
                for tick in 0..<700 {
                    body.step(isBlocked: { cell in
                        let answer = rough(cell)
                        if answer { hits += 1 }
                        return answer
                    })
                    guard assertJointsAreFree(body, "\(name), round \(round), tick \(tick)", isBlocked: rough) else {
                        return
                    }
                    stoodOnGround = stoodOnGround || fixture.rig.joints.indices.contains { index in
                        let sole = body.positions[index] - FixedPoint(x: 0, y: fixture.rig.joints[index].groundRadius)
                        return sole.y & 255 == 0 && rough(RagdollGeometry.cell(sole - FixedPoint(x: 0, y: 1)))
                    }
                }
                XCTAssertGreaterThan(hits, 0, "\(name), round \(round)")

                body = try RagdollBody(rig: fixture.rig, pose: start, facing: .right)
                try body.launch(from: start, impulse: impulse, isBlocked: flat)
                var lowest = [Int32](repeating: .max, count: start.count)
                for tick in 0..<700 {
                    body.step(isBlocked: flat)
                    for index in start.indices {
                        let radius = fixture.rig.joints[index].groundRadius
                        XCTAssertGreaterThanOrEqual(body.positions[index].y, radius, "\(name), tick \(tick)")
                        lowest[index] = min(lowest[index], body.positions[index].y - radius)
                    }
                }
                XCTAssertEqual(lowest.min(), 0, "\(name), round \(round): a joint reached its ground radius")
            }
            // Not in every round: a body can also hang over cells by its rods.
            XCTAssertTrue(stoodOnGround, "\(name): a joint stood on rough ground")
        }
    }

    // MARK: - Release

    func testReleaseInsideWallAndLowCeiling() throws {
        struct Scene {
            let name: String
            let anchor: CellPosition
            let isBlocked: (CellPosition) -> Bool
            /// The region the anchor lies in.
            let isOnAnchorSide: (CellPosition) -> Bool
        }
        let scenes = [
            Scene(name: "thick wall", anchor: CellPosition(x: -3, y: 5), isBlocked: { $0.x >= 0 },
                  isOnAnchorSide: { $0.x < 0 }),
            Scene(name: "thin wall on the right", anchor: CellPosition(x: -4, y: 5), isBlocked: { $0.x == -2 },
                  isOnAnchorSide: { $0.x < -2 }),
            Scene(name: "thin wall on the left", anchor: CellPosition(x: 3, y: 5), isBlocked: { $0.x == 0 },
                  isOnAnchorSide: { $0.x > 0 }),
            Scene(name: "low ceiling", anchor: CellPosition(x: 0, y: 1), isBlocked: { $0.y < 0 || $0.y >= 4 },
                  isOnAnchorSide: { (0..<4).contains($0.y) }),
            Scene(name: "thin ceiling", anchor: CellPosition(x: 0, y: 1), isBlocked: { $0.y == -1 || $0.y == 4 },
                  isOnAnchorSide: { (0..<4).contains($0.y) }),
        ]
        for (rigName, fixture) in [("hat", try RagdollFixture.hat()), ("figure", try RagdollFixture.hanging())] {
            for scene in scenes {
                for impulse in [FixedPoint.zero, FixedPoint(x: 2500, y: 2500)] {
                    var body = try RagdollBody(rig: fixture.rig, pose: fixture.pose, facing: .right)
                    for index in fixture.pose.indices { try body.drive(joint: index, to: fixture.pose[index]) }
                    let outside = body.positions.filter { !scene.isOnAnchorSide(RagdollGeometry.cell($0)) }
                    XCTAssertFalse(outside.isEmpty, "\(rigName), \(scene.name): joints start beyond the wall")
                    try body.release(from: scene.anchor, impulse: impulse, isBlocked: scene.isBlocked)
                    for tick in 0...60 {
                        for position in body.positions {
                            let cell = RagdollGeometry.cell(position)
                            XCTAssertTrue(scene.isOnAnchorSide(cell) && !scene.isBlocked(cell),
                                          "\(rigName), \(scene.name), tick \(tick): \(cell)")
                        }
                        body.step(isBlocked: scene.isBlocked)
                    }
                }
            }
        }
    }

    func testReleaseRefusesRodThroughPost() throws {
        let fixture = try RagdollFixture.wand()
        let post = CellPosition(x: 0, y: 0)
        let isBlocked: (CellPosition) -> Bool = { $0 == post }
        let wanted = [FixedPoint(x: -384, y: 128), FixedPoint(x: 640, y: 128)]
        let anchor = CellPosition(x: 0, y: 2)
        let centre = FixedPoint(x: 128, y: 640)
        for target in wanted {
            XCTAssertTrue(RagdollCollision.isClear(from: centre, to: target, isBlocked: isBlocked))
        }
        XCTAssertFalse(RagdollCollision.isClear(from: wanted[0], to: wanted[1], isBlocked: isBlocked))

        var body = try RagdollBody(rig: fixture.rig, pose: wanted, facing: .right)
        try body.launch(from: wanted, anchor: anchor, impulse: .zero, isBlocked: isBlocked)
        XCTAssertEqual(body.positions, [wanted[0], centre])
        XCTAssertTrue(RagdollCollision.isClear(from: body.positions[0], to: body.positions[1], isBlocked: isBlocked))
        for tick in 1...60 {
            body.step(isBlocked: isBlocked)
            guard assertJointsAreFree(body, "tick \(tick)", isBlocked: isBlocked) else { return }
        }
    }

    // MARK: - Push-out

    func testClosingCellPushOutOrder() throws {
        let fixture = try RagdollFixture.single()
        let start = FixedPoint(x: 100, y: 60)
        // Every cell within reach, nearest first, then highest, then leftmost.
        var cells: [CellPosition] = []
        for x in -4...4 {
            for y in -4...4 where (1...16).contains(x * x + y * y) { cells.append(CellPosition(x: x, y: y)) }
        }
        cells.sort {
            let (first, second) = ($0.x * $0.x + $0.y * $0.y, $1.x * $1.x + $1.y * $1.y)
            return (first, -$0.y, $0.x) < (second, -$1.y, $1.x)
        }
        XCTAssertEqual(cells.prefix(4), [CellPosition(x: 0, y: 1), CellPosition(x: -1, y: 0),
                                         CellPosition(x: 1, y: 0), CellPosition(x: 0, y: -1)])

        // Closes one more cell each round, so each choice has to be the next one.
        var closed: Set<CellPosition> = [CellPosition(x: 0, y: 0)]
        for expected in cells {
            var body = try RagdollBody(rig: fixture.rig, pose: [start], facing: .right)
            body.step(isBlocked: openSpace)
            XCTAssertEqual(body.positions, [start])
            body.step(isBlocked: closed.contains)
            XCTAssertEqual(body.positions[0], nearestPoint(to: start, in: expected), "\(expected)")
            XCTAssertFalse(body.isBuried, "\(expected)")
            // Pushed out without speed.
            body.step(isBlocked: closed.contains)
            XCTAssertEqual(body.positions[0], nearestPoint(to: start, in: expected), "\(expected)")
            closed.insert(expected)
        }
        var body = try RagdollBody(rig: fixture.rig, pose: [start], facing: .right)
        body.step(isBlocked: closed.contains)
        XCTAssertTrue(body.isBuried)
        XCTAssertEqual(body.positions, [start])
    }

    func testPushOutRadiusEdge() throws {
        let fixture = try RagdollFixture.single()
        let start = FixedPoint(x: 100, y: 60)
        for (free, isReached) in [(CellPosition(x: 4, y: 0), true), (CellPosition(x: 3, y: 3), false),
                                  (CellPosition(x: 5, y: 0), false)] {
            var body = try RagdollBody(rig: fixture.rig, pose: [start], facing: .right)
            body.step(isBlocked: { $0 != free })
            XCTAssertEqual(body.isBuried, !isReached, "\(free)")
            XCTAssertEqual(body.positions[0], isReached ? nearestPoint(to: start, in: free) : start, "\(free)")
        }
    }

    func testBuriedJointResumes() throws {
        let fixture = try RagdollFixture.single(tuning: .init())
        var body = try RagdollBody(rig: fixture.rig, pose: fixture.pose, facing: .right)
        try body.launch(from: fixture.pose, impulse: FixedPoint(x: 900, y: 900), isBlocked: openSpace)
        body.step(isBlocked: openSpace)
        let trapped = body.positions
        for _ in 0..<40 {
            body.step(isBlocked: { _ in true })
            XCTAssertTrue(body.isBuried)
            XCTAssertEqual(body.positions, trapped)
        }
        // It resumes from a standstill: one tick of free fall.
        body.step(isBlocked: openSpace)
        XCTAssertFalse(body.isBuried)
        XCTAssertEqual(body.positions[0], trapped[0] - FixedPoint(x: 0, y: 34))
        body.step(isBlocked: openSpace)
        XCTAssertLessThan(body.positions[0].y, trapped[0].y - 100)
    }

    private func nearestPoint(to position: FixedPoint, in cell: CellPosition) -> FixedPoint {
        func clamp(_ value: Int32, _ cell: Int) -> Int32 { min(max(value, Int32(cell * 256)), Int32(cell * 256 + 255)) }
        return FixedPoint(x: clamp(position.x, cell.x), y: clamp(position.y, cell.y))
    }

    // MARK: - World

    /// Drives, throws and lands a body, recording every pose.
    private func trace(_ fixture: RagdollFixture, cellX: Int, cellY: Int) throws -> [[FixedPoint]] {
        // Uneven ground, a wall and a floating cell, all relative to the shift.
        let isBlocked: (CellPosition) -> Bool = { cell in
            let (x, y) = (cell.x - cellX, cell.y - cellY)
            return y < (x & 3 == 0 ? -5 : -6) || x > 14 || (x == 9 && y == 1)
        }
        let start = fixture.pose(cellX: cellX, cellY: cellY)
        var body = try RagdollBody(rig: fixture.rig, pose: start, facing: .left)
        var poses: [[FixedPoint]] = []
        for tick in 0..<400 {
            if tick < 20 {
                try body.drive(joint: 0, to: start[0] + FixedPoint(x: Int32(tick) * 60, y: Int32(tick) * 25))
            }
            if tick == 20 {
                try body.release(from: RagdollGeometry.cell(body.positions[0]), impulse: FixedPoint(x: 400, y: 100),
                                 isBlocked: isBlocked)
            }
            body.step(isBlocked: isBlocked)
            poses.append(body.positions)
        }
        return poses
    }

    func testTranslatedSceneIsIdentical() throws {
        for fixture in [try RagdollFixture.hat(), try RagdollFixture.hanging()] {
            let base = try trace(fixture, cellX: 0, cellY: 0)
            XCTAssertLessThan(try XCTUnwrap(base.last?.map(\.y).min()), -3 * 256, "the body landed")
            for (cellX, cellY) in [(-37, -21), (-7, 3), (-999_000, 999_000), (500_000, -999_000)] {
                let shift = FixedPoint.fromCells(x: cellX, y: cellY)
                let shifted = try trace(fixture, cellX: cellX, cellY: cellY)
                for tick in base.indices {
                    guard shifted[tick] == base[tick].map({ $0 + shift }) else {
                        return XCTFail("shift (\(cellX), \(cellY)) differs at tick \(tick)")
                    }
                }
            }
        }
    }

    func testBoundsEdge() throws {
        let limit = Simulation.coordinateBounds.upperBound
        XCTAssertEqual(limit, SimulationGrid.coordinateLimit)
        var askedCells = 0
        let isBlocked: (CellPosition) -> Bool = { cell in
            askedCells += 1
            if abs(cell.x) > limit || abs(cell.y) > limit { XCTFail("asked about \(cell)") }
            return false
        }
        let high = Int32(limit + 1) * 256 - 1
        let low = Int32(-limit) * 256
        // Without friction, which would draw a joint on the lower edge back.
        let single = try RagdollFixture.single(tuning: RagdollTuning(gravity: 0, damping: 0, friction: 0))
        for x: Int32 in [-1, 0, 1] {
            for y: Int32 in [-1, 0, 1] where x != 0 || y != 0 {
                let start = [FixedPoint.fromCells(x: Int(x) * (limit - 3), y: Int(y) * (limit - 3))]
                var body = try RagdollBody(rig: single.rig, pose: start, facing: .right)
                try body.launch(from: start, impulse: FixedPoint(x: x * 4096, y: y * 4096), isBlocked: isBlocked)
                for _ in 0..<3 {
                    body.step(isBlocked: isBlocked)
                    let expected = FixedPoint(x: x == 0 ? 0 : x > 0 ? high : low, y: y == 0 ? 0 : y > 0 ? high : low)
                    XCTAssertEqual(body.positions[0], expected)
                }
            }
        }

        // A whole body in each corner of the world: thrown at the edges, it stays
        // inside and comes to rest on the lower one.
        let hat = try RagdollFixture.hat()
        for x in [-1, 1] {
            for y in [-1, 1] {
                let start = hat.pose(cellX: x * (limit - 6), cellY: y * (limit - 6))
                var body = try RagdollBody(rig: hat.rig, pose: start, facing: .right)
                try body.launch(from: start, impulse: FixedPoint(x: Int32(x) * 3000, y: Int32(y) * 3000),
                                isBlocked: isBlocked)
                for _ in 0..<600 {
                    body.step(isBlocked: isBlocked)
                    for position in body.positions {
                        XCTAssertTrue((low...high).contains(position.x) && (low...high).contains(position.y))
                    }
                }
                if y < 0 { XCTAssertTrue(body.isResting) }
            }
        }
        XCTAssertGreaterThan(askedCells, 0)
    }

    /// Push-out looks around a trapped joint, which in a corner of the world
    /// includes cells beyond the bounds: they count as blocked without the
    /// closure being asked about them.
    func testPushOutAtBoundsEdge() throws {
        let limit = Simulation.coordinateBounds.upperBound
        let fixture = try RagdollFixture.single()
        for x in [-1, 1] {
            for y in [-1, 1] {
                let corner = CellPosition(x: x * limit, y: y * limit)
                let start = FixedPoint.fromCells(x: corner.x, y: corner.y) + FixedPoint(x: 100, y: 60)
                var askedCells = 0
                func ask(_ cell: CellPosition) {
                    askedCells += 1
                    if abs(cell.x) > limit || abs(cell.y) > limit { XCTFail("asked about \(cell)") }
                }

                var body = try RagdollBody(rig: fixture.rig, pose: [start], facing: .right)
                body.step(isBlocked: { ask($0); return true })
                XCTAssertTrue(body.isBuried, "\(corner)")
                XCTAssertEqual(body.positions, [start], "\(corner)")

                // Up, then left, then right: the first of these inside the world.
                let expected = y < 0 ? CellPosition(x: corner.x, y: corner.y + 1)
                    : CellPosition(x: corner.x - x, y: corner.y)
                body.step(isBlocked: { ask($0); return $0 == corner })
                XCTAssertFalse(body.isBuried, "\(corner)")
                XCTAssertEqual(body.positions[0], nearestPoint(to: start, in: expected), "\(corner)")
                XCTAssertGreaterThan(askedCells, 0)
            }
        }
    }

    /// The body knows cells only as blocked or not: every material that blocks
    /// characters gives the same motion, every other one is empty space.
    func testMaterialIsIrrelevant() throws {
        let fixture = try RagdollFixture.hat()
        let start = fixture.pose(cellX: 0, cellY: 8)

        func finalPose(floor material: Material) throws -> [FixedPoint] {
            var body = try RagdollBody(rig: fixture.rig, pose: start, facing: .right)
            for _ in 0..<150 {
                body.step(isBlocked: { ($0.y < 0 ? material : Material.empty).blocksCharacter })
            }
            return body.positions
        }

        let onRock = try finalPose(floor: .solid)
        let falling = try finalPose(floor: .empty)
        XCTAssertGreaterThan(try XCTUnwrap(onRock.map(\.y).min()), 0)
        XCTAssertLessThan(try XCTUnwrap(falling.map(\.y).max()), 0)
        for material in Material.allCases {
            XCTAssertEqual(try finalPose(floor: material), material.blocksCharacter ? onRock : falling, "\(material)")
        }
    }
}
