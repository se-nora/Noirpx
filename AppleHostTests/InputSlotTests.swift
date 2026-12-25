import XCTest
import GamePresentation
import InputAdapters
import SimulationCore
import os
@testable import Noirpx

/// Input edges written by the main thread reach the worker exactly once,
/// even when more frames are written than ticks consume. The slot stores
/// `InputSnapshot`s. `bridged(_:)` reads a consumed snapshot through
/// `InputPayload(snapshot:)`, which builds its `HeldInput` with the same
/// `HeldInput(snapshot:)` the worker uses. The worker itself no longer goes
/// through `InputPayload`.
final class InputSlotTests: XCTestCase {

    private let tapCell = CellPosition(x: 3, y: 4)
    private let cellA = CellPosition(x: 1, y: 2)
    private let cellB = CellPosition(x: 7, y: 8)

    /// A cast pressed and released before the frame is written.
    private let castTap = InputSnapshot(castPressed: true)

    /// An explosion-brush paint pressed and released before the frame is written.
    private var explosionPaintTap: InputSnapshot {
        InputSnapshot(explosionBrushSelected: true, paintPressed: true, paintPressCell: tapCell)
    }

    /// Every field set to a value other than its default.
    private var allFields: InputSnapshot {
        InputSnapshot(
            horizontal: -1,
            heldJump: true,
            paintHeld: true,
            paintCell: CellPosition(x: 1, y: 2),
            castHeld: true,
            castAim: CellPosition(x: 5, y: 6),
            brushRadius: 7,
            selectedMaterial: .water,
            explosionBrushSelected: true,
            jump: true,
            paintPressed: true,
            paintPressCell: CellPosition(x: 3, y: 4),
            castPressed: true,
            paintClicks: [InputSnapshot.PaintClick(cell: CellPosition(x: 9, y: 10), material: .sand)],
            paintStrokes: [InputSnapshot.PaintStroke(from: CellPosition(x: 11, y: 12), to: CellPosition(x: 13, y: 14),
                                                     radius: 2, material: .water)],
            fluidActions: [InputAdapters.FluidAction.collect(at: CellPosition(x: 15, y: 16))],
            wandSlotDelta: 3,
            craftingActions: [.toggleGrid],
            runControl: .nextLevel
        )
    }

    /// What the worker reads for one tick.
    private func bridged(_ slot: InputSlot) -> InputPayload {
        InputPayload(snapshot: slot.consumeTransient())
    }

    /// The painted blasts of the next `ticks` ticks the worker would run.
    private func paintedBlasts(from slot: InputSlot, ticks: Int) -> [BrushAction] {
        var trail = PaintedBlastTrail()
        return (0..<ticks).compactMap { _ in
            let payload = bridged(slot)
            return payload.heldInput.brushAction(explosionSelected: payload.explosionBrushSelected,
                                                 material: payload.selectedMaterial, trail: &trail)
        }
    }

    // MARK: Worker-visible edges

    func testPaintTapOverSeveralFramesGivesOneBlast() {
        let slot = InputSlot()
        slot.write(explosionPaintTap)
        let idle = InputSnapshot(explosionBrushSelected: true)
        slot.write(idle)  // two more frames without a press, written before the worker ticks
        slot.write(idle)
        XCTAssertEqual(paintedBlasts(from: slot, ticks: 5), [.blast(center: tapCell, radius: 1)])
    }

    func testClearPaintPressDropsAnUnconsumedTap() {
        let slot = InputSlot()
        slot.write(explosionPaintTap)
        slot.clearPaintPress()
        XCTAssertEqual(paintedBlasts(from: slot, ticks: 3), [])
    }

    func testCastTapBetweenFramesReachesWorkerOnce() {
        let slot = InputSlot()
        slot.write(castTap)
        let tick1 = bridged(slot)
        XCTAssertFalse(tick1.heldInput.castHeld)
        XCTAssertTrue(tick1.heldInput.shouldAttemptCast(isCasting: false), "a tap starts a cast")
        let tick2 = bridged(slot)
        XCTAssertFalse(tick2.heldInput.shouldAttemptCast(isCasting: false), "a tap starts only one cast")
    }

