/// Tests for `CreatureMovementStepper` implementations: `GroundWalkerStepper` and `HopperStepper`.
///
/// Verifies per-mode movement, support checks, death rules, and deterministic arcs.
/// Each stepper is a pure function of `(position, materialAt, bounds) -> CellPosition`,
/// so tests run without a full simulation and are fast and deterministic.
@testable import SimulationCore
import XCTest

final class MovementStepperTests: XCTestCase {
    // MARK: - Test helpers

    private let bounds = Simulation.coordinateBounds

    /// Flat solid floor at y = 0, empty above.
    private func flatFloor(_ cell: CellPosition) -> Material {
        cell.y == 0 ? .solid : .empty
    }

    /// Solid floor with a gap at x=5.
    private func floorWithGap(_ cell: CellPosition) -> Material {
        if cell.y == 0, cell.x != 5 { return .solid }
        return .empty
    }

    /// Solid floor only up to x=8 (floor ends, void beyond).
    private func floorEndingAt(_ cell: CellPosition) -> Material {
        if cell.y == 0, cell.x < 9 { return .solid }
        return .empty
    }

    /// Solid floor with a 1-cell ledge up at x=5.
    private func floorWithLedge(_ cell: CellPosition) -> Material {
        if cell.y == 0 { return .solid }
        if cell.y == 1, cell.x >= 5 { return .solid }
        return .empty
    }

    /// Solid floor with a ceiling above at y=3.
    private func floorWithCeiling(_ cell: CellPosition) -> Material {
        if cell.y == 0 { return .solid }
        if cell.y == 3 { return .solid }
        return .empty
    }

    /// All solid (traps creatures).
    private func allSolid(_ cell: CellPosition) -> Material { .solid }

    /// No floor — void.
    private func void(_ cell: CellPosition) -> Material { .empty }

    private let farPlayer = CellPosition(x: 100, y: 100)

    // MARK: - GroundWalkerStepper

    func testGroundWalkerCanStandOnSolidFloor() {
        let stepper = GroundWalkerStepper(width: 3, height: 2)
        XCTAssertTrue(stepper.canStand(at: CellPosition(x: 10, y: 1), bounds: bounds, materialAt: flatFloor))
        XCTAssertTrue(stepper.canStand(at: CellPosition(x: -5, y: 1), bounds: bounds, materialAt: flatFloor))
    }

    func testGroundWalkerCannotStandWithoutFloor() {
        let stepper = GroundWalkerStepper(width: 3, height: 2)
        XCTAssertFalse(stepper.canStand(at: CellPosition(x: 10, y: 5), bounds: bounds, materialAt: flatFloor))
        XCTAssertFalse(stepper.canStand(at: CellPosition(x: 10, y: 5), bounds: bounds, materialAt: void))
    }

    func testGroundWalkerCannotStandOverGap() {
        let stepper = GroundWalkerStepper(width: 3, height: 2)
        // At x=4, width=3 covers x=4,5,6. Gap at x=5 => no floor under x=5.
        XCTAssertFalse(stepper.canStand(at: CellPosition(x: 4, y: 1), bounds: bounds, materialAt: floorWithGap))
        // At x=3, covers x=3,4,5 => gap at 5.
        XCTAssertFalse(stepper.canStand(at: CellPosition(x: 3, y: 1), bounds: bounds, materialAt: floorWithGap))
        // At x=6, covers x=6,7,8 => no gap.
        XCTAssertTrue(stepper.canStand(at: CellPosition(x: 6, y: 1), bounds: bounds, materialAt: floorWithGap))
    }

