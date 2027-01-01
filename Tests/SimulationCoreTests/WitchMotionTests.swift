import XCTest
@testable import SimulationCore

/// `WitchMotion` over ticks: the gait, state rules, blends and dips.
final class WitchMotionTests: XCTestCase {
    private static let facings: [RagdollFacing] = [.right, .left]
    private static let seeds = Array(stride(from: 0, through: 220, by: 20))

    private static func input(dx: Int = 0, dy: Int = 0, groundedBefore: Bool = true,
                              groundedAfter: Bool = true, verticalDirection: Int = 0,
                              isLevitating: Bool = false, facing: RagdollFacing? = .right,
                              landingImpact: Int = 0) -> WitchMotionInput {
        WitchMotionInput(dx: dx, dy: dy, groundedBefore: groundedBefore, groundedAfter: groundedAfter,
                         verticalDirection: verticalDirection, isLevitating: isLevitating,
                         facing: facing, landingImpact: landingImpact)
    }

    /// Advances, poses and checks the geometry.
    @discardableResult
    private static func step(_ motion: inout WitchMotion, _ input: WitchMotionInput,
                             file: StaticString = #filePath, line: UInt = #line) -> [FixedPoint] {
        motion.advance(input)
        var pose = WitchRig.referencePose
        motion.writePose(into: &pose)
        let violation = WitchPoseGeometry.violation(pose: pose, facing: motion.facing,
                                                    rootDip: motion.rootDip)
        XCTAssertNil(violation, file: file, line: line)
        return pose
    }

    /// A motion settled into the gait at its sixth tick.
    private static func running(facing: RagdollFacing) -> WitchMotion {
        var motion = WitchMotion()
        for _ in 0..<6 {
            step(&motion, input(dx: Int(facing.sign), facing: facing))
        }
        return motion
    }

    func testGaitStartsFromIdle() {
        let phases = [544, 688, 832, 976]
        let rootHeights: [Int32] = [1623, 1552, 1497, 1476]
        let table: [(WitchRig.Joint, [(Int32, Int32)])] = [
            (.kneeNear, [(338, 901), (224, 788), (43, 700), (-220, 709)]),
            (.footNear, [(-85, 228), (-341, 228), (-597, 228), (-853, 228)]),
            (.kneeFar, [(437, 955), (603, 1029), (738, 1195), (798, 1481)]),
            (.footFar, [(-117, 384), (-23, 537), (130, 681), (396, 793)]),
            (.elbowNear, [(117, 1972), (107, 1899), (119, 1847), (172, 1840)]),
            (.handNear, [(544, 2128), (535, 2050), (551, 1988), (612, 1959)]),
            (.wandTip, [(686, 2631), (684, 2551), (713, 2485), (796, 2448)]),
            (.elbowFar, [(-240, 2023), (-309, 1996), (-382, 2009), (-444, 2073)]),
            (.handFar, [(-60, 1605), (-107, 1588), (-215, 1586), (-444, 1618)]),
        ]
        for facing in Self.facings {
            let sign = Int32(facing.sign)
            var motion = WitchMotion()
            for tick in 0..<4 {
                let pose = Self.step(&motion, Self.input(dx: Int(sign), facing: facing))
                XCTAssertEqual(motion.phase, phases[tick])
                XCTAssertEqual(pose[WitchRig.Joint.root.rawValue], FixedPoint(x: 0, y: rootHeights[tick]))
                for (joint, positions) in table {
                    XCTAssertEqual(pose[joint.rawValue],
                                   FixedPoint(x: sign * positions[tick].0, y: positions[tick].1),
                                   "\(joint) tick \(tick + 1) \(facing)")
                }
            }
            XCTAssertFalse(motion.isBlending)
        }
    }

