import WorldTestSupport
import XCTest
@testable import GamePresentation
import SimulationCore
import simd

final class ExplosionCameraEventTests: XCTestCase {

    // Helper: build a minimal SimulationSnapshot at a specific tick with a blast flash.
    // Returns a snapshot whose blastFlash contains the specified cells and tick.
    // This mirrors the production path where RenderFrameBuilder receives snapshot.blastFlash.
    private func makeSnapshotWithFlash(
        targetTick: UInt64,
        cells: [CellPosition]
    ) -> SimulationSnapshot {
        // CaveRun init advances once, so runStartTick >= 1.
        // Advance (targetTick - runStartTick) times to reach targetTick.
        let config = CaveBiomeRoster.config(forLevel: 1, height: 64)
        var run = try! CaveRun(seed: DailyWorld.seed, width: 128, height: 64, level: 1, biomeConfig: config)
        let runStartTick = run.currentTick
        let advancesNeeded = targetTick > runStartTick ? targetTick - runStartTick : 0
        for _ in 0..<Int(advancesNeeded) {
            try! run.advance(horizontal: 0, jump: false, heldJump: false, activeChunks: nil)
        }
        let baseSnapshot = run.simulation.snapshot
        // Construct a new snapshot with our test blastFlash, preserving all other fields.
        return SimulationSnapshot(
            tick: baseSnapshot.tick,
            seed: baseSnapshot.seed,
            randomState: baseSnapshot.randomState,
            chunks: baseSnapshot.chunks,
            blastFlash: BlastFlash(cells: cells, tick: baseSnapshot.tick),
            projectiles: baseSnapshot.projectiles,
            debris: baseSnapshot.debris,
            rigidBodies: baseSnapshot.rigidBodies
        )
    }

    // Helper: make a FixtureCharacter at a known position
    private func makeCharacter(at center: CellPosition = CellPosition(x: 0, y: 0)) -> FixtureCharacter {
        FixtureCharacter(position: CellPosition(x: center.x - FixtureCharacter.width/2, y: center.y - FixtureCharacter.height/2))
    }

    func testEventEmittedOnCreationTickWithCorrectCenterAndRadius() {
        // 3x3 box at (10,10)-(12,12) -> center (11,11), box side = 3 cells, radius = max(1.5, 1.0) = 1.5
        let cells = (10...12).flatMap { x in (10...12).map { CellPosition(x: x, y: $0) } }
        let snapshot = makeSnapshotWithFlash(targetTick: 100, cells: cells)
        var animationTracking = CreatureAnimationTracking()

        let frame = RenderFrameBuilder.make(
            snapshot: snapshot,
            previousSnapshot: nil,
            character: makeCharacter(at: CellPosition(x: 11, y: 11)),
            witch: nil,
            creatures: [],
            blastFlash: snapshot.blastFlash,
            projectileSnapshots: [],
            debrisSnapshots: [],
            rigidBodySnapshots: [],
            animationTracking: &animationTracking
        )

        XCTAssertEqual(frame.camera.events.count, 1)
        let event = frame.camera.events[0]
        XCTAssertEqual(event.tick, snapshot.tick)
        if case .explosion(let radius, let center) = event.kind {
            XCTAssertEqual(center.x, 11, accuracy: 0.001)
            XCTAssertEqual(center.y, 11, accuracy: 0.001)
            XCTAssertEqual(radius, 1.5, accuracy: 0.001, "Raw radius 1.5, min 1.0 = 1.5")
        } else { XCTFail("Expected .explosion event") }
    }

    func testNoEventForOlderFlashWithinRetention() {
        // Flash created at tick 50, snapshot at tick 55 (within 12-tick retention)
        let cells = [CellPosition(x: 0, y: 0)]
        let snapshot = makeSnapshotWithFlash(targetTick: 55, cells: cells)
        // Override snapshot's blastFlash to have older tick (simulating retained flash from tick 50)
        let oldFlash = BlastFlash(cells: cells, tick: 50)
        let snapshotWithOldFlash = SimulationSnapshot(
            tick: snapshot.tick,
            seed: snapshot.seed,
            randomState: snapshot.randomState,
            chunks: snapshot.chunks,
            blastFlash: oldFlash,
            projectiles: snapshot.projectiles,
            debris: snapshot.debris,
            rigidBodies: snapshot.rigidBodies
        )
        var animationTracking = CreatureAnimationTracking()

        let frame = RenderFrameBuilder.make(
            snapshot: snapshotWithOldFlash,
            previousSnapshot: nil,
            character: makeCharacter(),
            witch: nil,
            creatures: [],
            blastFlash: snapshotWithOldFlash.blastFlash,
            projectileSnapshots: [],
            debrisSnapshots: [],
            rigidBodySnapshots: [],
            animationTracking: &animationTracking
        )
        XCTAssertTrue(frame.camera.events.isEmpty, "Older flash within retention must not produce event")
    }

