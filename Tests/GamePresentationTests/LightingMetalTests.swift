#if canImport(Metal)
import Foundation
import Metal
import XCTest
import CryptoKit
@testable import GamePresentation
import SimulationCore

/// Runs the shipping `LightingShaderSource.metal` (the same string the app
/// compiles, with the same options, binding indices, tile lists, and
/// threadgroup rule) against the CPU lighting path. A missing Metal device or a
/// compile failure fails the test.
final class LightingMetalTests: XCTestCase {
    func testKernelMatchesCPUFixtureScene() throws {
        let scene = try LightingFixtureScene()
        let lights = scene.packedLights
        let mask = scene.attenuationMask
        // Lights 1 to 6 are valid; the bad radius, intensity, softness, and
        // colour lights and the ambient light never reach the kernel.
        XCTAssertEqual(scene.sources.count, 12)
        XCTAssertEqual(lights.count, 6)
        try assertKernelMatchesCPU(
            name: "fixture",
            lights: lights,
            mask: mask,
            width: scene.width,
            height: scene.height,
            cpu: LightingPass.lightMap(packedLights: lights, attenuationMask: mask, width: scene.width, height: scene.height)
        )
    }

    func testKernelMatchesCPUCaveFrame() throws {
        let cave = try SharedLightingCave.plain.get()
        try assertKernelMatchesCPU(
            name: "cave",
            lights: cave.scene.packedLights,
            mask: cave.scene.attenuationMask,
            width: cave.scene.viewport.columns,
            height: cave.scene.viewport.rows,
            cpu: cave.lightMap
        )
    }

    func testKernelMatchesCPULavaFrame() throws {
        let lava = try SharedLightingCave.lava.get()
        XCTAssertEqual(lava.scene.packedLights.count, 2_897)
        try assertKernelMatchesCPU(
            name: "lava",
            lights: lava.scene.packedLights,
            mask: lava.scene.attenuationMask,
            width: lava.scene.viewport.columns,
            height: lava.scene.viewport.rows,
            cpu: lava.lightMap
        )
    }

    /// The kernel over tile lists writes the same bytes as the same kernel
    /// with every light listed in every tile: culling changes no texel.
    func testCulledKernelMatchesUnculledKernel() throws {
        let fixture = try LightingFixtureScene()
        try assertCulledKernelMatchesUnculled(
            name: "fixture",
            lights: fixture.packedLights,
            mask: fixture.attenuationMask,
            width: fixture.width,
            height: fixture.height
        )
        for (name, shared) in [("cave", SharedLightingCave.plain), ("lava", SharedLightingCave.lava)] {
            let cave = try shared.get()
            try assertCulledKernelMatchesUnculled(
                name: name,
                lights: cave.scene.packedLights,
                mask: cave.scene.attenuationMask,
                width: cave.scene.viewport.columns,
                height: cave.scene.viewport.rows
            )
        }
    }

    /// 200 seeded lights around the 128 x 72 fixture, many partly or entirely
    /// off the grid (negative texel coordinates included), with fractional radii.
    func testSeededLightsCulledKernelMatchesUnculledAndCPU() throws {
        let fixture = try LightingFixtureScene()
        var random = SplitMix64(seed: 0x5EED_7117)
        func unit() -> Float {
            Float(random.next() % 1001) / 1000
        }
        var sources: [RenderLightSource] = []
        for index in 0..<200 {
            let x = Int(random.next() % 221) - 110
            let y = Int(random.next() % 141) - 70
            let radius = Float(random.next() % 39_700) / 1000 + 0.3
            sources.append(RenderLightSource(
                id: UInt64(index),
                type: .point,
                position: CellPosition(x: x, y: y),
                color: SIMD3<Float>(unit(), unit(), unit()),
                radius: radius,
                castsOcclusion: index % 2 == 0,
                // About 50 lights reach an average texel; intensities this low
                // keep most sums below 1, so the bytes compare unclamped light.
                intensity: 0.005 + 0.045 * unit(),
                shadowSoftness: radius * unit()
            ))
        }
        let lights = LightingPass.packedLights(
            from: sources,
            camera: LightingPass.projectionCamera(for: nil, viewport: fixture.viewport),
            width: fixture.width,
            height: fixture.height
        )
        XCTAssertEqual(lights.count, 200)
        XCTAssertTrue(lights.contains { $0.positionRadius.x < 0 }, "some lights sit left of the grid")
        let offGrid = lights.filter {
            LightTileLists.texelBounds(of: $0, width: fixture.width, height: fixture.height) == nil
        }
        XCTAssertFalse(offGrid.isEmpty, "some lights are entirely off the grid")
        try assertCulledKernelMatchesUnculled(
            name: "seeded",
            lights: lights,
            mask: fixture.attenuationMask,
            width: fixture.width,
            height: fixture.height
        )
        let cpu = LightingPass.lightMap(
            packedLights: lights,
            attenuationMask: fixture.attenuationMask,
            width: fixture.width,
            height: fixture.height
        )
        let litTexels = stride(from: 0, to: cpu.count, by: 4).filter { cpu[$0 + 3] > 0 }
        let saturatedTexels = litTexels.filter { cpu[$0] == 255 || cpu[$0 + 1] == 255 || cpu[$0 + 2] == 255 }
        print("LIGHTING_SEEDED lit_texels=\(litTexels.count) saturated_texels=\(saturatedTexels.count)")
        XCTAssertLessThan(saturatedTexels.count * 10, litTexels.count, "fewer than 10 % of lit texels clamp")
        try assertKernelMatchesCPU(
            name: "seeded",
            lights: lights,
            mask: fixture.attenuationMask,
            width: fixture.width,
            height: fixture.height,
            cpu: cpu
        )
    }

