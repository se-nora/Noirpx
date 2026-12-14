#if canImport(Metal)
import Foundation
import Metal
import XCTest
@testable import GamePresentation
import SimulationCore

/// Opt-in measurements of `EmitterLightReduction` on the cave and lava scenes of
/// the lighting benchmark, and the comparison pictures. Neither test asserts a
/// timing.
extension LightingBenchmarkTests {
    /// NOIRPX_BENCHMARK=1. Per scene and variant: light count, reduction cost,
    /// tile-list build, CPU pass, Metal kernel p50 and maximum with the
    /// per-round ratio to the shipping list, and the light-map difference
    /// against the shipping list. The GPU configurations run interleaved in a
    /// balanced order; `rimFloor` has the `rimDark` list and reuses its
    /// dispatches.
    func testEmitterMergeTimings() throws {
        guard ProcessInfo.processInfo.environment["NOIRPX_BENCHMARK"] == "1" else {
            throw XCTSkip("Set NOIRPX_BENCHMARK=1 to run the emitter light merge benchmark.")
        }
        let runStart = DispatchTime.now().uptimeNanoseconds
        let runLoadStart = Self.loadAverage()
        let kernel = try LightingMetalHarness.Kernel(device: LightingMetalHarness.device())
        print(
            "LIGHT_MERGE_DEFINITION merge=EmitterLightReduction.reduce"
                + " floor=emitterTexels+applySelfLightFloor_on_a_copy_of_the_map"
                + " list_build=LightTileLists.init"
                + " cpu_pass=LightingPass.lightMap(packedLights:attenuationMask:glintMask:width:height:)"
                + "_incl_tile_list_build_excl_packing_and_masks"
                + " gpu=one_kernel_dispatch_per_command_buffer_excl_upload_and_readback"
        )
        for (name, shared) in [("cave", SharedLightingCave.plain), ("lava", SharedLightingCave.lava)] {
            let loadStart = Self.loadAverage()
            try measureEmitterMerge(scene: name, cave: shared.get(), kernel: kernel, loadStart: loadStart)
        }
        let seconds = Double(DispatchTime.now().uptimeNanoseconds - runStart) / 1_000_000_000
        print(
            "LIGHT_MERGE_RUN load_start=\(runLoadStart) load_end=\(Self.loadAverage())"
                + " seconds=\(String(format: "%.1f", seconds))"
        )
    }

    /// NOIRPX_LIGHT_MERGE_PICTURES=<absolute directory>. Per scene and variant
    /// the lit frame `<scene>-<label>.png` and, for every non-shipping
    /// variant, the light-map difference against the shipping list times 8
    /// `<scene>-<label>-diff-x8.png`.
    func testEmitterMergePictures() throws {
        guard let directory = ProcessInfo.processInfo.environment["NOIRPX_LIGHT_MERGE_PICTURES"] else {
            throw XCTSkip("Set NOIRPX_LIGHT_MERGE_PICTURES=<absolute directory> to write the emitter merge pictures.")
        }
        guard directory.hasPrefix("/") else {
            XCTFail("NOIRPX_LIGHT_MERGE_PICTURES must be an absolute path, got '\(directory)'")
            return
        }
        try FileManager.default.createDirectory(atPath: directory, withIntermediateDirectories: true)

        let lava = try SharedLightingCave.lava.get().scene
        var streamFire: [(CellPosition, Material)] = []
        for y in -10...(-6) {
            for x in -60...60 {
                streamFire.append((CellPosition(x: x, y: y), .solid))
            }
        }
        for y in -5...10 {
            streamFire.append((CellPosition(x: -15, y: y), .lava))
        }
        streamFire.append((CellPosition(x: 15, y: -5), .fire))
        for y in -5...5 {
            for x in 16...18 {
                streamFire.append((CellPosition(x: x, y: y), .solid))
            }
        }
        var pool: [(CellPosition, Material)] = []
        for y in -2...21 {
            for x in -2...31 {
                let inPool = (0...29).contains(x) && (0...19).contains(y)
                pool.append((CellPosition(x: x, y: y), inPool ? .lava : .solid))
            }
        }
        let scenes = [
            MergePictureScene(
                name: "lava", snapshot: lava.snapshot, viewport: lava.viewport, camera: lava.camera,
                sources: lava.frame.lightSources, scale: 2
            ),
            try MergePictureScene(name: "stream-fire", cells: streamFire, center: CellPosition(x: 0, y: 0)),
            try MergePictureScene(name: "pool-30x20", cells: pool, center: CellPosition(x: 15, y: 10))
        ]
        for scene in scenes {
            try writeMergePictures(scene, directory: directory)
        }
    }

    // MARK: - Timings

