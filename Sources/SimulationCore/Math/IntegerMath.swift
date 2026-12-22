/// Exact integer arithmetic, the same on every machine.
public enum IntegerMath {
    /// Exact floor of the square root: the largest `r` with `r * r <= value`,
    /// computed digit by digit.
    public static func isqrt(_ value: UInt64) -> UInt64 {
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

    /// `dividend / divisor` rounded to nearest, halves away from zero, so negating
    /// the dividend negates the result. `divisor` must be positive.
    static func roundedDivide(_ dividend: Int64, by divisor: Int64) -> Int64 {
        let half = divisor / 2
        return dividend >= 0 ? (dividend + half) / divisor : -((half - dividend) / divisor)
    }
}
