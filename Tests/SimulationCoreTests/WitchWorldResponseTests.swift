import WorldTestSupport
import XCTest
@testable import SimulationCore

/// Blasts and currents pushing the witch's loose parts, in `WitchBody` and in a
/// `CaveRun`.
final class WitchWorldResponseTests: XCTestCase {
    private static let idleInput = CharacterInput(horizontal: 0, jump: false, heldJump: false)
    private static let position = CellPosition(x: 40, y: 40)
    private static let standing = FixtureCharacter(position: position, grounded: true,
                                                   verticalVelocity: 0, verticalRemainder: 0)

    private static func floor(_ cell: CellPosition) -> Bool { cell.y < position.y }

    private func step(_ body: inout WitchBody, isBlocked: (CellPosition) -> Bool = floor) {
        body.advance(before: Self.standing, after: Self.standing, horizontal: 0, isBlocked: isBlocked)
    }

    /// A body that has followed a character standing still, and so holds a pose.
    private func makeStandingBody() -> WitchBody {
        var body = WitchBody(at: Self.position)
        for _ in 0..<40 { step(&body) }
        XCTAssertTrue(body.hasPoseToRelease)
        return body
    }

    private func cell(of joint: WitchRig.Joint, in body: WitchBody) -> CellPosition {
        RagdollGeometry.cell(body.position(of: joint))
    }

    private func blast(x: Int, y: Int, radius: Int = 4) -> ExplosionDamageEvent {
        ExplosionDamageEvent(center: CellPosition(x: x, y: y), power: 1, radius: radius, tick: 0)
    }

    // MARK: - Blasts

    func testABlastPushesFreeJointsAwayOnBothSides() {
        let body = makeStandingBody()
        for joint in [WitchRig.Joint.hemFront, .hemBack, .hairTip] {
            for side in [-1, 1] {
                let jointCell = cell(of: joint, in: body)
                var pushed = body
                var still = body
                still.respondsToWorld = false
                let event = blast(x: jointCell.x + 3 * side, y: jointCell.y)
                pushed.respond(toBlasts: [event], flow: { _ in .zero })
                still.respond(toBlasts: [event], flow: { _ in .zero })
                XCTAssertEqual(pushed.positions, body.positions, "a response moves nothing itself")

                step(&pushed)
                step(&still)
                XCTAssertLessThan(Int(pushed.position(of: joint).x - still.position(of: joint).x) * side, 0,
                                  "\(joint), blast on side \(side)")
            }
        }
    }

    func testABlastAtItsReachChangesNothing() throws {
        let body = makeStandingBody()
        let leftmost = try XCTUnwrap(WitchBody.freeJoints.min {
            body.position(of: $0).x < body.position(of: $1).x
        })
        let anchor = cell(of: leftmost, in: body)
        let reach = Double(2 * 4 * 256)

        func run(centreX: Int) -> (pushed: [[FixedPoint]], still: [[FixedPoint]], nearest: Double) {
            var pushed = body
            var still = body
            still.respondsToWorld = false
            let centre = FixedPoint(x: Int32(centreX * 256 + 128), y: Int32(anchor.y * 256 + 128))
            let nearest = WitchBody.freeJoints.map {
                RagdollGeometry.distance(centre, body.position(of: $0))
            }.min() ?? 0
            pushed.respond(toBlasts: [blast(x: centreX, y: anchor.y)], flow: { _ in .zero })
            var pushedFrames: [[FixedPoint]] = []
            var stillFrames: [[FixedPoint]] = []
            for _ in 0..<5 {
                step(&pushed)
                step(&still)
                pushedFrames.append(pushed.positions)
                stillFrames.append(still.positions)
            }
            return (pushedFrames, stillFrames, nearest)
        }

        let outside = run(centreX: anchor.x - 9)
        XCTAssertGreaterThanOrEqual(outside.nearest, reach)
        XCTAssertEqual(outside.pushed, outside.still)

        let inside = run(centreX: anchor.x - 6)
        XCTAssertLessThanOrEqual(inside.nearest, reach * 7 / 8)
        XCTAssertNotEqual(inside.pushed, inside.still)
    }

