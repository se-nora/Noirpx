// Constants recorded on unmodified code at commit f7329aadc.
// Re-record protocol: only a commit that bumps rulesVersion or digestVersion may
// re-record, taking values from the failure message and updating this SHA; no
// other change may touch them.

/// Pins the v7 run save of a non-sanctuary cave run: the bytes, their hash and
/// the session digest before and after a decode and restore.
@testable import SimulationCore
import XCTest

final class SanctuarySaveFixtureTests: XCTestCase {
    private let codec = SaveCodec()

    private let fixtureSeed: UInt64 = 7
    private let fixtureTicks = 120

    private let expectedByteCount = 902_414
    private let expectedByteHash: UInt64 = 3_734_458_474_545_984_709
    private let expectedSessionDigest: UInt64 = 18_065_663_551_503_524_547
    private let expectedRestoredSessionDigest: UInt64 = 18_065_663_551_503_524_547

    /// FNV-1a 64-bit over the bytes.
    private func fnv1a64(_ bytes: [UInt8]) -> UInt64 {
        var hash: UInt64 = 0xcbf2_9ce4_8422_2325
        for byte in bytes {
            hash ^= UInt64(byte)
            hash = hash &* 0x0000_0100_0000_01b3
        }
        return hash
    }

    private func saveState(of run: CaveRun) throws -> RunSaveState {
        let wandRuntimes = run.wands.indices.map { index in
            WandController(wand: run.wands[index], manaPool: ManaPool(),
                           seed: run.seed, wandIndex: index).saveRuntimeState()
        }
        return try XCTUnwrap(run.makeSaveState(wandRuntime: wandRuntimes))
    }

    /// Seed 7, level 1, a collected and an uncollected gold pickup, then
    /// scripted walking and jumping.
    private func makeFixtureRun() throws -> CaveRun {
        var run = try CaveRun(seed: fixtureSeed, width: 512, height: 256, level: 1)
        let extents = run.world.extents
        run.testAppendPickup(.gold(amount: 11), at: run.character.position)
        run.testAppendPickup(.gold(amount: 13), at: CellPosition(x: extents.minX, y: extents.minY),
                             remainingTicks: 900)
        for tick in 0..<fixtureTicks {
            let horizontal = (tick / 20) % 2 == 0 ? 1 : -1
            try run.advance(horizontal: horizontal, jump: tick % 30 == 0)
        }
        return run
    }

    func testPreChangeCaveSaveStillLoads() throws {
        let run = try makeFixtureRun()
        XCTAssertEqual(run.level, 1)
        XCTAssertGreaterThan(run.runGold, 0, "the fixture collects a gold pickup")

        let bytes = try codec.encodeRun(try saveState(of: run))
        let flags = UInt16(bytes[6]) | UInt16(bytes[7]) << 8
        XCTAssertEqual(flags, 0, "no optional blocks")
        XCTAssertEqual(SaveCodec.rulesVersion, 27)
        XCTAssertEqual(SaveCodec.digestVersion, 20)

        let restored = try CaveRun.restore(from: try codec.decodeRun(bytes))
        XCTAssertEqual(restored.sessionDigest, run.sessionDigest)

        XCTAssertEqual(bytes.count, expectedByteCount, "byte count")
        XCTAssertEqual(fnv1a64(bytes), expectedByteHash, "byte hash")
        XCTAssertEqual(run.sessionDigest, expectedSessionDigest, "session digest")
        XCTAssertEqual(restored.sessionDigest, expectedRestoredSessionDigest, "restored session digest")
    }
}
