import XCTest
import SimulationCore

/// Tests for DailySeed: deterministic per-UTC-day seed computation.
final class DailySeedTests: XCTestCase {

    // MARK: - Same-day determinism

    func testDailySeedSameDay() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        // Start at midnight UTC to ensure all hours stay within the same day
        let base = calendar.date(from: DateComponents(year: 2026, month: 12, day: 3, hour: 0, minute: 0, second: 0))!

        // Multiple instants within the same UTC day must yield the same seed.
        let seeds = (0..<24).map { hour in
            let date = calendar.date(byAdding: .hour, value: hour, to: base)!
            return DailySeed.seed(for: date)
        }

        let first = try XCTUnwrap(seeds.first)
        for seed in seeds {
            XCTAssertEqual(seed, first, "Seed must be identical across the same UTC day")
        }
    }

    func testDailySeedSameDayAcrossMidnightBoundary() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!

        let justBeforeMidnight = calendar.date(from: DateComponents(year: 2026, month: 12, day: 3, hour: 23, minute: 59, second: 59))!
        let justAfterMidnight = calendar.date(from: DateComponents(year: 2026, month: 12, day: 4, hour: 0, minute: 0, second: 0))!

        let seedBefore = DailySeed.seed(for: justBeforeMidnight)
        let seedAfter = DailySeed.seed(for: justAfterMidnight)
        XCTAssertNotEqual(seedBefore, seedAfter, "Seed must change at UTC midnight")
    }

    // MARK: - Known values against SplitMix64

    func testDailySeedMatchesSplitMix64() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        let date = calendar.date(from: DateComponents(year: 2026, month: 12, day: 3, hour: 6))!

        let dateHash = UInt64(2026 * 10000 + 12 * 100 + 3) // 20261203
        var rng = SplitMix64(seed: dateHash)
        let expected = rng.next()
        XCTAssertEqual(DailySeed.seed(for: date), expected)
    }

    func testDailySeedKnownValue20270101() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        let date = calendar.date(from: DateComponents(year: 2027, month: 1, day: 1, hour: 0))!

        let dateHash = UInt64(2027 * 10000 + 1 * 100 + 1) // 20270101
        var rng = SplitMix64(seed: dateHash)
        let expected = rng.next()
        XCTAssertEqual(DailySeed.seed(for: date), expected)
    }

    // MARK: - Different days differ

    func testDailySeedDifferentDays() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!

        let d1 = calendar.date(from: DateComponents(year: 2026, month: 12, day: 3))!
        let d2 = calendar.date(from: DateComponents(year: 2026, month: 12, day: 4))!
        let d3 = calendar.date(from: DateComponents(year: 2027, month: 1, day: 1))!

        XCTAssertNotEqual(DailySeed.seed(for: d1), DailySeed.seed(for: d2))
        XCTAssertNotEqual(DailySeed.seed(for: d2), DailySeed.seed(for: d3))
        XCTAssertNotEqual(DailySeed.seed(for: d1), DailySeed.seed(for: d3))
    }

    // MARK: - Leap year handling

    func testDailySeedLeapDay() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        let leapDay = calendar.date(from: DateComponents(year: 2024, month: 2, day: 29, hour: 12))!

        let dateHash = UInt64(2024 * 10000 + 2 * 100 + 29) // 20240229
        var rng = SplitMix64(seed: dateHash)
        let expected = rng.next()
        XCTAssertEqual(DailySeed.seed(for: leapDay), expected)
    }
}