    func testStanceAnkleStaysPlanted() {
        let legs = [(joint: WitchRig.Joint.footNear, offset: 0), (joint: .footFar, offset: 2048)]
        for facing in Self.facings {
            let direction = Int(facing.sign)
            var motion = WitchMotion()
            var cellX = 0
            var pose = Self.step(&motion, Self.input(facing: facing))
            XCTAssertEqual(motion.phase, 400)
            XCTAssertEqual(pose[WitchRig.Joint.footNear.rawValue],
                           FixedPoint(x: Int32(171 * direction), y: 228))
            var plantedTicks = 0
            for tick in 1...256 {
                let previousPose = pose
                let previousPhase = motion.phase
                let previousX = 256 * cellX
                cellX += direction
                pose = Self.step(&motion, Self.input(dx: direction, facing: facing))
                for leg in legs {
                    guard (previousPhase + leg.offset) & 4095 <= 992,
                          (motion.phase + leg.offset) & 4095 <= 992 else { continue }
                    let before = previousPose[leg.joint.rawValue]
                    let after = pose[leg.joint.rawValue]
                    XCTAssertLessThanOrEqual(abs(256 * cellX + Int(after.x) - previousX - Int(before.x)), 2,
                                             "\(leg.joint) tick \(tick) \(facing)")
                    XCTAssertLessThanOrEqual(abs(after.y - before.y), 1, "\(leg.joint) tick \(tick) \(facing)")
                    plantedTicks += 1
                }
            }
            // Nine whole cycles visit every multiple of 16 once per leg; 54 of them
            // (0...848) start a tick that stays in the stance.
            XCTAssertEqual(plantedTicks, 108)
        }
    }

    func testContinuitySweep() {
        for facing in Self.facings {
            var sweep = Sweep(facing: facing, seeds: Self.seeds)
            sweep.run()
            XCTAssertEqual(sweep.sequenceCount, 6512)
            XCTAssertEqual(sweep.tickCount, 66_748)
            XCTAssertEqual(sweep.violationCount, 0, "\(facing): \(sweep.firstViolation)")
        }
    }

    func testImpulseSaturates() {
        for facing in Self.facings {
            let start = Self.running(facing: facing)
            for seed in Self.seeds {
                var expected: WitchMotion?
                for cells in 2...3 {
                    for impact in 0...12 {
                        var motion = start
                        motion.impulseDip = seed
                        Self.step(&motion, Self.input(dx: Int(facing.sign), dy: cells, groundedBefore: false,
                                                      facing: facing, landingImpact: impact))
                        if let expected {
                            XCTAssertEqual(motion, expected, "seed \(seed) cells \(cells) impact \(impact)")
                        }
                        expected = motion
                    }
                }
            }
        }
    }

    /// The impulse dip on the tick of `first` and on the idle ticks after it.
    private static func impulseDips(after first: WitchMotionInput, count: Int,
                                    facing: RagdollFacing) -> [Int] {
        var motion = WitchMotion()
        var next = first
        return (0..<count).map { _ in
            step(&motion, next)
            next = input(facing: facing)
            return motion.impulseDip
        }
    }

    func testImpulseDecays() {
        for facing in Self.facings {
            let full = [220, 180, 140, 100, 60, 20, 0]
            for cells in 1...3 {
                let stepUp = Self.input(dx: Int(facing.sign), dy: cells, facing: facing)
                XCTAssertEqual(Self.impulseDips(after: stepUp, count: 7, facing: facing),
                               cells == 1 ? [144, 104, 64, 24, 0, 0, 0] : full)
            }
            for impact in [11, 12] {
                let landing = Self.input(groundedBefore: false, facing: facing, landingImpact: impact)
                XCTAssertEqual(Self.impulseDips(after: landing, count: 7, facing: facing), full)
            }
            let soft = Self.input(groundedBefore: false, facing: facing, landingImpact: 5)
            XCTAssertEqual(Self.impulseDips(after: soft, count: 4, facing: facing), [100, 60, 20, 0])

            var previous = 0
            for impact in 0...20 {
                let landing = Self.input(groundedBefore: false, facing: facing, landingImpact: impact)
                let dips = Self.impulseDips(after: landing, count: 7, facing: facing)
                XCTAssertGreaterThanOrEqual(dips[0], previous)
                XCTAssertLessThanOrEqual(dips[0], 220)
                XCTAssertEqual(dips[6], 0)
                previous = dips[0]
            }
            XCTAssertEqual(previous, 220)
        }
    }

