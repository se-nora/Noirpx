import XCTest
@testable import GamePresentation
import SimulationCore

/// Pins that the seed entry screen fits every HUD canvas the app produces:
/// each drawn rect and hit region lies inside the canvas, and the controls do
/// not overlap one another.
final class SeedEntryFitTests: XCTestCase {

    /// HUD canvas sizes (`HUDCanvas`) of the destinations the app runs in.
    private static let canvases: [(name: String, destinationWidth: Int, destinationHeight: Int)] = [
        ("iPhone 16 portrait", 1179, 2556),
        ("iPhone 16 Pro Max portrait", 1320, 2868),
        ("iPhone SE portrait", 750, 1334),
        ("iPad portrait", 2048, 2732),
        ("iPhone 16 landscape", 2556, 1179),
        ("iPad landscape", 2732, 2048),
        ("macOS 1280x800 window", 2560, 1600),
        ("design 16:9", 800, 450),
        ("design 4:3", 600, 450),
    ]

    private func state(modifiers: RunModifiers = [.hardcore, .noSanctuary, .pacifist]) -> DisplayListState {
        DisplayListState(
            version: "v0", worldKind: .cave, seed: 42, worldWidth: 1024, worldHeight: 512,
            tick: 0, selectedMaterial: .sand, isCasting: false, discoveredMaterials: [.sand],
            hudVisible: true, titleScreen: true, continueEnabled: false, versionString: "v0",
            seedEntryOpen: true, seedEntryValue: "18446744073709551615",
            pendingRunModifiers: modifiers
        )
    }

    private func rect(of item: DisplayItem) -> DisplayRect? {
        switch item {
        case .fillRect(let rect, _), .strokeRect(let rect, _, _), .roundRect(let rect, _, _),
             .text(let rect, _, _), .hitRegion(let rect, _):
            return rect
        default:
            return nil
        }
    }

    func testEverySeedScreenRectLiesInsideTheCanvas() {
        for canvasSpec in Self.canvases {
            guard let canvas = HUDCanvas(destinationWidth: canvasSpec.destinationWidth,
                                         destinationHeight: canvasSpec.destinationHeight) else {
                return XCTFail("\(canvasSpec.name): no canvas")
            }
            let list = HUDLayout.seedEntryScreen(width: canvas.width, height: canvas.height, state: state())
            XCTAssertFalse(list.items.isEmpty, canvasSpec.name)
            for item in list.items {
                guard let rect = rect(of: item) else { continue }
                XCTAssertTrue(rect.x >= 0 && rect.y >= 0
                              && rect.x + rect.width <= canvas.width
                              && rect.y + rect.height <= canvas.height,
                              "\(canvasSpec.name) \(canvas.width)x\(canvas.height): \(item) leaves the canvas")
            }
        }
    }

    func testSeedScreenHitRegionsDoNotOverlap() {
        for canvasSpec in Self.canvases {
            guard let canvas = HUDCanvas(destinationWidth: canvasSpec.destinationWidth,
                                         destinationHeight: canvasSpec.destinationHeight) else {
                return XCTFail("\(canvasSpec.name): no canvas")
            }
            let list = HUDLayout.seedEntryScreen(width: canvas.width, height: canvas.height, state: state())
            let regions: [(DisplayRect, DisplayActionTag)] = list.items.compactMap {
                if case .hitRegion(let rect, let tag) = $0 { return (rect, tag) }
                return nil
            }
            // 3 modifiers + 10 digits + Backspace, Clear, Random, Start.
            XCTAssertEqual(regions.count, 17, canvasSpec.name)
            for (index, first) in regions.enumerated() {
                for second in regions[(index + 1)...] {
                    let overlaps = first.0.x < second.0.x + second.0.width && second.0.x < first.0.x + first.0.width
                        && first.0.y < second.0.y + second.0.height && second.0.y < first.0.y + first.0.height
                    XCTAssertFalse(overlaps, "\(canvasSpec.name): \(first.1) overlaps \(second.1)")
                }
            }
        }
    }
}

extension SeedEntryFitTests {
    private func hitRect(_ tag: DisplayActionTag, in list: DisplayList) -> DisplayRect? {
        for item in list.items {
            if case .hitRegion(let rect, let itemTag) = item, itemTag == tag { return rect }
        }
        return nil
    }

    /// Portrait iPhone (235x511): four key columns do not fit, so Random and
    /// Start sit side by side in a row below the keypad.
    func testNarrowPortraitPutsRandomAndStartBelowTheKeypad() throws {
        let list = HUDLayout.seedEntryScreen(width: 235, height: 511, state: state())
        let clear = try XCTUnwrap(hitRect(.titleSeedClear, in: list))
        let random = try XCTUnwrap(hitRect(.titleSeedRandom, in: list))
        let start = try XCTUnwrap(hitRect(.titleSeedStart, in: list))
        XCTAssertGreaterThan(random.y, clear.y + clear.height - 1)
        XCTAssertEqual(random.y, start.y)
        XCTAssertLessThan(random.x + random.width, start.x)
        XCTAssertGreaterThanOrEqual(random.height, 44)
        XCTAssertGreaterThanOrEqual(random.width, BitmapFont.textWidth("Random"))
    }

    /// A landscape canvas the layout already fitted keeps the quarter-height
    /// anchor and the keypad position; Random/Start stay in a column flush
    /// right of the keypad, their top aligned with the keypad's top row.
    func testLandscapeThatAlreadyFitsKeepsKeypadWithButtonColumnAlignedToItsTop() throws {
        let list = HUDLayout.seedEntryScreen(width: 1278, height: 589, state: state())
        XCTAssertEqual(hitRect(.titleSeedDigit(1), in: list), DisplayRect(x: 451, y: 380, width: 120, height: 44))
        XCTAssertEqual(hitRect(.titleSeedRandom, in: list), DisplayRect(x: 827, y: 380, width: 120, height: 44))
        XCTAssertEqual(hitRect(.titleSeedStart, in: list), DisplayRect(x: 827, y: 432, width: 120, height: 44))
        XCTAssertEqual(hitRect(.titleSeedClear, in: list), DisplayRect(x: 707, y: 536, width: 120, height: 44))
    }
}
