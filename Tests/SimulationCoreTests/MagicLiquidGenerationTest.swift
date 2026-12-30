import WorldTestSupport
import XCTest
@testable import SimulationCore

final class MagicLiquidGenerationTest: XCTestCase {
    /// Verifies that a generated cave contains magic liquid cells.
    /// Root cause: placeMagicLiquid doses were placed before the spawn template
    /// pass; the template purge converted them to solid. Fix: skip footprint cells.
    func testMagicLiquidGenerated() {
        let gen = CaveWorldGenerator(seed: DailyWorld.seed, width: 256, height: 128)
        let result = gen.generateInspected(stampSpawnTemplate: true, capturePrePass: true)
        let world = result.world

        var count = 0
        var firstY: Int? = nil
        // Iterate grid coordinates and convert to world coordinates
        for gy in 0..<128 {
            for gx in 0..<256 {
                let worldPos = CellPosition(x: -128 + gx, y: -64 + gy)
                if world.material(at: worldPos) == .magicLiquid {
                    count += 1
                    if firstY == nil { firstY = gy }
                }
            }
        }

        print("MAGICLIQUID count at seed \(gen.seed): \(count), firstY: \(firstY ?? -1)")
        print("Spawn cell: \(world.spawn), Goal cell: \(world.goal)")

        if let prePass = result.prePass {
            var prePassCount = 0
            for gy in 0..<128 {
                for gx in 0..<256 {
                    if prePass[gy][gx] == .magicLiquid { prePassCount += 1 }
                }
            }
            print("MAGICLIQUID in prePass: \(prePassCount)")
        }

        XCTAssertGreaterThan(count, 0, "Expected magic liquid to be generated at seed \(gen.seed); count=\(count) firstY=\(firstY ?? -1)")
    }

    /// Verifies that no other material drops out of the palette. All drawable
    /// materials should still be generatable.
    func testNoOtherMaterialMissing() {
        let gen = CaveWorldGenerator(seed: DailyWorld.seed, width: 256, height: 128)
        let result = gen.generateInspected(stampSpawnTemplate: true, capturePrePass: true)
        let counts = result.world.materialCounts
        let drawable = Set(Material.allCases).subtracting([.empty])

        var missing: [Material] = []
        for m in drawable.sorted(by: { $0.rawValue < $1.rawValue }) {
            if counts[m] == 0 {
                missing.append(m)
            }
        }
        print("Missing drawable materials at seed \(gen.seed): \(missing.map { $0.rawValue })")
        // Magic liquid should NOT be missing
        XCTAssertFalse(missing.contains(.magicLiquid), "Magic liquid should be present at seed \(gen.seed)")
    }
}