    func testFacingFollowsTheEffectiveHorizontalInput() {
        var motion = WitchMotion()
        XCTAssertEqual(motion.facing, .right)
        let still = FixtureCharacter()
        // A status that blocks movement passes 0, whatever key is held.
        let blocked = WitchMotionInput(before: still, after: still, horizontal: 0)
        XCTAssertNil(blocked.facing)
        Self.step(&motion, blocked)
        XCTAssertEqual(motion.facing, .right)
        Self.step(&motion, WitchMotionInput(before: still, after: still, horizontal: -1))
        XCTAssertEqual(motion.facing, .left)
        Self.step(&motion, blocked)
        XCTAssertEqual(motion.facing, .left)
        Self.step(&motion, WitchMotionInput(before: still, after: still, horizontal: 1))
        XCTAssertEqual(motion.facing, .right)
    }

    private static func character(x: Int = 0, y: Int = 0, grounded: Bool = true, verticalVelocity: Int = 0,
                                  lastLandingImpactVelocity: Int = 0, levitationEnergy: Int = 100,
                                  landedThisTick: Bool = false) -> FixtureCharacter {
        FixtureCharacter(position: CellPosition(x: x, y: y), grounded: grounded,
                         verticalVelocity: verticalVelocity, verticalRemainder: 0,
                         lastLandingImpactVelocity: lastLandingImpactVelocity,
                         levitationEnergy: levitationEnergy, landedThisTick: landedThisTick)
    }

    func testInputDerivesMovementAndGrounding() {
        let input = WitchMotionInput(before: Self.character(x: 3, y: 4, grounded: false),
                                     after: Self.character(x: 2, y: 6), horizontal: -1)
        XCTAssertEqual(input.dx, -1)
        XCTAssertEqual(input.dy, 2)
        XCTAssertFalse(input.groundedBefore)
        XCTAssertTrue(input.groundedAfter)
    }

    func testLevitatingWhenTheEnergyFell() {
        for (energy, isLevitating) in [(99, true), (100, false), (102, false)] {
            let input = WitchMotionInput(before: Self.character(),
                                         after: Self.character(levitationEnergy: energy), horizontal: 0)
            XCTAssertEqual(input.isLevitating, isLevitating, "\(energy)")
        }
    }

    func testVerticalDirectionIsTheVelocitySignWithoutMovement() {
        for (velocity, direction) in [(7, 1), (0, 0), (-3, -1)] {
            let input = WitchMotionInput(
                before: Self.character(grounded: false),
                after: Self.character(grounded: false, verticalVelocity: velocity), horizontal: 0)
            XCTAssertEqual(input.dy, 0)
            XCTAssertEqual(input.verticalDirection, direction)
        }
    }

    func testStepUpNeedsGroundAWalkAndARise() {
        for cells in 1...3 {
            XCTAssertEqual(Self.input(dx: -1, dy: cells).stepUpCells, cells)
        }
        for dy in [-1, 0, 4] {
            XCTAssertEqual(Self.input(dx: 1, dy: dy).stepUpCells, 0)
        }
        XCTAssertEqual(Self.input(dx: 0, dy: 1).stepUpCells, 0)
        XCTAssertEqual(Self.input(dx: 1, dy: 1, groundedAfter: false).stepUpCells, 0)
    }

    func testLandingAndStepUpInOneTick() {
        let input = WitchMotionInput(
            before: Self.character(grounded: false),
            after: Self.character(x: 1, y: 2, lastLandingImpactVelocity: 6, landedThisTick: true),
            horizontal: 1)
        XCTAssertEqual(input.stepUpCells, 2)
        XCTAssertEqual(input.landingImpact, 6)
    }

    func testLandingImpactOnlyOnTheLandingTick() {
        let input = WitchMotionInput(before: Self.character(),
                                     after: Self.character(lastLandingImpactVelocity: 9), horizontal: 0)
        XCTAssertEqual(input.landingImpact, 0)
    }

