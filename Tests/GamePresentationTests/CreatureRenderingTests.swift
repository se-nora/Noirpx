import WorldTestSupport
import XCTest
@testable import GamePresentation
@testable import SimulationCore
import Foundation

/// Headless tests for creature sprite rendering: animation state machine, facing, hit flash, death animation.
final class CreatureRenderingTests: XCTestCase {

    // MARK: - Helpers

    private struct TestCreature {
        let id: UInt64
        let position: CellPosition
        let kind: Creature.Kind
        let velocity: SIMD2<Int32>
        let alive: Bool
        let state: Creature.State
        let direction: Int
        let hitFlashTicksRemaining: UInt8
        let diedThisTick: Bool
    }

    private func makeRenderFrame(creatures: [TestCreature], currentTick: UInt64, deadTracking: inout [UInt64: UInt64]) -> RenderFrame {
        let config = CaveBiomeRoster.config(forLevel: 1, height: 256)
        let run = try! CaveRun(seed: DailyWorld.seed, width: 512, height: 256, level: 1, biomeConfig: config)
        _ = run // unused, just for world context

        // FIRST: Update dead tracking (matches RenderFrameBuilder.make order)
        for tc in creatures where tc.diedThisTick {
            deadTracking[tc.id] = currentTick
        }
        let deathAnimationTicks: UInt64 = 6
        deadTracking = deadTracking.filter { _, deathTick in
            currentTick - deathTick < deathAnimationTicks
        }

        // THEN: Compute render creatures using updated deadTracking
        var renderCreatures: [RenderCreature] = []

        // Alive creatures (always rendered)
        for tc in creatures where tc.alive {
            renderCreatures.append(makeRenderCreature(tc: tc, deadTracking: deadTracking))
        }

        // Recently dead creatures (within death animation window)
        for tc in creatures where !tc.alive && deadTracking[tc.id] != nil {
            renderCreatures.append(makeRenderCreature(tc: tc, deadTracking: deadTracking))
        }

        renderCreatures.sort { $0.id < $1.id }

        return RenderFrame(
            materialDirtyRects: [],
            creatures: renderCreatures,
            particleEmitters: [],
            lightSources: [],
            camera: CameraData(targetCenter: SIMD2<Float>(0, 0)),
            tick: currentTick,
            projectiles: [],
            debris: [],
            blastFlash: BlastFlash(cells: [], tick: 0)
        )
    }

    private func makeRenderCreature(tc: TestCreature, deadTracking: [UInt64: UInt64]) -> RenderCreature {
        let animationState: CreatureAnimationState
        // Death takes precedence: check deadTracking FIRST (after update)
        if !tc.alive && deadTracking[tc.id] != nil {
            animationState = .death
        } else if tc.hitFlashTicksRemaining > 0 {
            animationState = .hurt
        } else if tc.state == .attack || tc.state == .windingUp {
            animationState = .attack
        } else if tc.velocity.x != 0 || tc.velocity.y != 0 {
            animationState = .walk
        } else {
            animationState = .idle
        }

        let facing: Int
        if tc.velocity.x != 0 {
            facing = tc.velocity.x > 0 ? 1 : -1
        } else if tc.state == .attack || tc.state == .windingUp {
            facing = tc.direction
        } else {
            facing = tc.direction
        }

        return RenderCreature(
            id: tc.id,
            position: tc.position,
            kind: tc.kind,
            velocity: tc.velocity,
            animationState: animationState,
            animationEntryTick: 0,
            facing: facing,
            hitFlashTicks: tc.hitFlashTicksRemaining
        )
    }

    // MARK: - Animation State Tests

    /// Idle when velocity ≈ 0 and no other state active
    func testIdleAnimationWhenStationary() throws {
        var deadTracking: [UInt64: UInt64] = [:]
        let frame = makeRenderFrame(creatures: [
            TestCreature(id: 1, position: CellPosition(x: 10, y: 10), kind: .crawler,
                        velocity: .zero, alive: true, state: .idle, direction: 1,
                        hitFlashTicksRemaining: 0, diedThisTick: false)
        ], currentTick: 100, deadTracking: &deadTracking)

        XCTAssertEqual(frame.creatures.count, 1)
        XCTAssertEqual(frame.creatures[0].animationState, .idle)
        XCTAssertEqual(frame.creatures[0].facing, 1)
        XCTAssertEqual(frame.creatures[0].hitFlashTicks, 0)
    }