    func testBlastPushVelocityFadesFromTheRadiusToTheReach() {
        let full = WitchBody.blastPush
        func assertPush(x: Int32, y: Int32, radius: Int = 4, _ expectedX: Int64, _ expectedY: Int64,
                        line: UInt = #line) {
            let joint = FixedPoint(x: 10 * 256 + 128 + x, y: 10 * 256 + 128 + y)
            let push = WitchBody.blastPushVelocity(at: joint, from: blast(x: 10, y: 10, radius: radius))
            XCTAssertEqual(push.x, expectedX, line: line)
            XCTAssertEqual(push.y, expectedY, line: line)
        }

        assertPush(x: 0, y: 0, 0, full)
        assertPush(x: 256, y: 0, full, 0)
        assertPush(x: 1024, y: 0, full, 0)
        assertPush(x: -256, y: 0, -full, 0)
        assertPush(x: 0, y: -1024, 0, -full)
        assertPush(x: 1536, y: 0, full / 2, 0)
        assertPush(x: 2048, y: 0, 0, 0)
        assertPush(x: 3000, y: 0, 0, 0)
        assertPush(x: 0, y: -3000, 0, 0)
        assertPush(x: 256, y: 0, radius: 0, 0, 0)
        assertPush(x: 0, y: 0, radius: -1, 0, 0)
    }

    // MARK: - Currents

    /// A current of ordinary strength, 256, drags the hem. The soft rods of the
    /// hair and hat tips hold them against it, so the test only requires that
    /// the tips do not move upstream there.
    func testACurrentDragsFreeJointsDownstreamInBothDirections() {
        let body = makeStandingBody()
        let heldTips: [WitchRig.Joint] = [.hairTip, .hatTip]
        for flow in [Int16(256), -256, 1024, -1024] {
            var dragged = body
            var still = body
            still.respondsToWorld = false
            for _ in 0..<10 {
                step(&dragged)
                step(&still)
                dragged.respond(toBlasts: [], flow: { _ in FlowVelocity(dx: flow, dy: 0) })
                still.respond(toBlasts: [], flow: { _ in FlowVelocity(dx: flow, dy: 0) })
            }
            for joint in WitchBody.freeJoints {
                let downstream = Int(dragged.position(of: joint).x - still.position(of: joint).x) * Int(flow.signum())
                XCTAssertGreaterThanOrEqual(downstream, 0, "\(joint), flow \(flow)")
                if abs(flow) == 1024 || !heldTips.contains(joint) {
                    XCTAssertGreaterThan(downstream, 0, "\(joint), flow \(flow)")
                }
            }
            for joint in WitchRig.drivenJoints {
                XCTAssertEqual(dragged.position(of: joint), still.position(of: joint), "\(joint), flow \(flow)")
            }
        }
    }

    func testStillWaterPushesNothing() {
        let body = makeStandingBody()
        var still = body
        still.respond(toBlasts: [], flow: { _ in .zero })
        still.respond(toBlasts: [blast(x: Self.position.x, y: Self.position.y, radius: 0)], flow: { _ in .zero })
        XCTAssertEqual(still, body)
    }

    func testAPlacedBodyIsNotPushed() {
        var body = WitchBody(at: Self.position)
        let placed = body
        body.respond(toBlasts: [blast(x: Self.position.x - 2, y: Self.position.y + 4, radius: 8)],
                     flow: { _ in FlowVelocity(dx: 1024, dy: 1024) })
        XCTAssertEqual(body, placed)
    }

    // MARK: - Terrain and rods

    func testRepeatedBlastsKeepJointsOutOfTerrain() {
        let position = Self.position
        let cases: [(name: String, isBlocked: (CellPosition) -> Bool, centre: CellPosition)] = [
            ("wall", { Self.floor($0) || $0.x >= position.x + 8 },
             CellPosition(x: position.x - 3, y: position.y + 4)),
            ("floor", Self.floor, CellPosition(x: position.x + 3, y: position.y + 12)),
            ("ceiling", { Self.floor($0) || $0.y >= position.y + 18 },
             CellPosition(x: position.x + 3, y: position.y - 2)),
        ]

        for terrain in cases {
            let event = blast(x: terrain.centre.x, y: terrain.centre.y, radius: 12)
            for blasts in [1, 2, 3, 30] {
                for isCollapsing in [false, true] {
                    var body = makeStandingBody()
                    let joints = isCollapsing ? WitchRig.Joint.allCases : WitchBody.freeJoints
                    for tick in 0..<90 {
                        let events = tick < blasts ? [event] : []
                        let before = body.positions
                        if isCollapsing {
                            body.collapse(floorY: 0, blasts: events, isBlocked: terrain.isBlocked)
                        } else {
                            step(&body, isBlocked: terrain.isBlocked)
                            body.respond(toBlasts: events, flow: { _ in .zero })
                        }
                        let context = "\(terrain.name), \(blasts) blasts, collapsing \(isCollapsing), tick \(tick)"
                        for joint in joints {
                            XCTAssertFalse(terrain.isBlocked(cell(of: joint, in: body)), "\(joint), \(context)")
                            XCTAssertLessThanOrEqual(
                                RagdollGeometry.distance(before[joint.rawValue], body.position(of: joint)),
                                4096, "\(joint), \(context)")
                        }
                    }
                    XCTAssertNil(body.lastError)
                }
            }
        }
    }