    func testAirborneStates() {
        for facing in Self.facings {
            let direction = Int(facing.sign)
            var walkOff = Self.running(facing: facing)
            var wasGrounded = true
            for tick in 1...6 {
                Self.step(&walkOff, Self.input(dx: direction, groundedBefore: wasGrounded,
                                               groundedAfter: false, verticalDirection: -1, facing: facing))
                wasGrounded = false
                XCTAssertEqual(walkOff.state, tick < 5 ? .run : .falling, "tick \(tick)")
            }

            var jump = Self.running(facing: facing)
            Self.step(&jump, Self.input(groundedAfter: false, verticalDirection: 1, facing: facing))
            XCTAssertEqual(jump.state, .rising)
            // At the apex the velocity is 0.
            Self.step(&jump, Self.input(groundedBefore: false, groundedAfter: false, facing: facing))
            XCTAssertEqual(jump.state, .falling)

            var levitation = Self.running(facing: facing)
            Self.step(&levitation, Self.input(groundedAfter: false, verticalDirection: -1,
                                              isLevitating: true, facing: facing))
            XCTAssertEqual(levitation.state, .levitating)

            var fresh = WitchMotion()
            Self.step(&fresh, Self.input(groundedBefore: false, groundedAfter: false, facing: facing))
            XCTAssertEqual(fresh.state, .falling)
        }
    }

    func testAnAirborneSpellWithoutRisingKeepsTheGaitForFourTicks() {
        for facing in Self.facings {
            var motion = Self.running(facing: facing)
            var wasGrounded = true
            for tick in 1...5 {
                Self.step(&motion, Self.input(dx: Int(facing.sign), dy: 1, groundedBefore: wasGrounded,
                                              groundedAfter: false, facing: facing))
                wasGrounded = false
                XCTAssertEqual(motion.state, tick < 5 ? .run : .falling, "tick \(tick)")
            }

            // Rising spends the grace.
            var jumped = Self.running(facing: facing)
            Self.step(&jumped, Self.input(groundedAfter: false, verticalDirection: 1, facing: facing))
            Self.step(&jumped, Self.input(dy: 1, groundedBefore: false, groundedAfter: false, facing: facing))
            XCTAssertEqual(jumped.state, .falling)
        }
    }

    func testBlockedWalkingHoldsThePhaseAndIdles() {
        for facing in Self.facings {
            var motion = Self.running(facing: facing)
            let phase = motion.phase
            for _ in 0..<8 {
                Self.step(&motion, Self.input(facing: facing))
                XCTAssertEqual(motion.state, .idle)
                XCTAssertEqual(motion.phase, phase)
                XCTAssertEqual(motion.facing, facing)
            }
            XCTAssertFalse(motion.isBlending)
        }
    }

    func testAirbornePhaseIsFrozen() {
        for facing in Self.facings {
            var motion = Self.running(facing: facing)
            let phase = motion.phase
            var wasGrounded = true
            for tick in 0..<10 {
                Self.step(&motion, Self.input(dx: Int(facing.sign) * (1 + tick % 2), groundedBefore: wasGrounded,
                                              groundedAfter: false, verticalDirection: -1, facing: facing))
                wasGrounded = false
                XCTAssertEqual(motion.phase, phase)
            }
        }
    }

    func testResetIsANewMotion() {
        var motion = Self.running(facing: .left)
        Self.step(&motion, Self.input(groundedAfter: false, verticalDirection: 1, facing: .left))
        motion.reset()
        XCTAssertEqual(motion, WitchMotion())
    }

    func testTheSameInputGivesTheSamePoses() {
        let script = (0..<300).map { tick -> WitchMotionInput in
            let spell = (tick / 7) % 5
            let isAirborne = spell >= 2
            let wasAirborne = tick > 0 && ((tick - 1) / 7) % 5 >= 2
            return Self.input(dx: spell == 0 ? 0 : 1, dy: tick % 31 == 0 ? 2 : 0,
                              groundedBefore: !wasAirborne, groundedAfter: !isAirborne,
                              verticalDirection: spell == 2 ? 1 : (spell == 3 ? -1 : 0),
                              isLevitating: spell == 4, facing: (tick / 53) % 2 == 0 ? .right : .left,
                              landingImpact: !isAirborne && wasAirborne ? tick % 13 : 0)
        }
        var first = WitchMotion()
        let poses = script.map { Self.step(&first, $0) }
        var second = WitchMotion()
        for (tick, input) in script.enumerated() {
            XCTAssertEqual(Self.step(&second, input), poses[tick], "tick \(tick)")
        }
    }