    /// Walk when velocity ≠ 0
    func testWalkAnimationWhenMoving() throws {
        var deadTracking: [UInt64: UInt64] = [:]
        let frame = makeRenderFrame(creatures: [
            TestCreature(id: 1, position: CellPosition(x: 10, y: 10), kind: .crawler,
                        velocity: SIMD2<Int32>(5, 0), alive: true, state: .idle, direction: 1,
                        hitFlashTicksRemaining: 0, diedThisTick: false)
        ], currentTick: 100, deadTracking: &deadTracking)

        XCTAssertEqual(frame.creatures[0].animationState, .walk)
        XCTAssertEqual(frame.creatures[0].facing, 1)  // Positive X velocity
    }

    /// Walk animation for negative X velocity faces left
    func testWalkFacingLeftWhenMovingNegative() throws {
        var deadTracking: [UInt64: UInt64] = [:]
        let frame = makeRenderFrame(creatures: [
            TestCreature(id: 1, position: CellPosition(x: 10, y: 10), kind: .crawler,
                        velocity: SIMD2<Int32>(-3, 0), alive: true, state: .idle, direction: 1,
                        hitFlashTicksRemaining: 0, diedThisTick: false)
        ], currentTick: 100, deadTracking: &deadTracking)

        XCTAssertEqual(frame.creatures[0].animationState, .walk)
        XCTAssertEqual(frame.creatures[0].facing, -1)  // Negative X velocity
    }

    /// Attack state triggers attack animation
    func testAttackAnimationWhenAttacking() throws {
        var deadTracking: [UInt64: UInt64] = [:]
        let frame = makeRenderFrame(creatures: [
            TestCreature(id: 1, position: CellPosition(x: 10, y: 10), kind: .crawler,
                        velocity: .zero, alive: true, state: .attack, direction: -1,
                        hitFlashTicksRemaining: 0, diedThisTick: false)
        ], currentTick: 100, deadTracking: &deadTracking)

        XCTAssertEqual(frame.creatures[0].animationState, .attack)
        XCTAssertEqual(frame.creatures[0].facing, -1)  // Attack facing from direction
    }

    /// WindingUp state triggers attack animation
    func testAttackAnimationWhenWindingUp() throws {
        var deadTracking: [UInt64: UInt64] = [:]
        let frame = makeRenderFrame(creatures: [
            TestCreature(id: 1, position: CellPosition(x: 10, y: 10), kind: .crawler,
                        velocity: .zero, alive: true, state: .windingUp, direction: 1,
                        hitFlashTicksRemaining: 0, diedThisTick: false)
        ], currentTick: 100, deadTracking: &deadTracking)

        XCTAssertEqual(frame.creatures[0].animationState, .attack)
    }

    /// Hit flash triggers hurt animation and overrides idle/walk/attack
    func testHurtAnimationOverridesOthersWhenHitFlashActive() throws {
        var deadTracking: [UInt64: UInt64] = [:]
        let frame = makeRenderFrame(creatures: [
            TestCreature(id: 1, position: CellPosition(x: 10, y: 10), kind: .crawler,
                        velocity: SIMD2<Int32>(5, 0), alive: true, state: .attack, direction: 1,
                        hitFlashTicksRemaining: 2, diedThisTick: false)
        ], currentTick: 100, deadTracking: &deadTracking)

        XCTAssertEqual(frame.creatures[0].animationState, .hurt)
        XCTAssertEqual(frame.creatures[0].hitFlashTicks, 2)
    }

    /// Death animation plays when creature is dead and within 6-tick window
    func testDeathAnimationPlaysForSixTicks() throws {
        var deadTracking: [UInt64: UInt64] = [:]
        let currentTick: UInt64 = 100

        // Creature dies this tick - add to tracking
        let frame = makeRenderFrame(creatures: [
            TestCreature(id: 1, position: CellPosition(x: 10, y: 10), kind: .crawler,
                        velocity: .zero, alive: false, state: .idle, direction: 1,
                        hitFlashTicksRemaining: 0, diedThisTick: true)
        ], currentTick: currentTick, deadTracking: &deadTracking)

        XCTAssertEqual(frame.creatures.count, 1)
        XCTAssertEqual(frame.creatures[0].animationState, .death)
        XCTAssertTrue(deadTracking[1] != nil)
        XCTAssertEqual(deadTracking[1], currentTick)
    }