    /// A probe kernel calls the shipping `noirpxLit` for a grid of base and
    /// light values; the GPU result matches `FixturePixels.applyLightMap`.
    func testCompositeHelperMatchesCPU() throws {
        let device = try LightingMetalHarness.device()
        let threadgroupHeight = LightTileLists.tileSize
        let probeSource = LightingShaderSource.metalSource(threadgroupHeight: threadgroupHeight) + """
        kernel void noirpxLitProbe(
            device const float4 *baseValues [[buffer(0)]],
            device const float4 *lightValues [[buffer(1)]],
            constant float &ambientValue [[buffer(2)]],
            device float4 *results [[buffer(3)]],
            uint index [[thread_position_in_grid]]
        ) {
            results[index] = float4(noirpxLit(baseValues[index].rgb, lightValues[index].rgb, ambientValue), 1.0f);
        }
        """
        let library = try device.makeLibrary(source: probeSource, options: nil)
        let function = try XCTUnwrap(library.makeFunction(name: "noirpxLitProbe"))
        let pipeline = try device.makeComputePipelineState(function: function)
        let queue = try XCTUnwrap(device.makeCommandQueue())

        let steps = Array(stride(from: 0, through: 255, by: 15)) + [254, 255]
        var baseBytes: [[UInt8]] = []
        var lightBytes: [[UInt8]] = []
        for base in steps {
            for light in steps {
                baseBytes.append([UInt8(base), UInt8(255 - base), UInt8(base / 2)])
                lightBytes.append([UInt8(light), UInt8(light / 3), 0])
            }
        }
        func floats(_ bytes: [[UInt8]]) -> [SIMD4<Float>] {
            bytes.map { SIMD4<Float>(Float($0[0]) / 255, Float($0[1]) / 255, Float($0[2]) / 255, 1) }
        }
        for ambient: Float in [0.15, 1] {
            let count = baseBytes.count
            let baseBuffer = try LightingMetalHarness.buffer(device, floats(baseBytes))
            let lightBuffer = try LightingMetalHarness.buffer(device, floats(lightBytes))
            let resultBuffer = try XCTUnwrap(device.makeBuffer(
                length: count * MemoryLayout<SIMD4<Float>>.stride, options: .storageModeShared
            ))
            let commandBuffer = try XCTUnwrap(queue.makeCommandBuffer())
            let encoder = try XCTUnwrap(commandBuffer.makeComputeCommandEncoder())
            encoder.setComputePipelineState(pipeline)
            encoder.setBuffer(baseBuffer, offset: 0, index: 0)
            encoder.setBuffer(lightBuffer, offset: 0, index: 1)
            var ambientValue = ambient
            encoder.setBytes(&ambientValue, length: MemoryLayout<Float>.size, index: 2)
            encoder.setBuffer(resultBuffer, offset: 0, index: 3)
            encoder.dispatchThreads(
                MTLSize(width: count, height: 1, depth: 1),
                threadsPerThreadgroup: MTLSize(width: pipeline.threadExecutionWidth, height: 1, depth: 1)
            )
            encoder.endEncoding()
            commandBuffer.commit()
            commandBuffer.waitUntilCompleted()
            XCTAssertNil(commandBuffer.error)
            let results = resultBuffer.contents().bindMemory(to: SIMD4<Float>.self, capacity: count)

            var cpu: [UInt8] = baseBytes.flatMap { $0 + [UInt8(255)] }
            let lightMap: [UInt8] = lightBytes.flatMap { $0 + [UInt8(255)] }
            FixturePixels.applyLightMap(to: &cpu, lightMap: lightMap, width: count, height: 1, ambient: ambient)
            var maxDiff = 0
            for index in 0..<count {
                for channel in 0..<3 {
                    let value: Float = results[index][channel]
                    let gpu = Int((min(1, max(0, value)) * 255).rounded())
                    let diff = abs(gpu - Int(cpu[index * 4 + channel]))
                    maxDiff = max(maxDiff, diff)
                    XCTAssertLessThanOrEqual(diff, 1, "ambient \(ambient) sample \(index) channel \(channel)")
                    XCTAssertLessThanOrEqual(gpu, Int(baseBytes[index][channel]) + 1, "never brighter than base")
                    if ambient == 1, lightBytes[index][channel] == 0 {
                        XCTAssertEqual(gpu, Int(baseBytes[index][channel]), "ambient 1, black light leaves base")
                    }
                }
            }
            print("LIGHTING_COMPOSITE_PROBE ambient=\(ambient) samples=\(count) max_diff=\(maxDiff)")
        }
    }

