import WorldTestSupport
import XCTest
import GamePersistence
@testable import GamePresentation
@testable import SimulationCore

/// Request bookkeeping for loading and saving a run (`RunRequestGate`) and the
/// save-state preparation that refuses hardcore runs and prepares sanctuary runs.
final class RunPersistenceFlowTests: XCTestCase {

    // MARK: - Load

    func testFailLoadClearsPendingAndSetsError() throws {
        var gate = RunRequestGate()
        let id = try XCTUnwrap(gate.beginLoad())
        XCTAssertTrue(gate.isLoadPending)
        XCTAssertTrue(gate.failLoad(id, message: "Failed to load run from slot 1: damaged"))
        XCTAssertFalse(gate.isLoadPending)
        XCTAssertNil(gate.pendingLoad)
        XCTAssertEqual(gate.statusError, "Failed to load run from slot 1: damaged")
        XCTAssertTrue(gate.beginRunStart(), "a failed load no longer blocks run starts")
    }

    func testSecondBeginLoadRejected() throws {
        var gate = RunRequestGate()
        let first = try XCTUnwrap(gate.beginLoad())
        XCTAssertNil(gate.beginLoad())
        XCTAssertEqual(gate.pendingLoad, first, "the rejected request leaves the pending load alone")
        XCTAssertTrue(gate.completeLoad(first))
        XCTAssertNotNil(gate.beginLoad(), "a new load is allowed once the first settled")
    }

    func testRunStartBlockedWhileLoadPending() throws {
        var gate = RunRequestGate()
        gate.setError("old error")
        let id = try XCTUnwrap(gate.beginLoad())
        gate.setError("kept")
        XCTAssertFalse(gate.beginRunStart())
        XCTAssertEqual(gate.statusError, "kept", "a refused run start changes nothing")
        XCTAssertEqual(gate.pendingLoad, id)
        XCTAssertTrue(gate.completeLoad(id))
        XCTAssertTrue(gate.beginRunStart())
    }

    func testCompleteLoadClearsPendingAndError() throws {
        var gate = RunRequestGate()
        gate.setError("old")
        let id = try XCTUnwrap(gate.beginLoad())
        XCTAssertNil(gate.statusError, "beginLoad clears the previous error")
        gate.setError("late error")
        XCTAssertTrue(gate.completeLoad(id))
        XCTAssertNil(gate.pendingLoad)
        XCTAssertNil(gate.statusError)
    }

    func testStaleLoadCallbacksIgnored() throws {
        var gate = RunRequestGate()
        let first = try XCTUnwrap(gate.beginLoad())
        XCTAssertTrue(gate.completeLoad(first))
        let second = try XCTUnwrap(gate.beginLoad())
        XCTAssertNotEqual(first, second)

        XCTAssertFalse(gate.completeLoad(first), "a callback of an earlier load is stale")
        XCTAssertFalse(gate.failLoad(first, message: "stale"))
        XCTAssertEqual(gate.pendingLoad, second)
        XCTAssertNil(gate.statusError)

        XCTAssertFalse(gate.completeLoad(999), "an unknown id is stale")
        XCTAssertTrue(gate.isLoadPending)
    }

    func testLoadCallbackWithNoPendingLoadIgnored() {
        var gate = RunRequestGate()
        XCTAssertFalse(gate.completeLoad(1))
        XCTAssertFalse(gate.failLoad(1, message: "nothing pending"))
        XCTAssertNil(gate.statusError)
    }

    func testBeginRunStartClearsErrorAndPendingSaveQuit() throws {
        var gate = RunRequestGate()
        let quit = try XCTUnwrap(gate.beginSave(quitOnSuccess: true))
        gate.setError("Save failed: x")
        XCTAssertTrue(gate.beginRunStart())
        XCTAssertNil(gate.statusError)
        XCTAssertNil(gate.pendingSaveQuit)
        XCTAssertFalse(gate.completeSave(quit), "a run start made the Save & Quit stale")
    }

    func testPlayTimeTicksSubtractsTheOrigin() {
        XCTAssertEqual(RunRequestGate.playTimeTicks(tick: 100, runStartTick: 40), 60)
        XCTAssertEqual(RunRequestGate.playTimeTicks(tick: 40, runStartTick: 40), 0)
        XCTAssertEqual(RunRequestGate.playTimeTicks(tick: 10, runStartTick: 40), 10 &- 40)
        XCTAssertEqual(RunRequestGate.playTimeTicks(tick: 0, runStartTick: UInt64.max), 1)
        XCTAssertEqual(RunRequestGate.playTimeTicks(tick: UInt64.max, runStartTick: 0), UInt64.max)
    }