    /// Seeded walks of short spells, so state changes pile up inside one blend,
    /// with step-ups, landings and turns among them.
    func testRepeatedlyInterruptedBlendsStayContinuousAndEnd() {
        var walk = InterruptionWalk()
        for seed in 0..<8 {
            walk.run(seed: UInt64(seed), ticks: 3_000)
        }
        XCTAssertNil(walk.firstViolation)
        XCTAssertEqual(walk.tickCount, 24_000)
        for facing in Self.facings {
            let counts = walk.counts[facing == .right ? 0 : 1]
            XCTAssertGreaterThan(counts.interruptedTwice, 0, "\(facing)")
            XCTAssertGreaterThan(counts.interruptedThrice, 0, "\(facing)")
            XCTAssertGreaterThan(counts.stepUps, 0, "\(facing)")
            XCTAssertGreaterThan(counts.landings, 0, "\(facing)")
        }
    }

    private struct InterruptionWalk {
        /// What happened inside blends that had been interrupted at least twice.
        struct Counts {
            var interruptedTwice = 0
            var interruptedThrice = 0
            var stepUps = 0
            var landings = 0
        }

        private(set) var counts = [Counts(), Counts()]
        private(set) var tickCount = 0
        private(set) var firstViolation: String?
        private var context = ""

        mutating func run(seed: UInt64, ticks: Int) {
            var random = SplitMix64(seed: seed)
            func roll(_ bound: Int) -> Int { Int(random.next() % UInt64(bound)) }
            var motion = WitchMotion()
            var pose = WitchRig.referencePose
            motion.writePose(into: &pose)
            var isGrounded = true
            var facing = RagdollFacing.right
            var kind = Sweep.Kind.idle
            var spellRemaining = 0
            // State changes since the running blend began, its first one not counted.
            var interruptions = 0
            for tick in 0..<ticks {
                if spellRemaining == 0 {
                    kind = Sweep.Kind.allCases[roll(Sweep.Kind.allCases.count)]
                    spellRemaining = 1 + (roll(8) == 0 ? roll(12) : roll(3))
                    if roll(6) == 0 { facing = facing == .right ? .left : .right }
                }
                spellRemaining -= 1
                var input = kind.input(wasGrounded: isGrounded, facing: facing)
                if kind == .run && roll(3) == 0 { input.dy = 1 + roll(3) }
                if kind.isGrounded && !isGrounded { input.landingImpact = 1 + roll(12) }
                isGrounded = kind.isGrounded

                let state = motion.state
                let wasBlending = motion.isBlending
                context = "seed \(seed) tick \(tick): \(input), after state \(state)"
                advance(&motion, &pose, input)
                tickCount += 1
                if motion.state != state {
                    interruptions = wasBlending ? interruptions + 1 : 0
                } else if !wasBlending {
                    interruptions = 0
                }
                if interruptions >= 2 {
                    let side = motion.facing == .right ? 0 : 1
                    if motion.state != state && interruptions == 2 { counts[side].interruptedTwice += 1 }
                    if motion.state != state && interruptions == 3 { counts[side].interruptedThrice += 1 }
                    if input.stepUpCells > 0 { counts[side].stepUps += 1 }
                    if input.landingImpact > 0 { counts[side].landings += 1 }
                }
                checkSettling(motion, pose, kind: kind, wasGrounded: isGrounded)
            }
        }