    private func measureEmitterMerge(
        scene: String,
        cave: SharedLightingCave,
        kernel: LightingMetalHarness.Kernel,
        loadStart: String
    ) throws {
        let frame = cave.scene
        let width = frame.viewport.columns
        let height = frame.viewport.rows
        let sources = frame.frame.lightSources
        let masks = frame.lightMasks
        let mask = masks.attenuation
        let glint = masks.glint

        struct Config {
            let reduction: EmitterLightReduction
            let lights: [RenderLightSource]
            let packed: [GPULight]
            let lists: LightTileLists
            let identicalList: Bool
            let listBuildMilliseconds: Double
            let cpuMilliseconds: Double
            let cpuMap: [UInt8]
        }
        // A..D of the balanced order.
        let gpuReductions: [EmitterLightReduction] = [.perCell, .block2, .block4, .rimDark]
        var configs: [Config] = []
        for reduction in gpuReductions {
            let lights = reduction.reduce(sources)
            let packed = LightingPass.packedLights(from: lights, camera: frame.camera, width: width, height: height)
            let lists = LightTileLists(lights: packed, width: width, height: height)
            let listBuildMilliseconds = Self.median(warmups: 2, runs: 30) {
                _ = LightTileLists(lights: packed, width: width, height: height)
            }
            let identicalList = reduction != .perCell && lights == sources
            var cpuMap: [UInt8] = []
            var cpuMilliseconds = 0.0
            if identicalList, let shipping = configs.first {
                cpuMap = shipping.cpuMap
                cpuMilliseconds = shipping.cpuMilliseconds
            } else {
                cpuMilliseconds = Self.median(warmups: 1, runs: 5) {
                    cpuMap = LightingPass.lightMap(
                        packedLights: packed, attenuationMask: mask, glintMask: glint, width: width, height: height
                    )
                }
            }
            if reduction == .perCell {
                XCTAssertTrue(cpuMap == cave.lightMap, "\(scene): the shipping list no longer gives the shared light map")
            }
            configs.append(Config(
                reduction: reduction, lights: lights, packed: packed, lists: lists, identicalList: identicalList,
                listBuildMilliseconds: listBuildMilliseconds, cpuMilliseconds: cpuMilliseconds, cpuMap: cpuMap
            ))
        }

        var mergeMilliseconds: [EmitterLightReduction: Double] = [:]
        for reduction in EmitterLightReduction.allCases {
            mergeMilliseconds[reduction] = Self.median(warmups: 2, runs: 30) {
                _ = reduction.reduce(sources)
            }
        }
        let rimDarkMap = try XCTUnwrap(configs.first { $0.reduction == .rimDark }).cpuMap
        var flooredMap = rimDarkMap
        let floor = EmitterLightReduction.spikeSelfLightFloor
        EmitterLightReduction.applySelfLightFloor(
            floor,
            texels: EmitterLightReduction.emitterTexels(of: sources, camera: frame.camera, width: width, height: height),
            to: &flooredMap
        )
        let floorMilliseconds = Self.median(warmups: 2, runs: 30) {
            var copy = rimDarkMap
            EmitterLightReduction.applySelfLightFloor(
                floor,
                texels: EmitterLightReduction.emitterTexels(
                    of: sources, camera: frame.camera, width: width, height: height
                ),
                to: &copy
            )
        }

        // One dispatch per configuration against its CPU map, then the
        // remaining warm-ups.
        for config in configs {
            for warmup in 0..<5 {
                let result = try kernel.run(
                    lights: config.packed, tileLists: config.lists, mask: mask, glint: glint,
                    width: width, height: height
                )
                if warmup == 0 {
                    var maxDifference = 0
                    for index in 0..<min(result.bytes.count, config.cpuMap.count) {
                        maxDifference = max(maxDifference, abs(Int(result.bytes[index]) - Int(config.cpuMap[index])))
                    }
                    XCTAssertEqual(result.bytes.count, config.cpuMap.count)
                    XCTAssertLessThanOrEqual(
                        maxDifference, 2, "\(scene) \(config.reduction.label): CPU and Metal differ by more than 2/255"
                    )
                }
            }
        }

        // 32 rounds cycling the rows ABDC, BCAD, CDBA, DACB: every
        // configuration takes every position, and follows every other one, once
        // per four rounds.
        let order = [[0, 1, 3, 2], [1, 2, 0, 3], [2, 3, 1, 0], [3, 0, 2, 1]]
        let rounds = 32
        var samples = [[Double?]](repeating: [Double?](repeating: nil, count: rounds), count: configs.count)
        for round in 0..<rounds {
            for index in order[round % order.count] {
                let config = configs[index]
                let result = try kernel.run(
                    lights: config.packed, tileLists: config.lists, mask: mask, glint: glint,
                    width: width, height: height
                )
                if result.gpuStartTime != 0 && result.gpuEndTime != 0 {
                    samples[index][round] = result.milliseconds
                }
            }
        }
        let loadEnd = Self.loadAverage()

        func gpuFields(_ index: Int) -> String {
            let valid = samples[index].compactMap { $0 }.sorted()
            let ratios = (0..<rounds).compactMap { round -> Double? in
                guard let sample = samples[index][round], let shipping = samples[0][round], shipping > 0 else {
                    return nil
                }
                return sample / shipping
            }.sorted()
            func milliseconds(_ value: Double?) -> String { value.map(Self.format) ?? "-1" }
            func ratio(_ value: Double?) -> String { value.map { String(format: "%.3f", $0) } ?? "-1" }
            return "gpu_ms_p50=\(milliseconds(valid.isEmpty ? nil : valid[valid.count / 2]))"
                + " gpu_ms_max=\(milliseconds(valid.last))"
                + " ratio_median=\(ratio(Self.nearestRank(ratios, 0.5)))"
                + " ratio_q1=\(ratio(Self.nearestRank(ratios, 0.25)))"
                + " ratio_q3=\(ratio(Self.nearestRank(ratios, 0.75)))"
        }

        for reduction in EmitterLightReduction.allCases {
            let index = try XCTUnwrap(gpuReductions.firstIndex(of: reduction == .rimFloor ? .rimDark : reduction))
            let config = configs[index]
            let lights = reduction == .rimFloor ? reduction.reduce(sources) : config.lights
            let map = reduction == .rimFloor ? flooredMap : config.cpuMap
            let difference = LightMapDifference(map, configs[0].cpuMap, texelCount: width * height)
            let floorField = reduction.selfLightFloor == nil ? "n/a" : String(format: "%.3f", floorMilliseconds)
            print(
                "LIGHT_MERGE_BENCH scene=\(scene) variant=\(reduction.label) lights=\(lights.count)"
                    + " identical_list=\(reduction != .perCell && lights == sources)"
                    + " merge_ms_p50=\(String(format: "%.3f", mergeMilliseconds[reduction] ?? -1))"
                    + " floor_ms_p50=\(floorField)"
                    + " list_build_ms_p50=\(Self.format(config.listBuildMilliseconds))"
                    + " cpu_pass_ms_p50=\(Self.format(config.cpuMilliseconds))"
                    + " gpu=\(reduction == .rimFloor ? "shared-rim-dark" : "own")"
                    + " \(gpuFields(index))"
                    + " \(difference.fields)"
                    + " load_start=\(loadStart) load_end=\(loadEnd)"
            )
        }
        for index in configs.indices {
            let values = (0..<rounds).map { round -> String in
                guard let sample = samples[index][round], let shipping = samples[0][round], shipping > 0 else {
                    return "-1"
                }
                return String(format: "%.3f", sample / shipping)
            }
            print(
                "LIGHT_MERGE_RATIOS scene=\(scene) variant=\(configs[index].reduction.label)"
                    + " values=\(values.joined(separator: ","))"
            )
        }
    }

