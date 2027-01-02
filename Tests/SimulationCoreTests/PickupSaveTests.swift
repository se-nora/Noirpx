/// Tests for live pickups in run saves: round trip, resumed behavior and
/// rejection of bad pickup data.
@testable import SimulationCore
import WorldTestSupport
import XCTest

final class PickupSaveTests: XCTestCase {
    private let codec = SaveCodec()

    /// Generated cave whose creatures include no ranged species.
    private let runSeed: UInt64 = DailyWorld.seed

    /// Encoded size of a gold and of a flask pickup entry.
    private let goldEntryBytes = 25
    private let flaskEntryBytes = 26
    /// Encoded size of the trailing next pickup id.
    private let nextIdBytes = 8

    // MARK: - Helpers

    private func makeRun(seed: UInt64) throws -> CaveRun {
        try CaveRun(seed: seed, width: 512, height: 256)
    }

    private func saveState(of run: CaveRun) throws -> RunSaveState {
        let wandRuntimes = run.wands.indices.map { index in
            WandController(wand: run.wands[index], manaPool: ManaPool(),
                           seed: run.seed, wandIndex: index).saveRuntimeState()
        }
        return try XCTUnwrap(run.makeSaveState(wandRuntime: wandRuntimes))
    }

    /// Save and restore through the canonical codec.
    private func roundTrip(_ run: CaveRun) throws -> CaveRun {
        try CaveRun.restore(from: try codec.decodeRun(try codec.encodeRun(try saveState(of: run))))
    }

    private func blocks(_ run: CaveRun, _ position: CellPosition) -> Bool {
        run.simulation.materialForGameplay(at: position).blocksCharacter
    }

    /// First cell accepted by `accept`, more than 2 cells from every body cell.
    /// Scans columns from `fromX` to the right edge, then from the left edge up to
    /// 16 cells before the character; first around the character's height, then
    /// over the whole height.
    private func firstCell(in run: CaveRun, fromX: Int,
                           where accept: (CellPosition) -> Bool) throws -> CellPosition {
        let extents = run.world.extents
        let body = run.character.bodyCells
        let characterY = run.character.position.y
        let near = max(extents.minY + 3, characterY - 40)...min(extents.maxY, characterY + 20)
        let columns = Array(stride(from: fromX, through: extents.maxX, by: 1))
            + Array(stride(from: extents.minX, to: run.character.position.x - 16, by: 1))
        for rows in [near, (extents.minY + 3)...extents.maxY] {
            for x in columns {
                for y in rows {
                    let position = CellPosition(x: x, y: y)
                    let clearOfBody = body.allSatisfy { max(abs($0.x - x), abs($0.y - y)) > 2 }
                    if clearOfBody, accept(position) { return position }
                }
            }
        }
        return try XCTUnwrap(nil as CellPosition?, "no matching cell from x \(fromX)")
    }

    /// An open cell standing on a blocking cell.
    private func restingCell(in run: CaveRun, fromX: Int) throws -> CellPosition {
        try firstCell(in: run, fromX: fromX) { position in
            !blocks(run, position) && blocks(run, CellPosition(x: position.x, y: position.y - 1))
        }
    }

    private func creatureCell(for kind: Creature.Kind, in run: CaveRun, fromX: Int) throws -> CellPosition {
        try firstCell(in: run, fromX: fromX) { run.hasFirmFooting(for: kind, at: $0) }
    }

    /// A cell with at least 3 open cells below it and ground further down.
    private func fallingCell(in run: CaveRun, fromX: Int) throws -> CellPosition {
        try firstCell(in: run, fromX: fromX) { position in
            let open = (0...3).allSatisfy { !blocks(run, CellPosition(x: position.x, y: position.y - $0)) }
            guard open else { return false }
            return (run.world.extents.minY..<(position.y - 3)).contains { y in
                blocks(run, CellPosition(x: position.x, y: y))
            }
        }
    }

    // MARK: - Round trip