        /// From here, holding `kind` ends the blend on its target pose.
        private mutating func checkSettling(_ start: WitchMotion, _ startPose: [FixedPoint],
                                            kind: Sweep.Kind, wasGrounded: Bool) {
            var motion = start
            var pose = startPose
            // Four ticks of grace, six of blend and six of impulse decay at most.
            for _ in 0..<16 {
                advance(&motion, &pose, kind.input(wasGrounded: wasGrounded, facing: start.facing))
            }
            let expected: WitchMotion.State = switch kind {
            case .idle: .idle
            case .run: .run
            case .rising: .rising
            case .falling: .falling
            case .levitating: .levitating
            }
            var target = WitchRig.referencePose
            WitchMotion.writePose(WitchMotion.targets(for: expected, phase: motion.phase), impulseDip: 0,
                                  facing: motion.facing, into: &target)
            if motion.state != expected || motion.isBlending || pose != target {
                fail("holding \(kind) did not settle: \(motion.state), blending \(motion.isBlending)")
            }
        }

        private mutating func advance(_ motion: inout WitchMotion, _ pose: inout [FixedPoint],
                                      _ input: WitchMotionInput) {
            let before = pose
            let facing = motion.facing
            motion.advance(input)
            motion.writePose(into: &pose)
            if let violation = WitchPoseGeometry.violation(pose: pose, facing: motion.facing,
                                                           rootDip: motion.rootDip) {
                fail(violation)
            }
            // A turn mirrors and re-places the pose.
            guard motion.facing == facing else { return }
            let root = WitchRig.Joint.root.rawValue
            for joint in WitchPoseGeometry.drivenIndices {
                let movedX = (pose[joint].x - pose[root].x) - (before[joint].x - before[root].x)
                let movedY = (pose[joint].y - pose[root].y) - (before[joint].y - before[root].y)
                if abs(movedX) > 683 || abs(movedY) > 683 {
                    fail("\(WitchRig.rig.jointNames[joint]) moved (\(movedX),\(movedY))")
                }
            }
        }

        private mutating func fail(_ message: String) {
            if firstViolation == nil { firstViolation = "\(context): \(message)" }
        }
    }

    /// Every input change from every settled start, with every impulse on every
    /// tick: no joint jumps, no pose breaks, every blend ends.
    private struct Sweep {
        fileprivate enum Kind: CaseIterable {
            case idle, run, rising, falling, levitating

            var isGrounded: Bool { self == .idle || self == .run }

            func input(wasGrounded: Bool, facing: RagdollFacing) -> WitchMotionInput {
                WitchMotionTests.input(dx: self == .idle ? 0 : Int(facing.sign), groundedBefore: wasGrounded,
                                       groundedAfter: isGrounded,
                                       verticalDirection: isGrounded ? 0 : (self == .falling ? -1 : 1),
                                       isLevitating: self == .levitating, facing: facing)
            }
        }

        private struct Walker {
            var motion = WitchMotion()
            var isGrounded = true
            /// Ticks since the state changed, the changing tick included.
            var stateAge = 100
        }

        let facing: RagdollFacing
        let seeds: [Int]
        private(set) var sequenceCount = 0
        private(set) var tickCount = 0
        private(set) var violationCount = 0
        private(set) var firstViolation = ""
        private var context = (start: "", first: Kind.idle, depth: 0, second: Kind.idle, tick: 0)
        private var posesBefore: [[FixedPoint]]
        private var poseAfter = WitchRig.referencePose

        init(facing: RagdollFacing, seeds: [Int]) {
            self.facing = facing
            self.seeds = seeds
            posesBefore = seeds.map { _ in WitchRig.referencePose }
        }

        mutating func run() {
            var starts: [(kind: Kind, phase: Int, walker: Walker)] = [(.idle, 400, settled(.idle, phase: 400))]
            for kind in Kind.allCases where kind != .idle {
                for index in 0..<16 {
                    let phase = 160 + 256 * index
                    starts.append((kind, phase, settled(kind, phase: phase)))
                }
            }
            for start in starts {
                for first in Kind.allCases where first != start.kind {
                    var prefix = start.walker
                    // Long enough to outlast the grace of a walk-off.
                    let depthLimit = first == .falling && start.walker.isGrounded ? 10 : 6
                    for depth in 1...depthLimit {
                        context = ("\(start.kind) \(start.phase)", first, depth, first, 0)
                        tick(&prefix, first)
                        for second in Kind.allCases where second != first {
                            var branch = prefix
                            for index in 1...10 {
                                context = ("\(start.kind) \(start.phase)", first, depth, second, index)
                                tick(&branch, second)
                            }
                            sequenceCount += 1
                        }
                    }
                }
            }
        }

