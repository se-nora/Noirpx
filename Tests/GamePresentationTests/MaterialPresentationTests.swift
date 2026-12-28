import XCTest
@testable import GamePresentation
@testable import SimulationCore

/// Shape of the MaterialPresentation table: one complete row per material.
final class MaterialPresentationTests: XCTestCase {

    func testEveryMaterialHasARow() {
        XCTAssertEqual(MaterialPresentation.all.count, Material.allCases.count)
        for material in Material.allCases {
            let row = MaterialPresentation.of(material)
            XCTAssertFalse(row.wandName.isEmpty, "wand name of \(material)")
            XCTAssertFalse(row.accessibilityName.isEmpty, "accessibility name of \(material)")
            if material != .empty {
                XCTAssertEqual(row.palette?.count, 4, "palette of \(material)")
            }
        }
    }

    func testEmptyHasNoPaletteAndDrawsNothing() {
        XCTAssertNil(MaterialPresentation.of(.empty).palette)
        for isBurning in [false, true] {
            for tick: UInt64 in [0, 4] {
                let color = FixturePixels.cellColor(
                    material: .empty,
                    isBurning: isBurning,
                    worldX: 3,
                    worldY: -5,
                    tick: tick
                )
                XCTAssertEqual(color, 0, "empty cell, burning \(isBurning), tick \(tick)")
            }
        }
    }

    func testOnlyPitchAndOilHaveABurningLook() {
        let burningPaletteMaterials: Set<Material> = [.pitch, .oil]
        let burningEmissiveMaterials: Set<Material> = [.pitch, .oil, .coal, .wood]
        for material in Material.allCases {
            let row = MaterialPresentation.of(material)
            let expectsBurningPalette = burningPaletteMaterials.contains(material)
            let expectsBurningEmissive = burningEmissiveMaterials.contains(material)
            XCTAssertEqual(row.burningPalette != nil, expectsBurningPalette, "burning palette of \(material)")
            XCTAssertEqual(
                row.burningEmissiveLight != nil,
                expectsBurningEmissive,
                "burning emissive light of \(material)"
            )
        }
    }
}
