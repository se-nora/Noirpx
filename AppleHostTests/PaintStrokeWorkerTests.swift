import XCTest
import GamePersistence
import GamePresentation
import InputAdapters
import SimulationCore
@testable import Noirpx

/// The brush on a never-started worker: a queued stroke fills its rows, and an
/// explosion tap does not outlive a pause or a run start.
final class PaintStrokeWorkerTests: XCTestCase {

    private static let seed: UInt64 = DailyWorld.seed
    private static let radius = 32
    /// Rock around the painted area, in cells. What the cave holds there can turn
    /// or dissolve rock it touches, one layer a tick, so a ring thicker than the
    /// ticks any test here runs keeps it off the painted cells.
    private static let ringThickness = 8

    /// A started run with a solid stroke painted below the character.
    private struct PaintedRun {
        let worker: SimulationWorker
        let start: CellPosition
        let end: CellPosition

        var cells: [CellPosition] {
            BrushShape.strokeRows(from: start, to: end, radius: PaintStrokeWorkerTests.radius)
                .flatMap { row in row.x.map { CellPosition(x: $0, y: row.y) } }
        }

        /// Queues a stroke over the painted area, `ring` cells wider on every side.
        func enqueueStroke(_ material: SimulationCore.Material, ring: Int = 0, targetTick: UInt64) {
            worker.enqueueCommand(.paintStroke(from: start, to: end, radius: PaintStrokeWorkerTests.radius + ring,
                                               material: material), targetTick: targetTick)
        }

        func materials() throws -> [SimulationCore.Material] {
            let snapshot = worker.readFront().snapshot
            return try cells.map { try snapshot.material(at: $0) }
        }
    }

    private func runStart(streamed: Bool) -> Noirpx.SimulationCommand {
        streamed
            ? .newStreamedRun(seed: Self.seed, start: .spawnPad)
            : .newRun(seed: Self.seed, modifiers: .none)
    }

    private func startRun(_ worker: SimulationWorker, streamed: Bool) {
        worker.enqueueRunStart(runStart(streamed: streamed))
        worker.pump(steps: 0)
    }

    private func makePaintedRun(streamed: Bool,
                                startingRunCache: StartingRunCache? = hostTestStartingRunCache) throws -> PaintedRun {
        let worker = SimulationWorker(startingRunCache: startingRunCache)
        startRun(worker, streamed: streamed)
        let character = worker.readFront().character
        // The cave run's brush is clipped to the chunks around the viewport.
        worker.writeViewport(FixtureViewport(drawableWidth: 1600, drawableHeight: 900,
                                             center: character.cameraCenter))
        let start = CellPosition(x: character.position.x - 20, y: character.position.y - 64)
        let painted = PaintedRun(worker: worker, start: start, end: CellPosition(x: start.x + 39, y: start.y))

        painted.enqueueStroke(.solid, ring: Self.ringThickness, targetTick: 1)
        painted.enqueueStroke(.empty, targetTick: 1)
        worker.pump(steps: 1)
        XCTAssertFalse(try painted.materials().contains(.solid), "the area starts cleared of rock")
        painted.enqueueStroke(.solid, targetTick: 2)
        worker.pump(steps: 1)
        return painted
    }

    func testPaintStrokeFillsItsRowsInACaveRun() throws {
        let painted = try makePaintedRun(streamed: false)
        let materials = try painted.materials()
        XCTAssertEqual(materials.filter { $0 != .solid }.count, 0)
    }

    func testPaintStrokeFillsItsRowsInAStreamedRun() throws {
        let painted = try makePaintedRun(streamed: true)
        let materials = try painted.materials()
        XCTAssertEqual(materials.filter { $0 != .solid }.count, 0)
    }

    // MARK: - Explosion tap

    /// An explosion tap on the middle of the painted stroke, not yet consumed.
    private func writeExplosionTap(on painted: PaintedRun) {
        let cell = CellPosition(x: painted.start.x + 20, y: painted.start.y)
        painted.worker.writeInput(InputSnapshot(brushRadius: 8, explosionBrushSelected: true,
                                                paintPressed: true, paintPressCell: cell))
    }

    func testExplosionTapBreaksPaintedRock() throws {
        for streamed in [false, true] {
            let painted = try makePaintedRun(streamed: streamed)
            writeExplosionTap(on: painted)
            painted.worker.pump(steps: 3)
            XCTAssertTrue(try painted.materials().contains { $0 != .solid }, "streamed: \(streamed)")
        }
    }

    func testExplosionTapMadeBeforeAPauseDoesNotBlast() throws {
        for streamed in [false, true] {
            let painted = try makePaintedRun(streamed: streamed)
            writeExplosionTap(on: painted)
            painted.worker.setSimulationPaused(true)
            painted.worker.pump(steps: 1)
            painted.worker.setSimulationPaused(false)
            painted.worker.pump(steps: 3)
            XCTAssertTrue(try painted.materials().allSatisfy { $0 == .solid }, "streamed: \(streamed)")
        }
    }

    func testExplosionTapMadeBeforeARunStartDoesNotBlast() throws {
        for streamed in [false, true] {
            let painted = try makePaintedRun(streamed: streamed)
            writeExplosionTap(on: painted)
            startRun(painted.worker, streamed: streamed)  // same seed: the same terrain again
            painted.enqueueStroke(.solid, ring: Self.ringThickness, targetTick: 1)
            painted.worker.pump(steps: 3)
            XCTAssertTrue(try painted.materials().allSatisfy { $0 == .solid }, "streamed: \(streamed)")
        }
    }

