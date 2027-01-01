import WorldTestSupport
import XCTest
@testable import SimulationCore

/// The witch's pose and ragdoll against her 7 x 16 box.
final class WitchBodySizeTests: XCTestCase {
    private static let facings: [RagdollFacing] = [.right, .left]
    private static let floorTop = 9
    private static let spawn = CellPosition(x: 60, y: floorTop + 1)

    // MARK: - Scale

    func testHatTipReachesTheTopOfTheBox() {
        let tip = WitchRig.Joint.hatTip.rawValue
        XCTAssertEqual(WitchRig.referencePose[tip].y + WitchRig.rig.joints[tip].groundRadius, 4096)
        for foot in [WitchRig.Joint.footNear, .footFar] {
            XCTAssertEqual(WitchRig.referencePose[foot.rawValue].y, 228)
            XCTAssertEqual(WitchRig.rig.joints[foot.rawValue].groundRadius, 228)
        }
    }

    func testScaledIsExactAtTheEnds() {
        XCTAssertEqual([0, 2304, -2304].map { WitchRig.scaled($0) }, [0, 4096, -4096])
        XCTAssertEqual(4096, Int32(FixtureCharacter.height * 256))
    }

    /// The limbs work in the units of the unscaled rows.
    func testLimbLengthsMatchTheRows() {
        let chains: [(limb: WitchLimb, upper: Int64, lower: Int64)] = [
            (.legNear, 200_840, 200_456), (.legFar, 201_546, 200_458),
            (.armNear, 84_800, 65_344), (.armFar, 83_200, 65_600), (.wand, 240_041, 86_489),
        ]
        for chain in chains {
            // Any span the chain can reach.
            let upper = FixedPoint(x: 0, y: 0)
            let lower = FixedPoint(x: 300, y: -200)
            let middle = chain.limb.middle(upper: upper, lower: lower)
            XCTAssertEqual(Self.length(upper, middle), Double(chain.upper).squareRoot(), accuracy: 1, "\(chain.limb)")
            XCTAssertEqual(Self.length(middle, lower), Double(chain.lower).squareRoot(), accuracy: 1, "\(chain.limb)")
        }

        let joints: [(WitchRig.Joint, WitchRig.Joint, Int64)] = [
            (.root, .kneeNear, 200_840), (.kneeNear, .footNear, 200_456),
            (.root, .kneeFar, 201_546), (.kneeFar, .footFar, 200_458),
            (.chest, .elbowNear, 84_800), (.elbowNear, .handNear, 65_344),
            (.chest, .elbowFar, 83_200), (.elbowFar, .handFar, 65_600),
            (.elbowNear, .wandTip, 240_041), (.wandTip, .handNear, 86_489),
        ]
        for (from, to, squared) in joints {
            let expected = Double(squared).squareRoot() * Double(FixtureCharacter.height) / 9
            let length = Self.length(WitchRig.referencePose[from.rawValue], WitchRig.referencePose[to.rawValue])
            XCTAssertEqual(length, expected, accuracy: 1, "\(from) to \(to)")
        }
    }

    private static func length(_ from: FixedPoint, _ to: FixedPoint) -> Double {
        let offset = RagdollVector(from: from, to: to)
        return Double(offset.x * offset.x + offset.y * offset.y).squareRoot()
    }

    // MARK: - Gait

    func testGaitDipFollowsTheStance() {
        let dips = [0, 496, 992, 1520, 2048].map { WitchMotion.targets(for: .run, phase: $0).baseDip }
        XCTAssertEqual(dips, [128, 192, 128, 0, 128])
    }

    func testPlantedFootDoesNotSlide() {
        let legs = [(joint: WitchRig.Joint.footNear, offset: 0), (joint: .footFar, offset: 2048)]
        for facing in Self.facings {
            let direction = Int(facing.sign)
            var motion = WitchMotion()
            var pose = WitchRig.referencePose
            motion.writePose(into: &pose)
            var plantedTicks = 0
            for cell in 1...60 {
                let previousPose = pose
                let previousPhase = motion.phase
                motion.advance(WitchMotionInput(dx: direction, dy: 0, groundedBefore: true, groundedAfter: true,
                                                verticalDirection: 0, isLevitating: false, facing: facing,
                                                landingImpact: 0))
                motion.writePose(into: &pose)
                for leg in legs where (previousPhase + leg.offset) & 4095 <= 992
                    && (motion.phase + leg.offset) & 4095 <= 992 && !motion.isBlending {
                    let slide = Int(pose[leg.joint.rawValue].x - previousPose[leg.joint.rawValue].x) + 256 * direction
                    XCTAssertLessThanOrEqual(abs(slide), 2, "\(leg.joint), cell \(cell), \(facing)")
                    XCTAssertEqual(pose[leg.joint.rawValue].y, 228, "\(leg.joint), cell \(cell), \(facing)")
                    plantedTicks += 1
                }
            }
            XCTAssertGreaterThan(plantedTicks, 20, "\(facing)")
        }
    }

