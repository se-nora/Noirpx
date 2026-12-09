import XCTest
@testable import GamePresentation
import SimulationCore
import simd

final class ExplosionCameraEventTests: XCTestCase {

    // Helper: build a minimal SimulationSnapshot at a specific tick with a blast flash
    // Returns (snapshot, flash) where flash.tick == snapshot.tick
    private func makeSnapshotWithFlash(
        targetTick: UInt64,
        cells: [CellPosition]
    ) -> (SimulationSnapshot, BlastFlash) {
        // CaveRun init advances once, so runStartTick >= 1.
        // Advance (targetTick - runStartTick) times to reach targetTick.
        let config = CaveBiomeRoster.config(forLevel: 1, height: 64)
        var run = try! CaveRun(seed: 1, width: 128, height: 64, level: 1, biomeConfig: config)
        let runStartTick = run.currentTick
        let advancesNeeded = targetTick > runStartTick ? targetTick - runStartTick : 0
        for _ in 0..<Int(advancesNeeded) {
            try! run.advance(horizontal: 0, jump: false, heldJump: false, activeChunks: nil)
        }
        let snapshot = run.simulation.snapshot
        let flash = BlastFlash(cells: cells, tick: snapshot.tick)
        return (snapshot, flash)
    }

    // Helper: make a FixtureCharacter at a known position
    private func makeCharacter(at center: CellPosition = CellPosition(x: 0, y: 0)) -> FixtureCharacter {
        FixtureCharacter(position: CellPosition(x: center.x - FixtureCharacter.width/2, y: center.y - FixtureCharacter.height/2))
    }

    func testEventEmittedOnCreationTickWithCorrectCenterAndRadius() {
        // 3x3 box at (10,10)-(12,12) -> center (11,11), box side = 3 cells, radius = 1.5, shake radius = 6.0
        let cells = (10...12).flatMap { x in (10...12).map { CellPosition(x: x, y: $0) } }
        let (snapshot, flash) = makeSnapshotWithFlash(targetTick: 100, cells: cells)
        var deadTracking: [UInt64: UInt64] = [:]

        let frame = RenderFrameBuilder.make(
            snapshot: snapshot,
            previousSnapshot: nil,
            character: makeCharacter(at: CellPosition(x: 11, y: 11)),
            creatures: [],
            blastFlash: flash,
            projectileSnapshots: [],
            debrisSnapshots: [],
            rigidBodySnapshots: [],
            deadCreatureTracking: &deadTracking
        )

        XCTAssertEqual(frame.camera.events.count, 1)
        let event = frame.camera.events[0]
        XCTAssertEqual(event.tick, snapshot.tick)
        if case .explosion(let radius, let center) = event.kind {
            XCTAssertEqual(center.x, 11, accuracy: 0.001)
            XCTAssertEqual(center.y, 11, accuracy: 0.001)
            XCTAssertEqual(radius, 6.0, accuracy: 0.001, "Raw radius 1.5 * shake scale 4.0 = 6.0")
        } else { XCTFail("Expected .explosion event") }
    }

    func testNoEventForOlderFlashWithinRetention() {
        // Flash created at tick 50, snapshot at tick 55 (within 12-tick retention)
        let cells = [CellPosition(x: 0, y: 0)]
        let (snapshot, _) = makeSnapshotWithFlash(targetTick: 55, cells: cells)
        // Override flash to have older tick (simulating retained flash from tick 50)
        let oldFlash = BlastFlash(cells: cells, tick: 50)
        var deadTracking: [UInt64: UInt64] = [:]

        let frame = RenderFrameBuilder.make(
            snapshot: snapshot,
            previousSnapshot: nil,
            character: makeCharacter(),
            creatures: [],
            blastFlash: oldFlash,
            projectileSnapshots: [],
            debrisSnapshots: [],
            rigidBodySnapshots: [],
            deadCreatureTracking: &deadTracking
        )
        XCTAssertTrue(frame.camera.events.isEmpty, "Older flash within retention must not produce event")
    }

    func testNoEventForNilBlastFlash() {
        let (snapshot, _) = makeSnapshotWithFlash(targetTick: 100, cells: [])
        var deadTracking: [UInt64: UInt64] = [:]

        let frame = RenderFrameBuilder.make(
            snapshot: snapshot,
            previousSnapshot: nil,
            character: makeCharacter(),
            creatures: [],
            blastFlash: nil,
            projectileSnapshots: [],
            debrisSnapshots: [],
            rigidBodySnapshots: [],
            deadCreatureTracking: &deadTracking
        )
        XCTAssertTrue(frame.camera.events.isEmpty, "nil blastFlash must not produce event")
    }