    func testPlayTimeWrapsSoARebasedOriginCountsForward() {
        // 100 ticks already played when the tick frame restarted at 1.
        let origin = UInt64(1) &- 100
        XCTAssertEqual(RunRequestGate.playTimeTicks(tick: 1, runStartTick: origin), 100)
        XCTAssertEqual(RunRequestGate.playTimeTicks(tick: 6, runStartTick: origin), 105)
    }

    // MARK: - Save & Quit

    func testSaveQuitOnlyOnMatchingSuccess() throws {
        var gate = RunRequestGate()
        let plain = try XCTUnwrap(gate.beginSave(quitOnSuccess: false))
        XCTAssertNil(gate.pendingSaveQuit)
        XCTAssertFalse(gate.completeSave(plain), "a plain save never quits")

        let quit = try XCTUnwrap(gate.beginSave(quitOnSuccess: true))
        XCTAssertEqual(gate.pendingSaveQuit, quit)
        XCTAssertFalse(gate.completeSave(plain), "another request's success does not quit")
        XCTAssertEqual(gate.pendingSaveQuit, quit)
        XCTAssertFalse(gate.completeSave(quit + 1), "an unknown id does not quit")
        XCTAssertTrue(gate.completeSave(quit))
        XCTAssertNil(gate.pendingSaveQuit)
        XCTAssertFalse(gate.completeSave(quit), "the quit fires once")
    }

    func testFailSaveCancelsQuit() throws {
        var gate = RunRequestGate()
        let quit = try XCTUnwrap(gate.beginSave(quitOnSuccess: true))
        gate.failSave(quit, message: "Save failed: disk")
        XCTAssertNil(gate.pendingSaveQuit)
        XCTAssertEqual(gate.statusError, "Save failed: disk")
        XCTAssertFalse(gate.completeSave(quit), "a later success of the failed id cannot quit")
        XCTAssertNotNil(gate.beginSave(quitOnSuccess: true), "Save & Quit can be retried")
    }

    func testFailSaveOfOtherRequestKeepsQuitPending() throws {
        var gate = RunRequestGate()
        let plain = try XCTUnwrap(gate.beginSave(quitOnSuccess: false))
        let quit = try XCTUnwrap(gate.beginSave(quitOnSuccess: true))
        gate.failSave(plain, message: "Save failed: other")
        XCTAssertEqual(gate.pendingSaveQuit, quit)
        XCTAssertEqual(gate.statusError, "Save failed: other", "a failure always reports")
        XCTAssertTrue(gate.completeSave(quit))
    }

    func testCancelSaveQuitBlocksStaleQuit() throws {
        var gate = RunRequestGate()
        let quit = try XCTUnwrap(gate.beginSave(quitOnSuccess: true))
        gate.cancelSaveQuit()
        XCTAssertNil(gate.pendingSaveQuit)
        XCTAssertFalse(gate.completeSave(quit))
    }

    func testDoubleSaveQuitRejected() throws {
        var gate = RunRequestGate()
        let first = try XCTUnwrap(gate.beginSave(quitOnSuccess: true))
        XCTAssertNil(gate.beginSave(quitOnSuccess: true))
        XCTAssertEqual(gate.pendingSaveQuit, first)
        XCTAssertNotNil(gate.beginSave(quitOnSuccess: false), "plain saves are not limited")
        XCTAssertEqual(gate.pendingSaveQuit, first)
    }

    func testSaveSuccessClearsErrorOnlyWhenNewest() throws {
        var gate = RunRequestGate()
        let older = try XCTUnwrap(gate.beginSave(quitOnSuccess: false))
        let newer = try XCTUnwrap(gate.beginSave(quitOnSuccess: false))
        gate.failSave(newer, message: "Save failed: newest")
        _ = gate.completeSave(older)
        XCTAssertEqual(gate.statusError, "Save failed: newest", "an older success keeps the newer error")

        let latest = try XCTUnwrap(gate.beginSave(quitOnSuccess: false))
        XCTAssertNil(gate.statusError, "beginSave clears the error")
        gate.setError("Save failed: again")
        _ = gate.completeSave(latest)
        XCTAssertNil(gate.statusError)
    }

    func testIdsAreUniqueAcrossLoadsAndSaves() throws {
        var gate = RunRequestGate()
        let load = try XCTUnwrap(gate.beginLoad())
        let save = try XCTUnwrap(gate.beginSave(quitOnSuccess: false))
        XCTAssertEqual(load, 1)
        XCTAssertNotEqual(load, save)
    }

    // MARK: - Save preparation

    private func smallRun(modifiers: RunModifiers = .none) throws -> CaveRun {
        try CaveRun(seed: DailyWorld.seed, width: 128, height: 64, modifiers: modifiers)
    }

