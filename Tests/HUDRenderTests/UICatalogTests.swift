import GamePresentation
import XCTest
@testable import HUDRender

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
}
