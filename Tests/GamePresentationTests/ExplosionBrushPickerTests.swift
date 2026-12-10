import XCTest
import SimulationCore
@testable import GamePresentation

/// The explosion brush's entry in the material picker and its action tag.
final class ExplosionBrushPickerTests: XCTestCase {
    private func state(explosion: Bool, material: SimulationCore.Material, radius: Int) -> DisplayListState {
        DisplayListState(version: "0.0.0", worldKind: .cave, seed: 1, worldWidth: 1024, worldHeight: 512,
                         position: CellPosition(x: 0, y: 0), tick: 0, selectedMaterial: material,
                         brushRadius: radius, explosionBrushSelected: explosion,
                         discoveredMaterials: [.sand, .water], materialPickerOpen: true,
                         viewportWidth: 800, viewportHeight: 450)
    }

    private func picker(_ state: DisplayListState) -> [DisplayItem] {
        var component = MaterialPickerComponent()
        var list = DisplayList(width: state.viewportWidth, height: state.viewportHeight)
        component.renderScaled(into: &list, state: state,
                               provider: ScaledFrameProvider(scale: 1, outerPadding: 8, fontSize: 12, lineHeight: 14))
        return list.items
    }

    private func texts(_ items: [DisplayItem]) -> [String] {
        items.compactMap { item -> String? in
            if case .text(_, let runs, _) = item { return runs.map(\.text).joined() }
            return nil
        }
    }

    /// Action tags of the entry cells the selection outline is drawn around.
    private func outlinedEntries(_ items: [DisplayItem]) -> [DisplayActionTag] {
        let outlines = items.compactMap { item -> DisplayRect? in
            if case .strokeRect(let rect, HUDPanelStyle.selected, _) = item { return rect }
            return nil
        }
        return items.compactMap { item -> DisplayActionTag? in
            if case .hitRegion(let rect, let tag) = item, outlines.contains(rect) { return tag }
            return nil
        }
    }

    func testSelectExplosionRoundTripsThroughItsString() {
        XCTAssertEqual(DisplayActionTag.selectExplosion.jsonString, "selectExplosion")
        XCTAssertEqual(DisplayActionTag.from(json: "selectExplosion"), .selectExplosion)
    }

    func testThePickerListsExplosionAfterErase() {
        let items = picker(state(explosion: false, material: .sand, radius: 3))
        XCTAssertEqual(items.compactMap(\.actionTag),
                       [.hudPanel, .selectErase, .selectExplosion, .selectMaterial(.sand), .selectMaterial(.water)])
        XCTAssertTrue(texts(items).contains("  Explosion"), "\(texts(items))")
    }

    func testTheExplosionBrushTakesTheHeaderAndTheSelection() {
        let selected = state(explosion: true, material: .sand, radius: 32)
        let items = picker(selected)
        XCTAssertTrue(texts(items).contains("MATERIALS  Explosion r32  -/= size"), "\(texts(items))")
        XCTAssertEqual(outlinedEntries(items), [.selectExplosion])
        XCTAssertEqual(HUDAccessibility.value(for: .selectExplosion, state: selected), "Selected")
        XCTAssertNil(HUDAccessibility.value(for: .selectMaterial(.sand), state: selected))
    }

    func testTheHeaderNamesTheMaterialOrErase() {
        let cases: [(SimulationCore.Material, DisplayActionTag)] = [
            (.water, .selectMaterial(.water)),
            (.empty, .selectErase),
        ]
        for (material, tag) in cases {
            let unselected = state(explosion: false, material: material, radius: 5)
            let items = picker(unselected)
            let name = material == .empty ? MaterialBrush.eraseTitle : MaterialBrush.title(for: material)
            XCTAssertTrue(texts(items).contains("MATERIALS  \(name) r5  -/= size"), "\(texts(items))")
            XCTAssertEqual(outlinedEntries(items), [tag])
            XCTAssertNil(HUDAccessibility.value(for: .selectExplosion, state: unselected))
        }
    }
}