    func testHardcoreRefused() throws {
        let run = try smallRun(modifiers: .hardcore)
        let controller = WandController(wand: run.activeWand, manaPool: ManaPool())
        XCTAssertThrowsError(try RunSavePreparation.saveState(run: run, wandController: controller)) { error in
            XCTAssertEqual(error as? RunSaveRefusal, .hardcore)
        }
    }

    func testHardcoreIsCheckedBeforeSanctuary() throws {
        var run = try smallRun(modifiers: .hardcore)
        run.sanctuaryState = .inSanctuary(SanctuaryVisit(
            level: 1,
            shopInventory: SanctuaryShopInventory(offers: [], generationSeed: 1),
            enteredAtTick: 0,
            perkChoice: .empty
        ))
        let controller = WandController(wand: run.activeWand, manaPool: ManaPool())
        XCTAssertThrowsError(try RunSavePreparation.saveState(run: run, wandController: controller)) { error in
            XCTAssertEqual(error as? RunSaveRefusal, .hardcore)
        }
    }

    func testSanctuaryRunPreparesSaveState() throws {
        var run = try CaveRun(seed: DailyWorld.seed, width: 256, height: 128, level: 1)
        run.levelComplete = true
        let sanctuary = try XCTUnwrap(run.nextLevel(unlockedSpellIds: RecipeRegistry.standard.recipes.map { $0.id }))
        guard case .inSanctuary(let visit) = sanctuary.sanctuaryState else {
            return XCTFail("nextLevel should enter the sanctuary")
        }
        let controller = WandController(wand: sanctuary.activeWand, manaPool: ManaPool())
        let state = try RunSavePreparation.saveState(run: sanctuary, wandController: controller)
        XCTAssertEqual(try XCTUnwrap(state.sanctuary).level, visit.level)
    }

    func testNewPerkSaveFieldsReadAsDamagedContent() {
        let errors: [SaveError] = [
            .invalidGameplayField(.sanctuaryPerkOffer),
            .invalidGameplayField(.sanctuaryPerkOfferActive),
            .invalidGameplayField(.sanctuaryPerkTaken),
            .oversizedCount(field: .sanctuaryPerkOffers, declared: 4, limit: 3)
        ]
        for error in errors {
            XCTAssertEqual(RunLoadFailureKind(error), .damagedContent, "\(error)")
        }
    }

    func testRerollIndexFieldReadsAsDamagedContent() {
        XCTAssertEqual(RunLoadFailureKind(SaveError.invalidGameplayField(.sanctuaryRerollIndex)), .damagedContent)
    }

    func testChecksumMismatchReadsAsDamagedContent() {
        let error = SaveError.payloadChecksumMismatch(stored: 1, recomputed: 2)
        XCTAssertEqual(RunLoadFailureKind(error), .damagedContent)
    }

    func testDeadCaveRunSaveIsRefused() throws {
        var run = try smallRun()
        run.killPlayer(cause: .lava)
        XCTAssertNotEqual(run.outcome, .playing)
        let controller = WandController(wand: run.activeWand, manaPool: ManaPool())
        XCTAssertThrowsError(try RunSavePreparation.saveState(run: run, wandController: controller)) { error in
            XCTAssertEqual(error as? RunSaveRefusal, .died)
        }
    }

    func testDeadHardcoreRunSaysHardcore() throws {
        var run = try smallRun(modifiers: .hardcore)
        run.killPlayer(cause: .lava)
        let controller = WandController(wand: run.activeWand, manaPool: ManaPool())
        XCTAssertThrowsError(try RunSavePreparation.saveState(run: run, wandController: controller)) { error in
            XCTAssertEqual(error as? RunSaveRefusal, .hardcore)
        }
    }

    func testNormalRunProducesSaveState() throws {
        let run = try smallRun()
        let controller = WandController(wand: run.activeWand, manaPool: ManaPool())
        let state = try RunSavePreparation.saveState(run: run, wandController: controller)
        XCTAssertEqual(state.wandRuntimes.count, run.wands.count)
        XCTAssertEqual(state.seed, run.seed)
    }