    func testGroundWalkerCannotStandBodyOverlapsSolid() {
        let stepper = GroundWalkerStepper(width: 3, height: 2)
        // Body cells y=1,2 would overlap solid ceiling at y=3? No, height=2 so body at y=1,2.
        // Floor with ceiling at y=3: body at y=1,2 is clear.
        XCTAssertTrue(stepper.canStand(at: CellPosition(x: 10, y: 1), bounds: bounds, materialAt: floorWithCeiling))
        // If body taller, would hit ceiling.
        let tall = GroundWalkerStepper(width: 3, height: 3)
        XCTAssertFalse(tall.canStand(at: CellPosition(x: 10, y: 1), bounds: bounds, materialAt: floorWithCeiling))
    }

    func testGroundWalkerDeathRuleUnsupported() {
        let stepper = GroundWalkerStepper(width: 3, height: 2)
        XCTAssertFalse(stepper.deathRule(at: CellPosition(x: 10, y: 1), bounds: bounds, materialAt: flatFloor))
        XCTAssertTrue(stepper.deathRule(at: CellPosition(x: 10, y: 5), bounds: bounds, materialAt: flatFloor))
        XCTAssertTrue(stepper.deathRule(at: CellPosition(x: 10, y: 5), bounds: bounds, materialAt: void))
    }

    func testGroundWalkerStepsOnFlatFloor() {
        let stepper = GroundWalkerStepper(width: 3, height: 2)
        var direction = 1
        var phase = 0
        let pos = CellPosition(x: 10, y: 1)

        let next = stepper.step(into: pos, direction: &direction, movementPhase: &phase,
                                bounds: bounds, materialAt: flatFloor,
                                aim: CreatureAim(characterPosition: farPlayer), state: .wander)
        XCTAssertEqual(next, CellPosition(x: 11, y: 1))
        XCTAssertEqual(direction, 1)
    }

    func testGroundWalkerReversesAtWall() {
        let stepper = GroundWalkerStepper(width: 3, height: 2)
        var direction = 1
        var phase = 0
        // At right bound, candidate x+1 is out of bounds -> canStand fails.
        let pos = CellPosition(x: bounds.upperBound - 2, y: 1)

        let next = stepper.step(into: pos, direction: &direction, movementPhase: &phase,
                                bounds: bounds, materialAt: flatFloor,
                                aim: CreatureAim(characterPosition: farPlayer), state: .wander)
        XCTAssertEqual(next, pos) // Stays in place
        XCTAssertEqual(direction, -1) // Reversed
    }

    func testGroundWalkerReversesAtLedge() {
        let stepper = GroundWalkerStepper(width: 3, height: 2)
        var direction = 1
        var phase = 0
        // Floor ends at x=4; at x=3, candidate x=4 is OK. At x=4, candidate x=5 is gap.
        // Use x=4 where candidate x=5 has no floor.
        let pos = CellPosition(x: 4, y: 1)

        let next = stepper.step(into: pos, direction: &direction, movementPhase: &phase,
                                bounds: bounds, materialAt: floorWithGap,
                                aim: CreatureAim(characterPosition: farPlayer), state: .wander)
        XCTAssertEqual(next, pos)
        XCTAssertEqual(direction, -1)
    }

    func testGroundWalkerDoesNotReverseInChase() {
        let stepper = GroundWalkerStepper(width: 3, height: 2)
        var direction = 1
        var phase = 0
        // Same ledge, but chase state should NOT reverse
        let pos = CellPosition(x: 4, y: 1)

        let next = stepper.step(into: pos, direction: &direction, movementPhase: &phase,
                                bounds: bounds, materialAt: floorWithGap,
                                aim: CreatureAim(characterPosition: farPlayer), state: .chase)
        XCTAssertEqual(next, pos)
        XCTAssertEqual(direction, 1) // Does NOT reverse in chase
    }

    func testGroundWalkerChasesPlayerHorizontally() {
        let stepper = GroundWalkerStepper(width: 3, height: 2)
        var direction = -1
        var phase = 0
        let pos = CellPosition(x: 10, y: 1)
        let player = CellPosition(x: 20, y: 1) // Player to the right

        let next = stepper.step(into: pos, direction: &direction, movementPhase: &phase,
                                bounds: bounds, materialAt: flatFloor,
                                aim: CreatureAim(characterPosition: player), state: .chase)
        XCTAssertEqual(next, CellPosition(x: 11, y: 1))
        XCTAssertEqual(direction, 1) // Turns toward player
    }