    private func assertKernelMatchesCPU(
        name: String,
        lights: [GPULight],
        mask: [Float],
        width: Int,
        height: Int,
        cpu: [UInt8]
    ) throws {
        let device = try LightingMetalHarness.device()
        let kernel = try LightingMetalHarness.Kernel(device: device)
        let gpu = try kernel.run(
            lights: lights,
            tileLists: LightTileLists(lights: lights, width: width, height: height),
            mask: mask,
            width: width,
            height: height
        ).bytes
        XCTAssertEqual(gpu.count, cpu.count)
        var maxDiff = 0
        var worst = 0
        var litTexels = 0
        for index in 0..<min(gpu.count, cpu.count) {
            let diff = abs(Int(gpu[index]) - Int(cpu[index]))
            if diff > maxDiff {
                maxDiff = diff
                worst = index
            }
            if index % 4 == 0, cpu[index] > 0 || cpu[index + 1] > 0 || cpu[index + 2] > 0 {
                litTexels += 1
            }
        }
        let texel = worst / 4
        print(
            "LIGHTING_PARITY scene=\(name) size=\(width)x\(height) lights=\(lights.count)"
                + " lit_texels=\(litTexels) max_diff=\(maxDiff)"
                + " worst=(\(texel % width),\(texel / width)) channel=\(worst % 4)"
                + " cpu=\(cpu[worst]) gpu=\(gpu[worst])"
        )
        XCTAssertLessThanOrEqual(maxDiff, 2, "CPU and Metal light maps differ by more than 2/255")
        XCTAssertGreaterThan(litTexels, 1000)
    }

    private func assertCulledKernelMatchesUnculled(
        name: String,
        lights: [GPULight],
        mask: [Float],
        width: Int,
        height: Int
    ) throws {
        let device = try LightingMetalHarness.device()
        let kernel = try LightingMetalHarness.Kernel(device: device)
        let culledLists = LightTileLists(lights: lights, width: width, height: height)
        let culled = try kernel.run(lights: lights, tileLists: culledLists, mask: mask, width: width, height: height).bytes
        let unculled = try kernel.run(
            lights: lights,
            tileLists: .everyLightInEveryTile(lightCount: lights.count, width: width, height: height),
            mask: mask,
            width: width,
            height: height
        ).bytes
        XCTAssertEqual(culled.count, unculled.count)
        let differing = zip(culled, unculled).enumerated().filter { $0.element.0 != $0.element.1 }
        print(
            "LIGHTING_TILE_IDENTITY scene=\(name) size=\(width)x\(height) lights=\(lights.count)"
                + " list_entries=\(culledLists.lightIndices.count) differing_bytes=\(differing.count)"
        )
        if let first = differing.first {
            let texel = first.offset / 4
            XCTFail(
                "\(name): GPU tile lists and GPU every-light lists differ in \(differing.count) bytes, first at"
                    + " texel (\(texel % width),\(texel / width)) channel \(first.offset % 4):"
                    + " \(first.element.0) against \(first.element.1)"
            )
        }
    }


    /// Early-exit parity: construct a mask with a horizontal block of attenuation=1
    /// thick enough to exceed maxEffectiveDepth (≈31.607); verify CPU and Metal
    /// both return exactly 0 at the boundary and identical >0 just before it.
    func testEarlyExitParity() throws {
        let device = try LightingMetalHarness.device()
        let kernel = try LightingMetalHarness.Kernel(device: device)

        // 64x32 grid with a horizontal block of attenuation=1 from x=8 to x=40 (33 cells)
        // at y=15..17 (3 rows thick so the horizontal ray at y=16 stays inside).
        // Ray from light at (0.5, 16.5) to target at (39.5, 16.5) crosses 31 full atten=1 cells
        // (x=8..38) + 0.5 cell (x=39) = depth 31.5 < 31.607 → transmission > 0.
        // Ray to target at (40.5, 16.5) crosses 32 full atten=1 cells (x=8..39) = depth 32.0
        // at cell x=39, triggering early exit before reaching target cell.
        let width = 64
        let height = 32
        var mask = [Float](repeating: 0, count: width * height)
        for y in 15..<18 {
            for x in 8..<41 {
                mask[y * width + x] = 1.0
            }
        }

        let light = GPULight(
            positionRadius: SIMD4<Float>(0, 16, 64, 1), // casts occlusion, radius covers grid
            colorIntensity: SIMD4<Float>(1, 1, 1, 1),
            shadowSoftness: 0 // single centre ray
        )
        let lights = [light]

        let lists = LightTileLists(lights: lights, width: width, height: height)

        // CPU reference
        let cpu = LightingPass.lightMap(
            packedLights: lights,
            attenuationMask: mask,
            width: width,
            height: height
        )

        // GPU
        let gpu = try kernel.run(
            lights: lights, tileLists: lists, mask: mask, width: width, height: height
        ).bytes


        // Target (39, 16): index = 16 * 64 + 39 = 1063 → depth=31.5 → transmission > 0
        let beforeOffset = (16 * width + 39) * 4
        // Target (40, 16): index = 16 * 64 + 40 = 1064 → early exit at cell 39 (depth=32) → transmission = 0
        let afterOffset = (16 * width + 40) * 4

        // Before boundary (31.5 depth): should have light (alpha > 0)
        XCTAssertGreaterThan(gpu[beforeOffset + 3], 0, "Before maxEffectiveDepth: texel should be lit")
        // At boundary (early exit at depth=32): transmission = 0, alpha = 0
        XCTAssertEqual(gpu[afterOffset + 3], 0, "At maxEffectiveDepth boundary: texel should be dark (transmission=0)")

        // Verify CPU and Metal match at the boundary (≤2/255 per channel)
        XCTAssertLessThanOrEqual(abs(Int(cpu[beforeOffset]) - Int(gpu[beforeOffset])), 2)
        XCTAssertLessThanOrEqual(abs(Int(cpu[beforeOffset + 3]) - Int(gpu[beforeOffset + 3])), 2)
        XCTAssertEqual(cpu[afterOffset + 3], 0, "CPU: At boundary should be dark")
        XCTAssertEqual(gpu[afterOffset + 3], 0, "Metal: At boundary should be dark")

        print("LIGHTING_EARLY_EXIT parity verified: before=\(gpu[beforeOffset + 3]) after=\(gpu[afterOffset + 3])")
    }