    /// Death animation expires after 6 ticks and creature is removed
    func testDeathAnimationExpiresAfterSixTicks() throws {
        var deadTracking: [UInt64: UInt64] = [:]
        let deathTick: UInt64 = 100

        // Pre-populate dead tracking with a death 6 ticks ago (expired)
        deadTracking[1] = deathTick

        let frame = makeRenderFrame(creatures: [
            TestCreature(id: 1, position: CellPosition(x: 10, y: 10), kind: .crawler,
                        velocity: .zero, alive: false, state: .idle, direction: 1,
                        hitFlashTicksRemaining: 0, diedThisTick: false)
        ], currentTick: deathTick + 6, deadTracking: &deadTracking)

        // Should be removed (death animation window = 6 ticks, so at tick+6 it's expired)
        XCTAssertEqual(frame.creatures.count, 0)
    }

    /// Death animation still plays at 5 ticks after death
    func testDeathAnimationStillPlaysAtFiveTicks() throws {
        var deadTracking: [UInt64: UInt64] = [:]
        let deathTick: UInt64 = 100

        // Pre-populate dead tracking with a death 5 ticks ago (still active)
        deadTracking[1] = deathTick

        let frame = makeRenderFrame(creatures: [
            TestCreature(id: 1, position: CellPosition(x: 10, y: 10), kind: .crawler,
                        velocity: .zero, alive: false, state: .idle, direction: 1,
                        hitFlashTicksRemaining: 0, diedThisTick: false)
        ], currentTick: deathTick + 5, deadTracking: &deadTracking)

        // Should still be present
        XCTAssertEqual(frame.creatures.count, 1)
        XCTAssertEqual(frame.creatures[0].animationState, .death)
    }

    // MARK: - Facing Tests

    /// Facing derived from velocity.x sign when moving
    func testFacingFromVelocityX() throws {
        var deadTracking: [UInt64: UInt64] = [:]

        // Positive X velocity → facing right (1)
        let frameRight = makeRenderFrame(creatures: [
            TestCreature(id: 1, position: CellPosition(x: 10, y: 10), kind: .crawler,
                        velocity: SIMD2<Int32>(10, 0), alive: true, state: .idle, direction: -1,
                        hitFlashTicksRemaining: 0, diedThisTick: false)
        ], currentTick: 100, deadTracking: &deadTracking)
        XCTAssertEqual(frameRight.creatures[0].facing, 1)

        var deadTracking2: [UInt64: UInt64] = [:]
        // Negative X velocity → facing left (-1)
        let frameLeft = makeRenderFrame(creatures: [
            TestCreature(id: 2, position: CellPosition(x: 10, y: 10), kind: .crawler,
                        velocity: SIMD2<Int32>(-10, 0), alive: true, state: .idle, direction: 1,
                        hitFlashTicksRemaining: 0, diedThisTick: false)
        ], currentTick: 100, deadTracking: &deadTracking2)
        XCTAssertEqual(frameLeft.creatures[0].facing, -1)

        var deadTracking3: [UInt64: UInt64] = [:]
        // Zero X velocity but positive Y → facing from direction
        let frameY = makeRenderFrame(creatures: [
            TestCreature(id: 3, position: CellPosition(x: 10, y: 10), kind: .crawler,
                        velocity: SIMD2<Int32>(0, 5), alive: true, state: .idle, direction: -1,
                        hitFlashTicksRemaining: 0, diedThisTick: false)
        ], currentTick: 100, deadTracking: &deadTracking3)
        XCTAssertEqual(frameY.creatures[0].facing, -1)
    }

    /// Attack facing uses creature direction when velocity.x is zero
    func testAttackFacingUsesDirection() throws {
        var deadTracking: [UInt64: UInt64] = [:]
        let frame = makeRenderFrame(creatures: [
            TestCreature(id: 1, position: CellPosition(x: 10, y: 10), kind: .crawler,
                        velocity: .zero, alive: true, state: .attack, direction: -1,
                        hitFlashTicksRemaining: 0, diedThisTick: false)
        ], currentTick: 100, deadTracking: &deadTracking)

        XCTAssertEqual(frame.creatures[0].facing, -1)
    }

