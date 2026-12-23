/// Whole-file checksum of a Cave Run save: FNV-1a 64 over every byte before the
/// last eight, stored little-endian in those eight. Each step is a bijection of
/// the hash state, so changing any one byte changes the result. It detects
/// accidental damage, not forgery.
enum SaveChecksum {
    static let byteCount = 8

    /// The checksum of everything in `file` before its checksum bytes.
    static func compute(_ file: [UInt8]) -> UInt64 {
        precondition(file.count >= byteCount)
        return file.withUnsafeBufferPointer { buffer in
            var hash: UInt64 = 0xcbf29ce484222325
            for index in 0..<(buffer.count - byteCount) {
                hash ^= UInt64(buffer[index])
                hash &*= 0x100000001b3
            }
            return hash
        }
    }

    /// Writes the checksum into the last eight bytes of `file`.
    static func seal(_ file: inout [UInt8]) {
        let checksum = compute(file)
        let start = file.count - byteCount
        for index in 0..<byteCount {
            file[start + index] = UInt8(truncatingIfNeeded: checksum >> (8 * index))
        }
    }

    /// - Throws: `SaveError.payloadChecksumMismatch` when the last eight bytes
    ///   are not the checksum of the bytes before them.
    static func verify(_ file: [UInt8]) throws {
        let recomputed = compute(file)
        let start = file.count - byteCount
        var stored: UInt64 = 0
        for index in 0..<byteCount {
            stored |= UInt64(file[start + index]) << (8 * index)
        }
        guard stored == recomputed else {
            throw SaveError.payloadChecksumMismatch(stored: stored, recomputed: recomputed)
        }
    }
}