    func testPushedHairAndHemKeepTheirLength() {
        let rods: [(WitchRig.Joint, WitchRig.Joint)] = [
            (.head, .hairTip), (.root, .hemFront), (.root, .hemBack), (.hatBase, .hatTip),
        ]
        var body = makeStandingBody()
        var worst = 0.0
        for tick in 0..<120 {
            step(&body, isBlocked: { _ in false })
            let side = (tick / 20) % 2 == 0 ? -4 : 10
            let events = tick % 10 == 0 ? [blast(x: Self.position.x + side, y: Self.position.y + 5, radius: 8)] : []
            let flow = FlowVelocity(dx: tick < 60 ? 2048 : -2048, dy: 512)
            body.respond(toBlasts: events, flow: { _ in flow })
            for (first, second) in rods {
                let rest = RagdollGeometry.distance(WitchRig.referencePose[first.rawValue],
                                                    WitchRig.referencePose[second.rawValue])
                let length = RagdollGeometry.distance(body.position(of: first), body.position(of: second))
                worst = max(worst, abs(length - rest))
            }
        }
        XCTAssertLessThanOrEqual(worst, 64)
    }

    // MARK: - Collapse

    func testACollapseInAConstantCurrentFinishes() {
        let standing = makeStandingBody()
        var plain = standing
        for _ in 0..<WitchBody.maximumCollapseSteps { plain.collapse(floorY: 0, isBlocked: Self.floor) }

        for flow in [Int16(256), -256, 2048, -2048] {
            var body = standing
            for _ in 0..<WitchBody.maximumCollapseSteps where !body.isCollapseFinished {
                body.collapse(floorY: 0, flow: { _ in FlowVelocity(dx: flow, dy: 0) }, isBlocked: Self.floor)
            }
            XCTAssertTrue(body.isCollapseFinished, "flow \(flow)")
            XCTAssertFalse(body.isBuried, "flow \(flow)")
            XCTAssertFalse(Self.floor(cell(of: .root, in: body)), "flow \(flow)")
            XCTAssertNotEqual(body.positions, plain.positions, "flow \(flow)")
        }
    }

    func testAFinishedCollapseIsNotWoken() {
        var body = makeStandingBody()
        while !body.isCollapseFinished { body.collapse(floorY: 0, isBlocked: Self.floor) }
        let finished = body
        let event = blast(x: cell(of: .root, in: body).x - 2, y: cell(of: .root, in: body).y, radius: 8)
        let flow = FlowVelocity(dx: 1024, dy: 1024)

        body.collapse(floorY: 0, blasts: [event], flow: { _ in flow }, isBlocked: Self.floor)
        body.respond(toBlasts: [event], flow: { _ in flow })

        XCTAssertEqual(body, finished)
    }

    // MARK: - CaveRun

    /// She stands in a tank of water on a long floor.
    private func makeTankRun(responds: Bool = true) throws -> CaveRun {
        var cells: [CellPosition: Material] = [:]
        for x in 60..<190 {
            for y in 0...9 { cells[CellPosition(x: x, y: y)] = .sanctuaryWall }
        }
        for y in 10..<32 {
            cells[CellPosition(x: 112, y: y)] = .solid
            cells[CellPosition(x: 129, y: y)] = .solid
        }
        for x in 113..<129 {
            for y in 10..<20 { cells[CellPosition(x: x, y: y)] = .water }
        }
        var run = try CaveRun.authored(seed: 42, width: 256, height: 128, cells: cells,
                                       playerPosition: CellPosition(x: 120, y: 10))
        run.witchBody.respondsToWorld = responds
        for _ in 0..<60 { try run.advance(input: Self.idleInput) }
        return run
    }

    /// Opens the foot of the right wall.
    private func openDrain(_ run: inout CaveRun) throws {
        for y in 10..<14 { try run.testEnqueueMaterial(.empty, at: CellPosition(x: 129, y: y)) }
    }

    private func hasFlow(at body: WitchBody, in run: CaveRun) -> Bool {
        body.freeJointCells.contains { run.simulation.liquidVelocity(at: $0) != .zero }
    }

    /// A blast within reach of her hem that does not reach her box.
    private func blastBesideHem(of run: CaveRun) -> ExplosionDamageEvent {
        let hem = cell(of: .hemBack, in: run.witchBody)
        return blast(x: hem.x - 6, y: hem.y)
    }