    func testPickupsRoundTripThroughBytes() throws {
        var run = try makeRun(seed: runSeed)
        let extents = run.world.extents
        run.testAppendPickup(.gold(amount: 7), at: CellPosition(x: extents.minX, y: extents.minY),
                             remainingTicks: 1)
        run.testAppendPickup(.flask(FlaskFill(material: .water, cells: 6)),
                             at: CellPosition(x: extents.maxX, y: extents.maxY), remainingTicks: 500)
        run.testAppendPickup(.gold(amount: Int(Int32.max)), at: CellPosition(x: 40, y: 50),
                             remainingTicks: 900)
        run.testAppendPickup(.flask(FlaskFill(material: .oil, cells: 6)), at: CellPosition(x: 41, y: 50))

        let state = try saveState(of: run)
        let bytes = try codec.encodeRun(state)
        let decoded = try codec.decodeRun(bytes)
        XCTAssertEqual(try codec.encodeRun(decoded), bytes)
        XCTAssertEqual(decoded.pickups, run.pickups)
        XCTAssertEqual(decoded.nextPickupId, 5)

        let restored = try CaveRun.restore(from: decoded)
        XCTAssertEqual(restored.pickups, run.pickups)
        XCTAssertEqual(restored.nextPickupId, run.nextPickupId)
    }

    // MARK: - Resumed behavior

    func testRestoredRunMatchesControlFor300Ticks() throws {
        var control = try makeRun(seed: runSeed)
        // Only the crawler below lives here: a generated creature could shoot or
        // kill the player, which ends the run.
        control.creatures.removeAll()
        let crawlerCell = try creatureCell(for: .crawler, in: control,
                                           fromX: control.character.position.x + 16)
        let crawlerId = try XCTUnwrap(control.addCreature(kind: .crawler, at: crawlerCell))
        for _ in 0..<5 {
            try control.advance(horizontal: 0, jump: false)
        }
        XCTAssertEqual(control.creatures.first { $0.id == crawlerId }?.alive, true)

        let characterX = control.character.position.x
        // 2 cells right of her body: outside the collect radius of 1, so it cannot fall into her.
        let fallingStart = try fallingCell(in: control, fromX: characterX + FixtureCharacter.width + 1)
        let restingStart = try restingCell(in: control, fromX: characterX + 12)
        control.testAppendPickup(.flask(FlaskFill(material: .water, cells: 6)), at: control.character.position)
        control.testAppendPickup(.gold(amount: 11), at: control.character.position)
        control.testAppendPickup(.gold(amount: 13), at: fallingStart, remainingTicks: 600)
        control.testAppendPickup(.gold(amount: 17), at: restingStart, remainingTicks: 100)
        let collectedFlaskId = control.nextPickupId - 4
        let collectedId = control.nextPickupId - 3
        let fallingId = control.nextPickupId - 2
        let expiringId = control.nextPickupId - 1
        XCTAssertTrue(control.simulation.snapshot.projectiles.isEmpty, "no projectiles at save")

        var restored = try roundTrip(control)
        let goldAtSave = control.runGold
        let flaskAtSave = control.flask.contents
        var goldBeforeExpiry = goldAtSave
        var fell = false

        for tick in 1...300 {
            try control.advance(horizontal: 0, jump: false)
            try restored.advance(horizontal: 0, jump: false)

            let mismatch: String?
            if restored.sessionDigest != control.sessionDigest {
                mismatch = "sessionDigest"
            } else if restored.pickups != control.pickups {
                mismatch = "pickups"
            } else if restored.runGold != control.runGold {
                mismatch = "runGold"
            } else if restored.flask.contents != control.flask.contents {
                mismatch = "flask.contents"
            } else if restored.outcome != .playing || control.outcome != .playing {
                mismatch = "outcome"
            } else if !restored.simulation.snapshot.projectiles.isEmpty
                        || !control.simulation.snapshot.projectiles.isEmpty {
                mismatch = "projectiles"
            } else {
                mismatch = nil
            }
            if let mismatch {
                XCTFail("tick \(tick): \(mismatch) differs from the unsaved run")
                return
            }

            let ids = restored.pickups.map(\.id)
            if tick == 1 {
                XCTAssertFalse(ids.contains(collectedId), "the touched pickup is collected")
                XCTAssertEqual(restored.runGold, goldAtSave + 11)
                XCTAssertFalse(ids.contains(collectedFlaskId), "the touched flask is collected")
                XCTAssertEqual(restored.flask.contents,
                               flaskAtSave.merging([.water: 6], uniquingKeysWith: +))
            }
            if let falling = restored.pickups.first(where: { $0.id == fallingId }),
               falling.position.y < fallingStart.y {
                fell = true
            }
            if tick == 20 {
                XCTAssertTrue(ids.contains(fallingId), "the falling pickup is still alive")
            }
            if tick == 99 {
                XCTAssertTrue(ids.contains(expiringId), "alive until its last tick")
                goldBeforeExpiry = restored.runGold
            }
            if tick == 100 {
                XCTAssertFalse(ids.contains(expiringId), "expired on its last tick")
                XCTAssertEqual(restored.runGold, goldBeforeExpiry, "expiry pays nothing")
            }
        }
        XCTAssertTrue(fell, "the falling pickup moved down after restore")
    }