    /// Threadgroup parity: dispatch with 16x8 and 16x1 threadgroups to verify
    /// strided load + barrier + tile-origin check works for partial threadgroups.
    func testThreadgroupParity() throws {
        let device = try LightingMetalHarness.device()

        // Simple 64x32 grid with horizontal attenuation block (same as early-exit test)
        // for clean, deterministic parity verification.
        let width = 64
        let height = 32
        var mask = [Float](repeating: 0, count: width * height)
        for y in 15..<18 {
            for x in 8..<40 {
                mask[y * width + x] = 1.0
            }
        }
        let light = GPULight(
            positionRadius: SIMD4<Float>(0, 16, 64, 1),
            colorIntensity: SIMD4<Float>(1, 1, 1, 1),
            shadowSoftness: 0
        )
        let lights = [light]
        let lists = LightTileLists(lights: lights, width: width, height: height)

        let cpu = LightingPass.lightMap(
            packedLights: lights,
            attenuationMask: mask,
            width: width,
            height: height
        )

        // Test 16x8 threadgroup - compile MSL with threadgroupHeight=8
        let kernel16x8 = try LightingMetalHarness.Kernel(device: device, msl: LightingShaderSource.metalSource(threadgroupHeight: 8, useSharedAttenuation: true))
        let threadgroup16x8 = MTLSize(width: 16, height: 8, depth: 1)
        let gpu16x8 = try kernel16x8.run(
            lights: lights, tileLists: lists, mask: mask, width: width, height: height,
            threadgroup: threadgroup16x8
        ).bytes

        XCTAssertEqual(gpu16x8.count, cpu.count)
        var maxDiff16x8 = 0
        for index in 0..<min(gpu16x8.count, cpu.count) {
            let diff = abs(Int(gpu16x8[index]) - Int(cpu[index]))
            if diff > maxDiff16x8 { maxDiff16x8 = diff }
        }
        print("LIGHTING_16x8_PARITY size=\(width)x\(height) max_diff=\(maxDiff16x8)")
        XCTAssertLessThanOrEqual(maxDiff16x8, 2, "16x8 threadgroup: CPU and Metal differ by more than 2/255")

        // Test 16x1 threadgroup (most strided load case) - compile MSL with threadgroupHeight=1
        let kernel16x1 = try LightingMetalHarness.Kernel(device: device, msl: LightingShaderSource.metalSource(threadgroupHeight: 1, useSharedAttenuation: true))
        let threadgroup16x1 = MTLSize(width: 16, height: 1, depth: 1)
        let gpu16x1 = try kernel16x1.run(
            lights: lights, tileLists: lists, mask: mask, width: width, height: height,
            threadgroup: threadgroup16x1
        ).bytes

        XCTAssertEqual(gpu16x1.count, cpu.count)
        var maxDiff16x1 = 0
        for index in 0..<min(gpu16x1.count, cpu.count) {
            let diff = abs(Int(gpu16x1[index]) - Int(cpu[index]))
            if diff > maxDiff16x1 { maxDiff16x1 = diff }
        }
        print("LIGHTING_16x1_PARITY size=\(width)x\(height) max_diff=\(maxDiff16x1)")
        XCTAssertLessThanOrEqual(maxDiff16x1, 2, "16x1 threadgroup: CPU and Metal differ by more than 2/255")
    }