    func testCastPressIsNotOverwrittenByALaterFrameBeforeATick() {
        let slot = InputSlot()
        slot.write(castTap)
        slot.write(.empty)  // next frame, no press, written before the worker ticks
        XCTAssertTrue(bridged(slot).heldInput.castPressed)
        XCTAssertFalse(bridged(slot).heldInput.castPressed)
    }

    func testJumpPressIsNotOverwrittenByALaterFrameBeforeATick() {
        let slot = InputSlot()
        slot.write(InputSnapshot(heldJump: true, jump: true))
        slot.write(InputSnapshot(horizontal: 1))
        let tick1 = bridged(slot)
        XCTAssertTrue(tick1.controls.jump, "the unconsumed jump edge survives the newer frame")
        XCTAssertEqual(tick1.controls.horizontal, 1, "held state comes from the newest frame")
        XCTAssertFalse(tick1.controls.heldJump)
        XCTAssertFalse(bridged(slot).controls.jump, "the jump edge is consumed once")
    }

    func testHeldCastPersistsAcrossTicks() {
        let slot = InputSlot()
        slot.write(InputSnapshot(castHeld: true, castPressed: true))
        XCTAssertTrue(bridged(slot).heldInput.castHeld)
        let later = bridged(slot)
        XCTAssertTrue(later.heldInput.castHeld, "held state is not a one-shot")
        XCTAssertFalse(later.heldInput.castPressed)
        XCTAssertFalse(later.heldInput.shouldStopCast(isCasting: true), "holding does not cancel")
    }

    // MARK: Snapshot storage and merging

    func testWriteThenReadReturnsEveryField() {
        XCTAssertEqual(InputSlot().read(), .empty, "a fresh slot holds no input")

        let slot = InputSlot()
        slot.write(allFields)
        XCTAssertEqual(slot.read(), allFields)
        XCTAssertEqual(slot.read(), allFields, "read does not consume")

        let emptySlot = InputSlot()
        emptySlot.write(.empty)
        XCTAssertEqual(emptySlot.read(), .empty)
    }

    func testConsumeTransientReturnsWrittenAndKeepsHeldState() {
        let slot = InputSlot()
        slot.write(allFields)
        XCTAssertEqual(slot.consumeTransient(), allFields, "the consumed value is the one written")

        var cleared = allFields
        cleared.clearOneShots()
        XCTAssertEqual(slot.read(), cleared, "the slot keeps only held state")
        XCTAssertEqual(slot.consumeTransient(), cleared)
    }

    func testTwoWritesBeforeOneConsumeDeliverEachEdgeOnce() {
        let slot = InputSlot()
        slot.write(InputSnapshot(jump: true, paintPressed: true, paintPressCell: cellA, castPressed: true))
        slot.write(InputSnapshot(horizontal: 1))

        let first = slot.consumeTransient()
        XCTAssertTrue(first.jump)
        XCTAssertTrue(first.castPressed)
        XCTAssertTrue(first.paintPressed)
        XCTAssertEqual(first.paintPressCell, cellA)
        XCTAssertEqual(first.horizontal, 1, "held state comes from the newest frame")

        let second = slot.consumeTransient()
        XCTAssertFalse(second.jump)
        XCTAssertFalse(second.castPressed)
        XCTAssertFalse(second.paintPressed)
        XCTAssertNil(second.paintPressCell)
        XCTAssertEqual(second.horizontal, 1)
    }

    func testNewerPaintPressKeepsItsOwnCell() {
        let slot = InputSlot()
        slot.write(InputSnapshot(paintPressed: true, paintPressCell: cellA))
        slot.write(InputSnapshot(paintPressed: true, paintPressCell: cellB))
        let consumed = slot.consumeTransient()
        XCTAssertTrue(consumed.paintPressed)
        XCTAssertEqual(consumed.paintPressCell, cellB)
    }