    // MARK: - Carried flasks

    func testHealmenderFlaskSurvivesRestore() throws {
        var run = try makeRun(seed: runSeed)
        // The world's own creatures can die and drop flasks too.
        run.creatures.removeAll()
        let characterX = run.character.position.x
        let doomedCell = try creatureCell(for: .healmender, in: run, fromX: characterX + 20)
        let livingCell = try creatureCell(for: .healmender, in: run, fromX: doomedCell.x + 16)
        let doomedId = try XCTUnwrap(run.addCreature(kind: .healmender, at: doomedCell))
        let livingId = try XCTUnwrap(run.addCreature(kind: .healmender, at: livingCell))
        let carried = FlaskFill(material: .water, cells: 8)

        let index = try XCTUnwrap(run.creatures.firstIndex { $0.id == doomedId })
        for _ in 0..<20 where run.creatures[index].alive {
            let cell = run.creatures[index].position
            run.testInjectDamage(projectilePaths: [(projectileId: 1,
                                                    cells: [cell, CellPosition(x: cell.x + 1, y: cell.y)],
                                                    damageType: .physical, damageBonus: 5, owner: .player)],
                                 explosions: [])
            run.advanceCreatures()
        }
        XCTAssertFalse(run.creatures[index].alive, "the healmender dies")

        func flaskPickups(_ run: CaveRun) -> [FlaskFill] {
            run.pickups.compactMap { pickup in
                if case .flask(let fill) = pickup.drop { return fill }
                return nil
            }
        }
        func flaskPickupIds(_ run: CaveRun) -> [UInt64] {
            run.pickups.compactMap { pickup in
                if case .flask = pickup.drop { return pickup.id }
                return nil
            }
        }
        for _ in 0..<10 where !flaskPickups(run).contains(carried) {
            try run.advance(horizontal: 0, jump: false)
        }
        XCTAssertTrue(flaskPickups(run).contains(carried), "the carried flask dropped")
        XCTAssertEqual(run.creatures.first { $0.id == livingId }?.alive, true, "one healmender lives")
        let flaskIdsAtSave = flaskPickupIds(run)

        var restored = try roundTrip(run)
        let living = try XCTUnwrap(restored.creatures.first { $0.id == livingId })
        XCTAssertTrue(living.alive)
        XCTAssertEqual(living.carriedFlask, carried)
        let doomed = try XCTUnwrap(restored.creatures.first { $0.id == doomedId })
        XCTAssertFalse(doomed.alive)
        XCTAssertNil(doomed.carriedFlask)
        XCTAssertEqual(restored.pickups, run.pickups)

        // The living healmender can die in this world and drop its own flask, so
        // the resumed run is compared with the original.
        var resumed = restored
        for _ in 0..<60 {
            try resumed.advance(horizontal: 0, jump: false)
            try run.advance(horizontal: 0, jump: false)
        }
        XCTAssertEqual(resumed.pickups, run.pickups)
        XCTAssertEqual(resumed.creatures, run.creatures)

        // Without it, only the dead healmender could drop another flask.
        restored.creatures.removeAll { $0.id == livingId }
        for _ in 0..<60 {
            try restored.advance(horizontal: 0, jump: false)
        }
        XCTAssertEqual(flaskPickupIds(restored), flaskIdsAtSave, "no second drop")
    }

    // MARK: - Rejection

    private let goldPickup = PickupEntity(id: 1, drop: .gold(amount: 5), position: CellPosition(x: 40, y: 50))
    private let flaskPickup = PickupEntity(id: 2, drop: .flask(FlaskFill(material: .water, cells: 6)),
                                           position: CellPosition(x: 41, y: 50))

