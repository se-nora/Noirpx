import Foundation

/// Deterministic daily seed derived from UTC date.
/// Same UTC date always yields the same seed; changes at UTC midnight.
public struct DailySeed: Sendable {
    private init() {}

    /// Returns a deterministic UInt64 seed for the given UTC date.
    /// Uses `SplitMix64(dateHash).next()` where `dateHash = year*10000 + month*100 + day`
    /// derived from UTC calendar components.
    public static func seed(for utcDate: Date) -> UInt64 {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        let components = calendar.dateComponents([.year, .month, .day], from: utcDate)
        guard let year = components.year,
              let month = components.month,
              let day = components.day else {
            // Fallback: use a fixed date hash if components cannot be extracted
            var rng = SplitMix64(seed: 0)
            return rng.next()
        }
        let dateHash = UInt64(year * 10000 + month * 100 + day)
        var rng = SplitMix64(seed: dateHash)
        return rng.next()
    }
}