    /// The app's save entry point, in the sanctuary and on the level after it:
    /// the prepared bytes keep the carried parts and the assembled wand's record.
    func testPreparedSaveKeepsCarriedPartsAndInstalledRecord() throws {
        let core = WandPart(partType: .core, tier: 2, partId: "core")
        let grip = WandPart(partType: .grip, tier: 1, partId: "grip")
        let emitter = WandPart(partType: .emitter, tier: 0, partId: "emitter")
        let spares = [WandPart(partType: .grip, tier: 2, partId: "spare"),
                      WandPart(partType: .core, tier: 0, partId: "spare")]
        var run = try CaveRun(seed: DailyWorld.seed, width: 256, height: 128, level: 1)
        run.levelComplete = true
        var sanctuary = try XCTUnwrap(run.nextLevel(unlockedSpellIds: []))
        sanctuary.testSetCarriedParts(spares + [core, grip, emitter])
        XCTAssertEqual(sanctuary.assembleWand(coreId: "core", gripId: "grip", emitterId: "emitter"), .assembled)
        let level = try XCTUnwrap(sanctuary.exitSanctuary())
        let record = InstalledWandParts(core: core.saveState, grip: grip.saveState, emitter: emitter.saveState)

        for (label, live) in [("sanctuary", sanctuary), ("level", level)] {
            let controller = WandController(wand: live.activeWand, manaPool: ManaPool())
            let state = try RunSavePreparation.saveState(run: live, wandController: controller)
            let restored = try CaveRun.restore(from: try SaveCodec().decodeRun(try SaveCodec().encodeRun(state)))

            XCTAssertEqual(restored.carriedParts, spares, label)
            XCTAssertEqual(restored.wands[0].installedParts, record, label)
            XCTAssertNil(restored.wands[1].installedParts, label)
            XCTAssertEqual(restored.sessionDigest, live.sessionDigest, label)
        }
    }

    /// The save worker's path: save state, encode, sidecar from the live run.
    func testSaveSidecarCarriesRunPreview() throws {
        func spell(_ id: String) throws -> Spell {
            Spell(blueprint: try XCTUnwrap(RecipeRegistry.blueprintById[id], id))
        }
        var run = try CaveRun(seed: DailyWorld.seed, width: 256, height: 128, level: 1)
        XCTAssertTrue(run.selectPerk(.maxHealth))
        run.testSetHealth(73)
        run.wands[0] = Wand(slots: [nil, try spell("firebolt"), try spell("waterjet"), try spell("ice_shard")])
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("noirpx-preview-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = SaveStore(directory: directory)

        let controller = WandController(wand: run.activeWand, manaPool: ManaPool())
        let state = try RunSavePreparation.saveState(run: run, wandController: controller)
        let bytes = try SaveCodec().encodeRun(state)
        let metadata = SaveSlotMetadataExtraction().metadata(from: run, slot: 1, date: Date(), fileSize: bytes.count)
        try store.save(slot: 1, runBytes: bytes, metadata: metadata)

        let listed = try XCTUnwrap(store.slotStatuses()[0].metadata)
        guard case .success(_, let loaded) = try store.load(slot: 1) else {
            return XCTFail("expected .success from load")
        }
        for sidecar in [listed, loaded] {
            XCTAssertEqual(sidecar.health, 73)
            XCTAssertEqual(sidecar.maxHealth, CaveRun.baseMaxHealth + CaveRun.maxHealthPerkBonus)
            XCTAssertEqual(sidecar.wandSummary, "Firebolt +2")
        }
    }

    /// A committed wand edit reaches the save state and the slot card summary.
    func testSaveSummaryNamesCommittedWandEdit() throws {
        var run = try smallRun()
        let preEditSummary = SaveSlotMetadataExtraction()
            .metadata(from: run, slot: 1, date: Date(), fileSize: 0).wandSummary
        let waterjet = try XCTUnwrap(RecipeRegistry.blueprintById["waterjet"])
        let firebolt = try XCTUnwrap(RecipeRegistry.blueprintById["firebolt"])
        var edit = [Spell?](repeating: nil, count: run.wands[0].slots.count)
        // The world decides the starting wand; the edit leads with a spell it does not.
        let (first, second) = run.wands[0].slots[0]?.blueprint.id == waterjet.id
            ? (firebolt, waterjet) : (waterjet, firebolt)
        edit[0] = Spell(blueprint: first)
        edit[1] = Spell(blueprint: second)
        XCTAssertEqual(run.commitActiveWandSlots(edit), .applied)

        let controller = WandController(wand: run.activeWand, manaPool: ManaPool())
        let state = try RunSavePreparation.saveState(run: run, wandController: controller)
        XCTAssertEqual(state.wands[0].slots[0]?.blueprintId, first.id)
        let summary = SaveSlotMetadataExtraction()
            .metadata(from: run, slot: 1, date: Date(), fileSize: 0).wandSummary
        XCTAssertEqual(summary, "\(first.name) +1")
        XCTAssertNotEqual(summary, preEditSummary)
    }

    func testRefusalMessagesNonEmpty() {
        let expected: [(RunSaveRefusal, String)] = [
            (.hardcore, "Hardcore runs cannot be saved"),
            (.noActiveRun, "No run to save"),
            (.died, "Run has ended"),
        ]
        for (refusal, message) in expected {
            XCTAssertEqual(refusal.errorDescription, message)
            XCTAssertEqual(refusal.localizedDescription, message)
            XCTAssertEqual(BitmapFont.normalize(message), message, "messages are plain ASCII")
        }
    }
}