    private func gold(id: UInt64 = 1, amount: Int = 5, x: Int = 40, y: Int = 50,
                      remainingTicks: Int = PickupEntity.lifetimeTicks) -> PickupEntity {
        PickupEntity(id: id, drop: .gold(amount: amount), position: CellPosition(x: x, y: y),
                     remainingTicks: remainingTicks)
    }

    private func flask(id: UInt64 = 2, material: Material = .water, cells: Int = 6) -> PickupEntity {
        PickupEntity(id: id, drop: .flask(FlaskFill(material: material, cells: cells)),
                     position: CellPosition(x: 41, y: 50))
    }

    private func baseState(pickups: [PickupEntity], nextPickupId: UInt64 = 3) throws -> RunSaveState {
        var run = try CaveRun(seed: runSeed, width: 256, height: 128)
        // No packs: a creature-relations block would follow the pickup block,
        // and these tests patch the pickups from the end of the payload.
        for index in run.creatures.indices {
            run.testMutateCreature(at: index) { $0.packId = nil }
        }
        return withModifiedState(try saveState(of: run), pickups: pickups, nextPickupId: nextPickupId)
    }

    /// Offsets of the two entries and the next id in a save of `goldPickup`
    /// followed by `flaskPickup`.
    private func offsets(_ bytes: [UInt8]) -> (gold: Int, flask: Int, nextId: Int) {
        let nextId = bytes.count - nextIdBytes
        let flask = nextId - flaskEntryBytes
        return (flask - goldEntryBytes, flask, nextId)
    }

    private func patch(_ bytes: inout [UInt8], at offset: Int, _ value: Int64, width: Int) {
        for byte in 0..<width {
            bytes[offset + byte] = UInt8(truncatingIfNeeded: value >> (byte * 8))
        }
    }

    private func assertThrows(_ expected: SaveError, _ label: String,
                              file: StaticString = #filePath, line: UInt = #line,
                              _ body: () throws -> Void) {
        XCTAssertThrowsError(try body(), label, file: file, line: line) { error in
            XCTAssertEqual(error as? SaveError, expected, label, file: file, line: line)
        }
    }

    /// Both the encoder and restore reject a hand-built state.
    private func assertStateRejected(_ pickups: [PickupEntity], nextPickupId: UInt64 = 3,
                                     _ expected: SaveError,
                                     file: StaticString = #filePath, line: UInt = #line) throws {
        let state = try baseState(pickups: pickups, nextPickupId: nextPickupId)
        assertThrows(expected, "encode", file: file, line: line) { _ = try codec.encodeRun(state) }
        assertThrows(expected, "restore", file: file, line: line) { _ = try CaveRun.restore(from: state) }
    }

    /// Decoding a valid save with patched pickup bytes fails.
    private func assertBytesRejected(_ expected: SaveError,
                                     file: StaticString = #filePath, line: UInt = #line,
                                     _ mutate: (inout [UInt8], (gold: Int, flask: Int, nextId: Int)) -> Void) throws {
        let original = try codec.encodeRun(try baseState(pickups: [goldPickup, flaskPickup]))
        XCTAssertNoThrow(try codec.decodeRun(original), "unpatched save", file: file, line: line)
        let bytes = editingRunContent(original) { mutate(&$0, offsets($0)) }
        assertThrows(expected, "decode", file: file, line: line) { _ = try codec.decodeRun(bytes) }
    }

    func testRejectsUnknownDropKind() throws {
        for kind: Int64 in [0, 4, 255] {
            try assertBytesRejected(.invalidPickup(id: 1, field: .dropKind)) { bytes, at in
                patch(&bytes, at: at.gold + 8, kind, width: 1)
            }
        }
    }

    func testRejectsNonCollectibleFlaskMaterial() throws {
        let expected = SaveError.invalidPickup(id: 2, field: .flaskMaterial)
        try assertStateRejected([goldPickup, flask(material: .solid)], expected)
        try assertBytesRejected(expected) { bytes, at in
            patch(&bytes, at: at.flask + 9, Int64(Material.solid.rawValue), width: 1)
        }
    }

    func testRejectsUnknownFlaskMaterialByte() throws {
        try assertBytesRejected(.unknownMaterial(0xFF)) { bytes, at in
            patch(&bytes, at: at.flask + 9, 0xFF, width: 1)
        }
    }