    // MARK: - Joints and rock

    /// A level of indestructible ground, up to the row `groundTop` gives for a column.
    private func makeRun(spawn: CellPosition = spawn, groundTop: (Int) -> Int = { _ in floorTop }) throws -> CaveRun {
        var cells: [CellPosition: Material] = [:]
        for x in 0..<128 {
            let top = groundTop(x)
            for y in 0...top { cells[CellPosition(x: x, y: y)] = .sanctuaryWall }
        }
        return try CaveRun.authored(seed: 42, width: 128, height: 128, cells: cells, playerPosition: spawn)
    }

    private func assertDrivenJointsAreInTheBox(_ run: CaveRun, _ message: String, file: StaticString = #filePath,
                                               line: UInt = #line) {
        let box = run.character.position
        for joint in WitchRig.drivenJoints {
            let position = run.witchBody.position(of: joint)
            let x = Int(position.x) - box.x * 256
            let y = Int(position.y) - box.y * 256
            XCTAssertTrue((0...FixtureCharacter.width * 256).contains(x) && (0...FixtureCharacter.height * 256).contains(y),
                          "\(joint) at (\(x), \(y)) \(message)", file: file, line: line)
        }
    }

    private func assertNoJointIsInRock(_ run: CaveRun, _ message: String, file: StaticString = #filePath,
                                       line: UInt = #line) {
        for (joint, cell) in zip(WitchRig.Joint.allCases, run.witchBody.jointCells) {
            XCTAssertFalse(run.simulation.materialForGameplay(at: cell).blocksCharacter,
                           "\(joint) in rock at \(cell) \(message)", file: file, line: line)
        }
    }

    func testDrivenJointsStayInTheBox() throws {
        let columns = Self.spawn.x..<(Self.spawn.x + FixtureCharacter.width)
        for facing in Self.facings {
            let direction = Int(facing.sign)
            var states: Set<String> = []
            func advance(_ run: inout CaveRun, _ input: CharacterInput, _ name: String) throws {
                let before = run.character
                try run.advance(input: input)
                let after = run.character
                assertDrivenJointsAreInTheBox(run, "\(name), \(facing), tick \(run.currentTick)")
                assertNoJointIsInRock(run, "\(name), \(facing), tick \(run.currentTick)")
                if after.levitationEnergy < before.levitationEnergy { states.insert("levitating") }
                if after.position.y > before.position.y { states.insert("rising") }
                if after.position.y < before.position.y { states.insert("falling") }
                if after.position == before.position, after.grounded { states.insert("standing") }
                if after.position.x != before.position.x { states.insert("walking") }
            }

            var shaft = try makeRun(groundTop: { columns.contains($0) ? Self.floorTop : 100 })
            for tick in 0..<120 {
                // Into the wall, which turns her, then a jump held into levitation and the fall back.
                try advance(&shaft, CharacterInput(horizontal: tick < 60 ? direction : 0, jump: tick == 20 || tick == 70,
                                                   heldJump: (70..<90).contains(tick)), "shaft")
            }
            XCTAssertEqual(shaft.character.position, Self.spawn)
            XCTAssertEqual(shaft.witchBody.facing, facing)

            var open = try makeRun()
            for tick in 0..<60 {
                try advance(&open, CharacterInput(horizontal: tick < 40 ? direction : -direction, jump: tick == 25,
                                                  heldJump: false), "open floor")
            }
            XCTAssertEqual(states, ["standing", "walking", "rising", "falling", "levitating"])
        }
    }

    func testNoJointEntersRock() throws {
        let wall = 30
        let courses: [(name: String, groundTop: (Int) -> Int)] = [
            ("walls", { abs($0 - Self.spawn.x) > wall ? 100 : Self.floorTop }),
            ("steps", { Self.floorTop + 3 * (abs($0 - Self.spawn.x) / 12) }),
        ]
        for course in courses {
            for facing in Self.facings {
                var run = try makeRun(groundTop: course.groundTop)
                for tick in 0..<120 {
                    // To the wall or up the steps, then back.
                    let direction = Int(facing.sign) * (tick < 60 ? 1 : -1)
                    try run.advance(horizontal: direction, jump: tick % 40 == 39)
                    assertNoJointIsInRock(run, "\(course.name), \(facing), tick \(tick)")
                }
                XCTAssertEqual(run.witchBody.discontinuityCount, 1, course.name)
            }
        }

        for seed in DailyWorld.seeds {
            var random = SplitMix64(seed: seed)
            func roll(_ bound: Int) -> Int { Int(random.next() % UInt64(bound)) }
            // Ground that rises or falls by up to four cells every one to six columns.
            var tops = Array(repeating: Self.floorTop, count: 128)
            var top = Self.floorTop
            var column = 0
            while column < tops.count {
                let end = min(tops.count, column + 1 + roll(6))
                top = min(max(top + roll(9) - 4, 2), 24)
                for x in column..<end { tops[x] = top }
                column = end
            }
            for x in Self.spawn.x..<(Self.spawn.x + FixtureCharacter.width) { tops[x] = min(tops[x], Self.floorTop) }
            var run = try makeRun(groundTop: { tops[$0] })
            var direction = 1
            for tick in 0..<500 where run.outcome == .playing {
                if roll(25) == 0 { direction = roll(3) - 1 }
                try run.advance(input: CharacterInput(horizontal: direction, jump: roll(20) == 0,
                                                      heldJump: roll(3) == 0))
                assertNoJointIsInRock(run, "rough floor \(seed), tick \(tick)")
            }
            XCTAssertNil(run.witchBody.lastError, "rough floor \(seed)")
        }
    }

