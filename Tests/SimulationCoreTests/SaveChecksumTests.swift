@testable import SimulationCore
import WorldTestSupport
import XCTest

/// The whole-file checksum of a run save: its values, what a changed byte
/// decodes to, and where the check sits among the decoder's other checks.
final class SaveChecksumTests: XCTestCase {
    private let codec = SaveCodec()

    private func smallSave() throws -> [UInt8] {
        try codec.encodeRun(try CaveRun(seed: DailyWorld.seed, width: 128, height: 64))
    }

    private func largeSave() throws -> [UInt8] {
        try codec.encodeRun(try CaveRun(seed: DailyWorld.seed, width: 1024, height: 512))
    }

    func testComputeMatchesTheKnownVectors() {
        let checksumBytes = [UInt8](repeating: 0, count: SaveChecksum.byteCount)
        XCTAssertEqual(SaveChecksum.compute(checksumBytes), 0xcbf2_9ce4_8422_2325, "empty content")
        XCTAssertEqual(SaveChecksum.compute([0x61] + checksumBytes), 0xaf63_dc4c_8601_ec8c, "content \"a\"")
    }

    func testEveryFlippedByteOfASmallSaveIsRejected() throws {
        let bytes = try smallSave()
        XCTAssertLessThanOrEqual(bytes.count, 96 * 1024, "the full sweep needs a small save")
        assertFlipsRejected(bytes, at: Array(bytes.indices), name: "full")
    }

    func testStridedFlipsOfALargeSaveAreRejected() throws {
        let bytes = try largeSave()
        var offsets = Set(stride(from: 0, to: bytes.count, by: 8191))
        offsets.formUnion(0..<64)
        offsets.formUnion((bytes.count - 64)..<bytes.count)
        assertFlipsRejected(bytes, at: offsets.sorted(), name: "strided")
    }

    func testLargeSaveDecodesAndReencodesByteIdentically() throws {
        let bytes = try largeSave()
        XCTAssertEqual(try codec.encodeRun(try codec.decodeRun(bytes)), bytes)
    }

    func testFormatSevenSaveIsRejectedByItsVersion() throws {
        assertDecode(formatSevenProjection(try smallSave()), throws: .unknownFormatVersion(7))
    }

    func testPayloadShorterThanTheChecksumIsTruncated() throws {
        let header = Array(try smallSave().prefix(SaveCodec.headerByteCount))
        for payloadByteCount in [0, SaveChecksum.byteCount - 1] {
            var bytes = header + [UInt8](repeating: 0, count: payloadByteCount)
            writePayloadByteCount(into: &bytes)
            assertDecode(bytes, throws: .truncatedInput(neededBytes: 32, availableBytes: bytes.count))
        }
    }

    func testSizeIsCheckedBeforeTheChecksumAndContentAfterIt() throws {
        let bytes = try smallSave()
        let declared = bytes.count - SaveCodec.headerByteCount

        var appended = bytes + [0]
        assertDecode(appended, throws: .payloadSizeMismatch(declaredBytes: declared, actualBytes: declared + 1))

        writePayloadByteCount(into: &appended)
        XCTAssertThrowsError(try codec.decodeRun(appended)) { error in
            guard case .payloadChecksumMismatch = error as? SaveError else {
                return XCTFail("Expected payloadChecksumMismatch, got \(error)")
            }
        }

        let sealed = editingRunContent(bytes) { $0.append(0) }
        assertDecode(sealed, throws: .payloadSizeMismatch(declaredBytes: sealed.count, actualBytes: sealed.count - 1))
    }

    /// A flags change to another accepted combination passes every header check,
    /// so only the checksum covering the header can reject it.
    func testChangingFlagsToAnotherAcceptedValueFailsTheChecksum() throws {
        var run = try CaveRun(seed: DailyWorld.seed, width: 128, height: 64)
        // The flag set below must be one the save does not carry yet.
        run.clearCreatureRelations()
        var bytes = try codec.encodeRun(run)
        XCTAssertEqual(Array(bytes[6..<8]), [0x00, 0x00], "a level save without relations carries no optional block")
        XCTAssertNoThrow(try codec.decodeRun(bytes))

        bytes[6] = UInt8(SaveCodec.creatureRelationsBlockFlag)
        XCTAssertThrowsError(try codec.decodeRun(bytes)) { error in
            guard case .payloadChecksumMismatch = error as? SaveError else {
                return XCTFail("Expected payloadChecksumMismatch, got \(error)")
            }
        }
    }

    private func assertDecode(
        _ bytes: [UInt8], throws expected: SaveError, file: StaticString = #filePath, line: UInt = #line
    ) {
        XCTAssertThrowsError(try codec.decodeRun(bytes), file: file, line: line) { error in
            XCTAssertEqual(error as? SaveError, expected, file: file, line: line)
        }
    }

    /// Flips each byte of `bytes` at `offsets` in turn. A flipped header byte
    /// may fail a header or size check; every other flip fails the checksum.
    private func assertFlipsRejected(_ bytes: [UInt8], at offsets: [Int], name: String) {
        var flipped = bytes
        var countsByError: [String: Int] = [:]
        var accepted = 0
        for offset in offsets {
            flipped[offset] ^= 0xFF
            do {
                _ = try codec.decodeRun(flipped)
                accepted += 1
            } catch let error as SaveError {
                countsByError[String(String(describing: error).prefix { $0 != "(" }), default: 0] += 1
                switch error {
                case .payloadChecksumMismatch:
                    break
                case .badMagic, .unknownFormatVersion, .unsupportedFlags, .unsupportedRulesVersion,
                     .unsupportedDigestVersion, .payloadSizeMismatch, .oversizedPayload:
                    XCTAssertLessThan(offset, SaveCodec.headerByteCount, "\(error)")
                default:
                    XCTFail("Offset \(offset): unexpected \(error)")
                }
            } catch {
                XCTFail("Offset \(offset): unexpected \(error)")
            }
            flipped[offset] ^= 0xFF
        }
        print("SaveChecksum \(name) sweep: bytes \(bytes.count), total \(offsets.count), "
            + "errors \(countsByError.sorted { $0.key < $1.key }.map { "\($0.key) \($0.value)" }.joined(separator: ", ")), "
            + "accepted \(accepted)")
        XCTAssertEqual(accepted, 0)
    }
}
