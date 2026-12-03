import XCTest
@testable import GamePresentation

final class TitleSeedEntryTests: XCTestCase {

    // MARK: - Helpers

    private func baseState(
        seedEntryOpen: Bool = true,
        seedEntryValue: String = ""
    ) -> DisplayListState {
        DisplayListState(
            version: "v0.69.0",
            worldKind: .cave,
            seed: 42,
            worldWidth: 1024,
            worldHeight: 512,
            tick: 0,
            selectedMaterial: .sand,
            isCasting: false,
            discoveredMaterials: [.sand, .water, .fire],
            hudVisible: true,
            titleScreen: true,
            continueEnabled: false,
            versionString: "v0.69.0",
            seedEntryOpen: seedEntryOpen,
            seedEntryValue: seedEntryValue
        )
    }

    // MARK: - Acceptance: seedEntryScreen returns non-empty list with seed display

    func testSeedEntryScreenContainsTitleAndValue() {
        let width = 480
        let height = 270
        let list = HUDLayout.seedEntryScreen(width: width, height: height, state: baseState(seedEntryValue: "42"))

        XCTAssertFalse(list.items.isEmpty, "seedEntryScreen with seedEntryOpen == true returns non-empty list")

        // Title "Seed" text present
        let titleItems = list.items.compactMap { item -> String? in
            if case .text(let rect, let runs, _) = item,
               let first = runs.first,
               first.text == "Seed" {
                return first.text
            }
            return nil
        }
        XCTAssertEqual(titleItems.count, 1, "exactly one \"Seed\" title text item")

        // Value text item equals state.seedEntryValue
        let valueItems = list.items.compactMap { item -> String? in
            if case .text(let rect, let runs, _) = item,
               let first = runs.first,
               first.text == "42" {
                return first.text
            }
            return nil
        }
        XCTAssertEqual(valueItems.count, 1, "seed value text item \"42\" present")
    }

    func testSeedEntryScreenEmptyWhenSeedEntryOpenFalse() {
        let width = 480
        let height = 270
        let list = HUDLayout.seedEntryScreen(width: width, height: height, state: baseState(seedEntryOpen: false))
        XCTAssertTrue(list.items.isEmpty, "seedEntryScreen with seedEntryOpen == false returns empty list")
    }

    func testSeedEntryScreenEmptyWhenNonPositiveSize() {
        let list = HUDLayout.seedEntryScreen(width: 0, height: 270, state: baseState())
        XCTAssertTrue(list.items.isEmpty, "zero width returns empty list")
        let list2 = HUDLayout.seedEntryScreen(width: 480, height: 0, state: baseState())
        XCTAssertTrue(list2.items.isEmpty, "zero height returns empty list")
    }

    // MARK: - Acceptance: all ten digit hit regions present at correct positions

    func testAllTenDigitHitRegionsPresent() {
        let width = 480
        let height = 270
        let list = HUDLayout.seedEntryScreen(width: width, height: height, state: baseState())

        let digitHitRegions = list.items.compactMap { item -> (DisplayRect, DisplayActionTag)? in
            if case .hitRegion(let rect, let tag) = item {
                if case .titleSeedDigit(let i) = tag { return (rect, tag) }
            }
            return nil
        }

        let digits = digitHitRegions.map { item -> Int in
            if case .titleSeedDigit(let i) = item.1 { return i }
            return -1
        }
        XCTAssertEqual(digits.sorted(), [0, 1, 2, 3, 4, 5, 6, 7, 8, 9], "all ten digit hit regions present")

        // Each digit rect contains its own center via hitTest
        for (rect, tag) in digitHitRegions {
            let cx = rect.x + rect.width / 2
            let cy = rect.y + rect.height / 2
            let hitTag = list.hitTest(x: cx, y: cy)
            XCTAssertEqual(hitTag, tag, "hitTest at digit center returns \(tag)")
        }
    }