    /// Nearest-rank percentile of ascending `sorted`, or nil when empty.
    private static func nearestRank(_ sorted: [Double], _ percentile: Double) -> Double? {
        guard !sorted.isEmpty else { return nil }
        let rank = max(1, Int((percentile * Double(sorted.count)).rounded(.up)))
        return sorted[min(rank, sorted.count) - 1]
    }

    // MARK: - Pictures

    private func writeMergePictures(_ scene: MergePictureScene, directory: String) throws {
        let width = scene.viewport.columns
        let height = scene.viewport.rows
        let masks = LightingPass.lightMasks(
            snapshot: scene.snapshot, viewport: scene.viewport, camera: scene.camera, residentChunks: nil
        )
        let base = FixturePixels.rgba(snapshot: scene.snapshot, viewport: scene.viewport)
        XCTAssertEqual(base.count, width * height * 4)
        var shippingMap: [UInt8] = []
        for reduction in EmitterLightReduction.allCases {
            let lights = reduction.reduce(scene.sources)
            var map = LightingPass.lightMap(
                packedLights: LightingPass.packedLights(
                    from: lights, camera: scene.camera, width: width, height: height
                ),
                attenuationMask: masks.attenuation,
                glintMask: masks.glint,
                width: width,
                height: height
            )
            if let floor = reduction.selfLightFloor {
                EmitterLightReduction.applySelfLightFloor(
                    floor,
                    texels: EmitterLightReduction.emitterTexels(
                        of: scene.sources, camera: scene.camera, width: width, height: height
                    ),
                    to: &map
                )
            }
            if reduction == .perCell {
                shippingMap = map
            }

            var lit = base
            FixturePixels.applyLightMap(
                to: &lit, lightMap: map, width: width, height: height, ambient: RenderLightSource.defaultAmbientLevel
            )
            for texel in 0..<(width * height) {
                lit[texel * 4 + 3] = 255
            }
            let litPath = "\(directory)/\(scene.name)-\(reduction.label).png"
            try Self.writeUpscaled(lit, width: width, height: height, scale: scene.scale, to: litPath)

            var diffPath = "n/a"
            if reduction != .perCell {
                var amplified = [UInt8](repeating: 255, count: width * height * 4)
                for texel in 0..<(width * height) {
                    for channel in 0..<3 {
                        let index = texel * 4 + channel
                        amplified[index] = UInt8(min(255, abs(Int(map[index]) - Int(shippingMap[index])) * 8))
                    }
                }
                diffPath = "\(directory)/\(scene.name)-\(reduction.label)-diff-x8.png"
                try Self.writeUpscaled(amplified, width: width, height: height, scale: scene.scale, to: diffPath)
            }
            let difference = LightMapDifference(map, shippingMap, texelCount: width * height)
            print(
                "LIGHT_MERGE_PICTURES scene=\(scene.name) variant=\(reduction.label) size=\(width)x\(height)"
                    + " lights=\(lights.count) \(difference.fields) lit=\(litPath) diff=\(diffPath)"
            )
        }
    }