    func testOneShotArraysCarryOverInOrder() {
        let click1 = InputSnapshot.PaintClick(cell: cellA, material: .sand)
        let click2 = InputSnapshot.PaintClick(cell: cellB, material: .water)
        let stroke1 = InputSnapshot.PaintStroke(from: cellA, to: cellB, radius: 1, material: .sand)
        let stroke2 = InputSnapshot.PaintStroke(from: cellB, to: cellA, radius: 3, material: .water)
        let fluid1 = InputAdapters.FluidAction.collect(at: cellA)
        let fluid2 = InputAdapters.FluidAction.pour(at: cellB)
        let crafting1 = CraftingAction.toggleGrid
        let crafting2 = CraftingAction.clearGridSlot(index: 2)
        let first = InputSnapshot(paintClicks: [click1], paintStrokes: [stroke1], fluidActions: [fluid1],
                                  craftingActions: [crafting1])
        let second = InputSnapshot(paintClicks: [click2], paintStrokes: [stroke2], fluidActions: [fluid2],
                                   craftingActions: [crafting2])

        let slot = InputSlot()
        slot.write(first)
        slot.write(second)
        let merged = slot.consumeTransient()
        XCTAssertEqual(merged.paintClicks, [click1, click2])
        XCTAssertEqual(merged.paintStrokes, [stroke1, stroke2])
        XCTAssertEqual(merged.fluidActions, [fluid1, fluid2])
        XCTAssertEqual(merged.craftingActions, [crafting1, crafting2])

        slot.write(first)
        slot.write(.empty)
        let carried = slot.consumeTransient()
        XCTAssertEqual(carried.paintClicks, [click1])
        XCTAssertEqual(carried.paintStrokes, [stroke1])
        XCTAssertEqual(carried.fluidActions, [fluid1])
        XCTAssertEqual(carried.craftingActions, [crafting1])

        let drained = slot.consumeTransient()
        XCTAssertEqual(drained.paintClicks, [])
        XCTAssertEqual(drained.paintStrokes, [])
        XCTAssertEqual(drained.fluidActions, [])
        XCTAssertEqual(drained.craftingActions, [])
    }

    func testWandSlotDeltaSumsAndClamps() {
        func merged(_ older: Int8, _ newer: Int8) -> Int8 {
            let slot = InputSlot()
            slot.write(InputSnapshot(wandSlotDelta: older))
            slot.write(InputSnapshot(wandSlotDelta: newer))
            return slot.consumeTransient().wandSlotDelta
        }
        XCTAssertEqual(merged(1, 2), 3)
        XCTAssertEqual(merged(100, 100), 127)
        XCTAssertEqual(merged(-100, -100), -128)
    }

    func testRunControlKeepsNewerElseOlder() {
        let slot = InputSlot()
        slot.write(InputSnapshot(runControl: .restart(newSeed: true)))
        slot.write(InputSnapshot(runControl: .nextLevel))
        XCTAssertEqual(slot.consumeTransient().runControl, .nextLevel, "a newer request replaces an older one")

        slot.write(InputSnapshot(runControl: .exitSanctuary))
        slot.write(.empty)
        XCTAssertEqual(slot.consumeTransient().runControl, .exitSanctuary, "a frame without a request keeps the older one")
        XCTAssertNil(slot.consumeTransient().runControl)
    }

    func testConsumedPressIsNotResurrected() {
        let slot = InputSlot()
        slot.write(InputSnapshot(jump: true, paintPressed: true, paintPressCell: cellA, castPressed: true))
        _ = slot.consumeTransient()
        slot.write(InputSnapshot(paintHeld: true, paintCell: cellA, castHeld: true))

        let next = slot.consumeTransient()
        XCTAssertFalse(next.jump)
        XCTAssertFalse(next.paintPressed)
        XCTAssertNil(next.paintPressCell)
        XCTAssertFalse(next.castPressed)

        slot.write(InputSnapshot(paintHeld: true, paintCell: cellA, castHeld: true))
        let payload = bridged(slot)
        XCTAssertTrue(payload.heldInput.paintHeld)
        XCTAssertFalse(payload.heldInput.paintPressed, "a held paint without a press edge does not press again")
        XCTAssertTrue(payload.heldInput.castHeld)
        XCTAssertFalse(payload.heldInput.castPressed, "a held cast without a press edge does not press again")
    }