    // MARK: - HopperStepper

    func testHopperCanStandOnSolidFloor() {
        let stepper = HopperStepper(width: 3, height: 3, hopInterval: 5)
        XCTAssertTrue(stepper.canStand(at: CellPosition(x: 10, y: 1), bounds: bounds, materialAt: flatFloor))
    }

    func testHopperCannotStandWithoutFloor() {
        let stepper = HopperStepper(width: 3, height: 3, hopInterval: 5)
        XCTAssertFalse(stepper.canStand(at: CellPosition(x: 10, y: 5), bounds: bounds, materialAt: flatFloor))
        XCTAssertFalse(stepper.canStand(at: CellPosition(x: 10, y: 5), bounds: bounds, materialAt: void))
    }

    func testHopperCanStandOverGap() {
        let stepper = HopperStepper(width: 3, height: 3, hopInterval: 5)
        // canStand checks floor under full width. floorWithGap has gap at x=5.
        // At x=4, width=3 covers x=4,5,6 -> x=5 has no floor -> cannot stand
        XCTAssertFalse(stepper.canStand(at: CellPosition(x: 4, y: 1), bounds: bounds, materialAt: floorWithGap))
        // At x=2, covers x=2,3,4 -> all solid
        XCTAssertTrue(stepper.canStand(at: CellPosition(x: 2, y: 1), bounds: bounds, materialAt: floorWithGap))
    }

    func testHopperDeathRuleTrappedInSolid() {
        let stepper = HopperStepper(width: 3, height: 3, hopInterval: 5)
        // In all solid, all 4 neighbors blocked -> trapped -> dies
        XCTAssertTrue(stepper.deathRule(at: CellPosition(x: 10, y: 10), bounds: bounds, materialAt: allSolid))
        // On flat floor, not trapped (down is solid but up/left/right empty)
        XCTAssertFalse(stepper.deathRule(at: CellPosition(x: 10, y: 1), bounds: bounds, materialAt: flatFloor))
        // In void, not trapped (all empty)
        XCTAssertFalse(stepper.deathRule(at: CellPosition(x: 10, y: 10), bounds: bounds, materialAt: void))
    }

