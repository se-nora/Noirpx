import XCTest
import GamePresentation

final class PNGChunkCRCTests: XCTestCase {
    /// Bitwise CRC-32 (no table), independent of the writer's implementation.
    private func referenceCRC32(_ bytes: [UInt8]) -> UInt32 {
        var crc: UInt32 = 0xFFFFFFFF
        for byte in bytes {
            crc ^= UInt32(byte)
            for _ in 0..<8 {
                crc = crc & 1 != 0 ? (crc >> 1) ^ 0xEDB88320 : crc >> 1
            }
        }
        return crc ^ 0xFFFFFFFF
    }

    private struct Chunk {
        let type: String
        let data: [UInt8]
        let crc: UInt32
    }

    /// Returns nil unless the bytes are a signature followed by whole chunks ending exactly at IEND.
    private func parseChunks(_ png: [UInt8]) -> [Chunk]? {
        let signature: [UInt8] = [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]
        guard png.count >= signature.count, Array(png[0..<signature.count]) == signature else { return nil }
        var offset = signature.count
        func bigEndian32(at index: Int) -> UInt32 {
            png[index..<index + 4].reduce(0) { ($0 << 8) | UInt32($1) }
        }
        var chunks: [Chunk] = []
        while chunks.last?.type != "IEND" {
            guard offset + 8 <= png.count else { return nil }
            let length = Int(bigEndian32(at: offset))
            guard let type = String(bytes: png[offset + 4..<offset + 8], encoding: .ascii) else { return nil }
            let dataStart = offset + 8
            guard length <= png.count - dataStart - 4 else { return nil }
            let dataEnd = dataStart + length
            chunks.append(Chunk(type: type, data: Array(png[dataStart..<dataEnd]), crc: bigEndian32(at: dataEnd)))
            offset = dataEnd + 4
        }
        guard offset == png.count else { return nil }
        return chunks
    }

    func testReferenceCRC32MatchesCheckValue() {
        XCTAssertEqual(referenceCRC32(Array("123456789".utf8)), 0xCBF43926)
        XCTAssertEqual(referenceCRC32(Array("IEND".utf8)), 0xAE426082)
    }

    func testEveryChunkCRCMatchesIndependentCRC32() {
        for (width, height) in [(1, 1), (480, 270)] {
            let pixels = (0..<width * height * 4).map { UInt8(truncatingIfNeeded: $0 &* 31 &+ 7) }
            let png = Array(PNGWriter.pngData(pixels, width: width, height: height))
            guard let chunks = parseChunks(png) else {
                XCTFail("PNG failed to parse at \(width)x\(height)")
                continue
            }
            XCTAssertEqual(chunks.map(\.type), ["IHDR", "IDAT", "IEND"])
            for chunk in chunks {
                XCTAssertEqual(
                    chunk.crc, referenceCRC32(Array(chunk.type.utf8) + chunk.data),
                    "\(chunk.type) CRC at \(width)x\(height)")
            }
            if width == 480 {
                // More than one stored block: payload exceeds one block plus zlib framing.
                let idatCount = chunks.first { $0.type == "IDAT" }?.data.count ?? 0
                XCTAssertGreaterThan(idatCount, 65535 + 11)
            }
            XCTAssertEqual(
                Array(png.suffix(12)),
                [0x00, 0x00, 0x00, 0x00, 0x49, 0x45, 0x4E, 0x44, 0xAE, 0x42, 0x60, 0x82])
        }
    }
}
