import GamePresentation
import XCTest
@testable import HUDRender

/// Pins the display lists of the Cave run screens, set up as `UICatalog` sets
/// up a run except for the save slot statuses (slots only draw on the pause and
/// slot picker screens, which these scenes do not open), so a HUD change that
/// moves anything in a Cave run fails here.
final class CaveRunDisplayListPinTests: XCTestCase {
    /// Keyed "scene@WxH": the item count, and FNV-1a 64 over the items'
    /// descriptions joined by newlines.
    static let pins: [String: (count: Int, hash: UInt64)] = [
        "playing-hud@895x511": (count: 35, hash: 0x806bc8c88877f069),
        "exit-readout@895x511": (count: 36, hash: 0x8ec1cdb49c74b850),
        "world-map@895x511": (count: 2100, hash: 0x7501b7b7b7c862cf),
        "playing-hud@235x511": (count: 35, hash: 0xcdf6bdce6a5da4ca),
        "exit-readout@235x511": (count: 36, hash: 0x1f428cfc01d63eb0),
        "world-map@235x511": (count: 2099, hash: 0x401893144f056676),
    ]

    func testCaveRunDisplayListsMatchPreChangePins() throws {
        let landscape = try UICatalog.canvas()
        let portrait = try XCTUnwrap(HUDCanvas(destinationWidth: 235, destinationHeight: 511,
                                               designHeight: 511))
        let canvases = [landscape, (canvas: portrait, minimumTouchTarget: 44)]
        let scenes: [(name: String, configure: (inout HUDRender.RunScene) -> Void)] = [
            ("playing-hud", { _ in }),
            ("exit-readout", { $0.showExitReadout = true }),
            ("world-map", { $0.includeMap = true }),
        ]

        var keys = Set<String>()
        var mismatched: [String] = []
        var lines: [String] = []
        for (canvas, minimumTouchTarget) in canvases {
            for (name, configure) in scenes {
                var scene = HUDRender.RunScene()
                scene.version = UICatalog.versionString
                scene.versionString = UICatalog.versionString
                scene.showRunDetails = true
                scene.minimumTouchTarget = minimumTouchTarget
                configure(&scene)
                var ui = GameUI.standard(canvas: canvas)
                let items = ui.displayList(state: try HUDRender.buildState(scene, canvas: canvas)).items

                let key = "\(name)@\(canvas.width)x\(canvas.height)"
                let hash = Self.fnv1a(items.map { String(describing: $0) }.joined(separator: "\n"))
                keys.insert(key)
                if Self.pins[key]?.count != items.count || Self.pins[key]?.hash != hash {
                    mismatched.append(key)
                }
                lines.append("        \"\(key)\": (count: \(items.count), hash: 0x\(String(hash, radix: 16))),")
            }
        }

        XCTAssertTrue(mismatched.isEmpty && keys == Set(Self.pins.keys),
                      "Cave run display lists differ from the pins: \(mismatched). Computed:\n"
                          + lines.joined(separator: "\n"))
    }

    private static func fnv1a(_ text: String) -> UInt64 {
        text.utf8.reduce(0xcbf2_9ce4_8422_2325) { ($0 ^ UInt64($1)) &* 0x0000_0100_0000_01b3 }
    }
}
