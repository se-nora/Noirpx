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
            glint: scene.glintMask,
            width: scene.width,
            height: scene.height,
            cpu: LightingPass.lightMap(
                packedLights: lights, attenuationMask: mask, glintMask: scene.glintMask,
                width: scene.width, height: scene.height
            )
        )
    }

    func testKernelMatchesCPUCaveFrame() throws {
        let cave = try SharedLightingCave.plain.get()
        try assertKernelMatchesCPU(
            name: "cave",
            lights: cave.scene.packedLights,
            mask: cave.scene.attenuationMask,
            glint: cave.scene.glintMask,
            width: cave.scene.viewport.columns,
            height: cave.scene.viewport.rows,
            cpu: cave.lightMap
        )
    }

    func testKernelMatchesCPULavaFrame() throws {
        let lava = try SharedLightingCave.lava.get()
        XCTAssertEqual(lava.scene.packedLights.count, 2_898)
        try assertKernelMatchesCPU(
            name: "lava",
            lights: lava.scene.packedLights,
            mask: lava.scene.attenuationMask,
            glint: lava.scene.glintMask,
            width: lava.scene.viewport.columns,
            height: lava.scene.viewport.rows,
            cpu: lava.lightMap
        )
    }

    /// Every emitting cell state (fire, lava, magic liquid, burning pitch,
    /// burning oil) next to cold pitch and oil: the kernel applies the
    /// self-light floor like the CPU path, with the cells' own lights and with
    /// an empty light list (the kernel then reads the one zero light the
    /// renderer binds). With no light, an emitter is the floor (byte 127 or
    /// 128 from the 8-bit target's rounding) and every other texel is dark.
    func testKernelMatchesCPUAllEmitterCases() throws {
        let emitting: [(CellPosition, Material)] = [
            (CellPosition(x: -40, y: 0), .fire), (CellPosition(x: -20, y: 0), .lava),
            (CellPosition(x: 0, y: 0), .magicLiquid), (CellPosition(x: 20, y: 0), .pitch),
            (CellPosition(x: 40, y: 0), .oil)
        ]
        let cold: [(CellPosition, Material)] = [(CellPosition(x: 20, y: 10), .pitch), (CellPosition(x: 40, y: 10), .oil)]
        let snapshot = try LightSelfFloorTests.snapshot(
            emitting + cold, burning: [CellPosition(x: 20, y: 0), CellPosition(x: 40, y: 0)]
        )
        let viewport = try EmitterLightReductionTests.viewport(center: CellPosition(x: 0, y: 0))
        let width = viewport.columns
        let height = viewport.rows
        let masks = LightingPass.lightMasks(snapshot: snapshot, viewport: viewport, residentChunks: nil)
        let sources = LightingPass.fixtureLightSources(snapshot: snapshot, viewport: viewport, character: nil)
        XCTAssertEqual(sources.count, emitting.count)
        let packed = LightingPass.packedLights(
            from: sources,
            camera: LightingPass.projectionCamera(for: nil, viewport: viewport),
            width: width,
            height: height
        )
        let kernel = try LightingMetalHarness.Kernel(device: try LightingMetalHarness.device())
        let emitterTexels = Set(emitting.map { LightSelfFloorTests.texel(viewport, at: $0.0) })
        let runs: [(label: String, lights: [GPULight])] = [("own lights", packed), ("no lights", [])]
        for (label, lights) in runs {
            let cpu = LightingPass.lightMap(
                packedLights: lights, attenuationMask: masks.attenuation, glintMask: masks.glint,
                width: width, height: height
            )
            let gpu = try kernel.run(
                lights: lights,
                tileLists: LightTileLists(lights: lights, width: width, height: height),
                mask: masks.attenuation,
                glint: masks.glint,
                width: width,
                height: height
            ).bytes
            XCTAssertEqual(gpu.count, cpu.count, label)
            let maxDiff = zip(cpu, gpu).map { abs(Int($0) - Int($1)) }.max() ?? 255
            print("LIGHTING_PARITY scene=emitter-cases lights=\(label) max_diff=\(maxDiff)")
            XCTAssertLessThanOrEqual(maxDiff, 2, "\(label): CPU and Metal light maps differ by more than 2/255")
            for texel in emitterTexels {
                for channel in 0..<3 {
                    XCTAssertGreaterThanOrEqual(gpu[texel * 4 + channel], 127, "\(label): GPU emitter texel \(texel)")
                }
                XCTAssertEqual(gpu[texel * 4 + 3], 255, "\(label): GPU emitter texel \(texel) alpha")
            }
            guard lights.isEmpty else { continue }
            for texel in 0..<(width * height) {
                let bytes = Array(gpu[texel * 4..<texel * 4 + 4])
                if emitterTexels.contains(texel) {
                    XCTAssertTrue(
                        bytes.prefix(3).allSatisfy { $0 == 127 || $0 == 128 }, "GPU emitter texel \(texel): \(bytes)"
                    )
                } else {
                    XCTAssertEqual(bytes, [0, 0, 0, 0], "GPU texel \(texel) without light")
                }
            }
        }
    }

    /// The wand's small light where its tip is inside a wall, outside the view,
    /// and at negative world coordinates.
    func testKernelMatchesCPUForTheWandLight() throws {
        let origin = CellPosition(x: 0, y: 0)
        let negative = CellPosition(x: -203, y: -151)
        let cases: [(name: String, character: CellPosition, center: CellPosition, isWalled: Bool)] = [
            ("wand-in-wall", origin, origin, true),
            ("wand-off-screen", origin, CellPosition(x: -66, y: 0), false),
            ("wand-negative", negative, negative, false)
        ]
        for (name, position, center, isWalled) in cases {
            let tip = try XCTUnwrap(RenderWitch.idle(at: position).wandTipCell, name)
            let wall: [(CellPosition, Material)] = [
                (CellPosition(x: tip.x + (isWalled ? 0 : -4), y: tip.y), .solid),
                (CellPosition(x: tip.x + (isWalled ? 1 : -4), y: tip.y + 1), .solid)
            ]
            let snapshot = try LightSelfFloorTests.snapshot(wall)
            let viewport = try EmitterLightReductionTests.viewport(center: center)
            let width = viewport.columns
            let height = viewport.rows
            let masks = LightingPass.lightMasks(snapshot: snapshot, viewport: viewport, residentChunks: nil)
            let sources = LightingPass.fixtureLightSources(
                snapshot: snapshot, viewport: viewport, character: FixtureCharacter(position: position)
            )
            XCTAssertEqual(sources.map(\.id), [0, RenderLightSource.wandLightId], name)
            let packed = LightingPass.packedLights(
                from: sources,
                camera: LightingPass.projectionCamera(for: nil, viewport: viewport),
                width: width,
                height: height
            )
            let column = Int(try XCTUnwrap(packed.last).positionRadius.x)
            XCTAssertEqual((0..<width).contains(column), name != "wand-off-screen", "\(name): column \(column)")
            if isWalled {
                XCTAssertNotEqual(masks.attenuation[LightSelfFloorTests.texel(viewport, at: tip)], .zero, name)
            }
            func lightMap(_ lights: [GPULight]) -> [UInt8] {
                LightingPass.lightMap(packedLights: lights, attenuationMask: masks.attenuation,
                                      glintMask: masks.glint, width: width, height: height)
            }
            let cpu = lightMap(packed)
            XCTAssertNotEqual(cpu, lightMap(Array(packed.prefix(1))), "\(name): the wand lights the view")
            try assertKernelMatchesCPU(name: name, lights: packed, mask: masks.attenuation, glint: masks.glint,
                                       width: width, height: height, cpu: cpu)
        }
    }

    /// The kernel over tile lists writes the same bytes as the same kernel
    /// with every light listed in every tile: culling changes no texel.
    func testCulledKernelMatchesUnculledKernel() throws {
        let fixture = try LightingFixtureScene()
        try assertCulledKernelMatchesUnculled(
            name: "fixture",
            lights: fixture.packedLights,
            mask: fixture.attenuationMask,
            glint: fixture.glintMask,
            width: fixture.width,
            height: fixture.height
        )
        for (name, shared) in [("cave", SharedLightingCave.plain), ("lava", SharedLightingCave.lava)] {
            let cave = try shared.get()
            try assertCulledKernelMatchesUnculled(
                name: name,
                lights: cave.scene.packedLights,
                mask: cave.scene.attenuationMask,
                glint: cave.scene.glintMask,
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
            glint: fixture.glintMask,
            width: fixture.width,
            height: fixture.height
        )
        let cpu = LightingPass.lightMap(
            packedLights: lights,
            attenuationMask: fixture.attenuationMask,
            glintMask: fixture.glintMask,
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
            glint: fixture.glintMask,
            width: fixture.width,
            height: fixture.height,
            cpu: cpu
        )
    }

    /// A probe kernel calls the shipping `noirpxLit` for a grid of base and
    /// light values; the GPU result matches `FixturePixels.applyLightMap`.
    func testCompositeHelperMatchesCPU() throws {
        let device = try LightingMetalHarness.device()
        let probeSource = LightingShaderSource.metal + """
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
        mask: [LightAttenuationMask.Texel],
        glint: [LightGlintMask.Texel],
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
            glint: glint,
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
        mask: [LightAttenuationMask.Texel],
        glint: [LightGlintMask.Texel],
        width: Int,
        height: Int
    ) throws {
        let device = try LightingMetalHarness.device()
        let kernel = try LightingMetalHarness.Kernel(device: device)
        let culledLists = LightTileLists(lights: lights, width: width, height: height)
        let culled = try kernel.run(
            lights: lights, tileLists: culledLists, mask: mask, glint: glint, width: width, height: height
        ).bytes
        let unculled = try kernel.run(
            lights: lights,
            tileLists: .everyLightInEveryTile(lightCount: lights.count, width: width, height: height),
            mask: mask,
            glint: glint,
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
        var mask = [LightAttenuationMask.Texel](repeating: .zero, count: width * height)
        for y in 15..<18 {
            for x in 8..<41 {
                mask[y * width + x] = LightAttenuationMask.Texel(1, 0, 0, 0)
            }
        }

        let light = GPULight(
            positionRadius: SIMD4<Float>(0, 16, 64, 1), // casts occlusion, radius covers grid
            colorIntensity: SIMD4<Float>(1, 1, 1, 1),
            shadowSoftness: 0 // single centre ray
        )
        let lights = [light]

        let lists = LightTileLists(lights: lights, width: width, height: height)
        let glint = LightGlintMask.empty(width: width, height: height)

        // CPU reference
        let cpu = LightingPass.lightMap(
            packedLights: lights,
            attenuationMask: mask,
            glintMask: glint,
            width: width,
            height: height
        )

        // GPU
        let gpu = try kernel.run(
            lights: lights, tileLists: lists, mask: mask, glint: glint, width: width, height: height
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

    /// Threadgroup parity: the shipping kernel dispatched with 16x8 and 16x1
    /// threadgroups matches the CPU, so the result does not depend on the
    /// threadgroup shape `threadgroupSize` picks for a device.
    func testThreadgroupParity() throws {
        let device = try LightingMetalHarness.device()
        let kernel = try LightingMetalHarness.Kernel(device: device)

        // Simple 64x32 grid with horizontal attenuation block (same as early-exit test)
        // for clean, deterministic parity verification.
        let width = 64
        let height = 32
        var mask = [LightAttenuationMask.Texel](repeating: .zero, count: width * height)
        for y in 15..<18 {
            for x in 8..<40 {
                mask[y * width + x] = LightAttenuationMask.Texel(1, 0, 0, 0)
            }
        }
        let light = GPULight(
            positionRadius: SIMD4<Float>(0, 16, 64, 1),
            colorIntensity: SIMD4<Float>(1, 1, 1, 1),
            shadowSoftness: 0
        )
        let lights = [light]
        let lists = LightTileLists(lights: lights, width: width, height: height)
        let glint = LightGlintMask.empty(width: width, height: height)

        let cpu = LightingPass.lightMap(
            packedLights: lights,
            attenuationMask: mask,
            glintMask: glint,
            width: width,
            height: height
        )

        let threadgroup16x8 = MTLSize(width: 16, height: 8, depth: 1)
        let gpu16x8 = try kernel.run(
            lights: lights, tileLists: lists, mask: mask, glint: glint, width: width, height: height,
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

        let threadgroup16x1 = MTLSize(width: 16, height: 1, depth: 1)
        let gpu16x1 = try kernel.run(
            lights: lights, tileLists: lists, mask: mask, glint: glint, width: width, height: height,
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
            glintMask: fixture.glintMask,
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
            glintMask: fixture.glintMask,
            width: fixture.width,
            height: fixture.height
        )

        // SHA-256 digests of the tinted light model (`MaterialOptics`), seed
        // 0x123456789ABCDEF0 for cave/lava, seed 0x5EED_7117 for seeded. Tinted
        // texels per scene: fixture and seeded, the water pool and ice column;
        // cave, 104 ice, 15 acid, 13 slime, 9 oil, 3 crystal, 1 blood, 1 magic
        // liquid; lava, the cave's (11 slime, 2 oil, no crystal or blood)
        // plus 2880 lava. Fixture and seeded also carry the water glint on the pool's
        // rim; cave and lava hold no water. Emitting texels carry the
        // self-light floor: the cave's magic liquid, and in lava also the 2880
        // lava texels. Cave and lava also carry the idle witch's wand light
        // beside the player light.
        // Update these when the light model or a scene changes.
        let expectedDigests: [(name: String, bytes: [UInt8], digest: String)] = [
            ("fixture", fixtureCPU, "9c616d4722ebd604b6883cf81106980a54571d06209107946a3ab0c18cc21925"),
            ("cave", caveCPU, "1bfe603384130eeb42f3a5035b5185e760f0d5817eef6097f6141ad0c9185ae9"),
            ("lava", lavaCPU, "c35a13836c2ee0112b28bed9c2df349bc6e97ffbbb5999b992137176838d127e"),
            ("seeded", seededCPU, "fc471e969da699c6a7f050c1e7389ad9b91305669d5d6d3dfef2fa148dada493")
        ]

        for (name, bytes, expected) in expectedDigests {
            let digest = SHA256.hash(data: bytes).compactMap { String(format: "%02x", $0) }.joined()
            XCTAssertEqual(digest, expected, "Golden digest mismatch for \(name)")
            print("LIGHTING_GOLDEN \(name)=\(digest)")
        }
    }
}

/// Opt-in lighting benchmark (NOIRPX_BENCHMARK=1) on the 427 x 240 cave frame
/// (a 1920 x 1080 drawable)
/// and on the same cave with a 120 x 24 lava block: tile-list build, CPU
/// attenuation mask, CPU light map end to end and from packed lights, and the
/// shipping Metal kernel. "culled" uses the tile lists; "unculled" is the same
/// code with every light listed in every tile. Per scene the shipping
/// configuration runs once alone ("consecutive"), then the GPU variants run
/// interleaved: tile lists, every light, both again with shadow rays disabled
/// ("noray": every light's occlusion flag cleared, lists unchanged), and tile
/// lists with threadExecutionWidth x 4 threadgroups ("tew4"). The cave then runs
/// the bimodality patterns, in this order:
/// A: shipping alone, consecutive.
/// B: shipping and historical all-lights, the first of each pair swapped every round.
/// C: shipping, then historical all-lights at 32 x 4.
/// D: shipping, with an untimed no-ray dispatch after each.
/// E: as B with the tinted all-lights kernel.
/// The test asserts no timings. NOIRPX_BENCHMARK_GATE=1, which the full gate
/// sets, takes one sample and no warm-ups per timing here and four rounds in
/// the emitter merge benchmark: its timing lines are not samples to compare.
final class LightingBenchmarkTests: XCTestCase {
    static let gateRun = ProcessInfo.processInfo.environment["NOIRPX_BENCHMARK_GATE"] == "1"

    static func samples(_ full: Int) -> Int { gateRun ? 1 : full }

    static func warmups(_ full: Int) -> Int { gateRun ? 0 : full }

    /// The all-lights loop kernel, verbatim from commits affd0f20 and 578ad32d
    /// (same source file), with only the lightCount binding moved from buffer(1)
    /// to buffer(3) and the interpolated constants written out. It reads depth
    /// attenuation only, so it does none of the tint work.
    private static let allLightsKernelSource: String = """
    #include <metal_stdlib>
    using namespace metal;

    constant float NOIRPX_MAX_BRIGHTNESS = 1.0f;
    constant float NOIRPX_MAX_EFFECTIVE_DEPTH = 31.60696f;
    constant float NOIRPX_RAY_INFINITY = 1e30f;
    constant int NOIRPX_SHADOW_SAMPLE_COUNT = 4;
    constant float2 NOIRPX_SHADOW_DISC[4] = {
        float2(0.3535533905932738f, 0.0f),
        float2(-0.451544375875096f, 0.4136516367857983f),
        float2(0.06911610404911818f, -0.7875423570583817f),
        float2(0.5691424396454711f, 0.7423455283049809f)
    };

    struct GPULight {
        float4 positionRadius;
        float4 colorIntensity;
        float shadowSoftness;
        float padding0;
        float padding1;
        float padding2;
    };

    // Lit composite: the light map brightens the base colour up to its own
    // value (times NOIRPX_MAX_BRIGHTNESS); it never adds light on top of it.
    float3 noirpxLit(float3 base, float3 light, float ambient) {
        return base * clamp(ambient + light, 0.0f, NOIRPX_MAX_BRIGHTNESS);
    }

    float noirpxTransmission(float effectiveDepth) {
        if (effectiveDepth >= NOIRPX_MAX_EFFECTIVE_DEPTH) {
            return 0.0f;
        }
        return 1.0f / (1.0f + effectiveDepth * effectiveDepth);
    }

    float noirpxPointLightFalloff(float distanceSquared, float radius) {
        if (distanceSquared <= radius * radius) {
            return 1.0f;
        }
        float remaining = (radius * 2.0f - sqrt(distanceSquared)) / radius;
        return remaining * remaining * (3.0f - 2.0f * remaining);
    }

    // Grid walk from `origin` to the centre of `targetCell`, summing
    // pathLength * (1 / lightPenetrationDepth) per cell. Mirrors
    // LightingPass.rayTransmission operation for operation.
    float noirpxRayTransmission(
        float2 origin,
        int2 targetCell,
        int2 lightCell,
        texture2d<float, access::read> attenuation
    ) {
        int gridWidth = int(attenuation.get_width());
        int gridHeight = int(attenuation.get_height());
        float endX = float(targetCell.x) + 0.5f;
        float endY = float(targetCell.y) + 0.5f;
        float deltaX = endX - origin.x;
        float deltaY = endY - origin.y;
        float rayLength = sqrt(deltaX * deltaX + deltaY * deltaY);
        int cellX = int(floor(origin.x));
        int cellY = int(floor(origin.y));
        int stepX = deltaX > 0.0f ? 1 : (deltaX < 0.0f ? -1 : 0);
        int stepY = deltaY > 0.0f ? 1 : (deltaY < 0.0f ? -1 : 0);
        float tDeltaX = stepX != 0 ? rayLength / abs(deltaX) : NOIRPX_RAY_INFINITY;
        float tDeltaY = stepY != 0 ? rayLength / abs(deltaY) : NOIRPX_RAY_INFINITY;
        float tMaxX = stepX > 0 ? (float(cellX) + 1.0f - origin.x) * tDeltaX
            : (stepX < 0 ? (origin.x - float(cellX)) * tDeltaX : NOIRPX_RAY_INFINITY);
        float tMaxY = stepY > 0 ? (float(cellY) + 1.0f - origin.y) * tDeltaY
            : (stepY < 0 ? (origin.y - float(cellY)) * tDeltaY : NOIRPX_RAY_INFINITY);
        int maxSteps = abs(targetCell.x - cellX) + abs(targetCell.y - cellY) + 2;
        float travelled = 0.0f;
        float depth = 0.0f;
        for (int stepIndex = 0; stepIndex <= maxSteps; ++stepIndex) {
            float tExit = min(min(tMaxX, tMaxY), rayLength);
            bool isLightCell = cellX == lightCell.x && cellY == lightCell.y;
            bool insideGrid = cellX >= 0 && cellY >= 0 && cellX < gridWidth && cellY < gridHeight;
            if (!isLightCell && insideGrid) {
                depth += (tExit - travelled) * attenuation.read(uint2(uint(cellX), uint(cellY))).r;
                if (depth >= NOIRPX_MAX_EFFECTIVE_DEPTH) {
                    return 0.0f;
                }
            }
            if (tExit >= rayLength) {
                break;
            }
            bool moveX = tMaxX <= tMaxY;
            bool moveY = tMaxY <= tMaxX;
            travelled = tExit;
            cellX += moveX ? stepX : 0;
            cellY += moveY ? stepY : 0;
            tMaxX += moveX ? tDeltaX : 0.0f;
            tMaxY += moveY ? tDeltaY : 0.0f;
        }
        return noirpxTransmission(depth);
    }

    // Soft shadow: the average transmission of rays cast from a fixed Vogel
    // disc of radius shadowSoftness around the light centre.
    float noirpxShadowTransmission(
        GPULight light,
        int2 targetCell,
        texture2d<float, access::read> attenuation
    ) {
        int2 lightCell = int2(light.positionRadius.xy);
        float2 lightCentre = light.positionRadius.xy + 0.5f;
        float softness = light.shadowSoftness;
        if (softness <= 0.0f) {
            return noirpxRayTransmission(lightCentre, targetCell, lightCell, attenuation);
        }
        float transmissionSum = 0.0f;
        for (int sampleIndex = 0; sampleIndex < NOIRPX_SHADOW_SAMPLE_COUNT; ++sampleIndex) {
            float2 origin = float2(
                lightCentre.x + NOIRPX_SHADOW_DISC[sampleIndex].x * softness,
                lightCentre.y + NOIRPX_SHADOW_DISC[sampleIndex].y * softness
            );
            transmissionSum += noirpxRayTransmission(origin, targetCell, lightCell, attenuation);
        }
        return transmissionSum / float(NOIRPX_SHADOW_SAMPLE_COUNT);
    }

    kernel void lightingCompute(
        texture2d<float, access::write> output [[texture(0)]],
        texture2d<float, access::read> attenuation [[texture(1)]],
        constant GPULight *lights [[buffer(0)]],
        constant uint &lightCount [[buffer(\(LightingMetalHarness.Kernel.lightCountBufferIndex))]],
        uint2 position [[thread_position_in_grid]]
    ) {
        if (position.x >= output.get_width() || position.y >= output.get_height()) {
            return;
        }
        float3 accumulated = float3(0.0f);
        int2 targetCell = int2(position);
        float2 targetPoint = float2(position);
        for (uint lightIndex = 0; lightIndex < lightCount; ++lightIndex) {
            GPULight light = lights[lightIndex];
            float2 delta = targetPoint - light.positionRadius.xy;
            float distanceSquared = dot(delta, delta);
            float radius = light.positionRadius.z;
            float outerRadius = radius * 2.0f;
            if (distanceSquared >= outerRadius * outerRadius) {
                continue;
            }
            float transmission = 1.0f;
            if (light.positionRadius.w > 0.5f) {
                transmission = noirpxShadowTransmission(light, targetCell, attenuation);
                if (transmission <= 0.0f) {
                    continue;
                }
            }
            float falloff = noirpxPointLightFalloff(distanceSquared, radius);
            accumulated += light.colorIntensity.rgb * (light.colorIntensity.a * falloff * transmission);
        }
        float3 color = clamp(accumulated, 0.0f, 1.0f);
        float alpha = any(color > 0.0f) ? 1.0f : 0.0f;
        output.write(float4(color, alpha), position);
    }
    """

    /// The shipping kernel source with only its tile-list loop replaced by a
    /// loop over every light, so it does the same tint work. Fails the test when
    /// the shipping source no longer holds the replaced text.
    private static func tintedAllLightsKernelSource() throws -> String {
        let replacements = [
            (
                "uint entry = tileLightOffsets[tileIndex]; entry < listEnd; ++entry",
                "uint lightIndex = 0; lightIndex < lightCount; ++lightIndex"
            ),
            ("lights[tileLightIndices[entry]]", "lights[lightIndex]"),
            (
                "uint2 position [[thread_position_in_grid]]",
                "constant uint &lightCount [[buffer(\(LightingMetalHarness.Kernel.lightCountBufferIndex))]],\n"
                    + "    uint2 position [[thread_position_in_grid]]"
            )
        ]
        var source = LightingShaderSource.metal
        for (shipping, allLights) in replacements {
            let range = try XCTUnwrap(source.range(of: shipping), "shipping kernel no longer holds: \(shipping)")
            source.replaceSubrange(range, with: allLights)
        }
        return source
    }

    func testLightingPassTimings() throws {
        guard ProcessInfo.processInfo.environment["NOIRPX_BENCHMARK"] == "1" else {
            throw XCTSkip("Set NOIRPX_BENCHMARK=1 to run the lighting benchmark.")
        }
        let device = try LightingMetalHarness.device()
        let kernel = try LightingMetalHarness.Kernel(device: device)
        let tew4 = MTLSize(width: kernel.pipeline.threadExecutionWidth, height: 4, depth: 1)
        for scene in ["cave", "lava"] {
            let loadStart = Self.loadAverage()
            let frame = try LightingCaveScene(withLavaBlock: scene == "lava", drawableWidth: 1920, drawableHeight: 1080)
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
                _ = frame.lightMasks
            }
            let lightMapMilliseconds = Self.median(warmups: 2, runs: 10) {
                _ = frame.lightMap()
            }
            let masks = frame.lightMasks
            let mask = masks.attenuation
            let glint = masks.glint
            let culledCPUMilliseconds = Self.median(warmups: 2, runs: 10) {
                _ = LightingPass.lightMap(
                    packedLights: packed, tileLists: culledLists, attenuationMask: mask, glintMask: glint,
                    width: width, height: height
                )
            }
            let unculledCPUMilliseconds = Self.median(warmups: 2, runs: 10) {
                _ = LightingPass.lightMap(
                    packedLights: packed, tileLists: unculledLists, attenuationMask: mask, glintMask: glint,
                    width: width, height: height
                )
            }
            let variants: [(lights: [GPULight], lists: LightTileLists, threadgroup: MTLSize?, label: String)] = [
                (packed, culledLists, nil, "culled"),           // shipping: tile lists
                (packed, unculledLists, nil, "unculled"),       // every light in every tile
                (noRay, culledLists, nil, "culled_noray"),      // no shadow rays
                (noRay, unculledLists, nil, "unculled_noray"),  // no culling, no shadow rays
                (packed, culledLists, tew4, "culled_tew4")      // TEW4 threadgroup
            ]

            // Shipping configuration alone, 5 warm-ups then 30 consecutive
            // dispatches right after the CPU timings: the procedure of a
            // single-kernel measurement. Interleaving the near-idle no-ray
            // variants may change the GPU clock state for the short cave
            // dispatches (not measured); this run repeats the single-kernel
            // procedure for a like-for-like comparison.
            var consecutiveSamples: [(idx: Int, ms: Double, valid: Bool)] = []
            let consecutiveWarmups = Self.warmups(5)
            for run in 0..<(consecutiveWarmups + Self.samples(30)) {
                let result = try kernel.run(
                    lights: packed, tileLists: culledLists, mask: mask, glint: glint, width: width, height: height
                )
                if run >= consecutiveWarmups {
                    let valid = result.gpuStartTime != 0 && result.gpuEndTime != 0
                    consecutiveSamples.append((run - consecutiveWarmups, valid ? result.milliseconds : -1, valid))
                }
            }

            // Warm up all variants
            for variant in variants.indices {
                for _ in 0..<Self.warmups(5) {
                    let (lights, lists, threadgroup, _) = variants[variant]
                    _ = try kernel.run(
                        lights: lights, tileLists: lists, mask: mask, glint: glint, width: width, height: height,
                        threadgroup: threadgroup
                    )
                }
            }

            // Collect per-sample GPU times for all variants (30 samples each)
            var allSamples = [[(idx: Int, ms: Double, valid: Bool)]](repeating: [], count: variants.count)
            for run in 0..<Self.samples(30) {
                for variant in variants.indices {
                    let (lights, lists, threadgroup, label) = variants[variant]
                    let result = try kernel.run(
                        lights: lights, tileLists: lists, mask: mask, glint: glint, width: width, height: height,
                        threadgroup: threadgroup
                    )
                    let valid = result.gpuStartTime != 0 && result.gpuEndTime != 0
                    let ms = valid ? result.milliseconds : -1
                    allSamples[variant].append((run, ms, valid))
                    // Print per-sample line for cave variants
                    if scene == "cave" {
                        print("LIGHTING_BENCH_SAMPLE scene=\(scene) variant=\(label) idx=\(run) ms=\(String(format: "%.3f", ms))")
                    }
                }
            }

            // Print histograms and modes for cave variants
            if scene == "cave" {
                for variant in variants.indices {
                    let (_, _, _, label) = variants[variant]
                    emitVariantStats(variant: label, samples: allSamples[variant])
                }
            }

            // Sort for p50/max calculations (guard against empty valid arrays)
            let gpu = allSamples.map { $0.filter { $0.valid }.map { $0.ms }.sorted() }
            func p50(_ variant: Int) -> Double {
                let validSamples = gpu[variant]
                return validSamples.isEmpty ? -1 : validSamples[validSamples.count / 2]
            }
            func maximum(_ variant: Int) -> Double {
                let validSamples = gpu[variant]
                return validSamples.isEmpty ? -1 : validSamples[validSamples.count - 1]
            }
            func ratio(_ num: Int, _ denom: Int) -> String {
                let n = p50(num), d = p50(denom)
                return (n > 0 && d > 0) ? String(format: "%.3f", n / d) : "-1"
            }

            // Printed here so nothing runs between the consecutive dispatches
            if scene == "cave" {
                for sample in consecutiveSamples {
                    print("LIGHTING_BENCH_SAMPLE scene=\(scene) variant=gpu_culled_consecutive idx=\(sample.idx) ms=\(String(format: "%.3f", sample.ms))")
                }
                emitVariantStats(variant: "gpu_culled_consecutive", samples: consecutiveSamples)
            }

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
                    + " glint_surface_texels=\(glint.filter { LightGlintMask.flags($0) & LightGlintMask.surfaceFlag != 0 }.count)"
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
                    + " gpu_culled_consecutive_ms_p50=\(Self.format(p50From(consecutiveSamples))) gpu_culled_consecutive_ms_max=\(Self.format(maxFrom(consecutiveSamples)))"
                    + " gpu_culled_ms_p50=\(Self.format(p50(0))) gpu_culled_ms_max=\(Self.format(maximum(0)))"
                    + " gpu_unculled_ms_p50=\(Self.format(p50(1))) gpu_unculled_ms_max=\(Self.format(maximum(1)))"
                    + " gpu_culled_noray_ms_p50=\(Self.format(p50(2)))"
                    + " gpu_unculled_noray_ms_p50=\(Self.format(p50(3)))"
                    + " gpu_culled_tew4_ms_p50=\(Self.format(p50(4))) gpu_culled_tew4_ms_max=\(Self.format(maximum(4)))"
                    + " gpu_culled_over_unculled=\(ratio(0, 1))"
            )

            // ===== BIMODAL PATTERNS (cave only) =====
            if scene == "cave" {
                let shippingKernel = try LightingMetalHarness.Kernel(device: device)
                // Shipping threadgroup (16×h) for patterns A, B, D, E
                let shippingThreadgroup = shippingKernel.threadgroup
                // 32×4 threadgroup for pattern C (historical all-lights config)
                let allLightsThreadgroup32x4 = MTLSize(width: 32, height: 4, depth: 1)
                let allLightsKernel = try LightingMetalHarness.Kernel(
                    device: device, source: Self.allLightsKernelSource, threadgroup: shippingThreadgroup
                )
                let tintedAllLightsKernel = try LightingMetalHarness.Kernel(
                    device: device, source: Self.tintedAllLightsKernelSource(), threadgroup: shippingThreadgroup
                )
                try assertAllLightsKernelsMatchShipping(
                    shippingKernel: shippingKernel,
                    allLightsKernel: allLightsKernel,
                    tintedAllLightsKernel: tintedAllLightsKernel,
                    packed: packed,
                    culledLists: culledLists,
                    mask: mask,
                    glint: glint,
                    width: width,
                    height: height
                )

                // Pattern A: shipping only, 30 consecutive timed (5 warm)
                try runPatternA(
                    shippingKernel: shippingKernel,
                    packed: packed,
                    culledLists: culledLists,
                    mask: mask,
                    glint: glint,
                    width: width,
                    height: height,
                    shippingThreadgroup: shippingThreadgroup
                )

                // Pattern B: shipping and historical all-lights alternating, both at 16×h
                try runAlternatingPair(
                    pattern: "B",
                    shippingKernel: shippingKernel,
                    allLightsKernel: allLightsKernel,
                    allLightsVariant: "all-lights",
                    packed: packed,
                    culledLists: culledLists,
                    mask: mask,
                    glint: glint,
                    width: width,
                    height: height,
                    shippingThreadgroup: shippingThreadgroup
                )

                // Pattern C: shipping ↔ all-lights interleaved, 30 rounds, all-lights at 32×4
                try runPatternC(
                    shippingKernel: shippingKernel,
                    allLightsKernel: allLightsKernel,
                    packed: packed,
                    culledLists: culledLists,
                    mask: mask,
                    glint: glint,
                    width: width,
                    height: height,
                    shippingThreadgroup: shippingThreadgroup,
                    allLightsThreadgroup32x4: allLightsThreadgroup32x4,
                    lightCount: packed.count
                )

                // Pattern D: shipping, no-ray gap, shipping, no-ray gap... at 16×h
                try runPatternD(
                    shippingKernel: shippingKernel,
                    packed: packed,
                    culledLists: culledLists,
                    noRay: noRay,
                    mask: mask,
                    glint: glint,
                    width: width,
                    height: height,
                    shippingThreadgroup: shippingThreadgroup
                )

                // Pattern E: as B with the tinted all-lights kernel, the same-work comparison
                try runAlternatingPair(
                    pattern: "E",
                    shippingKernel: shippingKernel,
                    allLightsKernel: tintedAllLightsKernel,
                    allLightsVariant: "tinted-all-lights",
                    packed: packed,
                    culledLists: culledLists,
                    mask: mask,
                    glint: glint,
                    width: width,
                    height: height,
                    shippingThreadgroup: shippingThreadgroup
                )
            }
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

    /// Correct output before any timing: the tinted all-lights kernel writes
    /// the shipping bytes, and the historical one, which reads no tint and no
    /// glint, stays within the parity tests' 2/255 of the shipping kernel on
    /// the same mask with the tint cleared and an empty glint mask.
    private func assertAllLightsKernelsMatchShipping(
        shippingKernel: LightingMetalHarness.Kernel,
        allLightsKernel: LightingMetalHarness.Kernel,
        tintedAllLightsKernel: LightingMetalHarness.Kernel,
        packed: [GPULight],
        culledLists: LightTileLists,
        mask: [LightAttenuationMask.Texel],
        glint: [LightGlintMask.Texel],
        width: Int,
        height: Int
    ) throws {
        func bytes(
            _ kernel: LightingMetalHarness.Kernel,
            _ mask: [LightAttenuationMask.Texel],
            _ glint: [LightGlintMask.Texel],
            lightCount: Int? = nil
        ) throws -> [UInt8] {
            try kernel.run(
                lights: packed, tileLists: culledLists, mask: mask, glint: glint, width: width, height: height,
                lightCount: lightCount
            ).bytes
        }
        let shipping = try bytes(shippingKernel, mask, glint)
        let tinted = try bytes(tintedAllLightsKernel, mask, glint, lightCount: packed.count)
        let tintedDiffering = zip(shipping, tinted).filter { $0.0 != $0.1 }.count
        XCTAssertEqual(tinted.count, shipping.count)
        XCTAssertEqual(tintedDiffering, 0, "tinted all-lights kernel and shipping kernel differ")
        let untintedMask = mask.map { LightAttenuationMask.Texel($0.x, 0, 0, 0) }
        let noGlint = LightGlintMask.empty(width: width, height: height)
        let untintedShipping = try bytes(shippingKernel, untintedMask, noGlint)
        let historical = try bytes(allLightsKernel, untintedMask, noGlint, lightCount: packed.count)
        let historicalMaxDiff = zip(untintedShipping, historical).map { abs(Int($0.0) - Int($0.1)) }.max() ?? 255
        XCTAssertEqual(historical.count, untintedShipping.count)
        XCTAssertLessThanOrEqual(historicalMaxDiff, 2, "historical all-lights kernel differs from untinted shipping")
        let tintedTexels = mask.filter { $0.y > 0 || $0.z > 0 || $0.w > 0 }.count
        print(
            "LIGHTING_BIMODAL_CHECK tinted_all_lights_differing_bytes=\(tintedDiffering)"
                + " historical_all_lights_untinted_max_diff=\(historicalMaxDiff) tinted_texels=\(tintedTexels)"
        )
    }

    // Helper functions for safe p50/max from sample arrays
    private func p50From(_ samples: [(idx: Int, ms: Double, valid: Bool)]) -> Double {
        let valid = samples.filter { $0.valid }.map { $0.ms }.sorted()
        return valid.isEmpty ? -1 : valid[valid.count / 2]
    }
    private func maxFrom(_ samples: [(idx: Int, ms: Double, valid: Bool)]) -> Double {
        let valid = samples.filter { $0.valid }.map { $0.ms }.sorted()
        return valid.isEmpty ? -1 : valid[valid.count - 1]
    }

    // MARK: - Bimodal Pattern Implementations

    private func runPatternA(
        shippingKernel: LightingMetalHarness.Kernel,
        packed: [GPULight],
        culledLists: LightTileLists,
        mask: [LightAttenuationMask.Texel],
        glint: [LightGlintMask.Texel],
        width: Int,
        height: Int,
        shippingThreadgroup: MTLSize
    ) throws {
        let pattern = "A"
        let loadStart = Self.loadAverage()
        print("LIGHTING_BIMODAL_LOAD pattern=\(pattern) load_start=\(loadStart)")
        // 5 warm-up
        for _ in 0..<Self.warmups(5) {
            _ = try shippingKernel.run(
                lights: packed, tileLists: culledLists, mask: mask, glint: glint, width: width, height: height,
                threadgroup: shippingThreadgroup
            )
        }
        var samples: [(idx: Int, ms: Double, valid: Bool)] = []
        for idx in 0..<Self.samples(30) {
            let result = try shippingKernel.run(
                lights: packed, tileLists: culledLists, mask: mask, glint: glint, width: width, height: height,
                threadgroup: shippingThreadgroup
            )
            let valid = result.gpuStartTime != 0 && result.gpuEndTime != 0
            let ms = valid ? result.milliseconds : -1
            samples.append((idx, ms, valid))
            print("LIGHTING_BIMODAL pattern=\(pattern) variant=shipping idx=\(idx) ms=\(String(format: "%.3f", ms))")
        }

        // Emit in order: all _HIST, then all _MODES, then _PAIR (none), then _LOAD
        emitPatternSummaries(pattern: pattern, variantData: [("shipping", samples)], pairData: nil)
        let loadEnd = Self.loadAverage()
        print("LIGHTING_BIMODAL_LOAD pattern=\(pattern) load_end=\(loadEnd)")
    }

    /// Patterns B and E: 30 rounds of the shipping kernel and one all-lights
    /// kernel at the same threadgroup. Odd rounds dispatch the all-lights
    /// kernel first, so position in the pair favours neither.
    private func runAlternatingPair(
        pattern: String,
        shippingKernel: LightingMetalHarness.Kernel,
        allLightsKernel: LightingMetalHarness.Kernel,
        allLightsVariant: String,
        packed: [GPULight],
        culledLists: LightTileLists,
        mask: [LightAttenuationMask.Texel],
        glint: [LightGlintMask.Texel],
        width: Int,
        height: Int,
        shippingThreadgroup: MTLSize
    ) throws {
        let loadStart = Self.loadAverage()
        print("LIGHTING_BIMODAL_LOAD pattern=\(pattern) load_start=\(loadStart)")

        let kernels: [(variant: String, kernel: LightingMetalHarness.Kernel, lightCount: Int?)] = [
            ("shipping", shippingKernel, nil),
            (allLightsVariant, allLightsKernel, packed.count)
        ]
        var samples = [[(idx: Int, ms: Double, valid: Bool)]](repeating: [], count: kernels.count)

        // 5 warm-up each (interleaved)
        for _ in 0..<Self.warmups(5) {
            for entry in kernels {
                _ = try entry.kernel.run(
                    lights: packed, tileLists: culledLists, mask: mask, glint: glint, width: width, height: height,
                    threadgroup: shippingThreadgroup, lightCount: entry.lightCount
                )
            }
        }

        for idx in 0..<Self.samples(30) {
            for slot in idx.isMultiple(of: 2) ? [0, 1] : [1, 0] {
                let entry = kernels[slot]
                let result = try entry.kernel.run(
                    lights: packed, tileLists: culledLists, mask: mask, glint: glint, width: width, height: height,
                    threadgroup: shippingThreadgroup, lightCount: entry.lightCount
                )
                let valid = result.gpuStartTime != 0 && result.gpuEndTime != 0
                let ms = valid ? result.milliseconds : -1
                samples[slot].append((idx, ms, valid))
                print("LIGHTING_BIMODAL pattern=\(pattern) variant=\(entry.variant) idx=\(idx) ms=\(String(format: "%.3f", ms))")
            }
        }

        // Emit in order: all _HIST, then all _MODES, then _PAIR (clustered), then _LOAD
        emitPatternSummaries(
            pattern: pattern,
            variantData: kernels.indices.map { (kernels[$0].variant, samples[$0]) },
            pairData: nil
        )
        emitClusteredPairStats(pattern: pattern, shippingSamples: samples[0], allLightsSamples: samples[1])
        let loadEnd = Self.loadAverage()
        print("LIGHTING_BIMODAL_LOAD pattern=\(pattern) load_end=\(loadEnd)")
    }

    private func runPatternC(
        shippingKernel: LightingMetalHarness.Kernel,
        allLightsKernel: LightingMetalHarness.Kernel,
        packed: [GPULight],
        culledLists: LightTileLists,
        mask: [LightAttenuationMask.Texel],
        glint: [LightGlintMask.Texel],
        width: Int,
        height: Int,
        shippingThreadgroup: MTLSize,
        allLightsThreadgroup32x4: MTLSize,
        lightCount: Int
    ) throws {
        let pattern = "C"
        let loadStart = Self.loadAverage()
        print("LIGHTING_BIMODAL_LOAD pattern=\(pattern) load_start=\(loadStart)")

        var shippingSamples: [(idx: Int, ms: Double, valid: Bool)] = []
        var allLightsSamples: [(idx: Int, ms: Double, valid: Bool)] = []

        // 5 warm-up each (interleaved)
        for _ in 0..<Self.warmups(5) {
            _ = try shippingKernel.run(
                lights: packed, tileLists: culledLists, mask: mask, glint: glint, width: width, height: height,
                threadgroup: shippingThreadgroup
            )
            _ = try allLightsKernel.run(
                lights: packed, tileLists: culledLists, mask: mask, glint: glint, width: width, height: height,
                threadgroup: allLightsThreadgroup32x4, lightCount: lightCount
            )
        }

        for idx in 0..<Self.samples(30) {
            let shippingResult = try shippingKernel.run(
                lights: packed, tileLists: culledLists, mask: mask, glint: glint, width: width, height: height,
                threadgroup: shippingThreadgroup
            )
            let shippingValid = shippingResult.gpuStartTime != 0 && shippingResult.gpuEndTime != 0
            let shippingMs = shippingValid ? shippingResult.milliseconds : -1
            shippingSamples.append((idx, shippingMs, shippingValid))
            print("LIGHTING_BIMODAL pattern=\(pattern) variant=shipping idx=\(idx) ms=\(String(format: "%.3f", shippingMs))")

            let allLightsResult = try allLightsKernel.run(
                lights: packed, tileLists: culledLists, mask: mask, glint: glint, width: width, height: height,
                threadgroup: allLightsThreadgroup32x4, lightCount: lightCount
            )
            let allLightsValid = allLightsResult.gpuStartTime != 0 && allLightsResult.gpuEndTime != 0
            let allLightsMs = allLightsValid ? allLightsResult.milliseconds : -1
            allLightsSamples.append((idx, allLightsMs, allLightsValid))
            print("LIGHTING_BIMODAL pattern=\(pattern) variant=all-lights idx=\(idx) ms=\(String(format: "%.3f", allLightsMs))")
        }

        // Emit in order: all _HIST, then all _MODES, then _PAIR, then _LOAD (Pattern C must emit _PAIR)
        emitPatternSummaries(pattern: pattern, variantData: [
            ("shipping", shippingSamples),
            ("all-lights", allLightsSamples)
        ], pairData: (shippingSamples, allLightsSamples))
        let loadEnd = Self.loadAverage()
        print("LIGHTING_BIMODAL_LOAD pattern=\(pattern) load_end=\(loadEnd)")
    }

    private func runPatternD(
        shippingKernel: LightingMetalHarness.Kernel,
        packed: [GPULight],
        culledLists: LightTileLists,
        noRay: [GPULight],
        mask: [LightAttenuationMask.Texel],
        glint: [LightGlintMask.Texel],
        width: Int,
        height: Int,
        shippingThreadgroup: MTLSize
    ) throws {
        let pattern = "D"
        let loadStart = Self.loadAverage()
        print("LIGHTING_BIMODAL_LOAD pattern=\(pattern) load_start=\(loadStart)")

        // 5 warm-up (shipping + no-ray gap)
        for _ in 0..<Self.warmups(5) {
            _ = try shippingKernel.run(
                lights: packed, tileLists: culledLists, mask: mask, glint: glint, width: width, height: height,
                threadgroup: shippingThreadgroup
            )
            _ = try shippingKernel.run(
                lights: noRay, tileLists: culledLists, mask: mask, glint: glint, width: width, height: height,
                threadgroup: shippingThreadgroup
            )
        }

        var samples: [(idx: Int, ms: Double, valid: Bool)] = []
        for idx in 0..<Self.samples(30) {
            let shippingResult = try shippingKernel.run(
                lights: packed, tileLists: culledLists, mask: mask, glint: glint, width: width, height: height,
                threadgroup: shippingThreadgroup
            )
            let shippingValid = shippingResult.gpuStartTime != 0 && shippingResult.gpuEndTime != 0
            let shippingMs = shippingValid ? shippingResult.milliseconds : -1
            samples.append((idx, shippingMs, shippingValid))
            print("LIGHTING_BIMODAL pattern=\(pattern) variant=shipping idx=\(idx) ms=\(String(format: "%.3f", shippingMs))")

            // Untimed no-ray gap dispatch
            _ = try shippingKernel.run(
                lights: noRay, tileLists: culledLists, mask: mask, glint: glint, width: width, height: height,
                threadgroup: shippingThreadgroup
            )
        }

        // Emit in order: all _HIST, then all _MODES, then _PAIR (none), then _LOAD
        emitPatternSummaries(pattern: pattern, variantData: [("shipping", samples)], pairData: nil)
        let loadEnd = Self.loadAverage()
        print("LIGHTING_BIMODAL_LOAD pattern=\(pattern) load_end=\(loadEnd)")
    }

    private func emitVariantStats(variant: String, samples: [(idx: Int, ms: Double, valid: Bool)]) {
        print(histogramParts(label: "LIGHTING_BENCH_HIST variant=\(variant)", samples: samples))
        print(modesParts(label: "LIGHTING_BENCH_MODES variant=\(variant)", samples: samples))
    }

    // Compute histogram parts for a variant (returns string, doesn't print)
    private func histogramParts(label: String, samples: [(idx: Int, ms: Double, valid: Bool)]) -> String {
        let validSamples = samples.filter { $0.valid }.map { $0.ms }.sorted()
        if validSamples.isEmpty {
            return "\(label) buckets=0.5ms (no valid samples)"
        }
        let minVal = validSamples.first!
        let maxVal = validSamples.last!
        let bucketSize = 0.5
        let startBucket = floor(minVal / bucketSize) * bucketSize
        let endBucket = ceil(maxVal / bucketSize) * bucketSize
        var buckets: [Double: Int] = [:]
        var bucketKeys: [Double] = []
        var bucket = startBucket
        while bucket <= endBucket {
            buckets[bucket] = 0
            bucketKeys.append(bucket)
            bucket += bucketSize
        }
        for ms in validSamples {
            let bucketKey = floor(ms / bucketSize) * bucketSize
            buckets[bucketKey, default: 0] += 1
        }
        var histParts: [String] = []
        for key in bucketKeys {
            let count = buckets[key] ?? 0
            if count > 0 {
                let upper = key + bucketSize
                histParts.append("[\(String(format: "%.1f", key))-\(String(format: "%.1f", upper)))=\(count)")
            }
        }
        return "\(label) buckets=0.5ms \(histParts.joined(separator: " "))"
    }

    // Compute modes parts for a variant (returns string, doesn't print)
    private func modesParts(label: String, samples: [(idx: Int, ms: Double, valid: Bool)]) -> String {
        let validSamples = samples.filter { $0.valid }.map { $0.ms }
        let le8ms = validSamples.filter { $0 <= 8.0 }.count
        let ge10ms = validSamples.filter { $0 >= 10.0 }.count
        let other = validSamples.count - le8ms - ge10ms
        return "\(label) le8ms=\(le8ms) ge10ms=\(ge10ms) other=\(other)"
    }

    // Emit all summaries for a pattern in correct order: all _HIST, then all _MODES, then _PAIR, then _LOAD
    private func emitPatternSummaries(pattern: String, variantData: [(variant: String, samples: [(idx: Int, ms: Double, valid: Bool)])], pairData: (shippingSamples: [(idx: Int, ms: Double, valid: Bool)], allLightsSamples: [(idx: Int, ms: Double, valid: Bool)])?) {
        // Emit all _HIST
        for data in variantData {
            print(histogramParts(label: "LIGHTING_BIMODAL_HIST pattern=\(pattern) variant=\(data.variant)", samples: data.samples))
        }
        // Emit all _MODES
        for data in variantData {
            print(modesParts(label: "LIGHTING_BIMODAL_MODES pattern=\(pattern) variant=\(data.variant)", samples: data.samples))
        }
        // Emit _PAIR if present
        if let pair = pairData {
            emitPairStats(pattern: pattern, shippingSamples: pair.shippingSamples, allLightsSamples: pair.allLightsSamples)
        }
        // _LOAD is emitted by caller after this
    }

    // Per-cluster medians for the Pattern B and E pair comparisons - pair by dispatch index, classify into timing bands, compute delta only for same-band pairs
    private func emitClusteredPairStats(pattern: String, shippingSamples: [(idx: Int, ms: Double, valid: Bool)], allLightsSamples: [(idx: Int, ms: Double, valid: Bool)]) {
        // Pair by dispatch index (one shipping and one all-lights dispatch per round)
        var lowDeltas: [Double] = []
        var highDeltas: [Double] = []
        for i in 0..<min(shippingSamples.count, allLightsSamples.count) {
            let s = shippingSamples[i]
            let a = allLightsSamples[i]
            guard s.valid, a.valid else { continue }
            let sMs = s.ms
            let aMs = a.ms
            // Classify both into low (≤8ms) or high (≥10ms) cluster
            let sLow = sMs <= 8.0
            let sHigh = sMs >= 10.0
            let aLow = aMs <= 8.0
            let aHigh = aMs >= 10.0
            // Only compute delta when both are in the same cluster
            if sLow && aLow {
                lowDeltas.append(sMs - aMs)
            } else if sHigh && aHigh {
                highDeltas.append(sMs - aMs)
            }
        }
        let lowCount = lowDeltas.count
        let lowSlower = lowDeltas.filter { $0 > 0 }.count
        let highSlower = highDeltas.filter { $0 > 0 }.count
        let highCount = highDeltas.count
        let lowMedian = lowDeltas.isEmpty ? -1 : lowDeltas.sorted()[lowDeltas.count / 2]
        let highMedian = highDeltas.isEmpty ? -1 : highDeltas.sorted()[highDeltas.count / 2]
        // Overall medians for reference
        let shippingValid = shippingSamples.filter { $0.valid }.map { $0.ms }.sorted()
        let allLightsValid = allLightsSamples.filter { $0.valid }.map { $0.ms }.sorted()
        let shippingMedian = shippingValid.isEmpty ? -1 : shippingValid[shippingValid.count / 2]
        let allLightsMedian = allLightsValid.isEmpty ? -1 : allLightsValid[allLightsValid.count / 2]
        let overallDelta = (shippingMedian >= 0 && allLightsMedian >= 0) ? shippingMedian - allLightsMedian : -1
        // Print signed deltas; only use -1 sentinel when there are NO samples in that cluster
        let shippingMedianStr = shippingMedian >= 0 ? String(format: "%.3f", shippingMedian) : "-1"
        let allLightsMedianStr = allLightsMedian >= 0 ? String(format: "%.3f", allLightsMedian) : "-1"
        let overallDeltaStr = (shippingMedian >= 0 && allLightsMedian >= 0) ? String(format: "%.3f", overallDelta) : "-1"
        let lowDeltaStr = lowCount > 0 ? String(format: "%.3f", lowMedian) : "-1"
        let highDeltaStr = highCount > 0 ? String(format: "%.3f", highMedian) : "-1"
        print("LIGHTING_BIMODAL_PAIR pattern=\(pattern) shipping_median=\(shippingMedianStr) all_lights_median=\(allLightsMedianStr) delta_ms=\(overallDeltaStr) low_count=\(lowCount) low_delta=\(lowDeltaStr) low_slower=\(lowSlower) high_count=\(highCount) high_delta=\(highDeltaStr) high_slower=\(highSlower)")
    }

    private func emitPairStats(pattern: String, shippingSamples: [(idx: Int, ms: Double, valid: Bool)], allLightsSamples: [(idx: Int, ms: Double, valid: Bool)]) {
        let shippingValid = shippingSamples.filter { $0.valid }.map { $0.ms }.sorted()
        let allLightsValid = allLightsSamples.filter { $0.valid }.map { $0.ms }.sorted()
        if shippingValid.isEmpty || allLightsValid.isEmpty {
            print("LIGHTING_BIMODAL_PAIR pattern=\(pattern) shipping_median=-1 all_lights_median=-1 delta_ms=-1")
            return
        }
        let shippingMedian = shippingValid[shippingValid.count / 2]
        let allLightsMedian = allLightsValid[allLightsValid.count / 2]
        let delta = shippingMedian - allLightsMedian
        print("LIGHTING_BIMODAL_PAIR pattern=\(pattern) shipping_median=\(String(format: "%.3f", shippingMedian)) all_lights_median=\(String(format: "%.3f", allLightsMedian)) delta_ms=\(String(format: "%.3f", delta))")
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
    static func loadAverage() -> String {
        var loads = [Double](repeating: 0, count: 3)
        guard getloadavg(&loads, 3) == 3 else { return "unavailable" }
        return loads.map { String(format: "%.2f", $0) }.joined(separator: "/")
    }

    static func median(warmups: Int, runs: Int, _ body: () -> Void) -> Double {
        for _ in 0..<Self.warmups(warmups) { body() }
        var samples: [Double] = []
        for _ in 0..<Self.samples(runs) {
            let start = DispatchTime.now().uptimeNanoseconds
            body()
            samples.append(Double(DispatchTime.now().uptimeNanoseconds - start) / 1_000_000)
        }
        return samples.sorted()[samples.count / 2]
    }

    static func format(_ value: Double) -> String {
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
        /// The shipping kernel takes `LightingShaderSource.threadgroupSize`.
        let threadgroup: MTLSize

        /// Compiles the shipping `LightingShaderSource.metal`.
        init(device: MTLDevice) throws {
            self.device = device
            let library = try device.makeLibrary(source: LightingShaderSource.metal, options: nil)
            let function = try XCTUnwrap(library.makeFunction(name: LightingShaderSource.kernelFunctionName))
            pipeline = try device.makeComputePipelineState(function: function)
            queue = try XCTUnwrap(device.makeCommandQueue())
            let size = try XCTUnwrap(LightingShaderSource.threadgroupSize(
                maxTotalThreadsPerThreadgroup: pipeline.maxTotalThreadsPerThreadgroup
            ))
            threadgroup = MTLSize(width: size.width, height: size.height, depth: 1)
        }

        /// Buffer index of the light count that the all-lights kernels read.
        static let lightCountBufferIndex = 3

        /// Compiles a custom MSL source. The function name must be `lightingCompute`.
        init(device: MTLDevice, source: String, threadgroup: MTLSize) throws {
            self.device = device
            let library = try device.makeLibrary(source: source, options: nil)
            let function = try XCTUnwrap(library.makeFunction(name: "lightingCompute"))
            pipeline = try device.makeComputePipelineState(function: function)
            queue = try XCTUnwrap(device.makeCommandQueue())
            self.threadgroup = threadgroup
        }

        /// Dispatches one frame in its own command buffer and returns the RGBA
        /// bytes, the GPU execution time, and the raw GPU start/end timestamps.
        /// `threadgroup` overrides the kernel's threadgroup; only the benchmark passes one.
        /// `lightCount` is bound at `lightCountBufferIndex` for the all-lights kernels.
        /// The glint mask is bound at `glintTextureIndex`; the historical
        /// all-lights kernel declares no texture there and ignores it.
        func run(
            lights: [GPULight],
            tileLists: LightTileLists,
            mask: [LightAttenuationMask.Texel],
            glint: [LightGlintMask.Texel],
            width: Int,
            height: Int,
            threadgroup: MTLSize? = nil,
            lightCount: Int? = nil
        ) throws -> (bytes: [UInt8], milliseconds: Double, gpuStartTime: CFTimeInterval, gpuEndTime: CFTimeInterval) {
            precondition(tileLists.width == width && tileLists.height == height, "tile lists cover another grid")
            precondition(tileLists.lightCount == lights.count, "tile lists index another light array")
            precondition(mask.count >= width * height)
            precondition(glint.count >= width * height)
            let outputDescriptor = MTLTextureDescriptor.texture2DDescriptor(
                pixelFormat: .rgba8Unorm, width: width, height: height, mipmapped: false
            )
            outputDescriptor.usage = [.shaderRead, .shaderWrite]
            let output = try XCTUnwrap(device.makeTexture(descriptor: outputDescriptor))
            let maskTexture = try XCTUnwrap(LightAttenuationMask.makeTexture(
                device: device, texels: mask, width: width, height: height
            ))
            let glintTexture = try XCTUnwrap(LightAttenuationMask.makeTexture(
                device: device, texels: glint, width: width, height: height
            ))
            let lightBuffer = try LightingMetalHarness.buffer(device, lights.isEmpty ? [GPULight.zero] : lights)
            let offsetsBuffer = try LightingMetalHarness.buffer(device, tileLists.offsets)
            let indicesBuffer = try LightingMetalHarness.buffer(
                device,
                tileLists.lightIndices.isEmpty ? [UInt32(0)] : tileLists.lightIndices
            )
            let lightCountBuffer = try lightCount.map { try LightingMetalHarness.buffer(device, [UInt32($0)]) }
            let commandBuffer = try XCTUnwrap(queue.makeCommandBuffer())
            let encoder = try XCTUnwrap(commandBuffer.makeComputeCommandEncoder())
            encoder.setComputePipelineState(pipeline)
            encoder.setTexture(output, index: LightingShaderSource.outputTextureIndex)
            encoder.setTexture(maskTexture, index: LightingShaderSource.attenuationTextureIndex)
            encoder.setTexture(glintTexture, index: LightingShaderSource.glintTextureIndex)
            encoder.setBuffer(lightBuffer, offset: 0, index: LightingShaderSource.lightBufferIndex)
            encoder.setBuffer(offsetsBuffer, offset: 0, index: LightingShaderSource.tileLightOffsetsBufferIndex)
            encoder.setBuffer(indicesBuffer, offset: 0, index: LightingShaderSource.tileLightIndicesBufferIndex)
            if let lightCountBuffer {
                encoder.setBuffer(lightCountBuffer, offset: 0, index: Self.lightCountBufferIndex)
            }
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
            let gpuStartTime = commandBuffer.gpuStartTime
            let gpuEndTime = commandBuffer.gpuEndTime
            let milliseconds = (gpuEndTime - gpuStartTime) * 1000
            return (bytes, milliseconds, gpuStartTime, gpuEndTime)
        }
    }
}
#endif
