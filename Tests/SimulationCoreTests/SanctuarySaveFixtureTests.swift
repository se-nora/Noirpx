// Constants recorded on unmodified code at commit 8fefafa89 plus the chunk flow
// field change (digestVersion 21, flow block in the run save). Re-recorded for
// rulesVersion 29 (liquid current push) at commit 0dd22dd9a plus that change: the
// run states and digests did not move, only the rules version in the header
// bytes did, so only the byte hash changed. Re-recorded for rulesVersion 30
// (creature factions and packs): again only the rules version in the header bytes
// moved (byte count and session digest unchanged), so only the byte hash changed.
// Re-recorded for rulesVersion 31 (the phased schedule as the only material
// pass) at commit a5487f896 plus that change: the fixture run now settles under
// phased draws, so its state, digests, bytes and byte hash all moved.
// Re-recorded for rulesVersion 32 (lava spends heat boiling water) at commit
// 2a1dadc3b plus that change: the fixture run holds lava beside water, so the
// byte count (902_636 -> 902_658), session digest (1_034_416_371_559_796_262 ->
// 3_659_089_014_385_713_017) and byte hash (9_933_320_162_683_308_361 ->
// 1_474_147_339_935_315_126, which also carries the new header version) all moved.
// Re-recorded for digestVersion 22 (biome structure rooms in roster worlds): the
// world cells, the session digest (3_659_089_014_385_713_017 ->
// 12_022_692_499_392_411_592) and the digest version in the header bytes all moved,
// so the byte hash moved (1_474_147_339_935_315_126 -> 17_818_775_775_547_975_177);
// the byte count did not, as a stamped room replaces cells in place.
// Re-recorded for rulesVersion 33, digestVersion 23 and save format 9 (debris
// lives until it is deposited, and is saved) at commit a9b0df8b1 plus that
// change: the empty debris block adds 12 bytes (902_658 -> 902_670), the session
// digest folds the debris state and the new version word (12_022_692_499_392_411_592
// -> 8_920_276_985_480_984_228), and the byte hash follows
// (17_818_775_775_547_975_177 -> 11_701_808_995_628_459_060). No cell moved.
// Re-recorded for the wider biome creature rosters (content only, no version
// change): level 1 spawns different creatures, so the byte count (902_670 ->
// 902_869), byte hash (11_701_808_995_628_459_060 -> 10_228_799_631_564_547_174)
// and session digest (8_920_276_985_480_984_228 -> 17_608_294_974_961_150_890)
// moved.
// Re-recorded for rulesVersion 34 and save format 10 (material throws) at commit
// 8ab7e732d plus that change: the empty debris block's throw count adds one byte
// (902_869 -> 902_870) and the byte hash follows (10_228_799_631_564_547_174 ->
// 640_754_704_335_935_460); neither the session digest nor any cell moved.
// Re-recorded for rulesVersion 35 (run saves keep wand parts) on main at commit
// 56dff39cb plus that change: the fixture run carries no part and no record.
// Byte count and session digest unchanged, byte hash moved with the version
// bump (640_754_704_335_935_460 -> 13_298_502_222_921_032_473).
// Re-recorded for rulesVersion 36 (terrain tier materials) on main at commit
// a4f70cf35 plus that change. Byte count and session digest unchanged, byte hash
// moved (13_298_502_222_921_032_473 -> 17_167_981_638_005_386_086).
// Re-recorded for lava containment, which changed the fixture's world (byte hash
// 17_167_981_638_005_386_086 -> 8_295_145_835_038_460_567), and for rulesVersion
// 38 (caves with room for a 7 x 16 body) on main at commit 05657c0e8 plus that
// change: byte count 902_870 -> 810_609, and both hashes moved.
// Re-recorded for rulesVersion 39, digestVersion 24 and save format 11
// (temperature, latent heat and turn count per cell in place of heat): each saved
// cell adds 3 bytes, and slime counts turns apart from temperature, so its age no
// longer melts the ice beside it. Byte count 810_609 -> 920_904, and both hashes
// moved.
// Re-recorded for rulesVersion 40 (the witch's body is 7 x 16 cells) at commit
// bfd64bb9c plus that change: she collects and meets creatures from another
// cell set. Byte count unchanged, byte hash (10_522_202_310_688_271_097 ->
// 17_606_820_054_842_323_850) and session digest (3_752_867_190_151_763_714 ->
// 3_285_531_346_327_537_618) moved.
// Re-recorded for rulesVersion 41 (magic liquid rests against what it cannot
// transform): byte hash 17_606_820_054_842_323_850 -> 3_492_942_001_020_565_247,
// from the version word alone.
// Re-recorded for open liquid basins under rulesVersion 41, which changed the
// fixture's world: byte count 920_904 -> 922_752, byte hash
// 3_492_942_001_020_565_247 -> 2_795_129_364_826_935_150, session digest
// 3_285_531_346_327_537_618 -> 10_425_662_286_854_224_645.
// Re-record protocol: only a commit that bumps rulesVersion or digestVersion,
// changes what the fixture level spawns, or changes the fixture's generated
// world may re-record, taking values from the failure message; no other change
// may touch them.