    func testRejectsEmptyGoldAmount() throws {
        let expected = SaveError.invalidPickup(id: 1, field: .goldAmount)
        try assertStateRejected([gold(amount: 0), flaskPickup], expected)
        try assertStateRejected([gold(amount: Int(Int32.max) + 1), flaskPickup], expected)
        try assertBytesRejected(expected) { bytes, at in
            patch(&bytes, at: at.gold + 9, 0, width: 4)
        }
    }

    func testRejectsEmptyFlask() throws {
        let expected = SaveError.invalidPickup(id: 2, field: .flaskCells)
        try assertStateRejected([goldPickup, flask(cells: 0)], expected)
        try assertStateRejected([goldPickup, flask(cells: Int(Int32.max) + 1)], expected)
        try assertBytesRejected(expected) { bytes, at in
            patch(&bytes, at: at.flask + 10, 0, width: 4)
        }
    }

    func testRejectsPositionOutsideExtents() throws {
        let bounds = try baseState(pickups: [])
        let edges = [gold(x: bounds.worldExtentsMinX), gold(x: bounds.worldExtentsMaxX),
                     gold(y: bounds.worldExtentsMinY), gold(y: bounds.worldExtentsMaxY)]
        for edge in edges {
            let inside = try baseState(pickups: [edge, flaskPickup])
            let restored = try CaveRun.restore(from: try codec.decodeRun(try codec.encodeRun(inside)))
            XCTAssertEqual(restored.pickups, [edge, flaskPickup], "the extents are inclusive")
        }

        let expected = SaveError.invalidPickup(id: 1, field: .position)
        for x in [bounds.worldExtentsMinX - 1, bounds.worldExtentsMaxX + 1] {
            try assertStateRejected([gold(x: x), flaskPickup], expected)
            try assertBytesRejected(expected) { bytes, at in
                patch(&bytes, at: at.gold + 13, Int64(x), width: 4)
            }
        }
        for y in [bounds.worldExtentsMinY - 1, bounds.worldExtentsMaxY + 1] {
            try assertStateRejected([gold(y: y), flaskPickup], expected)
            try assertBytesRejected(expected) { bytes, at in
                patch(&bytes, at: at.gold + 17, Int64(y), width: 4)
            }
        }
    }

    func testRejectsRemainingTicksOutOfRange() throws {
        let expected = SaveError.invalidPickup(id: 1, field: .remainingTicks)
        for ticks in [0, PickupEntity.lifetimeTicks + 1] {
            try assertStateRejected([gold(remainingTicks: ticks), flaskPickup], expected)
            try assertBytesRejected(expected) { bytes, at in
                patch(&bytes, at: at.gold + 21, Int64(ticks), width: 4)
            }
        }
    }

    func testRejectsDuplicateIds() throws {
        let expected = SaveError.duplicatePickupIds(ids: [1])
        try assertStateRejected([goldPickup, flask(id: 1)], expected)
        try assertBytesRejected(expected) { bytes, at in
            patch(&bytes, at: at.flask, 1, width: 8)
        }
    }

    func testRejectsDescendingIds() throws {
        let expected = SaveError.invalidPickup(id: 1, field: .idOrder)
        try assertStateRejected([gold(id: 2), flask(id: 1)], expected)
        try assertBytesRejected(expected) { bytes, at in
            patch(&bytes, at: at.gold, 2, width: 8)
            patch(&bytes, at: at.flask, 1, width: 8)
        }
    }

    func testRejectsIdNotBelowNextPickupId() throws {
        let expected = SaveError.invalidPickup(id: 2, field: .idNotBelowNextPickupId)
        try assertStateRejected([goldPickup, flaskPickup], nextPickupId: 2, expected)
        try assertBytesRejected(expected) { bytes, at in
            patch(&bytes, at: at.nextId, 2, width: 8)
        }
    }

    func testRejectsZeroNextPickupId() throws {
        let expected = SaveError.invalidGameplayField(.nextPickupId)
        try assertStateRejected([], nextPickupId: 0, expected)
        try assertBytesRejected(expected) { bytes, at in
            patch(&bytes, at: at.nextId, 0, width: 8)
        }
    }