    func testClearPaintPressKeepsPaintHeld() {
        let slot = InputSlot()
        slot.write(InputSnapshot(paintHeld: true, paintCell: cellA, jump: true, paintPressed: true,
                                 paintPressCell: cellB, castPressed: true))
        slot.clearPaintPress()
        let value = slot.read()
        XCTAssertFalse(value.paintPressed)
        XCTAssertNil(value.paintPressCell)
        XCTAssertTrue(value.paintHeld)
        XCTAssertEqual(value.paintCell, cellA)
        XCTAssertTrue(value.jump)
        XCTAssertTrue(value.castPressed)
    }

    /// A writer thread presses for every index while the test thread consumes;
    /// each press, with its edges and cell, arrives in exactly one consumed
    /// snapshot, in order.
    func testConcurrentWritesAndConsumesDeliverEachPressOnce() {
        let pressCount = 4000
        let slot = InputSlot()
        let writerFinished = DispatchSemaphore(value: 0)
        let writer = Thread {
            for index in 0..<pressCount {
                let cell = CellPosition(x: index, y: 0)
                slot.write(InputSnapshot(jump: true, paintPressed: true, paintPressCell: cell, castPressed: true,
                                         paintClicks: [InputSnapshot.PaintClick(cell: cell, material: .sand)]))
                slot.write(.empty)
            }
            writerFinished.signal()
        }
        writer.start()

        // The semaphore is both the done flag and the join: the writer signals
        // after its last write. The deadline only guards against a hang.
        let hangDeadline = DispatchTime.now() + .seconds(600)
        var consumed: [InputSnapshot] = []
        var joined = false
        while !joined && DispatchTime.now() < hangDeadline {
            consumed.append(slot.consumeTransient())
            sched_yield()
            joined = writerFinished.wait(timeout: .now()) == .success
        }
        consumed.append(slot.consumeTransient())
        let final = slot.consumeTransient()

        XCTAssertTrue(joined, "the writer finished")
        XCTAssertEqual(consumed.flatMap(\.paintClicks).map(\.cell),
                       (0..<pressCount).map { CellPosition(x: $0, y: 0) },
                       "every press arrives once, in order")
        var mismatches = 0
        for snapshot in consumed {
            if let lastClick = snapshot.paintClicks.last {
                if !(snapshot.jump && snapshot.paintPressed && snapshot.castPressed)
                    || snapshot.paintPressCell != lastClick.cell {
                    mismatches += 1
                }
            } else if snapshot.jump || snapshot.paintPressed || snapshot.castPressed {
                mismatches += 1
            }
        }
        XCTAssertEqual(mismatches, 0, "edges and the press cell travel with their clicks")
        XCTAssertFalse(final.jump)
        XCTAssertFalse(final.paintPressed)
        XCTAssertFalse(final.castPressed)
        XCTAssertEqual(final.paintClicks, [])
    }

    // MARK: Lock timing

    /// One frame with every one-shot array filled; `index` tells frames apart.
    private func filledFrame(_ index: Int) -> InputSnapshot {
        func cell(_ offset: Int) -> CellPosition { CellPosition(x: index, y: offset) }
        return InputSnapshot(
            paintClicks: (0..<8).map { InputSnapshot.PaintClick(cell: cell($0), material: .sand) },
            paintStrokes: (0..<4).map {
                InputSnapshot.PaintStroke(from: cell($0), to: cell($0 + 1), radius: 2, material: .water)
            },
            fluidActions: [.collect(at: cell(0)), .pour(at: cell(1))],
            craftingActions: [.placeInGrid(index: index, material: .sand), .clearGridSlot(index: index)]
        )
    }