    func testNoEventForEmptyBlastFlash() {
        let (snapshot, flash) = makeSnapshotWithFlash(targetTick: 100, cells: [])
        var deadTracking: [UInt64: UInt64] = [:]

        let frame = RenderFrameBuilder.make(
            snapshot: snapshot,
            previousSnapshot: nil,
            character: makeCharacter(),
            creatures: [],
            blastFlash: flash,
            projectileSnapshots: [],
            debrisSnapshots: [],
            rigidBodySnapshots: [],
            deadCreatureTracking: &deadTracking
        )
        XCTAssertTrue(frame.camera.events.isEmpty, "Empty flash must not produce event")
    }

    func testSingleCellFlashRadiusClampedAndScaled() {
        let cells = [CellPosition(x: 5, y: 5)]
        let (snapshot, flash) = makeSnapshotWithFlash(targetTick: 10, cells: cells)
        var deadTracking: [UInt64: UInt64] = [:]

        let frame = RenderFrameBuilder.make(
            snapshot: snapshot,
            previousSnapshot: nil,
            character: makeCharacter(),
            creatures: [],
            blastFlash: flash,
            projectileSnapshots: [],
            debrisSnapshots: [],
            rigidBodySnapshots: [],
            deadCreatureTracking: &deadTracking
        )
        XCTAssertEqual(frame.camera.events.count, 1)
        if case .explosion(let radius, let center) = frame.camera.events[0].kind {
            XCTAssertEqual(radius, 4.0, accuracy: 0.001, "Single cell -> raw radius 1.0 * scale 4.0 = 4.0")
            XCTAssertEqual(center, SIMD2<Float>(5, 5))
        }
    }

    func testIrregularFlashBoundingBox() {
        // L-shape: (0,0), (1,0), (0,1) -> box (0,0)-(1,1) -> side = 2 cells, raw radius = 1.0, shake radius = 4.0
        let cells = [CellPosition(x: 0, y: 0), CellPosition(x: 1, y: 0), CellPosition(x: 0, y: 1)]
        let (snapshot, flash) = makeSnapshotWithFlash(targetTick: 1, cells: cells)
        var deadTracking: [UInt64: UInt64] = [:]

        let frame = RenderFrameBuilder.make(
            snapshot: snapshot,
            previousSnapshot: nil,
            character: makeCharacter(),
            creatures: [],
            blastFlash: flash,
            projectileSnapshots: [],
            debrisSnapshots: [],
            rigidBodySnapshots: [],
            deadCreatureTracking: &deadTracking
        )
        if case .explosion(let radius, let center) = frame.camera.events[0].kind {
            XCTAssertEqual(center.x, 0.5, accuracy: 0.001)
            XCTAssertEqual(center.y, 0.5, accuracy: 0.001)
            XCTAssertEqual(radius, 4.0, accuracy: 0.001)
        }
    }

    func testNegativeCoordinates() {
        // Box at (-5,-5) to (-3,-3) -> center (-4,-4), side = 3, raw radius = 1.5, shake radius = 6.0
        let cells = (-5...(-3)).flatMap { x in (-5...(-3)).map { CellPosition(x: x, y: $0) } }
        let (snapshot, flash) = makeSnapshotWithFlash(targetTick: 5, cells: cells)
        var deadTracking: [UInt64: UInt64] = [:]

        let frame = RenderFrameBuilder.make(
            snapshot: snapshot,
            previousSnapshot: nil,
            character: makeCharacter(),
            creatures: [],
            blastFlash: flash,
            projectileSnapshots: [],
            debrisSnapshots: [],
            rigidBodySnapshots: [],
            deadCreatureTracking: &deadTracking
        )
        if case .explosion(let radius, let center) = frame.camera.events[0].kind {
            XCTAssertEqual(center.x, -4, accuracy: 0.001)
            XCTAssertEqual(center.y, -4, accuracy: 0.001)
            XCTAssertEqual(radius, 6.0, accuracy: 0.001)
        }
    }

    func testFlashAt128CellCap() {
        // Create 128 cells in a line -> bbox 128x1 -> side = 128, raw radius = 64, shake radius = 256
        var cells: [CellPosition] = []
        for i in 0..<128 { cells.append(CellPosition(x: i, y: 0)) }
        let (snapshot, flash) = makeSnapshotWithFlash(targetTick: 1, cells: cells)
        var deadTracking: [UInt64: UInt64] = [:]

        let frame = RenderFrameBuilder.make(
            snapshot: snapshot,
            previousSnapshot: nil,
            character: makeCharacter(),
            creatures: [],
            blastFlash: flash,
            projectileSnapshots: [],
            debrisSnapshots: [],
            rigidBodySnapshots: [],
            deadCreatureTracking: &deadTracking
        )
        if case .explosion(let radius, let center) = frame.camera.events[0].kind {
            XCTAssertEqual(center.x, 63.5, accuracy: 0.001)
            XCTAssertEqual(center.y, 0, accuracy: 0.001)
            XCTAssertEqual(radius, 256.0, accuracy: 0.001)
        }
    }
}