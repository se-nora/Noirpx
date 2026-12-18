import XCTest
@testable import SimulationCore

final class MaterialTests: XCTestCase {
    /// Asserts that each material's rawValue equals its index in Material.allCases.
    func testRawValueMatchesAllCasesIndex() {
        for (idx, material) in Material.allCases.enumerated() {
            XCTAssertEqual(Int(material.rawValue), idx,
                "Material \(material) rawValue \(material.rawValue) != allCases index \(idx)")
        }
    }

    /// `isLiquid` is the catalog's liquid phase, and that set is exactly the
    /// seven liquids: steam and fire (gases) and pitch are not liquids.
    func testIsLiquidIsLiquidPhaseAndExactlySevenMaterials() {
        var liquids: Set<Material> = []
        for material in Material.allCases {
            XCTAssertEqual(material.isLiquid, material.properties.phase == .liquid,
                "Material \(material) isLiquid disagrees with its catalog phase")
            if material.isLiquid { liquids.insert(material) }
        }
        XCTAssertEqual(liquids, [.water, .oil, .lava, .acid, .blood, .slime, .magicLiquid])
    }
}