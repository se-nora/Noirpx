import XCTest
@testable import GamePresentation
import SimulationCore

final class TitleSeedEntryTests: XCTestCase {

    // MARK: - Helpers

    private func baseState(
        seedEntryOpen: Bool = true,
        seedEntryValue: String = "",
        pendingRunModifiers: RunModifiers = .none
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
            seedEntryValue: seedEntryValue,
            pendingRunModifiers: pendingRunModifiers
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

    // MARK: - Acceptance: modifier checkboxes render on seed-entry screen

    func testModifierCheckboxesRendered() {
        let width = 480
        let height = 270
        let list = HUDLayout.seedEntryScreen(width: width, height: height, state: baseState())

        // Checkbox labels present
        let labels = list.items.compactMap { item -> String? in
            if case .text(let rect, let runs, _) = item,
               let first = runs.first {
                return first.text
            }
            return nil
        }
        XCTAssertTrue(labels.contains("Hardcore"), "Hardcore checkbox label rendered")
        XCTAssertTrue(labels.contains("No Sanctuary"), "No Sanctuary checkbox label rendered")
        XCTAssertTrue(labels.contains("Pacifist"), "Pacifist checkbox label rendered")

        // One hit region per modifier toggle tag
        let toggleTags = list.items.compactMap { item -> DisplayActionTag? in
            if case .hitRegion(_, let tag) = item {
                if case .titleModifierToggle = tag { return tag }
            }
            return nil
        }
        XCTAssertEqual(toggleTags.count, 3, "exactly 3 modifier toggle hit regions")
        XCTAssertTrue(toggleTags.contains(.titleModifierToggle(.hardcore)))
        XCTAssertTrue(toggleTags.contains(.titleModifierToggle(.noSanctuary)))
        XCTAssertTrue(toggleTags.contains(.titleModifierToggle(.pacifist)))

        // Each toggle hit region is hit-testable at its own center
        for tag in toggleTags {
            guard let (x, y) = centerOfHitRegion(list, tag: tag) else {
                XCTFail("no hit region found for \(tag.jsonString)")
                continue
            }
            XCTAssertEqual(list.hitTest(x: x, y: y), tag, "hitTest at center of \(tag.jsonString)")
        }
    }

    func testModifierCheckboxCheckedStateReflectsPendingModifiers() {
        let width = 480
        let height = 270

        let boxCheckedColor = DisplayColor.rgba(0, 180, 120, 255)
        let boxUncheckedColor = DisplayColor.rgba(60, 60, 60, 255)

        func boxColorForModifier(_ modifier: RunModifiers, in list: DisplayList) -> DisplayColor? {
            // Find the checkbox roundRect for this modifier by looking at hit regions
            // tagged .titleModifierToggle(modifier), then find its roundRect neighbor
            guard let tagRect = list.items.first(where: { item in
                if case .hitRegion(let rect, let t) = item,
                   case .titleModifierToggle(let m) = t, m == modifier {
                    return true
                }
                return false
            }) else { return nil }
            if case .hitRegion(let tagRect, _) = tagRect {
                // Find a roundRect that overlaps this hit region's box area
                for item in list.items {
                    if case .roundRect(let rect, let color, _) = item,
                       rect.x == tagRect.x && rect.y == tagRect.y && rect.width == tagRect.height {
                        return color
                    }
                }
            }
            return nil
        }

        // No modifiers set -> all unchecked (box color dark)
        let uncheckedList = HUDLayout.seedEntryScreen(width: width, height: height, state: baseState(pendingRunModifiers: .none))
        for modifier in [RunModifiers.hardcore, .noSanctuary, .pacifist] {
            XCTAssertEqual(boxColorForModifier(modifier, in: uncheckedList), boxUncheckedColor,
                           "\(modifier) unchecked by default")
        }

        // Hardcore set -> only hardcore checked
        let hardcoreList = HUDLayout.seedEntryScreen(width: width, height: height, state: baseState(pendingRunModifiers: .hardcore))
        XCTAssertEqual(boxColorForModifier(.hardcore, in: hardcoreList), boxCheckedColor,
                       "hardcore checked when pending")
        XCTAssertEqual(boxColorForModifier(.noSanctuary, in: hardcoreList), boxUncheckedColor,
                       "noSanctuary unchecked when hardcore pending")
        XCTAssertEqual(boxColorForModifier(.pacifist, in: hardcoreList), boxUncheckedColor,
                       "pacifist unchecked when hardcore pending")

        // All modifiers set -> all checked
        let allList = HUDLayout.seedEntryScreen(width: width, height: height, state: baseState(pendingRunModifiers: [.hardcore, .noSanctuary, .pacifist]))
        for modifier in [RunModifiers.hardcore, .noSanctuary, .pacifist] {
            XCTAssertEqual(boxColorForModifier(modifier, in: allList), boxCheckedColor,
                           "\(modifier) checked when all pending")
        }
    }

    // MARK: - Acceptance: JSON round-trip of modifier toggle action tags

    func testTitleModifierToggleJSONRoundTrip() {
        let tags: [DisplayActionTag] = [
            .titleModifierToggle(.hardcore),
            .titleModifierToggle(.noSanctuary),
            .titleModifierToggle(.pacifist),
            .titleModifierToggle([.hardcore, .pacifist]),
        ]
        for tag in tags {
            let json = tag.jsonString
            let back = DisplayActionTag.from(json: json)
            XCTAssertEqual(back, tag, "\(tag) round-trips through JSON: \(json)")
        }
    }

    // MARK: - Helpers

    private func centerOfHitRegion(_ list: DisplayList, tag: DisplayActionTag) -> (Int, Int)? {
        for item in list.items.reversed() {
            if case .hitRegion(let rect, let t) = item, t == tag {
                return (rect.x + rect.width / 2, rect.y + rect.height / 2)
            }
        }
        return nil
    }
}