    func testDigitHitRegionsNonOverlappingAndGridOrder() {
        let width = 480
        let height = 270
        let list = HUDLayout.seedEntryScreen(width: width, height: height, state: baseState())

        var rects: [Int: DisplayRect] = [:]
        for item in list.items {
            if case .hitRegion(let rect, let tag) = item,
               case .titleSeedDigit(let i) = tag {
                rects[i] = rect
            }
        }

        // Bottom row: digit 0 centered under 8
        if let r0 = rects[0], let r8 = rects[8] {
            XCTAssertEqual(r0.x + r0.width / 2, r8.x + r8.width / 2, "digit 0 centered under digit 8")
        }

        // All rects pairwise non-overlapping
        let keys = rects.keys.sorted()
        for i in keys {
            for j in keys where j > i {
                let ri = rects[i]!
                let rj = rects[j]!
                let overlap = !(ri.x + ri.width <= rj.x || rj.x + rj.width <= ri.x ||
                    ri.y + ri.height <= rj.y || rj.y + rj.height <= ri.y)
                XCTAssertFalse(overlap, "digit \(i) and digit \(j) hit regions do not overlap")
            }
        }
    }

    // MARK: - Acceptance: Backspace/Clear/Random/Start hit regions

    func testBackspaceClearRandomStartHitRegionsPresent() {
        let width = 480
        let height = 270
        let list = HUDLayout.seedEntryScreen(width: width, height: height, state: baseState())

        let hitRegions = list.items.compactMap { item -> DisplayActionTag? in
            if case .hitRegion(_, let tag) = item { return tag }
            return nil
        }

        XCTAssertTrue(hitRegions.contains(.titleSeedBackspace), "Backspace hit region present")
        XCTAssertTrue(hitRegions.contains(.titleSeedClear), "Clear hit region present")
        XCTAssertTrue(hitRegions.contains(.titleSeedRandom), "Random hit region present")
    }

    // MARK: - Acceptance: Start disabled when seed value empty/invalid

    func testStartDisabledWhenSeedEntryEmpty() {
        let width = 480
        let height = 270
        let list = HUDLayout.seedEntryScreen(width: width, height: height, state: baseState(seedEntryValue: ""))

        let startHitRegions = list.items.compactMap { item -> (DisplayRect, DisplayActionTag)? in
            if case .hitRegion(let rect, let tag) = item, tag == .titleSeedStart { return (rect, tag) }
            return nil
        }
        XCTAssertTrue(startHitRegions.isEmpty, "no Start hit region when seedEntryValue is empty")
    }

    func testStartEnabledWhenSeedEntryValid() {
        let width = 480
        let height = 270
        let list = HUDLayout.seedEntryScreen(width: width, height: height, state: baseState(seedEntryValue: "42"))

        let startHitRegions = list.items.compactMap { item -> (DisplayRect, DisplayActionTag)? in
            if case .hitRegion(let rect, let tag) = item, tag == .titleSeedStart { return (rect, tag) }
            return nil
        }
        XCTAssertEqual(startHitRegions.count, 1, "exactly one Start hit region when seedEntryValue is valid")
    }

    func testStartDisabledWhenSeedEntryOverlong() {
        let width = 480
        let height = 270
        let overlong = String(repeating: "9", count: 21) // exceeds UInt64.max (20 digits)
        let list = HUDLayout.seedEntryScreen(width: width, height: height, state: baseState(seedEntryValue: overlong))

        let startHitRegions = list.items.compactMap { item -> (DisplayRect, DisplayActionTag)? in
            if case .hitRegion(let rect, let tag) = item, tag == .titleSeedStart { return (rect, tag) }
            return nil
        }
        XCTAssertTrue(startHitRegions.isEmpty, "no Start hit region when seedEntryValue does not parse as UInt64")
    }

    // MARK: - Acceptance: JSON round-trip of new action tags

    func testNewActionTagJSONRoundTrip() {
        let tags: [DisplayActionTag] = [
            .titleSeedDigit(0), .titleSeedDigit(5), .titleSeedDigit(9),
            .titleSeedBackspace, .titleSeedClear, .titleSeedRandom, .titleSeedStart
        ]
        for tag in tags {
            let json = tag.jsonString
            let back = DisplayActionTag.from(json: json)
            XCTAssertEqual(back, tag, "\(tag) round-trips through JSON: \(json)")
        }
    }

    func testTitleSeedDigitJSONStringFormat() {
        XCTAssertEqual(DisplayActionTag.titleSeedDigit(7).jsonString, "titleSeedDigit:7")
        XCTAssertEqual(DisplayActionTag.from(json: "titleSeedDigit:7"), .titleSeedDigit(7))
    }
}