    func testDropAfterLargestNextPickupIdWrapsAndFailsToSave() throws {
        var run = try CaveRun.restore(from: try baseState(pickups: [], nextPickupId: .max))
        run.testAppendPickup(.gold(amount: 5), at: CellPosition(x: 40, y: 50))
        XCTAssertEqual(run.pickups.map(\.id), [.max])
        XCTAssertEqual(run.nextPickupId, 0)

        let state = try saveState(of: run)
        assertThrows(.invalidGameplayField(.nextPickupId), "encode") { _ = try codec.encodeRun(state) }
    }

    func testRejectsTooManyPickups() throws {
        let count = CaveRun.maxLivePickups + 1
        let expected = SaveError.oversizedCount(field: .pickups, declared: count,
                                                limit: CaveRun.maxLivePickups)
        try assertStateRejected((1...count).map { gold(id: UInt64($0)) }, nextPickupId: UInt64(count + 1),
                                expected)

        let original = try codec.encodeRun(try baseState(pickups: [], nextPickupId: 1))
        let bytes = editingRunContent(original) { content in
            let countOffset = content.count - nextIdBytes - 4
            patch(&content, at: countOffset, Int64(count), width: 4)
        }
        assertThrows(expected, "decode") { _ = try codec.decodeRun(bytes) }
    }

    func testRejectsTruncatedPickupBlock() throws {
        let original = try codec.encodeRun(try baseState(pickups: [goldPickup, flaskPickup]))
        let bytes = editingRunContent(original) { $0.removeLast(10) }
        XCTAssertThrowsError(try codec.decodeRun(bytes)) { error in
            guard case SaveError.truncatedInput = error else {
                XCTFail("Expected truncatedInput, got \(error)")
                return
            }
        }
    }

    // MARK: - Rules version

    func testRejectsRulesVersion23() throws {
        var bytes = try codec.encodeRun(try baseState(pickups: []))
        patch(&bytes, at: 8, 23, width: 2)
        assertThrows(.unsupportedRulesVersion(23), "decode") { _ = try codec.decodeRun(bytes) }
    }

    func testRejectsRulesVersion27() throws {
        var bytes = try codec.encodeRun(try baseState(pickups: []))
        patch(&bytes, at: 8, 27, width: 2)
        assertThrows(.unsupportedRulesVersion(27), "decode") { _ = try codec.decodeRun(bytes) }
    }

    func testRejectsRulesVersion28() throws {
        var bytes = try codec.encodeRun(try baseState(pickups: []))
        patch(&bytes, at: 8, 28, width: 2)
        assertThrows(.unsupportedRulesVersion(28), "decode") { _ = try codec.decodeRun(bytes) }
    }

    func testRejectsRulesVersion29() throws {
        var bytes = try codec.encodeRun(try baseState(pickups: []))
        patch(&bytes, at: 8, 29, width: 2)
        assertThrows(.unsupportedRulesVersion(29), "decode") { _ = try codec.decodeRun(bytes) }
    }

    func testRejectsRulesVersion30() throws {
        var bytes = try codec.encodeRun(try baseState(pickups: []))
        patch(&bytes, at: 8, 30, width: 2)
        assertThrows(.unsupportedRulesVersion(30), "decode") { _ = try codec.decodeRun(bytes) }
    }

    func testRejectsRulesVersion31() throws {
        var bytes = try codec.encodeRun(try baseState(pickups: []))
        patch(&bytes, at: 8, 31, width: 2)
        assertThrows(.unsupportedRulesVersion(31), "decode") { _ = try codec.decodeRun(bytes) }
    }

    func testRejectsRulesVersion32() throws {
        var bytes = try codec.encodeRun(try baseState(pickups: []))
        patch(&bytes, at: 8, 32, width: 2)
        assertThrows(.unsupportedRulesVersion(32), "decode") { _ = try codec.decodeRun(bytes) }
    }

    func testRejectsRulesVersion33() throws {
        var bytes = try codec.encodeRun(try baseState(pickups: []))
        patch(&bytes, at: 8, 33, width: 2)
        assertThrows(.unsupportedRulesVersion(33), "decode") { _ = try codec.decodeRun(bytes) }
    }

    func testRejectsRulesVersion34() throws {
        var bytes = try codec.encodeRun(try baseState(pickups: []))
        patch(&bytes, at: 8, 34, width: 2)
        assertThrows(.unsupportedRulesVersion(34), "decode") { _ = try codec.decodeRun(bytes) }
    }