    func testNoEventForNilBlastFlash() {
        let baseSnapshot = makeSnapshotWithFlash(targetTick: 100, cells: [])
        // Create snapshot with nil blastFlash (empty cells, tick 0)
        let snapshot = SimulationSnapshot(
            tick: baseSnapshot.tick,
            seed: baseSnapshot.seed,
            randomState: baseSnapshot.randomState,
            chunks: baseSnapshot.chunks,
            blastFlash: BlastFlash(cells: [], tick: 0),
            projectiles: baseSnapshot.projectiles,
            debris: baseSnapshot.debris,
            rigidBodies: baseSnapshot.rigidBodies
        )
        var animationTracking = CreatureAnimationTracking()

        let frame = RenderFrameBuilder.make(
            snapshot: snapshot,
            previousSnapshot: nil,
            character: makeCharacter(),
            witch: nil,
            creatures: [],
            blastFlash: snapshot.blastFlash,
            projectileSnapshots: [],
            debrisSnapshots: [],
            rigidBodySnapshots: [],
            animationTracking: &animationTracking
        )
        XCTAssertTrue(frame.camera.events.isEmpty, "nil blastFlash must not produce event")
    }

    func testNoEventForEmptyBlastFlash() {
        let snapshot = makeSnapshotWithFlash(targetTick: 100, cells: [])
        var animationTracking = CreatureAnimationTracking()

        let frame = RenderFrameBuilder.make(
            snapshot: snapshot,
            previousSnapshot: nil,
            character: makeCharacter(),
            witch: nil,
            creatures: [],
            blastFlash: snapshot.blastFlash,
            projectileSnapshots: [],
            debrisSnapshots: [],
            rigidBodySnapshots: [],
            animationTracking: &animationTracking
        )
        XCTAssertTrue(frame.camera.events.isEmpty, "Empty flash must not produce event")
    }

    func testSingleCellFlashRadiusClampedAndScaled() {
        let cells = [CellPosition(x: 5, y: 5)]
        let snapshot = makeSnapshotWithFlash(targetTick: 10, cells: cells)
        var animationTracking = CreatureAnimationTracking()

        let frame = RenderFrameBuilder.make(
            snapshot: snapshot,
            previousSnapshot: nil,
            character: makeCharacter(),
            witch: nil,
            creatures: [],
            blastFlash: snapshot.blastFlash,
            projectileSnapshots: [],
            debrisSnapshots: [],
            rigidBodySnapshots: [],
            animationTracking: &animationTracking
        )
        XCTAssertEqual(frame.camera.events.count, 1)
        if case .explosion(let radius, let center) = frame.camera.events[0].kind {
            XCTAssertEqual(radius, 1.0, accuracy: 0.001, "Single cell -> raw radius 1.0, min 1.0 = 1.0")
            XCTAssertEqual(center, SIMD2<Float>(5, 5))
        }
    }

    func testIrregularFlashBoundingBox() {
        // L-shape: (0,0), (1,0), (0,1) -> box (0,0)-(1,1) -> side = 2 cells, raw radius = 1.0 -> radius = 1.0
        let cells = [CellPosition(x: 0, y: 0), CellPosition(x: 1, y: 0), CellPosition(x: 0, y: 1)]
        let snapshot = makeSnapshotWithFlash(targetTick: 1, cells: cells)
        var animationTracking = CreatureAnimationTracking()

        let frame = RenderFrameBuilder.make(
            snapshot: snapshot,
            previousSnapshot: nil,
            character: makeCharacter(),
            witch: nil,
            creatures: [],
            blastFlash: snapshot.blastFlash,
            projectileSnapshots: [],
            debrisSnapshots: [],
            rigidBodySnapshots: [],
            animationTracking: &animationTracking
        )
        if case .explosion(let radius, let center) = frame.camera.events[0].kind {
            XCTAssertEqual(center.x, 0.5, accuracy: 0.001)
            XCTAssertEqual(center.y, 0.5, accuracy: 0.001)
            XCTAssertEqual(radius, 1.0, accuracy: 0.001)
        }
    }