    // MARK: - Collapse

    private func collapse(_ run: inout CaveRun, _ message: String, file: StaticString = #filePath,
                          line: UInt = #line) {
        run.damagePlayer(thousandths: 1_000_000, cause: .explosion)
        XCTAssertEqual(run.outcome, .died, message, file: file, line: line)
        while !run.isCollapseFinished, run.witchBody.collapseSteps < 200 {
            run.advanceCollapse()
            assertNoJointIsInRock(run, "\(message), step \(run.witchBody.collapseSteps)", file: file, line: line)
        }
    }

    /// Her root, chest and head are held more than a cell off the ground, so a rod between
    /// them can lie over a cell that no joint touches.
    func testCollapseOverAFloatingCell() throws {
        for facing in Self.facings {
            for column in [-6, -4, -2, 8, 10, 12] {
                var run = try makeRun()
                run.simulation.set(.sanctuaryWall, at: CellPosition(x: Self.spawn.x + column, y: Self.floorTop + 2))
                // The step back turns her.
                try run.advance(horizontal: -Int(facing.sign), jump: false)
                try run.advance(horizontal: Int(facing.sign), jump: false)
                for _ in 0..<30 { try run.advance(horizontal: 0, jump: false) }
                XCTAssertEqual(run.witchBody.facing, facing)

                collapse(&run, "cell at \(column), \(facing)")

                XCTAssertTrue(run.isCollapseFinished, "cell at \(column), \(facing)")
                XCTAssertLessThanOrEqual(run.witchBody.collapseSteps, 180, "cell at \(column), \(facing)")
                XCTAssertFalse(run.witchBody.isBuried, "cell at \(column), \(facing)")
            }
        }
    }

    func testCollapseRestsOnFlatGround() throws {
        // Ticks since the jump, nil without one.
        let deaths: [(name: String, isWalking: Bool, airborneTicks: Int?)] = [
            ("idle", false, nil), ("walking", true, nil),
            ("jump 1", false, 1), ("jump 5", false, 5), ("jump 9", true, 9), ("jump 13", true, 13),
            ("jump 17", false, 17),
        ]
        for facing in Self.facings {
            for death in deaths {
                let direction = Int(facing.sign)
                var run = try makeRun()
                try run.advance(horizontal: direction, jump: false)
                for _ in 0..<12 { try run.advance(horizontal: death.isWalking ? direction : 0, jump: false) }
                for tick in 0..<(death.airborneTicks ?? 0) {
                    try run.advance(horizontal: death.isWalking ? direction : 0, jump: tick == 0)
                }

                collapse(&run, "\(death.name), \(facing)")

                XCTAssertTrue(run.isCollapseFinished, "\(death.name), \(facing)")
                XCTAssertLessThan(run.witchBody.collapseSteps, WitchBody.maximumCollapseSteps,
                                  "\(death.name), \(facing)")
            }
        }
        XCTAssertEqual(WitchBody.maximumCollapseSteps, 180)
    }

    // MARK: - A long run

    func testTenThousandTickCaveRunKeepsHerOutOfRock() throws {
        try skipUnlessSlowTier()
        func digest(checkingCells: Bool) throws -> UInt64 {
            var run = try CaveRun(seed: DailyWorld.seed)
            var random = SplitMix64(seed: DailyWorld.seed)
            var direction = 1
            for tick in 0..<10_000 {
                if tick % 40 == 0 { direction = Int(random.next() % 3) - 1 }
                run.testSetHealth(100)
                let phase = tick % 90
                try run.advance(input: CharacterInput(horizontal: direction, jump: phase == 30,
                                                      heldJump: (30..<70).contains(phase)))
                guard checkingCells else { continue }
                for cell in run.character.bodyCells {
                    XCTAssertFalse(run.simulation.materialForGameplay(at: cell).blocksCharacter,
                                   "her box, tick \(tick), \(cell)")
                }
                assertNoJointIsInRock(run, "tick \(tick)")
            }
            XCTAssertEqual(run.outcome, .playing)
            return run.sessionDigest
        }

        XCTAssertEqual(try digest(checkingCells: true), try digest(checkingCells: false))
    }
}
