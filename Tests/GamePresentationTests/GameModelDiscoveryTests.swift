import XCTest
@testable import GamePresentation
@testable import SimulationCore

/// Focused tests for material discovery behavior and the host's scan.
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

    /// A streamed run counts the chunks of the view around its focus, a cave
    /// run every live chunk.
    func testStreamedScanCountsOnlyTheViewAndCaveScanEveryChunk() {
        let snapshot = Self.snapshot([
            ChunkPosition(x: 0, y: 0): .sand,
            ChunkPosition(x: 1, y: 0): .water,
            ChunkPosition(x: 20, y: 0): .lava,
            ChunkPosition(x: 0, y: 20): .magicLiquid,
        ])

        let streamed = MaterialDiscoveryScan.newMaterials(
            in: snapshot, streamedFocus: CellPosition(x: 0, y: 0), discovered: []
        )
        XCTAssertEqual(streamed, [.sand, .water])

        let cave = MaterialDiscoveryScan.newMaterials(in: snapshot, streamedFocus: nil, discovered: Set(streamed))
        XCTAssertEqual(cave, [.lava, .magicLiquid])
    }

    /// Once all drawable materials are discovered, a scan has nothing to find.
    func testScanFindsNothingWhenAllDrawableMaterialsAreDiscovered() {
        let snapshot = Self.snapshot([ChunkPosition(x: 0, y: 0): .sand])

        XCTAssertEqual(MaterialDiscoveryScan.newMaterials(in: snapshot, streamedFocus: nil,
                                                          discovered: Set(MaterialBrush.drawable)), [])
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

    /// A snapshot holding one cell of each chunk's material, the rest empty.
    private static func snapshot(_ materials: [ChunkPosition: Material]) -> SimulationSnapshot {
        let chunks = materials.map { position, material in
            var cells = [Material](repeating: .empty, count: SimulationGrid.chunkSize * SimulationGrid.chunkSize)
            cells[0] = material
            return ChunkSnapshot(position: position, cells: cells)
        }
        return SimulationSnapshot(tick: 0, seed: 0, randomState: 0, chunks: chunks,
                                  blastFlash: BlastFlash(cells: [], tick: 0),
                                  projectiles: [], debris: [], rigidBodies: [])
    }
}