    /// The run start reaches the worker in the pump step that has already
    /// consumed the tap: it is queued from the callback of a command that the
    /// step drains first.
    func testExplosionTapDoesNotBlastARunStartedInTheSamePumpStep() throws {
        let spell = Spell(blueprint: try XCTUnwrap(RecipeRegistry.blueprintById["firebolt"]))
        for streamed in [false, true] {
            let painted = try makePaintedRun(streamed: streamed)
            let worker = painted.worker
            let command = runStart(streamed: streamed)  // same seed: the same terrain again
            worker.onCraftSettled = { [unowned worker] _, _ in
                worker.enqueueRunStart(command)
                painted.enqueueStroke(.solid, ring: Self.ringThickness, targetTick: 1)
            }
            writeExplosionTap(on: painted)
            worker.enqueueCommand(.tryCraft(spell: spell, request: 1), targetTick: 0)
            worker.pump(steps: 3)
            worker.onCraftSettled = nil
            XCTAssertEqual(worker.runStartsApplied(), 2, "streamed: \(streamed)")
            XCTAssertTrue(try painted.materials().allSatisfy { $0 == .solid }, "streamed: \(streamed)")
        }
    }

    /// An explosion brush over the end cell without holding it, whose press
    /// cell is the start cell.
    private func unheldPaintInput(on painted: PaintedRun, paintPressed: Bool) -> InputSnapshot {
        InputSnapshot(paintHeld: false, paintCell: painted.end, brushRadius: 8, explosionBrushSelected: true,
                      paintPressed: paintPressed, paintPressCell: painted.start)
    }

    func testPaintPressBlastsAtItsPressCellNotAtAnUnheldPaintCell() throws {
        for streamed in [false, true] {
            let painted = try makePaintedRun(streamed: streamed)
            painted.worker.writeInput(unheldPaintInput(on: painted, paintPressed: true))
            painted.worker.pump(steps: 3)
            let snapshot = painted.worker.readFront().snapshot
            XCTAssertNotEqual(try snapshot.material(at: painted.start), .solid, "streamed: \(streamed)")
            XCTAssertEqual(try snapshot.material(at: painted.end), .solid, "streamed: \(streamed)")
        }
    }

    func testPaintPressCellWithoutAPressDoesNothing() throws {
        for streamed in [false, true] {
            let painted = try makePaintedRun(streamed: streamed)
            painted.worker.writeInput(unheldPaintInput(on: painted, paintPressed: false))
            painted.worker.pump(steps: 3)
            XCTAssertTrue(try painted.materials().allSatisfy { $0 == .solid }, "streamed: \(streamed)")
        }
    }

    // MARK: - Brush radius

    /// The world digest three ticks after `input` is written to a painted run.
    /// `brushRadius` is assigned after init, which skips the initializer's clamp.
    private func digest(streamed: Bool, brushRadius: UInt8,
                        input: (PaintedRun) -> InputSnapshot) throws -> UInt64 {
        // No starting run cache: the caller compares two runs of the same inputs.
        let painted = try makePaintedRun(streamed: streamed, startingRunCache: nil)
        var snapshot = input(painted)
        snapshot.brushRadius = brushRadius
        painted.worker.writeInput(snapshot)
        painted.worker.pump(steps: 3)
        return painted.worker.readFront().snapshot.digest
    }

    func testOutOfRangeBrushRadiusActsAsTheNearestLegalRadius() throws {
        let brushes: [(name: String, input: (PaintedRun) -> InputSnapshot)] = [
            ("held material dab", { painted in
                InputSnapshot(paintHeld: true, paintCell: painted.start, selectedMaterial: .empty)
            }),
            ("explosion tap", { painted in
                InputSnapshot(explosionBrushSelected: true, paintPressed: true, paintPressCell: painted.start)
            }),
        ]
        for streamed in [false, true] {
            let idle = try digest(streamed: streamed, brushRadius: 1) { _ in .empty }
            for brush in brushes {
                for (outOfRange, legal) in [(UInt8(0), UInt8(1)), (UInt8(200), UInt8(128))] {
                    let message = "\(brush.name), radius \(outOfRange), streamed: \(streamed)"
                    let rawDigest = try digest(streamed: streamed, brushRadius: outOfRange, input: brush.input)
                    let legalDigest = try digest(streamed: streamed, brushRadius: legal, input: brush.input)
                    XCTAssertEqual(rawDigest, legalDigest, message)
                    XCTAssertNotEqual(rawDigest, idle, message)
                }
            }
        }
    }

    // MARK: - GameModel

    @MainActor
    func testGameModelQueuesNoStrokeWithTheExplosionBrush() {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("noirpx_stroke_\(UUID().uuidString)")
        SaveStore.setSharedForTesting(SaveStore(directory: directory))
        defer {
            SaveStore.setSharedForTesting(nil)
            try? FileManager.default.removeItem(at: directory)
        }
        let model = GameModel(settingsStorage: InMemorySettingsStorage(), startsSimulationThread: false)
        let start = CellPosition(x: 1, y: 2)
        let end = CellPosition(x: 9, y: 2)

        model.handleActionTag(.selectExplosion)
        model.paintStroke(from: start, to: end)
        XCTAssertEqual(model.simulationWorker.drainTestCommands(upToTick: .max), [])

        model.selectedMaterial = .sand  // picking the current material leaves explosion mode
        XCTAssertFalse(model.explosionBrushSelected)
        model.paintStroke(from: start, to: end)
        XCTAssertEqual(model.simulationWorker.drainTestCommands(upToTick: .max),
                       [.paintStroke(from: start, to: end, radius: 1, material: .sand)])
    }
}