    func testRejectsRulesVersion35() throws {
        var bytes = try codec.encodeRun(try baseState(pickups: []))
        patch(&bytes, at: 8, 35, width: 2)
        assertThrows(.unsupportedRulesVersion(35), "decode") { _ = try codec.decodeRun(bytes) }
    }

    func testRejectsRulesVersion36() throws {
        var bytes = try codec.encodeRun(try baseState(pickups: []))
        patch(&bytes, at: 8, 36, width: 2)
        assertThrows(.unsupportedRulesVersion(36), "decode") { _ = try codec.decodeRun(bytes) }
    }

    func testRejectsRulesVersion38() throws {
        var bytes = try codec.encodeRun(try baseState(pickups: []))
        patch(&bytes, at: 8, 38, width: 2)
        assertThrows(.unsupportedRulesVersion(38), "decode") { _ = try codec.decodeRun(bytes) }
    }

    func testRejectsRulesVersion39() throws {
        var bytes = try codec.encodeRun(try baseState(pickups: []))
        patch(&bytes, at: 8, 39, width: 2)
        assertThrows(.unsupportedRulesVersion(39), "decode") { _ = try codec.decodeRun(bytes) }
    }

    func testRejectsRulesVersion40() throws {
        var bytes = try codec.encodeRun(try baseState(pickups: []))
        patch(&bytes, at: 8, 40, width: 2)
        assertThrows(.unsupportedRulesVersion(40), "decode") { _ = try codec.decodeRun(bytes) }
    }

    func testSavesStampRulesVersion41() throws {
        let bytes = try codec.encodeRun(try baseState(pickups: []))
        XCTAssertEqual(SaveCodec.rulesVersion, 41)
        XCTAssertEqual(Array(bytes[8..<10]), [41, 0])
    }

    // MARK: - Wand part pickups

    private func partPickup(flags: WandPartFlags = [], partId: String = "p") -> PickupEntity {
        PickupEntity(id: 1, drop: .wandPart(WandPart(partType: .grip, tier: 1, partId: partId, flags: flags)),
                     position: CellPosition(x: 40, y: 50))
    }

    /// A save holding only `partPickup(partId:)`, with the offset of its kind byte.
    /// From there: type +1, tier +2, flags +11, id length +12, id +14.
    private func partSave(partId: String) throws -> (bytes: [UInt8], kind: Int) {
        let bytes = try codec.encodeRun(try baseState(pickups: [partPickup(partId: partId)]))
        XCTAssertNoThrow(try codec.decodeRun(bytes), "unpatched save")
        let kind = runContent(bytes).count - nextIdBytes - 26 - partId.utf8.count
        XCTAssertEqual(bytes[kind], 3)
        return (bytes, kind)
    }

    /// `partSave` with the stored part id replaced, lengths included.
    private func partSave(replacingIdWith partId: String) throws -> [UInt8] {
        let (original, kind) = try partSave(partId: "p")
        return editingRunContent(original) { bytes in
            patch(&bytes, at: kind + 12, Int64(partId.utf8.count), width: 2)
            bytes.replaceSubrange((kind + 14)..<(kind + 15), with: Array(partId.utf8))
        }
    }

    func testPartPickupRoundTripsEqual() throws {
        let part = WandPart(partType: .core, tier: 2,
                            statDeltas: WandStatDeltas(capacityDelta: -3, castDelayDelta: -300, rechargeDelta: 1200,
                                                       manaMaxDelta: -7, manaRegenDelta: 5, spreadDelta: -11),
                            flags: [.alwaysCast, .chainCast], partId: "salvage-test")
        var run = try makeRun(seed: runSeed)
        run.testAppendPickup(.wandPart(part), at: CellPosition(x: 40, y: 50))

        let bytes = try codec.encodeRun(try saveState(of: run))
        let entry: [UInt8] = [0x03, 0x00, 0x02, 0xFD, 0xD4, 0xFE, 0xB0, 0x04, 0xF9, 0x05, 0xF5, 0x09, 0x0C, 0x00]
            + Array("salvage-test".utf8)
        let matches = (0...(bytes.count - entry.count)).filter { Array(bytes[$0..<($0 + entry.count)]) == entry }
        XCTAssertEqual(matches.count, 1, "kind, fields and id as stored")

        let decoded = try codec.decodeRun(bytes)
        XCTAssertEqual(decoded.pickups.map(\.drop), [.wandPart(part)])
        XCTAssertEqual(try CaveRun.restore(from: decoded).pickups, run.pickups)
    }