    func testHopperHopCadenceAndArc() {
        // Arc: +1, +1, 0, -1, -1, 0 = net 0 over 6 ticks (launch + 5 mid-hop)
        let stepper = HopperStepper(width: 3, height: 3, hopInterval: 4)
        var direction = 1
        var phase = 0
        var pos = CellPosition(x: 10, y: 1)

        // Ticks 1-3: on ground, phase increments
        for _ in 1..<4 {
            pos = stepper.step(into: pos, direction: &direction, movementPhase: &phase,
                               bounds: bounds, materialAt: flatFloor,
                               aim: CreatureAim(characterPosition: farPlayer), state: .wander)
            XCTAssertEqual(pos.y, 1, "Should stay on ground during cadence")
        }

        // Tick 4: phase == hopInterval -> launch! y += 1
        pos = stepper.step(into: pos, direction: &direction, movementPhase: &phase,
                           bounds: bounds, materialAt: flatFloor,
                           aim: CreatureAim(characterPosition: farPlayer), state: .wander)
        XCTAssertEqual(pos.y, 2, "Launch: y+1")
        XCTAssertEqual(phase, -5, "Phase = -jumpArc.count+1 = -6+1 = -5")

        // Tick 5: mid-hop, idx = 6 + (-5) = 1 -> y += 1 (apex +2 total)
        pos = stepper.step(into: pos, direction: &direction, movementPhase: &phase,
                           bounds: bounds, materialAt: flatFloor,
                           aim: CreatureAim(characterPosition: farPlayer), state: .wander)
        XCTAssertEqual(pos.y, 3, "Apex: y+1 from launch")
        XCTAssertEqual(phase, -4)

        // Tick 6: idx = 2 -> y += 0 (hold at apex)
        pos = stepper.step(into: pos, direction: &direction, movementPhase: &phase,
                           bounds: bounds, materialAt: flatFloor,
                           aim: CreatureAim(characterPosition: farPlayer), state: .wander)
        XCTAssertEqual(pos.y, 3, "Hold at apex")
        XCTAssertEqual(phase, -3)

        // Tick 7: idx = 3 -> y += -1 (descend)
        pos = stepper.step(into: pos, direction: &direction, movementPhase: &phase,
                           bounds: bounds, materialAt: flatFloor,
                           aim: CreatureAim(characterPosition: farPlayer), state: .wander)
        XCTAssertEqual(pos.y, 2, "Descend: y-1")
        XCTAssertEqual(phase, -2)

        // Tick 8: idx = 4 -> y += -1 (back to ground level)
        pos = stepper.step(into: pos, direction: &direction, movementPhase: &phase,
                           bounds: bounds, materialAt: flatFloor,
                           aim: CreatureAim(characterPosition: farPlayer), state: .wander)
        XCTAssertEqual(pos.y, 1, "Back to ground level")
        XCTAssertEqual(phase, -1)

        // Tick 9: idx = 5 -> y += 0 (settle)
        pos = stepper.step(into: pos, direction: &direction, movementPhase: &phase,
                           bounds: bounds, materialAt: flatFloor,
                           aim: CreatureAim(characterPosition: farPlayer), state: .wander)
        XCTAssertEqual(pos.y, 1, "Settle")
        XCTAssertEqual(phase, 0, "Phase reset to 0 on landing")

        // Next tick back to counting
        pos = stepper.step(into: pos, direction: &direction, movementPhase: &phase,
                           bounds: bounds, materialAt: flatFloor,
                           aim: CreatureAim(characterPosition: farPlayer), state: .wander)
        XCTAssertEqual(pos.y, 1)
        XCTAssertEqual(phase, 1)
    }

    func testHopperHorizontalMovementDuringHop() {
        let stepper = HopperStepper(width: 3, height: 3, hopInterval: 4)
        var direction = 1
        var phase = 3 // One tick before launch
        var pos = CellPosition(x: 10, y: 1)

        // Launch tick: x += 1
        pos = stepper.step(into: pos, direction: &direction, movementPhase: &phase,
                           bounds: bounds, materialAt: flatFloor,
                           aim: CreatureAim(characterPosition: farPlayer), state: .wander)
        XCTAssertEqual(pos.x, 11, "Moves horizontally on launch")

        // Apex tick 1: x += 1
        pos = stepper.step(into: pos, direction: &direction, movementPhase: &phase,
                           bounds: bounds, materialAt: flatFloor,
                           aim: CreatureAim(characterPosition: farPlayer), state: .wander)
        XCTAssertEqual(pos.x, 12, "Moves horizontally at apex")

        // Hold at apex: x += 1
        pos = stepper.step(into: pos, direction: &direction, movementPhase: &phase,
                           bounds: bounds, materialAt: flatFloor,
                           aim: CreatureAim(characterPosition: farPlayer), state: .wander)
        XCTAssertEqual(pos.x, 13, "Moves horizontally at apex hold")

        // Descend: x += 1
        pos = stepper.step(into: pos, direction: &direction, movementPhase: &phase,
                           bounds: bounds, materialAt: flatFloor,
                           aim: CreatureAim(characterPosition: farPlayer), state: .wander)
        XCTAssertEqual(pos.x, 14, "Moves horizontally on descend")

        // Back to ground: x += 1
        pos = stepper.step(into: pos, direction: &direction, movementPhase: &phase,
                           bounds: bounds, materialAt: flatFloor,
                           aim: CreatureAim(characterPosition: farPlayer), state: .wander)
        XCTAssertEqual(pos.x, 15, "Moves horizontally on return")

        // Settle: x += 1
        pos = stepper.step(into: pos, direction: &direction, movementPhase: &phase,
                           bounds: bounds, materialAt: flatFloor,
                           aim: CreatureAim(characterPosition: farPlayer), state: .wander)
        XCTAssertEqual(pos.x, 16, "Moves horizontally on settle")
        XCTAssertEqual(phase, 0)
    }