    func testNegativeCoordinates() {
        // Box at (-5,-5) to (-3,-3) -> center (-4,-4), side = 3, raw radius = 1.5 -> radius = 1.5
        let cells = (-5...(-3)).flatMap { x in (-5...(-3)).map { CellPosition(x: x, y: $0) } }
        let snapshot = makeSnapshotWithFlash(targetTick: 5, cells: cells)
        var animationTracking = CreatureAnimationTracking()

        let frame = RenderFrameBuilder.make(
            snapshot: snapshot,
            previousSnapshot: nil,
            character: makeCharacter(),
            witch: nil,
            creatures: [],
            blastFlash: snapshot.blastFlash,
            projectileSnapshots: [],
            debrisSnapshots: [],
            rigidBodySnapshots: [],
            animationTracking: &animationTracking
        )
        if case .explosion(let radius, let center) = frame.camera.events[0].kind {
            XCTAssertEqual(center.x, -4, accuracy: 0.001)
            XCTAssertEqual(center.y, -4, accuracy: 0.001)
            XCTAssertEqual(radius, 1.5, accuracy: 0.001)
        }
    }

    func testFlashAt128CellCap() {
        // Create 128 cells in a line -> bbox 128x1 -> side = 128, raw radius = 64 -> radius = 64
        var cells: [CellPosition] = []
        for i in 0..<128 { cells.append(CellPosition(x: i, y: 0)) }
        let snapshot = makeSnapshotWithFlash(targetTick: 1, cells: cells)
        var animationTracking = CreatureAnimationTracking()

        let frame = RenderFrameBuilder.make(
            snapshot: snapshot,
            previousSnapshot: nil,
            character: makeCharacter(),
            witch: nil,
            creatures: [],
            blastFlash: snapshot.blastFlash,
            projectileSnapshots: [],
            debrisSnapshots: [],
            rigidBodySnapshots: [],
            animationTracking: &animationTracking
        )
        if case .explosion(let radius, let center) = frame.camera.events[0].kind {
            XCTAssertEqual(center.x, 63.5, accuracy: 0.001)
            XCTAssertEqual(center.y, 0, accuracy: 0.001)
            XCTAssertEqual(radius, 64.0, accuracy: 0.001)
        }
    }

    func testNoEventForFutureFlashTick() {
        // Flash tick > snapshot tick produces no event
        let cells = [CellPosition(x: 0, y: 0)]
        let config = CaveBiomeRoster.config(forLevel: 1, height: 64)
        var run = try! CaveRun(seed: DailyWorld.seed, width: 128, height: 64, level: 1, biomeConfig: config)
        let runStartTick = run.currentTick
        for _ in 0..<Int(100 - runStartTick) { try! run.advance(horizontal: 0, jump: false, heldJump: false, activeChunks: nil) }
        let snapshot = run.simulation.snapshot
        // Create a new snapshot with future-tick flash (SimulationSnapshot is immutable)
        let futureFlash = BlastFlash(cells: cells, tick: snapshot.tick + 1)
        let mutableSnapshot = SimulationSnapshot(
            tick: snapshot.tick,
            seed: snapshot.seed,
            randomState: snapshot.randomState,
            chunks: snapshot.chunks,
            blastFlash: futureFlash,
            projectiles: snapshot.projectiles,
            debris: snapshot.debris,
            rigidBodies: snapshot.rigidBodies
        )
        var animationTracking = CreatureAnimationTracking()

        let frame = RenderFrameBuilder.make(
            snapshot: mutableSnapshot,
            previousSnapshot: nil,
            character: makeCharacter(),
            witch: nil,
            creatures: [],
            blastFlash: mutableSnapshot.blastFlash,
            projectileSnapshots: [],
            debrisSnapshots: [],
            rigidBodySnapshots: [],
            animationTracking: &animationTracking
        )

        XCTAssertEqual(frame.camera.events.count, 0, "Flash with future tick produces no event")
    }

    func testMultipleExplosionsSameTickSingleEvent() {
        // Multiple cells in one flash produce exactly one event (shared flash)
        // Flash at two distant locations combined into one bounding box
        let cells = [CellPosition(x: 0, y: 0), CellPosition(x: 50, y: 50)]
        let snapshot = makeSnapshotWithFlash(targetTick: 10, cells: cells)
        var animationTracking = CreatureAnimationTracking()

        let frame = RenderFrameBuilder.make(
            snapshot: snapshot,
            previousSnapshot: nil,
            character: makeCharacter(),
            witch: nil,
            creatures: [],
            blastFlash: snapshot.blastFlash,
            projectileSnapshots: [],
            debrisSnapshots: [],
            rigidBodySnapshots: [],
            animationTracking: &animationTracking
        )

        XCTAssertEqual(frame.camera.events.count, 1, "Multiple cells in one flash produce exactly one event")
        if case .explosion(let radius, let center) = frame.camera.events[0].kind {
            // Center should be midpoint of (0,0) and (50,50) = (25,25)
            XCTAssertEqual(center.x, 25, accuracy: 0.001)
            XCTAssertEqual(center.y, 25, accuracy: 0.001)
            // Bounding box is 51x51 -> side = 51, radius = 25.5
            XCTAssertEqual(radius, 25.5, accuracy: 0.001)
        } else { XCTFail("Expected .explosion event") }
    }
}