    func testRejectsUnknownPartType() throws {
        let (original, kind) = try partSave(partId: "p")
        let bytes = editingRunContent(original) { patch(&$0, at: kind + 1, 3, width: 1) }
        assertThrows(.invalidPickup(id: 1, field: .partType), "decode") { _ = try codec.decodeRun(bytes) }
    }

    func testRejectsOutOfRangePartTier() throws {
        let (original, kind) = try partSave(partId: "p")
        let bytes = editingRunContent(original) { patch(&$0, at: kind + 2, 3, width: 1) }
        assertThrows(.invalidPickup(id: 1, field: .partTier), "decode") { _ = try codec.decodeRun(bytes) }
    }

    func testRejectsOverlongPartId() throws {
        let longest = String(repeating: "a", count: 64)
        XCTAssertNoThrow(try codec.decodeRun(try partSave(replacingIdWith: longest)), "64 bytes are allowed")

        let expected = SaveError.invalidPickup(id: 1, field: .partId)
        try assertStateRejected([partPickup(partId: longest + "a")], expected)
        let bytes = try partSave(replacingIdWith: longest + "a")
        assertThrows(expected, "decode") { _ = try codec.decodeRun(bytes) }
    }

    func testRejectsEmptyPartId() throws {
        let expected = SaveError.invalidPickup(id: 1, field: .partId)
        try assertStateRejected([partPickup(partId: "")], expected)
        let bytes = try partSave(replacingIdWith: "")
        assertThrows(expected, "decode") { _ = try codec.decodeRun(bytes) }
    }

    func testRejectsPartIdThatIsNotUTF8() throws {
        let (original, kind) = try partSave(partId: "p")
        let bytes = editingRunContent(original) { patch(&$0, at: kind + 14, 0xFF, width: 1) }
        assertThrows(.invalidGameplayField(.wandPartId), "decode") { _ = try codec.decodeRun(bytes) }
    }

    func testRejectsUnknownPartFlagBits() throws {
        let expected = SaveError.invalidPickup(id: 1, field: .partFlags)
        try assertStateRejected([partPickup(flags: WandPartFlags(rawValue: 0x10))], expected)
        let (original, kind) = try partSave(partId: "p")
        let bytes = editingRunContent(original) { patch(&$0, at: kind + 11, 0x10, width: 1) }
        assertThrows(expected, "decode") { _ = try codec.decodeRun(bytes) }
    }

    func testRestoredRunKeepsCarriedParts() throws {
        var run = try makeRun(seed: runSeed)
        let held = [WandPart(partType: .core, tier: 0, partId: "held")]
        run.testSetCarriedParts(held)
        XCTAssertEqual(try roundTrip(run).carriedParts, held)
    }

    func testPartIdsStayUniqueAndMatchControlAfterRestore() throws {
        func partDrops(_ run: CaveRun) -> [WandPart] {
            run.pickups.compactMap { pickup in
                if case .wandPart(let part) = pickup.drop { return part }
                return nil
            }
        }
        func killSpitling(at position: CellPosition, in run: inout CaveRun) throws {
            let id = try XCTUnwrap(run.addCreature(kind: .spitling, at: position))
            run.killCreature(id: id)
            try run.advance(horizontal: 0, jump: false)
        }
        var control = try makeRun(seed: runSeed)
        let cell = try creatureCell(for: .spitling, in: control, fromX: control.character.position.x + 16)
        try killSpitling(at: cell, in: &control)
        let firstDeath = partDrops(control)
        XCTAssertFalse(firstDeath.isEmpty, "a part lies on the ground at save time")

        var restored = try roundTrip(control)
        XCTAssertEqual(partDrops(restored), firstDeath)
        try killSpitling(at: cell, in: &control)
        try killSpitling(at: cell, in: &restored)

        let controlIds = partDrops(control).map(\.partId)
        XCTAssertGreaterThan(controlIds.count, firstDeath.count, "the second death drops parts too")
        XCTAssertEqual(partDrops(restored), partDrops(control))
        XCTAssertEqual(Set(controlIds).count, controlIds.count)
    }
}