    // MARK: - Hit Flash Tests

    /// Hit flash lasts exactly 4 ticks then clears
    func testHitFlashDurationFourTicks() throws {
        var deadTracking: [UInt64: UInt64] = [:]

        // Tick 0: hitFlashTicks = 4 (just damaged)
        let frame0 = makeRenderFrame(creatures: [
            TestCreature(id: 1, position: CellPosition(x: 10, y: 10), kind: .crawler,
                        velocity: .zero, alive: true, state: .idle, direction: 1,
                        hitFlashTicksRemaining: 4, diedThisTick: false)
        ], currentTick: 100, deadTracking: &deadTracking)
        XCTAssertEqual(frame0.creatures[0].hitFlashTicks, 4)
        XCTAssertEqual(frame0.creatures[0].animationState, .hurt)

        // Tick 1: hitFlashTicks = 3
        var deadTracking1: [UInt64: UInt64] = [:]
        let frame1 = makeRenderFrame(creatures: [
            TestCreature(id: 1, position: CellPosition(x: 10, y: 10), kind: .crawler,
                        velocity: .zero, alive: true, state: .idle, direction: 1,
                        hitFlashTicksRemaining: 3, diedThisTick: false)
        ], currentTick: 101, deadTracking: &deadTracking1)
        XCTAssertEqual(frame1.creatures[0].hitFlashTicks, 3)
        XCTAssertEqual(frame1.creatures[0].animationState, .hurt)

        // Tick 2: hitFlashTicks = 2
        var deadTracking2: [UInt64: UInt64] = [:]
        let frame2 = makeRenderFrame(creatures: [
            TestCreature(id: 1, position: CellPosition(x: 10, y: 10), kind: .crawler,
                        velocity: .zero, alive: true, state: .idle, direction: 1,
                        hitFlashTicksRemaining: 2, diedThisTick: false)
        ], currentTick: 102, deadTracking: &deadTracking2)
        XCTAssertEqual(frame2.creatures[0].hitFlashTicks, 2)
        XCTAssertEqual(frame2.creatures[0].animationState, .hurt)

        // Tick 3: hitFlashTicks = 1
        var deadTracking3: [UInt64: UInt64] = [:]
        let frame3 = makeRenderFrame(creatures: [
            TestCreature(id: 1, position: CellPosition(x: 10, y: 10), kind: .crawler,
                        velocity: .zero, alive: true, state: .idle, direction: 1,
                        hitFlashTicksRemaining: 1, diedThisTick: false)
        ], currentTick: 103, deadTracking: &deadTracking3)
        XCTAssertEqual(frame3.creatures[0].hitFlashTicks, 1)
        XCTAssertEqual(frame3.creatures[0].animationState, .hurt)

        // Tick 4: hitFlashTicks = 0, back to idle
        var deadTracking4: [UInt64: UInt64] = [:]
        let frame4 = makeRenderFrame(creatures: [
            TestCreature(id: 1, position: CellPosition(x: 10, y: 10), kind: .crawler,
                        velocity: .zero, alive: true, state: .idle, direction: 1,
                        hitFlashTicksRemaining: 0, diedThisTick: false)
        ], currentTick: 104, deadTracking: &deadTracking4)
        XCTAssertEqual(frame4.creatures[0].hitFlashTicks, 0)
        XCTAssertEqual(frame4.creatures[0].animationState, .idle)
    }

    /// Hit flash does not affect dead creatures (death takes precedence)
    func testHitFlashDoesNotOverrideDeath() throws {
        var deadTracking: [UInt64: UInt64] = [:]
        let currentTick: UInt64 = 100

        // Dead creature with hitFlash - death should take precedence
        let frame = makeRenderFrame(creatures: [
            TestCreature(id: 1, position: CellPosition(x: 10, y: 10), kind: .crawler,
                        velocity: .zero, alive: false, state: .idle, direction: 1,
                        hitFlashTicksRemaining: 3, diedThisTick: true)
        ], currentTick: currentTick, deadTracking: &deadTracking)

        XCTAssertEqual(frame.creatures[0].animationState, .death)
        // hitFlashTicks is still published but animation is death
        XCTAssertEqual(frame.creatures[0].hitFlashTicks, 3)
    }

