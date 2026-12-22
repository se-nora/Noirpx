/// Exact floor of the square root: the largest `r` with `r * r <= value`.
/// Computed digit by digit in integers, so the result is the same on every
/// machine.
public func isqrt(_ value: UInt64) -> UInt64 {
    guard value > 0 else { return 0 }
    var remainder = value
    var root: UInt64 = 0
    // The largest power of four not above `value`.
    var bit: UInt64 = 1 << UInt64((63 - value.leadingZeroBitCount) & ~1)
    while bit != 0 {
        if remainder >= root + bit {
            remainder -= root + bit
            root = (root >> 1) + bit
        } else {
            root >>= 1
        }
        bit >>= 2
    }
    return root
}