        private mutating func settled(_ kind: Kind, phase: Int) -> Walker {
            var walker = Walker()
            func apply(_ next: Kind) {
                walker.motion.advance(next.input(wasGrounded: walker.isGrounded, facing: facing))
                walker.isGrounded = next.isGrounded
            }
            if kind == .idle {
                apply(.idle)
            } else {
                var ticks = 0
                while ticks < 4 || walker.motion.phase != phase {
                    apply(.run)
                    ticks += 1
                }
                if kind != .run {
                    for _ in 0..<12 { apply(kind) }
                }
            }
            let expected: WitchMotion.State = switch kind {
            case .idle: .idle
            case .run: .run
            case .rising: .rising
            case .falling: .falling
            case .levitating: .levitating
            }
            if walker.motion.state != expected || walker.motion.phase != phase || walker.motion.isBlending {
                fail("start \(kind) \(phase) did not settle")
            }
            return walker
        }

        /// Checks every impulse variant of one tick of `kind`, then takes the
        /// tick without an impulse.
        private mutating func tick(_ walker: inout Walker, _ kind: Kind) {
            let input = kind.input(wasGrounded: walker.isGrounded, facing: facing)
            var next = walker.motion
            next.advance(input)
            tickCount += 1
            let stateAge = next.state == walker.motion.state ? walker.stateAge + 1 : 1
            if stateAge >= 6 && next.isBlending { fail("blend still running after \(stateAge) ticks") }

            for index in seeds.indices {
                var seeded = walker.motion
                seeded.impulseDip = seeds[index]
                seeded.writePose(into: &posesBefore[index])
            }
            for index in seeds.indices {
                check(walker.motion, input, seed: index, expecting: next)
                if kind == .run {
                    var stepped = input
                    stepped.dy = 1
                    check(walker.motion, stepped, seed: index, expecting: next)
                }
                if kind.isGrounded && !walker.isGrounded {
                    for impact in 0...12 {
                        var landed = input
                        landed.landingImpact = impact
                        check(walker.motion, landed, seed: index, expecting: next)
                    }
                }
            }
            walker = Walker(motion: next, isGrounded: input.groundedAfter, stateAge: stateAge)
        }

        private mutating func check(_ start: WitchMotion, _ input: WitchMotionInput, seed: Int,
                                    expecting unseeded: WitchMotion) {
            var motion = start
            motion.impulseDip = seeds[seed]
            motion.advance(input)
            motion.writePose(into: &poseAfter)
            let root = WitchRig.Joint.root.rawValue
            let before = posesBefore[seed]
            for joint in WitchPoseGeometry.drivenIndices {
                let movedX = (poseAfter[joint].x - poseAfter[root].x) - (before[joint].x - before[root].x)
                let movedY = (poseAfter[joint].y - poseAfter[root].y) - (before[joint].y - before[root].y)
                if abs(movedX) > 683 || abs(movedY) > 683 {
                    fail("\(WitchRig.rig.jointNames[joint]) moved (\(movedX),\(movedY)) from dip "
                        + "\(seeds[seed]), step \(input.stepUpCells), impact \(input.landingImpact)")
                }
            }
            if let violation = WitchPoseGeometry.violation(pose: poseAfter, facing: facing,
                                                           rootDip: motion.rootDip) {
                fail("\(violation) from dip \(seeds[seed]), step \(input.stepUpCells), "
                    + "impact \(input.landingImpact)")
            }
            motion.impulseDip = unseeded.impulseDip
            if motion != unseeded { fail("an impulse changed more than the dip") }
        }

        private mutating func fail(_ message: String) {
            if violationCount == 0 {
                firstViolation = "start \(context.start), \(context.first) x\(context.depth), "
                    + "\(context.second) tick \(context.tick): \(message)"
            }
            violationCount += 1
        }
    }
}