    func testHopperDoesNotMoveHorizontallyWhenDirectionZero() {
        let stepper = HopperStepper(width: 3, height: 3, hopInterval: 4)
        var direction = 0
        var phase = 3
        var pos = CellPosition(x: 10, y: 1)

        pos = stepper.step(into: pos, direction: &direction, movementPhase: &phase,
                           bounds: bounds, materialAt: flatFloor,
                           aim: CreatureAim(characterPosition: farPlayer), state: .wander)
        XCTAssertEqual(pos.x, 10, "No horizontal movement when direction=0")

        pos = stepper.step(into: pos, direction: &direction, movementPhase: &phase,
                           bounds: bounds, materialAt: flatFloor,
                           aim: CreatureAim(characterPosition: farPlayer), state: .wander)
        XCTAssertEqual(pos.x, 10)
    }

    func testHopperFallsWhenUnsupported() {
        let stepper = HopperStepper(width: 3, height: 3, hopInterval: 4)
        var direction = 1
        var phase = 0
        var pos = CellPosition(x: 10, y: 5) // No floor

        pos = stepper.step(into: pos, direction: &direction, movementPhase: &phase,
                           bounds: bounds, materialAt: flatFloor,
                           aim: CreatureAim(characterPosition: farPlayer), state: .wander)
        XCTAssertEqual(pos.y, 4, "Falls one cell")
        XCTAssertEqual(phase, 0, "Phase reset on fall")
    }

    func testHopperFallsAfterHoppingOffLedge() {
        // Hopper launches from edge of floor (x=4, covers 4,5,6 - floor at x=4 only)
        // Launches, arcs, and lands over void (no floor at x=7+)
        // hopInterval=1: launches immediately
        let stepper = HopperStepper(width: 3, height: 3, hopInterval: 1)
        var direction = 1
        var phase = 0
        var pos = CellPosition(x: 4, y: 1) // At edge

        // Launch
        pos = stepper.step(into: pos, direction: &direction, movementPhase: &phase,
                           bounds: bounds, materialAt: floorEndingAt,
                           aim: CreatureAim(characterPosition: farPlayer), state: .wander)
        XCTAssertEqual(pos, CellPosition(x: 5, y: 2))

        // Apex
        pos = stepper.step(into: pos, direction: &direction, movementPhase: &phase,
                           bounds: bounds, materialAt: floorEndingAt,
                           aim: CreatureAim(characterPosition: farPlayer), state: .wander)
        XCTAssertEqual(pos, CellPosition(x: 6, y: 3))

        // Hold
        pos = stepper.step(into: pos, direction: &direction, movementPhase: &phase,
                           bounds: bounds, materialAt: floorEndingAt,
                           aim: CreatureAim(characterPosition: farPlayer), state: .wander)
        XCTAssertEqual(pos, CellPosition(x: 7, y: 3))

        // Descend
        pos = stepper.step(into: pos, direction: &direction, movementPhase: &phase,
                           bounds: bounds, materialAt: floorEndingAt,
                           aim: CreatureAim(characterPosition: farPlayer), state: .wander)
        XCTAssertEqual(pos, CellPosition(x: 8, y: 2))

        // Back to ground level (but no floor!)
        pos = stepper.step(into: pos, direction: &direction, movementPhase: &phase,
                           bounds: bounds, materialAt: floorEndingAt,
                           aim: CreatureAim(characterPosition: farPlayer), state: .wander)
        XCTAssertEqual(pos, CellPosition(x: 9, y: 1))

        // Settle - no floor at x=9, y=1 -> falls next tick
        pos = stepper.step(into: pos, direction: &direction, movementPhase: &phase,
                           bounds: bounds, materialAt: floorEndingAt,
                           aim: CreatureAim(characterPosition: farPlayer), state: .wander)
        XCTAssertEqual(pos, CellPosition(x: 10, y: 1))
        XCTAssertEqual(phase, 0)

        // Next tick: unsupported at y=1, x=10 -> falls
        pos = stepper.step(into: pos, direction: &direction, movementPhase: &phase,
                           bounds: bounds, materialAt: floorEndingAt,
                           aim: CreatureAim(characterPosition: farPlayer), state: .wander)
        XCTAssertEqual(pos.y, 0, "Falls after landing over void")
    }