    private func machineModel() -> String {
        var size = 0
        guard sysctlbyname("hw.model", nil, &size, nil, 0) == 0, size > 0 else { return "unknown" }
        var bytes = [UInt8](repeating: 0, count: size)
        guard sysctlbyname("hw.model", &bytes, &size, nil, 0) == 0 else { return "unknown" }
        return String(decoding: bytes.prefix { $0 != 0 }, as: UTF8.self)
    }

    /// Times one write onto `pendingFrames` unconsumed frames, then the consume
    /// that follows, on a new slot per sample. Every pending frame is a real
    /// write of a fresh value, so the slot alone owns its arrays and the timed
    /// write also frees the ones it replaces.
    private func measureLockTiming(_ load: String, pendingFrames: Int, samples: Int) {
        let expected = (0...pendingFrames).map(filledFrame)
        let clicks = expected.flatMap(\.paintClicks)
        let strokes = expected.flatMap(\.paintStrokes)
        let fluids = expected.flatMap(\.fluidActions)
        let crafts = expected.flatMap(\.craftingActions)
        var writeTimes: [UInt64] = []
        var consumeTimes: [UInt64] = []
        var mismatches = 0
        for _ in 0..<samples {
            let slot = InputSlot()
            for index in 0..<pendingFrames { slot.write(filledFrame(index)) }
            let newest = filledFrame(pendingFrames)

            let writeStart = DispatchTime.now().uptimeNanoseconds
            slot.write(newest)
            let writeEnd = DispatchTime.now().uptimeNanoseconds
            let consumeStart = DispatchTime.now().uptimeNanoseconds
            let consumed = slot.consumeTransient()
            let consumeEnd = DispatchTime.now().uptimeNanoseconds
            withExtendedLifetime(consumed) {
                writeTimes.append(writeEnd - writeStart)
                consumeTimes.append(consumeEnd - consumeStart)
            }
            if consumed.paintClicks != clicks || consumed.paintStrokes != strokes
                || consumed.fluidActions != fluids || consumed.craftingActions != crafts {
                mismatches += 1
            }
        }
        XCTAssertEqual(clicks.count, 8 * (pendingFrames + 1))
        XCTAssertEqual(strokes.count, 4 * (pendingFrames + 1))
        XCTAssertEqual(fluids.count, 2 * (pendingFrames + 1))
        XCTAssertEqual(crafts.count, 2 * (pendingFrames + 1))
        XCTAssertEqual(mismatches, 0, "\(load): every element arrives once, in order")

        #if DEBUG
        let configuration = "Debug"
        #else
        let configuration = "Release"
        #endif
        let model = machineModel()
        let system = ProcessInfo.processInfo.operatingSystemVersionString
        for (operation, times) in [("write", writeTimes.sorted()), ("consumeTransient", consumeTimes.sorted())] {
            print("""
                LOCK-TIMING load=\(load) operation=\(operation) configuration=\(configuration) \
                machine=\(model) os="\(system)" pendingFrames=\(pendingFrames) \
                clicks=\(clicks.count) strokes=\(strokes.count) fluids=\(fluids.count) crafts=\(crafts.count) \
                samples=\(samples) medianNs=\(times[times.count / 2]) maxNs=\(times[times.count - 1])
                """)
        }
    }

    /// Prints how long the slot's lock section takes with filled arrays; the
    /// printed counts are those stored after the write. Asserts the elements,
    /// never a time.
    func testLockTimingWithFilledArrays() {
        measureLockTiming("one-tick", pendingFrames: 1, samples: 2000)
        measureLockTiming("backlog", pendingFrames: 600, samples: 50)
    }

    // MARK: Legacy bridge

