import Foundation
import XCTest
@testable import GamePresentation
import SimulationCore

/// Opt-in cost of the biome background on the CPU render paths, per
/// background source. Asserts no timing.
final class BackgroundPatternBenchmarkTests: XCTestCase {
    private let rounds = 15

    /// NOIRPX_BENCHMARK=1. Seed-1 streamed terrain across band boundary 4,
    /// 10 x 8 resident chunks (640 x 512 cells). Per source (`.none`,
    /// `.uniform`, `.columns`), interleaved per round: the median time of
    /// `FixturePixels.rasterizeChunk` per chunk over every resident chunk and
    /// of one `MaterialPassCPU` pass on a 640 x 400 drawable at the app's
    /// 509-cell long edge (509 x 318 cells); and the median time of
    /// building the `.columns` source from the resident chunks.
    func testBackgroundSourceTimings() throws {
        guard ProcessInfo.processInfo.environment["NOIRPX_BENCHMARK"] == "1" else {
            throw XCTSkip("Set NOIRPX_BENCHMARK=1 to run the background pattern benchmark.")
        }
        let generator = StreamedWorldGenerator(seed: 1)
        let boundaryY = -1 - generator.bandBoundaryDepth(4, atX: 320)
        let centerChunkY = ChunkPosition(cell: CellPosition(x: 320, y: boundaryY)).y
        let residents = (0...9).flatMap { chunkX in
            ((centerChunkY - 4)...(centerChunkY + 3)).map { ChunkPosition(x: chunkX, y: $0) }
        }
        let chunks = residents.map { generator.simulationChunkContent(at: $0) }
        let snapshot = SimulationSnapshot(
            tick: 0, seed: 1, randomState: 1,
            chunks: chunks,
            blastFlash: BlastFlash(cells: [], tick: 0),
            projectiles: [], debris: [], rigidBodies: []
        )
        let viewport = try XCTUnwrap(FixtureViewport(
            drawableWidth: 640, drawableHeight: 400, center: CellPosition(x: 320, y: boundaryY)
        ))
        XCTAssertEqual(viewport.columns, 509)
        XCTAssertEqual(viewport.rows, 318)

        let residentSet = Set(residents)
        let columns = BackgroundBiomeSource.streamed(generator: generator, residentChunks: residentSet)
        guard case .columns = columns else {
            return XCTFail("residents across boundary 4 give \(columns), not per-column bands")
        }
        let uniform = BackgroundBiomeSource.uniform(
            style: try XCTUnwrap(BackgroundPattern.styleIndex(forBiome: "Flooded Galleries")))
        let sources: [(String, BackgroundBiomeSource)] = [("none", .none), ("uniform", uniform), ("columns", columns)]

        var rasterizeNanoseconds: [String: [Double]] = [:]
        var passNanoseconds: [String: [Double]] = [:]
        var buildNanoseconds: [Double] = []
        var checksum = 0
        for round in 0..<rounds {
            let start = DispatchTime.now().uptimeNanoseconds
            let built = BackgroundBiomeSource.streamed(generator: generator, residentChunks: residentSet)
            buildNanoseconds.append(Double(DispatchTime.now().uptimeNanoseconds - start))
            XCTAssertEqual(built, columns)
            for offset in 0..<sources.count {
                let (name, source) = sources[(round + offset) % sources.count]
                let frame = RenderFrame(
                    materialDirtyRects: [], creatures: [], particleEmitters: [], lightSources: [],
                    camera: CameraData(targetCenter: SIMD2<Float>(-100_000, -100_000)),
                    tick: UInt64(round), background: source
                )
                let rasterizeStart = DispatchTime.now().uptimeNanoseconds
                for chunk in chunks {
                    checksum &+= Int(FixturePixels.rasterizeChunk(chunk: chunk, frame: UInt64(round), background: source)[0])
                }
                let rasterized = DispatchTime.now().uptimeNanoseconds
                checksum &+= Int(MaterialPassCPU().execute(viewport: viewport, frame: frame, snapshot: snapshot)[0])
                let passed = DispatchTime.now().uptimeNanoseconds
                rasterizeNanoseconds[name, default: []].append(Double(rasterized - rasterizeStart) / Double(chunks.count))
                passNanoseconds[name, default: []].append(Double(passed - rasterized))
            }
        }
        for (name, _) in sources {
            let rasterize = Self.median(rasterizeNanoseconds[name] ?? []) / 1_000
            let pass = Self.median(passNanoseconds[name] ?? []) / 1_000
            print("BACKGROUND_BENCH source=\(name) rounds=\(rounds)"
                + " rasterize_chunk_us_p50=\(String(format: "%.1f", rasterize))"
                + " material_pass_509x318_us_p50=\(String(format: "%.1f", pass))")
        }
        print("BACKGROUND_BENCH columns_build chunks=\(residents.count)"
            + " build_us_p50=\(String(format: "%.1f", Self.median(buildNanoseconds) / 1_000))"
            + " checksum=\(checksum)")
    }

    private static func median(_ values: [Double]) -> Double {
        let sorted = values.sorted()
        guard !sorted.isEmpty else { return 0 }
        let middle = sorted.count / 2
        return sorted.count % 2 == 0 ? (sorted[middle - 1] + sorted[middle]) / 2 : sorted[middle]
    }
}
