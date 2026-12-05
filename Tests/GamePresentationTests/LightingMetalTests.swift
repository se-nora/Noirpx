#if canImport(Metal)
import Foundation
import Metal
import XCTest
import GamePresentation
import SimulationCore

/// Runs the shipping `LightingShaderSource.metal` (the same string the app
/// compiles, with the same options and binding indices) against the CPU
/// lighting path. A missing Metal device or a compile failure fails the test.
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
        mask: [Float],
        width: Int,
        height: Int,
        cpu: [UInt8]
    ) throws {
        let device = try LightingMetalHarness.device()
        let kernel = try LightingMetalHarness.Kernel(device: device)
        let gpu = try kernel.run(lights: lights, mask: mask, width: width, height: height).bytes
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
}

/// Opt-in lighting benchmark (NOIRPX_BENCHMARK=1): CPU light map, CPU
/// attenuation mask, and the shipping Metal kernel on the 509 x 318 cave frame
/// and on the same cave with a 120 x 24 lava block.
final class LightingBenchmarkTests: XCTestCase {
    func testLightingPassTimings() throws {
        guard ProcessInfo.processInfo.environment["NOIRPX_BENCHMARK"] == "1" else {
            throw XCTSkip("Set NOIRPX_BENCHMARK=1 to run the lighting benchmark.")
        }
        let device = try LightingMetalHarness.device()
        let kernel = try LightingMetalHarness.Kernel(device: device)
        for scene in ["cave", "lava"] {
            let frame = try LightingCaveScene(withLavaBlock: scene == "lava")
            let width = frame.viewport.columns
            let height = frame.viewport.rows
            let packed = frame.packedLights
            let maskMilliseconds = Self.median(warmups: 2, runs: 10) {
                _ = frame.attenuationMask
            }
            let lightMapMilliseconds = Self.median(warmups: 2, runs: 10) {
                _ = frame.lightMap()
            }
            let mask = frame.attenuationMask
            var gpuSamples: [Double] = []
            for run in 0..<35 {
                let milliseconds = try kernel.run(lights: packed, mask: mask, width: width, height: height).milliseconds
                if run >= 5 {
                    gpuSamples.append(milliseconds)
                }
            }
            gpuSamples.sort()
            print(
                "LIGHTING_BENCH scene=\(scene) size=\(width)x\(height) lights=\(packed.count)"
                    + " lava_lights=\(frame.frame.lightSources.filter { $0.type == .lava }.count)"
                    + " shadow_samples=\(LightingPass.shadowSampleCount)"
                    + " cpu_lightmap_ms_p50=\(Self.format(lightMapMilliseconds))"
                    + " cpu_mask_ms_p50=\(Self.format(maskMilliseconds))"
                    + " gpu_kernel_ms_p50=\(Self.format(gpuSamples[gpuSamples.count / 2]))"
                    + " gpu_kernel_ms_max=\(Self.format(gpuSamples[gpuSamples.count - 1]))"
            )
        }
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

        init(device: MTLDevice) throws {
            self.device = device
            let library = try device.makeLibrary(source: LightingShaderSource.metal, options: nil)
            let function = try XCTUnwrap(library.makeFunction(name: LightingShaderSource.kernelFunctionName))
            pipeline = try device.makeComputePipelineState(function: function)
            queue = try XCTUnwrap(device.makeCommandQueue())
        }

        /// Dispatches one frame in its own command buffer and returns the RGBA
        /// bytes and the GPU execution time.
        func run(lights: [GPULight], mask: [Float], width: Int, height: Int) throws -> (bytes: [UInt8], milliseconds: Double) {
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
            let commandBuffer = try XCTUnwrap(queue.makeCommandBuffer())
            let encoder = try XCTUnwrap(commandBuffer.makeComputeCommandEncoder())
            encoder.setComputePipelineState(pipeline)
            encoder.setTexture(output, index: LightingShaderSource.outputTextureIndex)
            encoder.setTexture(maskTexture, index: LightingShaderSource.attenuationTextureIndex)
            encoder.setBuffer(lightBuffer, offset: 0, index: LightingShaderSource.lightBufferIndex)
            var lightCount = UInt32(lights.count)
            encoder.setBytes(&lightCount, length: MemoryLayout<UInt32>.size, index: LightingShaderSource.lightCountBufferIndex)
            encoder.dispatchThreads(
                MTLSize(width: width, height: height, depth: 1),
                threadsPerThreadgroup: MTLSize(width: pipeline.threadExecutionWidth, height: 4, depth: 1)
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