    /// Golden digest test: SHA-256 of CPU lightMap bytes for fixture, cave, lava,
    /// and seeded scenes. Asserts against recorded digests from shipping main.
    func testGoldenDigestCPU() throws {
        let fixture = try LightingFixtureScene()
        let cave = try SharedLightingCave.plain.get()
        let lava = try SharedLightingCave.lava.get()

        let fixtureCPU = LightingPass.lightMap(
            packedLights: fixture.packedLights,
            attenuationMask: fixture.attenuationMask,
            width: fixture.width,
            height: fixture.height
        )
        let caveCPU = cave.lightMap
        let lavaCPU = lava.lightMap

        // Seeded scene from testSeededLightsCulledKernelMatchesUnculledAndCPU
        var random = SplitMix64(seed: 0x5EED_7117)
        func unit() -> Float {
            Float(random.next() % 1001) / 1000
        }
        var sources: [RenderLightSource] = []
        for index in 0..<200 {
            let x = Int(random.next() % 221) - 110
            let y = Int(random.next() % 141) - 70
            let radius = Float(random.next() % 39_700) / 1000 + 0.3
            sources.append(RenderLightSource(
                id: UInt64(index),
                type: .point,
                position: CellPosition(x: x, y: y),
                color: SIMD3<Float>(unit(), unit(), unit()),
                radius: radius,
                castsOcclusion: index % 2 == 0,
                intensity: 0.005 + 0.045 * unit(),
                shadowSoftness: radius * unit()
            ))
        }
        let seededLights = LightingPass.packedLights(
            from: sources,
            camera: LightingPass.projectionCamera(for: nil, viewport: fixture.viewport),
            width: fixture.width,
            height: fixture.height
        )
        let seededCPU = LightingPass.lightMap(
            packedLights: seededLights,
            attenuationMask: fixture.attenuationMask,
            width: fixture.width,
            height: fixture.height
        )

        // SHA-256 digests recorded from shipping main branch (commit 5b6138c1420a2b407c57316ea395f8ada980e687, seed 0x123456789ABCDEF0 for cave/lava, seed 0x5EED_7117 for seeded).
        // Update these when the shipping main baseline changes.
        let expectedDigests: [(name: String, bytes: [UInt8], digest: String)] = [
            ("fixture", fixtureCPU, "eced3b8afcd163668400b56e90c7adf182c91739fd3edf7171c2350a2e81b970"),
            ("cave", caveCPU, "0e653d9b4951495a55c9e9e26975e6c701bed01fb02066ff7738756ae79ad403"),
            ("lava", lavaCPU, "e8085a29b1f89de7280e3f05016fdab7f531e3b4372bafea92d43674ab2730bb"),
            ("seeded", seededCPU, "79b36759d1900a3822dc2e261344e683b45fc35c9f3f73d070c6ee5f9b8d52e9")
        ]

        for (name, bytes, expected) in expectedDigests {
            let digest = SHA256.hash(data: bytes).compactMap { String(format: "%02x", $0) }.joined()
            XCTAssertEqual(digest, expected, "Golden digest mismatch for \(name)")
            print("LIGHTING_GOLDEN \(name)=\(digest)")
        }
    }

    /// Ensures the shared-memory kernel variant compiles and runs on a tiny grid.
    func testSharedMemoryPathCompiles() throws {
        let device = try LightingMetalHarness.device()
        let kernel = try LightingMetalHarness.Kernel(
            device: device,
            msl: LightingShaderSource.metalSource(threadgroupHeight: 16, useSharedAttenuation: true)
        )

        // Minimal 1x1 grid with one light
        let lights = [GPULight(positionRadius: SIMD4<Float>(0, 0, 1, 0),
                               colorIntensity: SIMD4<Float>(1, 1, 1, 1),
                               shadowSoftness: 0)]
        let mask = [Float](repeating: 0, count: 1)
        let lists = LightTileLists(lights: lights, width: 1, height: 1)

        let _ = try kernel.run(
            lights: lights, tileLists: lists, mask: mask, width: 1, height: 1
        ).bytes

        // Also test 16x8 threadgroup on tiny grid
        let threadgroup16x8 = MTLSize(width: 16, height: 8, depth: 1)
        let _ = try kernel.run(
            lights: lights, tileLists: lists, mask: mask, width: 1, height: 1,
            threadgroup: threadgroup16x8
        ).bytes

        print("LIGHTING_SHARED_MEM_COMPILES ok")
    }
}