    func testHopperArcClearsGap() {
        // Hopper starts on solid ground (x=2, covers 2,3,4), hops over gap at x=5, lands at x=7+ (solid)
        // 6-tick hop: launch + 5 mid-hop. Each tick x+=1. Total x advance = 6.
        // Start x=2 → end x=8. Gap at x=5 is cleared.
        let stepper = HopperStepper(width: 3, height: 3, hopInterval: 1)
        var direction = 1
        var phase = 0
        var pos = CellPosition(x: 2, y: 1)

        // Launch from solid ground
        pos = stepper.step(into: pos, direction: &direction, movementPhase: &phase,
                           bounds: bounds, materialAt: floorWithGap,
                           aim: CreatureAim(characterPosition: farPlayer), state: .wander)
        XCTAssertEqual(pos, CellPosition(x: 3, y: 2)) // +1, +1

        // Apex 1
        pos = stepper.step(into: pos, direction: &direction, movementPhase: &phase,
                           bounds: bounds, materialAt: floorWithGap,
                           aim: CreatureAim(characterPosition: farPlayer), state: .wander)
        XCTAssertEqual(pos, CellPosition(x: 4, y: 3))

        // Hold at apex
        pos = stepper.step(into: pos, direction: &direction, movementPhase: &phase,
                           bounds: bounds, materialAt: floorWithGap,
                           aim: CreatureAim(characterPosition: farPlayer), state: .wander)
        XCTAssertEqual(pos, CellPosition(x: 5, y: 3))

        // Descend
        pos = stepper.step(into: pos, direction: &direction, movementPhase: &phase,
                           bounds: bounds, materialAt: floorWithGap,
                           aim: CreatureAim(characterPosition: farPlayer), state: .wander)
        XCTAssertEqual(pos, CellPosition(x: 6, y: 2))

        // Back to ground
        pos = stepper.step(into: pos, direction: &direction, movementPhase: &phase,
                           bounds: bounds, materialAt: floorWithGap,
                           aim: CreatureAim(characterPosition: farPlayer), state: .wander)
        XCTAssertEqual(pos, CellPosition(x: 7, y: 1))

        // Settle - now on solid ground at x=7 (body covers 7,8,9 - floor at 7,8,9 is solid)
        pos = stepper.step(into: pos, direction: &direction, movementPhase: &phase,
                           bounds: bounds, materialAt: floorWithGap,
                           aim: CreatureAim(characterPosition: farPlayer), state: .wander)
        XCTAssertEqual(pos, CellPosition(x: 8, y: 1))
        XCTAssertEqual(phase, 0)
    }

