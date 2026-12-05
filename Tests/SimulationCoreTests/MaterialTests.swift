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
}