/// Opt-in lighting benchmark (NOIRPX_BENCHMARK=1) on the 509 x 318 cave frame
/// and on the same cave with a 120 x 24 lava block: tile-list build, CPU
/// attenuation mask, CPU light map end to end and from packed lights, and the
/// shipping Metal kernel. "culled" uses the tile lists; "unculled" is the same
/// code with every light listed in every tile. The shipping configuration runs
/// once alone ("consecutive"); then GPU variants run interleaved: tile lists,
/// every light, both again with shadow rays disabled ("noray": every light's
/// occlusion flag cleared, lists unchanged), and tile lists with
/// threadExecutionWidth x 4 threadgroups ("tew4"). The test asserts no timings.
final class LightingBenchmarkTests: XCTestCase {
    func testLightingPassTimings() throws {
        guard ProcessInfo.processInfo.environment["NOIRPX_BENCHMARK"] == "1" else {
            throw XCTSkip("Set NOIRPX_BENCHMARK=1 to run the lighting benchmark.")
        }
        let device = try LightingMetalHarness.device()
        let kernel = try LightingMetalHarness.Kernel(device: device)
        let tew4 = MTLSize(width: kernel.pipeline.threadExecutionWidth, height: 4, depth: 1)
        for scene in ["cave", "lava"] {
            let loadStart = Self.loadAverage()
            let frame = try LightingCaveScene(withLavaBlock: scene == "lava")
            let width = frame.viewport.columns
            let height = frame.viewport.rows
            let packed = frame.packedLights
            let culledLists = LightTileLists(lights: packed, width: width, height: height)
            let unculledLists = LightTileLists.everyLightInEveryTile(lightCount: packed.count, width: width, height: height)
            let noRay = packed.map { light -> GPULight in
                var copy = light
                copy.positionRadius.w = 0
                return copy
            }
            let listBuildMilliseconds = Self.median(warmups: 2, runs: 30) {
                _ = LightTileLists(lights: packed, width: width, height: height)
            }
            let maskMilliseconds = Self.median(warmups: 2, runs: 10) {
                _ = frame.attenuationMask
            }
            let lightMapMilliseconds = Self.median(warmups: 2, runs: 10) {
                _ = frame.lightMap()
            }
            let mask = frame.attenuationMask
            let culledCPUMilliseconds = Self.median(warmups: 2, runs: 10) {
                _ = LightingPass.lightMap(
                    packedLights: packed, tileLists: culledLists, attenuationMask: mask, width: width, height: height
                )
            }
            let unculledCPUMilliseconds = Self.median(warmups: 2, runs: 10) {
                _ = LightingPass.lightMap(
                    packedLights: packed, tileLists: unculledLists, attenuationMask: mask, width: width, height: height
                )
            }
            let threadgroupHeight = LightTileLists.tileSize
            let kernelShared = try LightingMetalHarness.Kernel(
                device: device,
                msl: LightingShaderSource.metalSource(threadgroupHeight: threadgroupHeight, useSharedAttenuation: true)
            )
            let kernelNoShared = try LightingMetalHarness.Kernel(
                device: device,
                msl: LightingShaderSource.metalSource(threadgroupHeight: threadgroupHeight, useSharedAttenuation: false)
            )
            let variants: [(kernel: LightingMetalHarness.Kernel, lights: [GPULight], lists: LightTileLists, threadgroup: MTLSize?)] = [
                (kernelShared, packed, culledLists, nil),     // A+B: shipping + shared attenuation (Lever B)
                (kernelNoShared, packed, culledLists, nil),   // A only: shipping + early exit, no shared mem (shipping)
                (kernelShared, packed, unculledLists, nil),   // no culling + shared
                (kernelShared, noRay, culledLists, nil),      // no shadow rays + shared (baseline for Lever A)
                (kernelShared, noRay, unculledLists, nil),    // no culling + no rays + shared
                (kernelShared, packed, culledLists, tew4)     // TEW4 threadgroup
            ]
            func dispatch(_ variant: Int) throws -> Double {
                let (k, lights, lists, threadgroup) = variants[variant]
                return try k.run(
                    lights: lights, tileLists: lists, mask: mask, width: width, height: height, threadgroup: threadgroup
                ).milliseconds
            }
            // Shipping configuration alone, 5 warm-ups then 30 consecutive
            // dispatches right after the CPU timings: the procedure of a
            // single-kernel measurement. Interleaving the near-idle no-ray
            // variants may change the GPU clock state for the short cave
            // dispatches (not measured); this run repeats the single-kernel
            // procedure for a like-for-like comparison.
            var consecutiveSamples: [Double] = []
            for run in 0..<35 {
                let milliseconds = try dispatch(0)
                if run >= 5 {
                    consecutiveSamples.append(milliseconds)
                }
            }
            consecutiveSamples.sort()
            for variant in variants.indices {
                for _ in 0..<5 {
                    _ = try dispatch(variant)
                }
            }
            var gpuSamples = [[Double]](repeating: [], count: variants.count)
            for _ in 0..<30 {
                for variant in variants.indices {
                    gpuSamples[variant].append(try dispatch(variant))
                }
            }
            let gpu = gpuSamples.map { $0.sorted() }
            func p50(_ variant: Int) -> Double { gpu[variant][gpu[variant].count / 2] }
            func maximum(_ variant: Int) -> Double { gpu[variant][gpu[variant].count - 1] }

            let tileCount = culledLists.tileCount
            let entries = culledLists.lightIndices.count
            var culledIterations = 0
            for row in 0..<culledLists.tileRows {
                for column in 0..<culledLists.tileColumns {
                    let texels = (min(width, (column + 1) * LightTileLists.tileSize) - column * LightTileLists.tileSize)
                        * (min(height, (row + 1) * LightTileLists.tileSize) - row * LightTileLists.tileSize)
                    culledIterations += texels * culledLists.lightIndices(inTileAtColumn: column, row: row).count
                }
            }
            let loadEnd = Self.loadAverage()
            print(
                "LIGHTING_BENCH scene=\(scene) size=\(width)x\(height) lights=\(packed.count)"
                    + " lava_lights=\(frame.frame.lightSources.filter { $0.type == .lava }.count)"
                    + " shadow_samples=\(LightingPass.shadowSampleCount)"
                    + " load_start=\(loadStart) load_end=\(loadEnd)"
                    + " tile=\(LightTileLists.tileSize)"
                    + " tiles=\(culledLists.tileColumns)x\(culledLists.tileRows)"
                    + " threadgroup=\(kernel.threadgroup.width)x\(kernel.threadgroup.height)"
                    + " list_entries=\(entries) unculled_entries=\(packed.count * tileCount)"
                    + " list_bytes=\(4 * (entries + tileCount + 1))"
                    + " texel_light_iterations_culled=\(culledIterations)"
                    + " texel_light_iterations_unculled=\(width * height * packed.count)"
                    + " in_range_pairs=\(Self.inRangePairs(packed, width: width, height: height))"
                    + " list_build_ms_p50=\(Self.format(listBuildMilliseconds))"
                    + " cpu_lightmap_ms_p50=\(Self.format(lightMapMilliseconds))"
                    + " cpu_lightmap_culled_ms_p50=\(Self.format(culledCPUMilliseconds))"
                    + " cpu_lightmap_unculled_ms_p50=\(Self.format(unculledCPUMilliseconds))"
                    + " cpu_mask_ms_p50=\(Self.format(maskMilliseconds))"
                    + " gpu_culled_consecutive_ms_p50=\(Self.format(consecutiveSamples[consecutiveSamples.count / 2]))"
                    + " gpu_culled_consecutive_ms_max=\(Self.format(consecutiveSamples[consecutiveSamples.count - 1]))"
                    + " gpu_culled_AB_ms_p50=\(Self.format(p50(0))) gpu_culled_AB_ms_max=\(Self.format(maximum(0)))"
                    + " gpu_culled_Aonly_ms_p50=\(Self.format(p50(1))) gpu_culled_Aonly_ms_max=\(Self.format(maximum(1)))"
                    + " gpu_unculled_ms_p50=\(Self.format(p50(2))) gpu_unculled_ms_max=\(Self.format(maximum(2)))"
                    + " gpu_culled_noray_ms_p50=\(Self.format(p50(3)))"
                    + " gpu_unculled_noray_ms_p50=\(Self.format(p50(4)))"
                    + " gpu_culled_tew4_ms_p50=\(Self.format(p50(5))) gpu_culled_tew4_ms_max=\(Self.format(maximum(5)))"
                    + " leverB_ms_delta=\(String(format: "%.3f", p50(1) - p50(0)))"
                    + " gpu_culled_over_unculled=\(String(format: "%.3f", p50(0) / p50(2)))"
            )
        }

        // Builder only: the GPU is never dispatched with lists this long.
        let width = 509
        let height = 318
        let diagonal = hypot(Float(width), Float(height))
        var random = SplitMix64(seed: 0xB16_7117)
        let stressLights = (0..<2_048).map { _ in
            GPULight(
                positionRadius: SIMD4<Float>(
                    Float(Int(random.next() % UInt64(width))), Float(Int(random.next() % UInt64(height))), diagonal, 1
                ),
                colorIntensity: SIMD4<Float>(1, 1, 1, 0.5),
                shadowSoftness: 0
            )
        }
        let stressLists = LightTileLists(lights: stressLights, width: width, height: height)
        let stressMilliseconds = Self.median(warmups: 2, runs: 30) {
            _ = LightTileLists(lights: stressLights, width: width, height: height)
        }
        print(
            "LIGHTING_TILE_STRESS size=\(width)x\(height) lights=\(stressLights.count) radius=diagonal"
                + " entries=\(stressLists.lightIndices.count)"
                + " bytes=\(4 * (stressLists.lightIndices.count + stressLists.tileCount + 1))"
                + " build_ms_p50=\(Self.format(stressMilliseconds))"
        )
    }