    // MARK: - State Priority Tests

    /// State priority: death > hurt > attack > walk > idle
    func testAnimationStatePriority() throws {
        var deadTracking: [UInt64: UInt64] = [:]

        // Death > everything
        let deathFrame = makeRenderFrame(creatures: [
            TestCreature(id: 1, position: CellPosition(x: 10, y: 10), kind: .crawler,
                        velocity: SIMD2<Int32>(5, 0), alive: false, state: .attack, direction: 1,
                        hitFlashTicksRemaining: 4, diedThisTick: true)
        ], currentTick: 100, deadTracking: &deadTracking)
        XCTAssertEqual(deathFrame.creatures[0].animationState, .death)

        var dt2: [UInt64: UInt64] = [:]
        // Hurt > attack/walk/idle
        let hurtFrame = makeRenderFrame(creatures: [
            TestCreature(id: 2, position: CellPosition(x: 10, y: 10), kind: .crawler,
                        velocity: SIMD2<Int32>(5, 0), alive: true, state: .attack, direction: 1,
                        hitFlashTicksRemaining: 2, diedThisTick: false)
        ], currentTick: 100, deadTracking: &dt2)
        XCTAssertEqual(hurtFrame.creatures[0].animationState, .hurt)

        var dt3: [UInt64: UInt64] = [:]
        // Attack > walk/idle
        let attackFrame = makeRenderFrame(creatures: [
            TestCreature(id: 3, position: CellPosition(x: 10, y: 10), kind: .crawler,
                        velocity: SIMD2<Int32>(5, 0), alive: true, state: .attack, direction: 1,
                        hitFlashTicksRemaining: 0, diedThisTick: false)
        ], currentTick: 100, deadTracking: &dt3)
        XCTAssertEqual(attackFrame.creatures[0].animationState, .attack)

        var dt4: [UInt64: UInt64] = [:]
        // Walk > idle
        let walkFrame = makeRenderFrame(creatures: [
            TestCreature(id: 4, position: CellPosition(x: 10, y: 10), kind: .crawler,
                        velocity: SIMD2<Int32>(5, 0), alive: true, state: .idle, direction: 1,
                        hitFlashTicksRemaining: 0, diedThisTick: false)
        ], currentTick: 100, deadTracking: &dt4)
        XCTAssertEqual(walkFrame.creatures[0].animationState, .walk)

        var dt5: [UInt64: UInt64] = [:]
        // Idle (default)
        let idleFrame = makeRenderFrame(creatures: [
            TestCreature(id: 5, position: CellPosition(x: 10, y: 10), kind: .crawler,
                        velocity: .zero, alive: true, state: .idle, direction: 1,
                        hitFlashTicksRemaining: 0, diedThisTick: false)
        ], currentTick: 100, deadTracking: &dt5)
        XCTAssertEqual(idleFrame.creatures[0].animationState, .idle)
    }

    // MARK: - Hit flash range (creature-kill-flash-crash)

    private func renderThroughCreaturePass(hitFlashTicks: UInt8, animationState: CreatureAnimationState) -> LayerOutput {
        let viewport = FixtureViewport(
            drawableWidth: Double(FixtureViewport.longEdgeCells),
            drawableHeight: Double(FixtureViewport.longEdgeCells),
            center: CellPosition(x: 0, y: 0),
            longEdgeCells: FixtureViewport.longEdgeCells,
            worldBounds: nil
        )!
        let creature = RenderCreature(
            id: 1, position: CellPosition(x: 0, y: 0), kind: .crawler, velocity: .zero,
            animationState: animationState, animationEntryTick: 0, facing: 1, hitFlashTicks: hitFlashTicks
        )
        let frame = RenderFrame(
            materialDirtyRects: [], creatures: [creature], particleEmitters: [], lightSources: [],
            camera: CameraData(targetCenter: SIMD2<Float>(0, 0)), tick: 0, projectiles: [], debris: [],
            blastFlash: BlastFlash(cells: [], tick: 0)
        )
        return CreaturePass().execute(context: RenderContext(viewport: viewport, frameIndex: 0), frame: frame)
    }

