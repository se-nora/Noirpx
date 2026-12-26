/// The pixels one `FixturePixels.applyBlastFlash` call blended, and how strongly.
public struct BlastFlashCoverage: Sendable {
    /// One bit per pixel, row by row from the top: bit `pixel % 64` of word
    /// `pixel / 64`, with `pixel = row * columns + column`.
    public let bits: [UInt64]
    public let columns: Int
    public let rows: Int
    /// The flash's weight over what it covers.
    public let alpha: UInt8

    /// Whether the flash covers a pixel inside the `columns` x `rows` buffer.
    public func contains(column: Int, row: Int) -> Bool {
        let pixel = row * columns + column
        return bits[pixel / 64] & (1 << UInt64(pixel % 64)) != 0
    }
}
