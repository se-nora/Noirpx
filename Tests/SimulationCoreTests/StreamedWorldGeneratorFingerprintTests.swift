import XCTest
@testable import SimulationCore

/// Pins the generator's output next to `StreamedWorldGenerator.terrainVersion`:
/// a change to `simulationChunkContent(at:)` fails here until the version is
/// bumped and the fingerprints are pinned again in the same change.
final class StreamedWorldGeneratorFingerprintTests: XCTestCase {
    /// In the third world the spawn pad adds cells to the terrain.
    private let seeds: [UInt64] = [0x5717_EA3D_0000_0003, 0x0D1C_E5EE_D000_0042, 18_062_509_644_248_692_625]
    /// Pinned per seed, for terrain version 8.
    private let expectedFingerprints: [UInt64] = [0x550B_A9D8_EDF7_1BDA, 0x1EA3_52CB_BC50_0398, 0xCCEE_4543_D399_CC6F]

    /// World corners, spawn chunk, the spawn pad's chunk, a band-boundary row,
    /// the chunk holding boundary 2 itself at x 4,000 (the middle of its blend
    /// zone), a mid-depth corridor chunk and a gallery row.
    private func sampledChunks(_ generator: StreamedWorldGenerator) -> [ChunkPosition] {
        [
            ChunkPosition(x: 0, y: -1),
            ChunkPosition(x: 255, y: -1),
            ChunkPosition(x: 0, y: -512),
            ChunkPosition(x: 255, y: -512),
            ChunkPosition(cell: CellPosition(x: generator.corridorCenterX(atY: -41), y: -41)),
            ChunkPosition(cell: CellPosition(x: generator.spawnPad.minX, y: generator.spawnPad.minY)),
            ChunkPosition(cell: CellPosition(x: 4_000, y: -1 - 8_448)),
            ChunkPosition(cell: CellPosition(x: 4_000, y: -1 - generator.bandBoundaryDepth(2, atX: 4_000))),
            ChunkPosition(cell: CellPosition(x: generator.corridorCenterX(atY: -16_384), y: -16_384)),
            ChunkPosition(cell: CellPosition(x: 4_000, y: generator.galleryCenterY(band: 1, atX: 4_000))),
        ]
    }

    /// FNV-1a 64 over every plane of every sampled chunk: position, materials,
    /// thermal states, velocities and travel remainders, little-endian.
    private func fingerprint(_ generator: StreamedWorldGenerator) -> UInt64 {
        var hash: UInt64 = 0xcbf2_9ce4_8422_2325
        func mix(_ byte: UInt8) {
            hash ^= UInt64(byte)
            hash = hash &* 0x0000_0100_0000_01b3
        }
        func mix(_ value: UInt16) {
            mix(UInt8(truncatingIfNeeded: value))
            mix(UInt8(truncatingIfNeeded: value >> 8))
        }
        func mix(_ value: Int32) {
            let bits = UInt32(bitPattern: value)
            for shift in stride(from: 0, to: 32, by: 8) {
                mix(UInt8(truncatingIfNeeded: bits >> shift))
            }
        }
        for position in sampledChunks(generator) {
            let content = generator.simulationChunkContent(at: position)
            mix(Int32(position.x))
            mix(Int32(position.y))
            for material in content.cells {
                mix(material.rawValue)
            }
            for state in content.thermalStates {
                mix(UInt16(bitPattern: state.temperature))
                mix(UInt16(bitPattern: state.latentHeat))
                mix(UInt8(state.isBurning ? 1 : 0))
                mix(state.burnElapsed)
                mix(state.fireElapsed)
                mix(state.steamDragPhase)
            }
            for velocity in content.velocityYQ8 {
                mix(velocity)
            }
            for remainder in content.travelRemainderQ8 {
                mix(remainder)
            }
        }
        return hash
    }

    func testGeneratorFingerprintPinnedToTerrainVersion() {
        let fingerprints = seeds.map { fingerprint(StreamedWorldGenerator(seed: $0)) }
        XCTAssertEqual(StreamedWorldGenerator.terrainVersion, 8)
        XCTAssertEqual(fingerprints, expectedFingerprints,
                       "generator output changed: bump terrainVersion and pin the new fingerprints "
                           + fingerprints.map { String(format: "0x%016llX", $0) }.joined(separator: ", "))
    }
}