    func testHopperReplayDeterminism() {
        let stepper = HopperStepper(width: 3, height: 3, hopInterval: 4)
        var pos1 = CellPosition(x: 10, y: 1)
        var dir1 = 1
        var phase1 = 0

        var pos2 = CellPosition(x: 10, y: 1)
        var dir2 = 1
        var phase2 = 0

        for _ in 0..<50 {
            pos1 = stepper.step(into: pos1, direction: &dir1, movementPhase: &phase1,
                                bounds: bounds, materialAt: flatFloor,
                                aim: CreatureAim(characterPosition: farPlayer), state: .wander)
            pos2 = stepper.step(into: pos2, direction: &dir2, movementPhase: &phase2,
                                bounds: bounds, materialAt: flatFloor,
                                aim: CreatureAim(characterPosition: farPlayer), state: .wander)
        }

        XCTAssertEqual(pos1, pos2)
        XCTAssertEqual(dir1, dir2)
        XCTAssertEqual(phase1, phase2)
    }

    func testGroundWalkerReplayDeterminism() {
        let stepper = GroundWalkerStepper(width: 3, height: 2)
        var pos1 = CellPosition(x: 10, y: 1)
        var dir1 = 1
        var phase1 = 0

        var pos2 = CellPosition(x: 10, y: 1)
        var dir2 = 1
        var phase2 = 0

        for _ in 0..<50 {
            pos1 = stepper.step(into: pos1, direction: &dir1, movementPhase: &phase1,
                                bounds: bounds, materialAt: floorWithGap,
                                aim: CreatureAim(characterPosition: farPlayer), state: .wander)
            pos2 = stepper.step(into: pos2, direction: &dir2, movementPhase: &phase2,
                                bounds: bounds, materialAt: floorWithGap,
                                aim: CreatureAim(characterPosition: farPlayer), state: .wander)
        }

        XCTAssertEqual(pos1, pos2)
        XCTAssertEqual(dir1, dir2)
    }

    // MARK: - Factory

    func testFactoryReturnsGroundWalkerForGroundMode() {
        let species = species(for: .crawler)
        let stepper = MovementStepperFactory.stepper(for: species)
        XCTAssertTrue(stepper is GroundWalkerStepper)
        let gw = stepper as! GroundWalkerStepper
        XCTAssertEqual(gw.width, species.width)
        XCTAssertEqual(gw.height, species.height)
    }

    func testFactoryReturnsHopperForHopperMode() {
        let species = species(for: .bounder)
        let stepper = MovementStepperFactory.stepper(for: species)
        XCTAssertTrue(stepper is HopperStepper)
        let hp = stepper as! HopperStepper
        XCTAssertEqual(hp.width, species.width)
        XCTAssertEqual(hp.height, species.height)
        XCTAssertEqual(hp.hopInterval, species.moveInterval)
    }

    func testFactoryFallsBackToGroundWalkerForDeferredModes() {
        // Use a flyer species from catalog if one existed (no flyers in first slice).
        // Manually construct to test fallback.
        let fallbackSpecies = CreatureSpecies(
            id: "test_flyer",
            width: 4, height: 3, maxHealth: 3, moveInterval: 6,
            detectionRadius: 30, loseInterestRadius: 45,
            biteHitPoints: 6, bitePauseTicks: 20, materialDamageCooldown: 30,
            explosionDamage: 2, explosionRadius: 3, explosionPower: 20,
            projectileDamage: 1, shotHitPoints: 7,
            bloodCellCount: 3, goldDropCount: 5,
            movementMode: .flyer, attackMode: .melee,
            attackCooldown: 0, windUpTicks: 0, dashDistance: 0,
            projectileBlueprintId: nil, healAmount: 0, fleeHealthThreshold: 0.0,
            defenseProfile: "soft", lootTable: .none, spawnTags: ["air"],
            paletteKey: "creature.test_flyer",
            digPower: 0, segmentCount: 0,
            splitProfile: nil
        )
        let stepper = MovementStepperFactory.stepper(for: fallbackSpecies)
        XCTAssertTrue(stepper is GroundWalkerStepper)
    }
}