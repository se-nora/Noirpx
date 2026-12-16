@testable import GamePresentation
import XCTest
@testable import HUDRender
import SimulationCore

final class UICatalogTests: XCTestCase {
    func testEveryStandardHUDComponentDrawsInSomeEntry() throws {
        let canvas = try UICatalog.canvas().canvas
        let components = GameUI.standard(canvas: canvas).children
        var undrawn = Set(components.map(\.id))
        for entry in try UICatalog.entries() {
            guard case .hud(let state) = entry.content else { continue }
            for component in components where undrawn.contains(component.id) {
                var alone = GameUI(outputHeight: canvas.height, designHeight: canvas.height)
                alone.addChild(component)
                let draws = alone.displayList(state: state).items.contains { item in
                    switch item {
                    case .clip, .hitRegion: return false
                    case .fillRect, .strokeRect, .roundRect, .text, .swatch: return true
                    }
                }
                if draws { undrawn.remove(component.id) }
            }
        }
        XCTAssertEqual(undrawn, [], "add a UICatalog entry that shows these components")
    }

    func testRenderingTwiceGivesIdenticalBytes() throws {
        let first = try UICatalog.entries()
        let second = try UICatalog.entries()
        XCTAssertEqual(first.map(\.name), second.map(\.name))
        XCTAssertEqual(Set(first.map(\.name)).count, first.count, "duplicate entry names")
        for (a, b) in zip(first, second) {
            XCTAssertEqual(try UICatalog.png(for: a), try UICatalog.png(for: b), a.name)
        }
    }

    func testStreamedEntriesShowDepthAndMap() throws {
        let canvas = try UICatalog.canvas().canvas
        let entries = try UICatalog.entries()
        func items(_ name: String) throws -> [DisplayItem] {
            let entry = try XCTUnwrap(entries.first { $0.name == name }, name)
            guard case .hud(let state) = entry.content else {
                XCTFail("\(name) is not a HUD entry")
                return []
            }
            var ui = GameUI.standard(canvas: canvas)
            return ui.displayList(state: state).items
        }
        func texts(_ items: [DisplayItem]) -> [String] {
            items.compactMap { item in
                guard case .text(_, let runs, _) = item else { return nil }
                return runs.map(\.text).joined()
            }
        }
        func drawsExplored(_ items: [DisplayItem]) -> Bool {
            items.contains { item in
                guard case .fillRect(_, let color) = item else { return false }
                return color == StreamedWorldMapOverlay.exploredColor
            }
        }
        func togglesMap(_ items: [DisplayItem]) -> Bool {
            items.contains { item in
                guard case .hitRegion(_, let tag) = item else { return false }
                return tag == .toggleWorldMap
            }
        }

        let hud = try items("streamed-hud")
        XCTAssertTrue(texts(hud).contains("Depth 2399"), "\(texts(hud))")
        XCTAssertTrue(texts(hud).contains { StreamedWorldGenerator.bandNames.contains($0) }, "\(texts(hud))")
        XCTAssertTrue(texts(try items("streamed-sanctuary-hud")).contains("Sanctuary"))
        XCTAssertFalse(texts(hud).contains { $0.hasPrefix("Exit") })
        XCTAssertFalse(drawsExplored(hud))

        let map = try items("streamed-map")
        XCTAssertTrue(togglesMap(map))
        XCTAssertTrue(drawsExplored(map))
    }
}