/// Pins the run save of a non-sanctuary cave run: the byte count and hash of its
/// format 7 projection (the save without its checksum, so the pins move only
/// with the content) and the session digest before and after a decode and
/// restore.
@testable import SimulationCore
import XCTest

final class SanctuarySaveFixtureTests: XCTestCase {
    private let codec = SaveCodec()

    private let fixtureSeed: UInt64 = 7
    private let fixtureTicks = 120

    private let expectedByteCount = 922_752
    private let expectedByteHash: UInt64 = 2_795_129_364_826_935_150
    private let expectedSessionDigest: UInt64 = 10_425_662_286_854_224_645
    private let expectedRestoredSessionDigest: UInt64 = 10_425_662_286_854_224_645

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
    /// scripted walking and jumping. Its pack's relation state is cleared, so
    /// the save has no optional block.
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
        run.clearCreatureRelations()
        return run
    }

    func testCaveRunSaveBytesAndDigestsMatchPins() throws {
        let run = try makeFixtureRun()
        XCTAssertEqual(run.level, 1)
        XCTAssertGreaterThan(run.runGold, 0, "the fixture collects a gold pickup")

        let bytes = try codec.encodeRun(try saveState(of: run))
        let flags = UInt16(bytes[6]) | UInt16(bytes[7]) << 8
        XCTAssertEqual(flags, 0, "no optional blocks")
        XCTAssertEqual(SaveCodec.rulesVersion, 41)
        XCTAssertEqual(SaveCodec.digestVersion, 24)

        let restored = try CaveRun.restore(from: try codec.decodeRun(bytes))
        XCTAssertEqual(restored.sessionDigest, run.sessionDigest)

        let projection = formatSevenProjection(bytes)
        XCTAssertEqual(bytes.count, expectedByteCount + SaveChecksum.byteCount, "file byte count")
        XCTAssertEqual(projection.count, expectedByteCount, "byte count")
        XCTAssertEqual(fnv1a64(projection), expectedByteHash, "byte hash")
        XCTAssertEqual(run.sessionDigest, expectedSessionDigest, "session digest")
        XCTAssertEqual(restored.sessionDigest, expectedRestoredSessionDigest, "restored session digest")
    }

    func testSaveFromThePreviousDigestVersionIsRejected() throws {
        var bytes = try codec.encodeRun(try saveState(of: try makeFixtureRun()))
        bytes[10] = 22
        bytes[11] = 0
        XCTAssertThrowsError(try codec.decodeRun(bytes)) { error in
            XCTAssertEqual(error as? SaveError, .unsupportedDigestVersion(22))
        }
    }
}