    /// Light-texel pairs that pass the per-texel distance test.
    private static func inRangePairs(_ lights: [GPULight], width: Int, height: Int) -> Int {
        var pairs = 0
        for light in lights {
            guard let bounds = LightTileLists.texelBounds(of: light, width: width, height: height) else { continue }
            let outerRadius = light.positionRadius.z * 2
            for y in bounds.minY...bounds.maxY {
                for x in bounds.minX...bounds.maxX {
                    let deltaX = Float(x) - light.positionRadius.x
                    let deltaY = Float(y) - light.positionRadius.y
                    if deltaX * deltaX + deltaY * deltaY < outerRadius * outerRadius {
                        pairs += 1
                    }
                }
            }
        }
        return pairs
    }

    /// 1, 5, and 15 minute load averages, as `uptime` prints them.
    private static func loadAverage() -> String {
        var loads = [Double](repeating: 0, count: 3)
        guard getloadavg(&loads, 3) == 3 else { return "unavailable" }
        return loads.map { String(format: "%.2f", $0) }.joined(separator: "/")
    }

    private static func median(warmups: Int, runs: Int, _ body: () -> Void) -> Double {
        for _ in 0..<warmups { body() }
        var samples: [Double] = []
        for _ in 0..<runs {
            let start = DispatchTime.now().uptimeNanoseconds
            body()
            samples.append(Double(DispatchTime.now().uptimeNanoseconds - start) / 1_000_000)
        }
        return samples.sorted()[samples.count / 2]
    }

    private static func format(_ value: Double) -> String {
        String(format: "%.2f", value)
    }
}

/// Compiles and dispatches the shipping lighting kernel exactly as
/// `MetalRenderer` does.
enum LightingMetalHarness {
    static func device() throws -> MTLDevice {
        try XCTUnwrap(MTLCreateSystemDefaultDevice(), "No Metal device: GPU lighting parity cannot run")
    }

    static func buffer<Element>(_ device: MTLDevice, _ values: [Element]) throws -> MTLBuffer {
        try XCTUnwrap(values.withUnsafeBytes { bytes in
            device.makeBuffer(bytes: bytes.baseAddress!, length: bytes.count, options: .storageModeShared)
        })
    }

    struct Kernel {
        let device: MTLDevice
        let pipeline: MTLComputePipelineState
        let queue: MTLCommandQueue
        /// The shipping threadgroup, from `LightingShaderSource.threadgroupSize`.
        let threadgroup: MTLSize

