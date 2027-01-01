import WorldTestSupport
import XCTest
@testable import SimulationCore

/// Player status slots in the canonical run format.
final class PlayerStatusSaveTests: XCTestCase {
    private let codec = SaveCodec()

    private func makeRun() throws -> CaveRun {
        try CaveRun(seed: DailyWorld.seed, width: 128, height: 64)
    }

    private func saveState(_ run: CaveRun) throws -> RunSaveState {
        let runtimes = run.wands.map { wand in
            WandController.WandRuntimeState(
                manaCurrent: 100, cooldowns: Array(repeating: 0, count: wand.slots.count),
                castState: .idle, nextSlotIndex: 0, rngState: 42,
                modifierQueue: [], pendingAimOffsets: []
            )
        }
        return try XCTUnwrap(run.makeSaveState(wandRuntime: runtimes))
    }

    func testMidStatusRoundTripMatchesToExpiry() throws {
        var control = try makeRun()
        XCTAssertTrue(control.applyPlayerStatus(
            StatusEffect(status: .burning, remainingTicks: 300, source: .spell, potency: 5)))
        XCTAssertTrue(control.applyPlayerStatus(
            StatusEffect(status: .poisoned, remainingTicks: 200, source: .contact, potency: 3)))
        XCTAssertTrue(control.applyPlayerStatus(
            StatusEffect(status: .wet, remainingTicks: 150, source: .materialWater, potency: 0)))
        for _ in 0..<50 {
            try control.advance(horizontal: 0, jump: false)
        }

        let decoded = try codec.decodeRun(try codec.encodeRun(control))
        var restored = try CaveRun.restore(from: decoded)
        XCTAssertEqual(decoded.playerStatuses, control.playerStatuses)
        XCTAssertEqual(restored.playerStatuses, control.playerStatuses)
        XCTAssertEqual(restored.sessionDigest, control.sessionDigest)

        for tick in 51...300 {
            try control.advance(horizontal: 0, jump: false)
            try restored.advance(horizontal: 0, jump: false)
            XCTAssertEqual(restored.healthThousandths, control.healthThousandths, "tick \(tick)")
            XCTAssertEqual(restored.sessionDigest, control.sessionDigest, "tick \(tick)")
        }
        XCTAssertEqual(control.outcome, .playing)
        XCTAssertEqual(control.playerStatuses.count, 0)
        XCTAssertEqual(restored.playerStatuses.count, 0)
    }

    func testDecodeRejectsTamperedStatusBlock() throws {
        var run = try makeRun()
        // A creature-relations block would follow the pickup tail.
        run.clearCreatureRelations()
        XCTAssertTrue(run.applyPlayerStatus(
            StatusEffect(status: .burning, remainingTicks: 300, source: .spell, potency: 5)))
        let bytes = try codec.encodeRun(run)
        // The status block precedes the 12-byte pickup tail (no pickups, next id
        // 1): the burning record (presence, status, ticks i32, source, potency
        // i32), then six absent slots.
        let content = runContent(bytes)
        let record = content.count - 29
        XCTAssertEqual(Array(content[record..<record + 17]),
                       [1, 0, 0x2c, 0x01, 0, 0, StatusSource.spell.rawValue, 5, 0, 0, 0, 0, 0, 0, 0, 0, 0])
        XCTAssertEqual(Array(content.suffix(12)), [0, 0, 0, 0, 1, 0, 0, 0, 0, 0, 0, 0])

        let cases: [(offset: Int, value: [UInt8], field: SaveField)] = [
            (0, [2], .playerStatus),
            (1, [CreatureStatus.wet.rawValue], .playerStatus),
            (1, [99], .playerStatus),
            (2, [0, 0, 0, 0], .playerStatus),
            (6, [99], .playerStatusSource),
            (7, [0xff, 0xff, 0xff, 0xff], .playerStatus),
        ]
        for entry in cases {
            let tampered = editingRunContent(bytes) { tampered in
                for (index, byte) in entry.value.enumerated() {
                    tampered[record + entry.offset + index] = byte
                }
            }
            XCTAssertThrowsError(try codec.decodeRun(tampered)) {
                XCTAssertEqual($0 as? SaveError, .invalidGameplayField(entry.field), "offset \(entry.offset)")
            }
        }

        let short = editingRunContent(bytes) { $0.removeLast() }
        XCTAssertThrowsError(try codec.decodeRun(short)) {
            guard case .truncatedInput = $0 as? SaveError else {
                return XCTFail("Expected truncatedInput, got \($0)")
            }
        }
    }

    func testRestoreRejectsInvalidSlots() throws {
        let limit = Int(Int32.max)
        let invalid = [
            StatusEffect(status: .wet, remainingTicks: 10, source: .spell, potency: 1),
            StatusEffect(status: .burning, remainingTicks: 0, source: .spell, potency: 1),
            StatusEffect(status: .burning, remainingTicks: limit + 1, source: .spell, potency: 1),
            StatusEffect(status: .burning, remainingTicks: 10, source: .spell, potency: -1),
            StatusEffect(status: .burning, remainingTicks: 10, source: .spell, potency: limit + 1),
        ]
        for effect in invalid {
            var run = try makeRun()
            run.playerStatuses[.burning] = effect
            let state = try saveState(run)
            XCTAssertThrowsError(try CaveRun.restore(from: state)) {
                XCTAssertEqual($0 as? SaveError, .invalidGameplayField(.playerStatus), "\(effect)")
            }
            XCTAssertThrowsError(try codec.encodeRun(state)) {
                XCTAssertEqual($0 as? SaveError, .invalidGameplayField(.playerStatus), "\(effect)")
            }
        }
    }

    func testEveryDamageCauseRoundTrips() throws {
        let base = try makeRun()
        for cause in CaveRun.DamageCause.allCases {
            var run = base
            run.damagePlayer(thousandths: CaveRun.maxHealthCeiling * 1000, cause: cause)
            let decoded = try codec.decodeRun(try codec.encodeRun(run))
            XCTAssertEqual(decoded.causeOfDeath, cause)
            XCTAssertEqual(decoded.lastDamageCause, cause)
        }
    }
}