    func testBridgeRoundTripsLegacyPayloads() {
        var payloads: [InputPayload] = [InputPayload()]

        var castTapPayload = InputPayload()
        castTapPayload.heldInput.setCastHeld(true)
        castTapPayload.heldInput.setCastHeld(false)
        payloads.append(castTapPayload)

        var heldCast = InputPayload()
        heldCast.heldInput.setCastHeld(true)
        payloads.append(heldCast)
        heldCast.heldInput.clearCastPress()
        payloads.append(heldCast)

        var explosionTap = InputPayload()
        explosionTap.explosionBrushSelected = true
        explosionTap.heldInput.setBrushRadius(8)
        explosionTap.heldInput.setPaintHeld(true, cell: tapCell)
        explosionTap.heldInput.setPaintHeld(false, cell: nil)
        payloads.append(explosionTap)

        var heldPaint = InputPayload()
        heldPaint.heldInput.setPaintHeld(true, cell: cellA)
        payloads.append(heldPaint)
        heldPaint.heldInput.clearPaintPress()
        payloads.append(heldPaint)

        for horizontal in -1...1 {
            for jump in [false, true] {
                for heldJump in [false, true] {
                    payloads.append(InputPayload(controls: GameplayInputResult(
                        horizontal: horizontal, jump: jump, heldJump: heldJump)))
                }
            }
        }

        var aimed = InputPayload()
        aimed.castAim = CellPosition(x: 5, y: 6)
        aimed.selectedMaterial = .water
        payloads.append(aimed)

        for radius in [1, 128] {
            var sized = InputPayload()
            sized.heldInput.setBrushRadius(radius)
            payloads.append(sized)
        }

        for payload in payloads {
            XCTAssertEqual(InputPayload(snapshot: payload.snapshot), payload)
        }
    }

    func testBridgeRoundTripsRepresentableSnapshots() {
        let snapshots = [
            InputSnapshot.empty,
            InputSnapshot(paintHeld: true, paintCell: cellA, paintPressed: true, paintPressCell: cellB),
            InputSnapshot(castHeld: true),
            InputSnapshot(horizontal: -1, heldJump: true, paintHeld: true, paintCell: cellA, castHeld: true,
                          castAim: cellB, brushRadius: 7, selectedMaterial: .water, explosionBrushSelected: true,
                          jump: true, paintPressed: true, paintPressCell: tapCell, castPressed: true),
        ]
        for snapshot in snapshots {
            XCTAssertEqual(InputPayload(snapshot: snapshot).snapshot, snapshot)
        }
    }

    func testBridgeDoesNotCarryOneShotArraysOrUnheldCells() {
        var source = allFields
        source.paintHeld = false
        source.brushRadius = 0

        var expected = source
        expected.paintClicks = []
        expected.paintStrokes = []
        expected.fluidActions = []
        expected.craftingActions = []
        expected.wandSlotDelta = 0
        expected.runControl = nil
        expected.paintCell = nil
        expected.brushRadius = 1
        XCTAssertEqual(InputPayload(snapshot: source).snapshot, expected)

        let wide = InputPayload(controls: GameplayInputResult(horizontal: 2, jump: false))
        XCTAssertEqual(wide.snapshot.horizontal, 1, "the bridge narrows horizontal to -1...1")
        XCTAssertNotEqual(InputPayload(snapshot: wide.snapshot), wide)
    }

    func testBridgedMovementEqualsCharacterInput() {
        for horizontal: Int8 in [-128, -2, -1, 0, 1, 2, 127] {
            for jump in [false, true] {
                for heldJump in [false, true] {
                    var snapshot = InputSnapshot(heldJump: heldJump, jump: jump)
                    snapshot.horizontal = horizontal
                    let controls = InputPayload(snapshot: snapshot).controls
                    XCTAssertEqual(CharacterInput(horizontal: controls.horizontal, jump: controls.jump,
                                                  heldJump: controls.heldJump),
                                   snapshot.characterInput, "horizontal \(horizontal)")
                }
            }
        }
    }
}