    func testADeadCaveRunAppliesNeitherItsLastBlastNorItsFlow() throws {
        var run = try makeTankRun()
        try openDrain(&run)
        for _ in 0..<6 { try run.advance(input: Self.idleInput) }
        run.damagePlayer(thousandths: 1_000_000, cause: .explosion)
        XCTAssertEqual(run.outcome, .died)
        let event = blastBesideHem(of: run)
        run.testInjectDamage(projectilePaths: [], explosions: [event])
        var off = run
        off.witchBody.respondsToWorld = false

        // Either alone would move her.
        let simulation = run.simulation
        func isBlocked(_ cell: CellPosition) -> Bool { simulation.materialForGameplay(at: cell).blocksCharacter }
        var plain = run.witchBody
        var blasted = run.witchBody
        var drifted = run.witchBody
        for _ in 0..<2 {
            plain.collapse(floorY: 0, isBlocked: isBlocked)
            blasted.collapse(floorY: 0, blasts: [event], isBlocked: isBlocked)
            drifted.collapse(floorY: 0, flow: { simulation.liquidVelocity(at: $0) }, isBlocked: isBlocked)
        }
        XCTAssertNotEqual(blasted.positions, plain.positions)
        XCTAssertNotEqual(drifted.positions, plain.positions)

        try run.advance(input: Self.idleInput)
        try off.advance(input: Self.idleInput)
        XCTAssertFalse(run.simulation.explosionDamageEvents.isEmpty)
        XCTAssertTrue(hasFlow(at: run.witchBody, in: run))
        XCTAssertFalse(run.isCollapseFinished)
        XCTAssertEqual(run.witchBody.positions, off.witchBody.positions)
        while !run.isCollapseFinished || !off.isCollapseFinished {
            try run.advance(input: Self.idleInput)
            try off.advance(input: Self.idleInput)
            XCTAssertEqual(run.witchBody.positions, off.witchBody.positions, "step \(run.witchBody.collapseSteps)")
        }
    }

    func testTheResponseChangesNoDigestSaveOrCount() throws {
        var run = try makeTankRun()
        var off = try makeTankRun(responds: false)
        try openDrain(&run)
        try openDrain(&off)
        let event = blastBesideHem(of: run)
        XCTAssertTrue(try run.enqueuePaintedBlast(center: event.center, radius: event.radius))
        XCTAssertTrue(try off.enqueuePaintedBlast(center: event.center, radius: event.radius))
        let codec = SaveCodec()
        var isDrifting = false
        var differs = false

        for tick in 1...30 {
            try run.advance(input: Self.idleInput)
            try off.advance(input: Self.idleInput)
            isDrifting = isDrifting || hasFlow(at: run.witchBody, in: run)
            differs = differs || run.witchBody.positions != off.witchBody.positions
            XCTAssertEqual(run.sessionDigest, off.sessionDigest, "tick \(tick)")
            XCTAssertEqual(try codec.encodeRun(run), try codec.encodeRun(off), "tick \(tick)")
            XCTAssertEqual(run.witchBody.discontinuityCount, off.witchBody.discontinuityCount, "tick \(tick)")
        }

        XCTAssertEqual(run.outcome, .playing)
        XCTAssertTrue(isDrifting)
        XCTAssertTrue(differs)
    }

    func testWorkerCountsGiveEqualJoints() throws {
        func joints(workers: Int) throws -> [[FixedPoint]] {
            var run = try CaveRun(seed: DailyWorld.seed, width: 256, height: 128,
                                  schedule: .phased(workers: workers))
            for _ in 0..<40 { try run.advance(input: Self.idleInput) }
            let position = run.character.position
            for x in (position.x - 4)..<(position.x + 11) {
                for y in (position.y + 16)..<(position.y + 24) {
                    try run.testEnqueueMaterial(.water, at: CellPosition(x: x, y: y))
                }
            }
            XCTAssertTrue(try run.enqueuePaintedBlast(
                center: blastBesideHem(of: run).center, radius: 4))
            var frames: [[FixedPoint]] = []
            var isDrifting = false
            for _ in 0..<40 {
                try run.advance(input: Self.idleInput)
                isDrifting = isDrifting || hasFlow(at: run.witchBody, in: run)
                frames.append(run.witchBody.positions)
            }
            XCTAssertTrue(isDrifting)
            return frames
        }

        XCTAssertEqual(try joints(workers: 1), try joints(workers: 4))
    }

    func testLiquidVelocityMatchesTheSnapshot() throws {
        var run = try makeTankRun()
        try openDrain(&run)
        var flowing = 0
        for tick in 1...12 {
            try run.advance(input: Self.idleInput)
            let snapshot = run.simulation.snapshot
            for x in 100..<170 {
                for y in 0..<32 {
                    let cell = CellPosition(x: x, y: y)
                    let flow = run.simulation.liquidVelocity(at: cell)
                    XCTAssertEqual(flow, snapshot.liquidVelocity(at: cell), "tick \(tick), \(cell)")
                    if flow != .zero { flowing += 1 }
                }
            }
        }
        XCTAssertGreaterThan(flowing, 0)
    }
}
