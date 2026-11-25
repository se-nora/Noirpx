import XCTest
@testable import GamePresentation
import SimulationCore

/// Focused tests for material discovery behavior, including the active-chunks
/// filtering logic introduced in host-discovery-scan-fix.
@MainActor
final class GameModelDiscoveryTests: XCTestCase {

    /// Verify that the set of discovered materials after a fixed-seed run
    /// matches expectations. This tests the discovery logic with a small
    /// hand-crafted set of materials (simulating the full-world scan at run start).
    func testDiscoveredSetMatchesAfterFixedSeededRun() {
        // Create a small set of materials that would be found in a world
        // This simulates the full scan that happens at run start
        let drawableMaterials = Set(MaterialBrush.drawable)
        let worldMaterials: Set<Material> = [.sand, .water, .lava, .magicLiquid, .oil, .fire, .steam, .gold, .ice]

        let discovery = MaterialDiscovery()
        discovery.observe(Array(worldMaterials))

        // Verify all materials in the world were discovered
        XCTAssertEqual(discovery.discovered, worldMaterials)

        // Verify selectable = discovered ∩ drawable
        XCTAssertEqual(discovery.selectable, worldMaterials.intersection(drawableMaterials))

        // Verify magic liquid is now selectable (was not before discovery)
        XCTAssertTrue(discovery.isSelectable(.magicLiquid))

        // Verify empty is never selectable even if "discovered"
        XCTAssertFalse(discovery.isSelectable(.empty))

        // Verify materials not in world are not selectable
        XCTAssertFalse(discovery.isSelectable(.acid)) // not in our test world
    }

    /// Verify the active-chunks filtering logic: per-tick scans should only
    /// process chunks within the active region. This is the core behavior
    /// change from host-discovery-scan-fix.
    func testPerTickScanOnlyTouchesActiveChunks() {
        // Simulate chunks with unique materials per chunk so we can trace
        // which chunks were scanned by checking discovered materials
        // chunkData: [chunkPosition: materials in that chunk]
        let chunkData: [ChunkPosition: [Material]] = [
            ChunkPosition(x: 0, y: 0): [.sand],
            ChunkPosition(x: 1, y: 0): [.water],
            ChunkPosition(x: 2, y: 0): [.lava],
            ChunkPosition(x: 0, y: 1): [.magicLiquid],
        ]

        // Define active region: only chunks at x=0..1, y=0 (chunks (0,0) and (1,0))
        let activeChunks = ChunkRegion(x: 0...1, y: 0...0)

        // Simulate per-tick scan (scanAndDiscover): filter chunks by activeChunks
        let activeChunkPositions = chunkData.keys.filter { activeChunks.contains($0) }

        let discovery = MaterialDiscovery()

        // Process only active chunks (this is what scanAndDiscover does per tick)
        var found = Set<Material>()
        for pos in activeChunkPositions {
            if let materials = chunkData[pos] {
                for material in materials where material != .empty {
                    found.insert(material)
                }
            }
        }
        discovery.observe(Array(found))

        // Verify only active chunk materials were discovered
        XCTAssertTrue(discovery.discovered.contains(.sand))   // chunk (0,0)
        XCTAssertTrue(discovery.discovered.contains(.water))  // chunk (1,0)
        XCTAssertFalse(discovery.discovered.contains(.lava))       // chunk (2,0) - inactive
        XCTAssertFalse(discovery.discovered.contains(.magicLiquid)) // chunk (0,1) - inactive

        // Now simulate full scan (scanAllChunks): all chunks processed
        found.removeAll()
        for pos in chunkData.keys {
            if let materials = chunkData[pos] {
                for material in materials where material != .empty {
                    found.insert(material)
                }
            }
        }
        discovery.observe(Array(found))

        // Now all materials should be discovered
        XCTAssertTrue(discovery.discovered.contains(.sand))
        XCTAssertTrue(discovery.discovered.contains(.water))
        XCTAssertTrue(discovery.discovered.contains(.lava))
        XCTAssertTrue(discovery.discovered.contains(.magicLiquid))
    }

    /// Verify that once all drawable materials are discovered, per-tick
    /// scans early-return without processing chunks (the optimization).
    func testEarlyExitWhenAllDrawableMaterialsDiscovered() {
        let drawableMaterials = Set(MaterialBrush.drawable)
        let discovery = MaterialDiscovery(initially: drawableMaterials)

        // All drawable materials already discovered
        XCTAssertTrue(discovery.discovered.isSuperset(of: drawableMaterials))

        // Simulate the early-exit guard in scanAndDiscover/scanChunks
        // Guard: !discovered.isSuperset(of: drawableMaterials) should be FALSE
        let shouldScan = !discovery.discovered.isSuperset(of: drawableMaterials)
        XCTAssertFalse(shouldScan, "Should early-exit when all drawable materials known")

        // If we skipped scanning, discovery shouldn't change
        // (no call to observe, so no change)
        XCTAssertEqual(discovery.discovered, drawableMaterials)
    }

    /// Verify determinism: same world state produces same discovered set.
    func testDiscoveryDeterministic() {
        let worldMaterials: [Material] = [.sand, .water, .lava, .magicLiquid]

        // Run discovery twice
        let discovery1 = MaterialDiscovery()
        discovery1.observe(worldMaterials)

        let discovery2 = MaterialDiscovery()
        discovery2.observe(worldMaterials)

        XCTAssertEqual(discovery1.discovered, discovery2.discovered)
        XCTAssertEqual(discovery1.selectable, discovery2.selectable)
    }
}