        init(device: MTLDevice) throws {
            // Compute the actual threadgroup height for this device (matches renderer logic).
            // Use the product of MTLSize dimensions as total threads (matches pipeline.maxTotalThreadsPerThreadgroup).
            let maxThreadsSize = device.maxThreadsPerThreadgroup
            let maxTotalThreads = maxThreadsSize.width * maxThreadsSize.height * maxThreadsSize.depth
            guard let size = LightingShaderSource.threadgroupSize(maxTotalThreadsPerThreadgroup: maxTotalThreads) else {
                throw NSError(domain: "LightingMetalHarness", code: -1, userInfo: [NSLocalizedDescriptionKey: "No valid threadgroup size for device"])
            }
            let threadgroupHeight = size.height
            try self.init(device: device, msl: LightingShaderSource.metalSource(threadgroupHeight: threadgroupHeight, useSharedAttenuation: false))
        }

        /// Creates a kernel with a specific threadgroup height.
        init(device: MTLDevice, threadgroupHeight: Int) throws {
            try self.init(device: device, msl: LightingShaderSource.metalSource(threadgroupHeight: threadgroupHeight, useSharedAttenuation: false))
        }

        /// Creates a kernel with a custom MSL source (for benchmark variants).
        init(device: MTLDevice, msl: String) throws {
            self.device = device
            let library = try device.makeLibrary(source: msl, options: nil)
            let function = try XCTUnwrap(library.makeFunction(name: LightingShaderSource.kernelFunctionName))
            pipeline = try device.makeComputePipelineState(function: function)
            queue = try XCTUnwrap(device.makeCommandQueue())
            let size = try XCTUnwrap(LightingShaderSource.threadgroupSize(
                maxTotalThreadsPerThreadgroup: pipeline.maxTotalThreadsPerThreadgroup
            ))
            threadgroup = MTLSize(width: size.width, height: size.height, depth: 1)
        }

        /// Dispatches one frame in its own command buffer and returns the RGBA
        /// bytes and the GPU execution time. `threadgroup` overrides the
        /// shipping threadgroup; only the benchmark passes one.
        func run(
            lights: [GPULight],
            tileLists: LightTileLists,
            mask: [Float],
            width: Int,
            height: Int,
            threadgroup: MTLSize? = nil
        ) throws -> (bytes: [UInt8], milliseconds: Double) {
            precondition(tileLists.width == width && tileLists.height == height, "tile lists cover another grid")
            precondition(tileLists.lightCount == lights.count, "tile lists index another light array")
            precondition(mask.count >= width * height)
            let outputDescriptor = MTLTextureDescriptor.texture2DDescriptor(
                pixelFormat: .rgba8Unorm, width: width, height: height, mipmapped: false
            )
            outputDescriptor.usage = [.shaderRead, .shaderWrite]
            let output = try XCTUnwrap(device.makeTexture(descriptor: outputDescriptor))
            let maskDescriptor = MTLTextureDescriptor.texture2DDescriptor(
                pixelFormat: .r32Float, width: width, height: height, mipmapped: false
            )
            maskDescriptor.usage = [.shaderRead]
            let maskTexture = try XCTUnwrap(device.makeTexture(descriptor: maskDescriptor))
            mask.withUnsafeBytes { bytes in
                maskTexture.replace(
                    region: MTLRegionMake2D(0, 0, width, height),
                    mipmapLevel: 0,
                    withBytes: bytes.baseAddress!,
                    bytesPerRow: width * MemoryLayout<Float>.size
                )
            }
            let lightBuffer = try LightingMetalHarness.buffer(device, lights.isEmpty ? [GPULight.zero] : lights)
            let offsetsBuffer = try LightingMetalHarness.buffer(device, tileLists.offsets)
            let indicesBuffer = try LightingMetalHarness.buffer(
                device,
                tileLists.lightIndices.isEmpty ? [UInt32(0)] : tileLists.lightIndices
            )
            let commandBuffer = try XCTUnwrap(queue.makeCommandBuffer())
            let encoder = try XCTUnwrap(commandBuffer.makeComputeCommandEncoder())
            encoder.setComputePipelineState(pipeline)
            encoder.setTexture(output, index: LightingShaderSource.outputTextureIndex)
            encoder.setTexture(maskTexture, index: LightingShaderSource.attenuationTextureIndex)
            encoder.setBuffer(lightBuffer, offset: 0, index: LightingShaderSource.lightBufferIndex)
            encoder.setBuffer(offsetsBuffer, offset: 0, index: LightingShaderSource.tileLightOffsetsBufferIndex)
            encoder.setBuffer(indicesBuffer, offset: 0, index: LightingShaderSource.tileLightIndicesBufferIndex)
            encoder.dispatchThreads(
                MTLSize(width: width, height: height, depth: 1),
                threadsPerThreadgroup: threadgroup ?? self.threadgroup
            )
            encoder.endEncoding()
            commandBuffer.commit()
            commandBuffer.waitUntilCompleted()
            XCTAssertNil(commandBuffer.error)
            var bytes = [UInt8](repeating: 0, count: width * height * 4)
            bytes.withUnsafeMutableBytes { pointer in
                output.getBytes(
                    pointer.baseAddress!,
                    bytesPerRow: width * 4,
                    from: MTLRegionMake2D(0, 0, width, height),
                    mipmapLevel: 0
                )
            }
            return (bytes, (commandBuffer.gpuEndTime - commandBuffer.gpuStartTime) * 1000)
        }
    }
}
#endif