    /// Writes `pixels` with each texel repeated `scale` x `scale` times.
    private static func writeUpscaled(_ pixels: [UInt8], width: Int, height: Int, scale: Int, to path: String) throws {
        let scaledWidth = width * scale
        var scaled = [UInt8](repeating: 0, count: scaledWidth * height * scale * 4)
        for y in 0..<(height * scale) {
            for x in 0..<scaledWidth {
                let source = ((y / scale) * width + x / scale) * 4
                let target = (y * scaledWidth + x) * 4
                for channel in 0..<4 {
                    scaled[target + channel] = pixels[source + channel]
                }
            }
        }
        try PNGWriter.write(scaled, width: scaledWidth, height: height * scale, to: path)
    }
}

/// One scene of the merge pictures.
private struct MergePictureScene {
    let name: String
    let snapshot: SimulationSnapshot
    let viewport: FixtureViewport
    let camera: RenderCamera
    let sources: [RenderLightSource]
    /// Nearest-neighbour upscale factor of the written pictures.
    let scale: Int

    init(
        name: String,
        snapshot: SimulationSnapshot,
        viewport: FixtureViewport,
        camera: RenderCamera,
        sources: [RenderLightSource],
        scale: Int
    ) {
        self.name = name
        self.snapshot = snapshot
        self.viewport = viewport
        self.camera = camera
        self.sources = sources
        self.scale = scale
    }

    /// A 128 x 72 scene of `cells` centred on `center`, lit by its emitters only.
    init(name: String, cells: [(CellPosition, Material)], center: CellPosition) throws {
        let snapshot = try LightingFixtureScene.snapshot(cells)
        let viewport = try XCTUnwrap(FixtureViewport(
            drawableWidth: 1280, drawableHeight: 720, center: center, longEdgeCells: 128
        ))
        self.init(
            name: name,
            snapshot: snapshot,
            viewport: viewport,
            camera: LightingPass.projectionCamera(for: nil, viewport: viewport),
            sources: LightingPass.fixtureLightSources(snapshot: snapshot, viewport: viewport, character: nil),
            scale: 4
        )
    }
}

/// Per-channel difference of two RGBA light maps over every texel, alpha ignored.
private struct LightMapDifference {
    let maximum: [Int]
    let mean: [Double]
    /// Share of texels whose largest channel difference exceeds 2 and 8 bytes.
    let shareOver2: Double
    let shareOver8: Double

    init(_ map: [UInt8], _ reference: [UInt8], texelCount: Int) {
        precondition(map.count >= texelCount * 4 && reference.count >= texelCount * 4)
        var maximum = [0, 0, 0]
        var total = [0, 0, 0]
        var over2 = 0
        var over8 = 0
        for texel in 0..<texelCount {
            var worst = 0
            for channel in 0..<3 {
                let difference = abs(Int(map[texel * 4 + channel]) - Int(reference[texel * 4 + channel]))
                maximum[channel] = max(maximum[channel], difference)
                total[channel] += difference
                worst = max(worst, difference)
            }
            if worst > 2 { over2 += 1 }
            if worst > 8 { over8 += 1 }
        }
        let count = Double(max(1, texelCount))
        self.maximum = maximum
        mean = total.map { Double($0) / count }
        shareOver2 = Double(over2) / count
        shareOver8 = Double(over8) / count
    }

    var fields: String {
        "diff_max_rgb=\(maximum.map(String.init).joined(separator: "/"))"
            + " diff_mean_rgb=\(mean.map { String(format: "%.3f", $0) }.joined(separator: "/"))"
            + " share_gt2=\(String(format: "%.4f", shareOver2))"
            + " share_gt8=\(String(format: "%.4f", shareOver8))"
    }
}
#endif