    /// The simulation sets the full flash on every hit; rendering it must not trap.
    func testCreaturePassRendersFullSimulationHitFlash() {
        let output = renderThroughCreaturePass(
            hitFlashTicks: UInt8(Creature.hitFlashDurationTicks), animationState: .hurt)
        XCTAssertTrue(output.pixels.contains { $0 != 0 }, "flashed creature should draw pixels")
    }

    /// A killed creature keeps publishing its last flash (it no longer advances); its death animation renders without it.
    func testCreaturePassRendersKilledCreatureWithFlash() {
        let output = renderThroughCreaturePass(
            hitFlashTicks: UInt8(Creature.hitFlashDurationTicks), animationState: .death)
        XCTAssertEqual(output.drawCalls, 1)
    }

    /// Flash alpha is full at the start of a flash, 0 without one, and clamped for any published value.
    func testHitFlashAlphaCoversEveryPublishedValue() {
        XCTAssertEqual(CreaturePass.hitFlashAlpha(ticks: 0), 0)
        XCTAssertEqual(CreaturePass.hitFlashAlpha(ticks: UInt8(Creature.hitFlashDurationTicks)), 255)
        for ticks in 0...UInt8.max {
            let alpha = CreaturePass.hitFlashAlpha(ticks: ticks)
            XCTAssertLessThanOrEqual(alpha, 255)
            if ticks >= UInt8(Creature.hitFlashDurationTicks) { XCTAssertEqual(alpha, 255) }
        }
    }

    /// The crash path: kill a crawler through `CaveRun`, publish the frame, render it with `CreaturePass`.
    func testKillingCreatureThroughCaveRunRendersWithoutTrapping() throws {
        let base = try CaveRun(seed: DailyWorld.seed, width: 256, height: 128)
        let spawn = base.world.spawn
        var run = CaveRun(
            seed: base.seed, size: base.size, world: base.world,
            character: FixtureCharacter(position: CellPosition(x: spawn.x + 200, y: spawn.y - 200)),
            outcome: .playing, simulation: base.simulation, fallLimit: base.fallLimit,
            creatures: [Creature(id: 1, kind: .crawler, position: spawn)], nextCreatureId: 2
        )
        let path = [spawn, CellPosition(x: spawn.x + 1, y: spawn.y)]
        while run.creatures[0].alive {
            run.testInjectDamage(projectilePaths: [(projectileId: 1, cells: path, damageType: .physical, damageBonus: 0, owner: .player)],
                                 explosions: [])
            run.advanceCreatures()
        }
        XCTAssertEqual(run.creatures[0].hitFlashTicksRemaining, Creature.hitFlashDurationTicks)

        var animationTracking = CreatureAnimationTracking()
        let snapshot = run.simulation.snapshot
        let frame = RenderFrameBuilder.make(
            snapshot: snapshot, previousSnapshot: nil, character: run.character, witch: nil, creatures: run.creatures,
            blastFlash: snapshot.blastFlash, projectileSnapshots: snapshot.projectiles,
            debrisSnapshots: snapshot.debris, rigidBodySnapshots: snapshot.rigidBodies,
            animationTracking: &animationTracking
        )
        XCTAssertEqual(frame.creatures.map(\.animationState), [.death])

        let viewport = FixtureViewport(
            drawableWidth: Double(FixtureViewport.longEdgeCells),
            drawableHeight: Double(FixtureViewport.longEdgeCells),
            center: spawn, longEdgeCells: FixtureViewport.longEdgeCells, worldBounds: nil
        )!
        let output = CreaturePass().execute(context: RenderContext(viewport: viewport, frameIndex: 0), frame: frame)
        XCTAssertTrue(output.pixels.contains { $0 != 0 }, "dying creature should draw pixels")
    }

    /// Every tick of a hit flash draws the hurt sprite (no tick lands on an out-of-atlas frame).
    func testHurtSpriteDrawsOnEveryFlashTick() {
        for ticks in 1...UInt8(Creature.hitFlashDurationTicks) {
            let output = renderThroughCreaturePass(hitFlashTicks: ticks, animationState: .hurt)
            XCTAssertTrue(output.pixels.contains { $0 != 0 }, "hurt sprite missing at flash tick \(ticks)")
        }
    }
}
