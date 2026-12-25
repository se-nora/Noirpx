@testable import CaptureComparison
import CoreGraphics
import Foundation
@testable import GamePresentation
import ImageIO
@testable import SandboxScenarios
@testable import SimulationCore
import UniformTypeIdentifiers
import XCTest

/// Measurement spike: does a candidate make submerged sand look blue, not only
/// darker, in the CPU composite? Every candidate is modelled here; nothing that
/// ships changes. Method and results: PLAN.md, "Light tint perceptibility
/// candidates". With `LIGHT_TINT_EXPORT_DIR` set to a directory, the measured
/// composites are also written there as PNGs (the comparison page's images).
final class LightTintPerceptibilityTests: XCTestCase {
    func testCIEDE2000MatchesSharmaReferencePairs() throws {
        let pairs: [(pair: Int, first: SIMD3<Double>, second: SIMD3<Double>, difference: Double)] = [
            (1, SIMD3(50, 2.6772, -79.7751), SIMD3(50, 0, -82.7485), 2.0425),
            (7, SIMD3(50, 0, 0), SIMD3(50, -1, 2), 2.3669),
            (9, SIMD3(50, 2.49, -0.001), SIMD3(50, -2.49, 0.0009), 7.1792),
            (11, SIMD3(50, 2.49, -0.001), SIMD3(50, -2.49, 0.0011), 7.2195),
            (17, SIMD3(50, 2.5, 0), SIMD3(73, 25, -18), 27.1492),
            (25, SIMD3(60.2574, -34.0099, 36.2677), SIMD3(60.4626, -34.1751, 39.4387), 1.2644),
        ]
        for entry in pairs {
            XCTAssertEqual(ciede2000(entry.first, entry.second), entry.difference, accuracy: 1e-4,
                           "Sharma pair \(entry.pair)")
        }
        XCTAssertEqual(ciede2000(pairs[1].first, pairs[1].second), ciede2000(pairs[1].second, pairs[1].first),
                       accuracy: 1e-12, "symmetry")

        // A sand patch the composite only darkened must score about 0.
        var original = [UInt8](repeating: 0, count: 8 * 4)
        for pixel in 0..<8 {
            FixturePixels.storeRGBA(FixturePixels.cellColor(material: .sand, isBurning: false, worldX: 8 + pixel,
                                                            worldY: 13, tick: 0),
                                    into: &original, pixel: pixel)
        }
        var darkened = original
        FixturePixels.applyLightMap(to: &darkened, lightMap: [UInt8](repeating: 0, count: 8 * 4),
                                    width: 8, height: 1, ambient: 0.26)
        let reference = encodedPatch(original)
        let test = encodedPatch(darkened)
        let encodedScaling = try XCTUnwrap(patchDifference(dry: reference, submerged: test), "unlit patch").dE00
        // The rejected method: scale the linear mean to the reference luminance.
        let referenceLinear = linearMean(reference)
        let testLinear = linearMean(test)
        let linearScaling = ciede2000(lab(referenceLinear),
                                      lab(testLinear * (luminance(referenceLinear) / luminance(testLinear))))
        print(String(format: "LIGHT_TINT_METHOD_CHECK encoded_scaling_dE00=%.3f linear_scaling_dE00=%.3f",
                     encodedScaling, linearScaling))
        fflush(nil)
        XCTAssertLessThan(encodedScaling, 1.0, "a darker copy differs only by byte rounding")
    }

    func testCandidateTable() throws {
        var layouts: [Layout] = []
        for receiver in [Material.sand, .solid] {
            for depth in [5, 11, 15] {
                layouts.append(try measureLayout(receiver: receiver, depth: depth))
            }
        }

        let exportDirectory = ProcessInfo.processInfo.environment["LIGHT_TINT_EXPORT_DIR"].map {
            URL(fileURLWithPath: $0, isDirectory: true)
        }
        if let exportDirectory {
            try FileManager.default.createDirectory(at: exportDirectory, withIntermediateDirectories: true)
        }

        // Printed only once every layout has passed its integrity checks.
        for layout in layouts {
            print(layout.report)
        }

        var rows: [Row] = []
        var baselineFrames: [String: Frame] = [:]
        for setting in Setting.all {
            for layout in layouts {
                let frame = try composite(layout, setting: setting, variant: setting.variant,
                                          waterTransmission: setting.tintsColumn
                                              ? MaterialOptics.of(.water).transmission : nil)
                let controlFrame = try composite(layout, setting: setting, variant: .control,
                                                 waterTransmission: setting.tintsColumn ? .one : nil)
                let candidate = try measure(layout, frame: frame)
                let control = try measure(layout, frame: controlFrame)
                rows.append(Row(setting: setting, receiver: layout.receiver, depth: layout.depth,
                                candidate: candidate, control: control))
                guard let exportDirectory else { continue }
                if setting.candidate == "baseline" {
                    baselineFrames[layout.name] = frame
                }
                try export(frame, baseline: try XCTUnwrap(baselineFrames[layout.name]), layout: layout,
                           setting: setting, scale: candidate.difference.scale, to: exportDirectory)
            }
        }
        XCTAssertEqual(rows.count, 72, "12 settings on 6 layouts")
        for row in rows {
            print(line(row))
        }
        print("LIGHT_TINT_RECOMMENDATION \(try recommendation(rows))")
        // XCTest reports on stderr; unflushed lines would be split by it.
        fflush(nil)

        let baseline = try XCTUnwrap(rows.first { $0.isThreshold && $0.setting.candidate == "baseline" })
        XCTAssertEqual(baseline.candidate.gain, 1.099, accuracy: 0.005, "baseline sand@11 B/R gain")
    }

    // MARK: - Layouts

    /// `light-through-liquids` with its two sampled beds made of `receiver`
    /// under `depth` cells of water.
    private func scenario(receiver: Material, depth: Int) throws -> SandboxScenario {
        let shipped = SandboxScenario.lightThroughLiquids
        let cave = try XCTUnwrap(shipped.cave)
        let rules: [(match: SandboxShape, replacement: SandboxShape)] = [
            (SandboxShape(.sand, SandboxRect(x: 5, y: 11, width: 33, height: 3)),
             SandboxShape(receiver, SandboxRect(x: 5, y: 11, width: 33, height: 3))),
            (SandboxShape(.sand, SandboxRect(x: 43, y: 11, width: 37, height: 3)),
             SandboxShape(receiver, SandboxRect(x: 43, y: 11, width: 37, height: 3))),
            (SandboxShape(.water, SandboxRect(x: 43, y: 14, width: 37, height: 11)),
             SandboxShape(.water, SandboxRect(x: 43, y: 14, width: 37, height: depth))),
            (SandboxShape(.solid, SandboxRect(x: 80, y: 11, width: 2, height: 14)),
             SandboxShape(.solid, SandboxRect(x: 80, y: 11, width: 2, height: max(14, 3 + depth)))),
        ]
        // H4: every rule matches exactly one shipped shape.
        for rule in rules {
            try requireIntegrity(cave.layout.shapes.filter { $0 == rule.match }.count == 1, "H4: \(rule.match)")
        }
        let shapes = cave.layout.shapes.map { shape in
            rules.first { $0.match == shape }?.replacement ?? shape
        }
        let name = receiver == .sand ? "sand" : "rock"
        return SandboxScenario(
            id: "light-tint-\(name)-\(depth)",
            title: "Light tint measurement",
            summary: "A \(name) bed dry and under \(depth) cells of water.",
            durationTicks: shipped.durationTicks,
            durationRationale: shipped.durationRationale,
            worldWidth: cave.worldWidth,
            worldHeight: cave.worldHeight,
            seed: shipped.seed,
            layout: SandboxLayout(shapes: shapes, player: cave.layout.player),
            inputs: [],
            camera: cave.camera
        )
    }

    /// Runs one layout to the end of its time box and builds its light maps,
    /// with the harness-integrity checks H1 to H3.
    private func measureLayout(receiver: Material, depth: Int) throws -> Layout {
        let scenario = receiver == .sand && depth == 11
            ? SandboxScenario.lightThroughLiquids
            : try scenario(receiver: receiver, depth: depth)
        var runner = try SandboxRunner(scenario: scenario)
        let initialWater = waterCount(runner.run.simulation.snapshot)
        while !runner.isFinished {
            try runner.step()
        }
        let run = runner.run
        let snapshot = run.simulation.snapshot
        let cave = try XCTUnwrap(scenario.cave)

        // H3: the measured cells are the intended ones and the water held still.
        for cellX in Array(dryColumns) + Array(submergedColumns) {
            try requireIntegrity(snapshot.material(at: CellPosition(x: cellX, y: sampleRow)) == receiver,
                                 "H3: receiver at x \(cellX)")
        }
        for cellX in submergedColumns {
            for cellY in (sampleRow + 1)...(sampleRow + depth) {
                try requireIntegrity(snapshot.material(at: CellPosition(x: cellX, y: cellY)) == .water,
                                     "H3: water at x \(cellX) y \(cellY)")
            }
            try requireIntegrity(snapshot.material(at: CellPosition(x: cellX, y: sampleRow + depth + 1)) != .water,
                                 "H3: pool surface at x \(cellX)")
        }
        try requireIntegrity(waterCount(snapshot) == initialWater, "H3: water count")

        let worldBounds = FixtureViewport.CellRange(x: 0...cave.worldWidth - 1, y: 0...cave.worldHeight - 1)
        let viewport = try XCTUnwrap(FixtureViewport(drawableWidth: 800, drawableHeight: 450,
                                                     center: cave.camera.center,
                                                     longEdgeCells: cave.camera.longEdgeCells,
                                                     worldBounds: worldBounds))
        XCTAssertEqual(viewport.columns, width)
        XCTAssertEqual(viewport.rows, height)
        let base = FixturePixels.rasterize(snapshot: snapshot, viewport: viewport,
                                           character: run.character, creatures: run.creatures).pixels
        var deadTracking: RenderFrameBuilder.DeadCreatureTracking = [:]
        let frame = RenderFrameBuilder.make(
            snapshot: snapshot,
            previousSnapshot: nil,
            character: run.character,
            witch: nil,
            creatures: run.creatures,
            blastFlash: snapshot.blastFlash,
            projectileSnapshots: snapshot.projectiles,
            debrisSnapshots: snapshot.debris,
            rigidBodySnapshots: snapshot.rigidBodies,
            deadCreatureTracking: &deadTracking
        )

        let camera = LightingPass.projectionCamera(for: nil, viewport: viewport)
        let masks = LightingPass.lightMasks(snapshot: snapshot, viewport: viewport, camera: nil, residentChunks: nil)
        let lights = LightingPass.packedLights(from: frame.lightSources, camera: camera, width: width, height: height)
        func map(_ mask: [LightAttenuationMask.Texel]) -> [UInt8] {
            LightingPass.lightMap(packedLights: lights, attenuationMask: mask, glintMask: masks.glint,
                                  width: width, height: height)
        }
        let water = MaterialOptics.of(.water).maskTexel
        try requireIntegrity(masks.attenuation.filter { $0 == water }.count == 37 * depth, "H3: water texels")
        var maps: [MapVariant: [UInt8]] = [:]
        for variant in MapVariant.allCases {
            let texel = variant.waterTexel(shipped: water)
            maps[variant] = map(masks.attenuation.map { $0 == water ? texel : $0 })
        }
        let shippedMap = try XCTUnwrap(maps[.shipped])

        // H1: the measured light map is the app's CPU light map.
        XCTAssertEqual(shippedMap, FixturePixels.lightMapFromRenderFrame(renderFrame: frame, viewport: viewport,
                                                                         snapshot: snapshot, residentChunks: nil))
        XCTAssertEqual(frame.ambientLevel, RenderLightSource.defaultAmbientLevel)
        // H2: the test composite at the baseline is the app's CPU composite.
        var expected = base
        FixturePixels.applyLightMap(to: &expected, lightMap: shippedMap, width: width, height: height,
                                    ambient: frame.ambientLevel)
        var composited = base
        for offset in stride(from: 0, to: width * height * 4, by: 4) {
            let pixel = composite(base: rgb(base, at: offset), light: rgb(shippedMap, at: offset),
                                  ambient: frame.ambientLevel, columnTint: .one, chromaGain: nil).bytes
            for channel in 0..<3 {
                composited[offset + channel] = pixel[channel]
            }
        }
        XCTAssertEqual(composited, expected)

        let playerSources = frame.lightSources.filter { $0.type == .player }
        let playerMap = LightingPass.lightMap(lightSources: playerSources, snapshot: snapshot, viewport: viewport)
        let othersMap = LightingPass.lightMap(lightSources: frame.lightSources.filter { $0.type != .player },
                                              snapshot: snapshot, viewport: viewport)
        let playerLights = LightingPass.packedLights(from: playerSources, camera: camera,
                                                     width: width, height: height)
        XCTAssertEqual(playerLights.count, 1)
        let player = try XCTUnwrap(playerLights.first).positionRadius

        // The camera maps world (x, y) to texel (x, 71 - y); light and texel
        // centres share the half-cell offset.
        let slants = submergedColumns.map { cellX -> Double in
            let deltaX = Double(cellX) - Double(player.x)
            let deltaY = Double(height - 1 - sampleRow) - Double(player.y)
            return (deltaX * deltaX + deltaY * deltaY).squareRoot() / abs(deltaY)
        }
        let waterPath = Double(depth) * slants.reduce(0, +) / Double(slants.count)
        let shadowed = [dryColumns, submergedColumns].contains { columns in
            let blues = columns.map { Double(playerMap[sampleOffset($0) + 2]) }
            let median = blues.sorted()[blues.count / 2]
            return blues.contains { $0 < 0.85 * median }
        }
        let spilled = (Array(dryColumns) + Array(submergedColumns)).contains { cellX in
            rgb(othersMap, at: sampleOffset(cellX)) != .zero
        }
        let report = "LIGHT_TINT_LAYOUT receiver=\(receiver == .sand ? "sand" : "rock") depth=\(depth) "
            + String(format: "water_path=%.2f shadow=%d spill=%d", waterPath, shadowed ? 1 : 0, spilled ? 1 : 0)

        XCTAssertEqual(cave.worldWidth, width)
        XCTAssertEqual(cave.worldHeight, height)
        let materials = try (0..<height).flatMap { cellY in
            try (0..<width).map { try snapshot.material(at: CellPosition(x: $0, y: cellY)) }
        }
        return Layout(receiver: receiver, depth: depth, base: base, maps: maps, materials: materials, report: report)
    }

    /// A failed integrity check stops the run, so no figure is printed for an
    /// invalid measurement.
    private func requireIntegrity(_ holds: Bool, _ message: String, file: StaticString = #filePath,
                                  line: UInt = #line) throws {
        guard holds else {
            XCTFail(message, file: file, line: line)
            throw IntegrityFailure()
        }
    }

    private func waterCount(_ snapshot: SimulationSnapshot) -> Int {
        snapshot.fullChunks.reduce(0) { total, chunk in total + chunk.cells.filter { $0 == .water }.count }
    }

    // MARK: - Measurement

    /// The whole frame of one layout under one setting. `waterTransmission`
    /// non-nil tints each cell's ambient by the column above it, with that
    /// transmission for water.
    private func composite(_ layout: Layout, setting: Setting, variant: MapVariant,
                           waterTransmission: SIMD3<Float>?) throws -> Frame {
        let lightMap = try XCTUnwrap(layout.maps[variant])
        var frame = Frame(pixels: layout.base, saturated: [Bool](repeating: false, count: width * height))
        for index in 0..<width * height {
            var tint = SIMD3<Float>.one
            if let waterTransmission {
                // Texel rows run downward, world rows upward.
                let cellX = index % width
                for cellY in (height - index / width)..<height {
                    let material = layout.materials[cellY * width + cellX]
                    tint *= material == .water ? waterTransmission : MaterialOptics.of(material).transmission
                }
            }
            let offset = index * 4
            let pixel = composite(base: rgb(layout.base, at: offset), light: rgb(lightMap, at: offset),
                                  ambient: setting.ambient, columnTint: tint, chromaGain: setting.chromaGain)
            for channel in 0..<3 {
                frame.pixels[offset + channel] = pixel.bytes[channel]
            }
            frame.saturated[index] = pixel.saturated
        }
        return frame
    }

    /// The two sampled patches of one composited frame.
    private func measure(_ layout: Layout, frame: Frame) throws -> Measurement {
        var saturated = false
        func patch(_ columns: ClosedRange<Int>) throws
            -> (encoded: [SIMD3<Double>], litSum: SIMD3<Double>, baseSum: SIMD3<Double>) {
            var encoded: [SIMD3<Double>] = []
            var litSum = SIMD3<Double>.zero
            var baseSum = SIMD3<Double>.zero
            for cellX in columns {
                let offset = sampleOffset(cellX)
                let base = rgb(layout.base, at: offset)
                let pixel = rgb(frame.pixels, at: offset)
                saturated = saturated || frame.saturated[offset / 4]
                let lit = SIMD3(Double(pixel.x), Double(pixel.y), Double(pixel.z))
                encoded.append(lit / 255)
                litSum += lit
                baseSum += SIMD3(Double(base.x), Double(base.y), Double(base.z))
            }
            return (encoded, litSum, baseSum)
        }
        let dry = try patch(dryColumns)
        let submerged = try patch(submergedColumns)
        let difference = try XCTUnwrap(patchDifference(dry: dry.encoded, submerged: submerged.encoded),
                                       "unlit patch")
        let factorDry = dry.litSum / dry.baseSum
        let factorSubmerged = submerged.litSum / submerged.baseSum
        let gain = (factorSubmerged.z / factorSubmerged.x) / (factorDry.z / factorDry.x)
        return Measurement(difference: difference, gain: gain, saturated: saturated)
    }

    /// `applyLightMap` for one pixel, with the ambient tinted by `columnTint`
    /// and the light factor's deviation from its grey mean scaled by
    /// `chromaGain`. `saturated` is true when any clamp binds.
    private func composite(base: SIMD3<UInt8>, light: SIMD3<UInt8>, ambient: Float, columnTint: SIMD3<Float>,
                           chromaGain: Float?) -> (bytes: SIMD3<UInt8>, saturated: Bool) {
        var factor = SIMD3<Float>.zero
        var saturated = false
        for channel in 0..<3 {
            let raw = ambient * columnTint[channel] + Float(light[channel]) / 255
            saturated = saturated || raw >= LightingPass.maxBrightness || raw <= 0
            factor[channel] = min(max(raw, 0), LightingPass.maxBrightness)
        }
        if let chromaGain {
            let mean = (factor.x + factor.y + factor.z) / 3
            for channel in 0..<3 {
                let raw = mean + chromaGain * (factor[channel] - mean)
                saturated = saturated || raw > LightingPass.maxBrightness || raw < 0
                factor[channel] = min(max(raw, 0), LightingPass.maxBrightness)
            }
        }
        var bytes = SIMD3<UInt8>.zero
        for channel in 0..<3 {
            bytes[channel] = UInt8(min(255, (Float(base[channel]) * factor[channel]).rounded(.toNearestOrEven)))
        }
        return (bytes, saturated)
    }

    private func rgb(_ pixels: [UInt8], at offset: Int) -> SIMD3<UInt8> {
        SIMD3(pixels[offset], pixels[offset + 1], pixels[offset + 2])
    }

    private func sampleOffset(_ cellX: Int) -> Int {
        ((height - 1 - sampleRow) * width + cellX) * 4
    }

    // MARK: - Output

    /// One (setting, layout): the composite, its x8 difference from the
    /// baseline, and the lightness-matched patches that dE00 compares (dry
    /// left, submerged right; the 8 cells above, the patch mean below).
    private func export(_ frame: Frame, baseline: Frame, layout: Layout, setting: Setting, scale: Double,
                        to directory: URL) throws {
        let stem = "\(layout.name)-\(setting.slug)"
        func write(_ pixels: [UInt8], _ columns: Int, _ name: String) throws {
            try writeCompressedPNG(pixels, width: columns, height: pixels.count / 4 / columns,
                                   to: directory.appendingPathComponent("\(name).png"))
        }
        func cropped(_ pixels: [UInt8]) -> [UInt8] {
            Array(pixels[(exportRows.lowerBound * width * 4)..<(exportRows.upperBound * width * 4)])
        }
        try write(cropped(frame.pixels), width, stem)
        if setting.candidate != "baseline" {
            var amplified = frame.pixels
            for offset in amplified.indices where offset % 4 != 3 {
                amplified[offset] = UInt8(min(255, 8 * abs(Int(frame.pixels[offset]) - Int(baseline.pixels[offset]))))
            }
            try write(cropped(amplified), width, "\(stem)-diff-x8")
        }

        func patch(_ columns: ClosedRange<Int>, scale: Double) -> [SIMD3<Double>] {
            columns.map { cellX in
                let pixel = rgb(frame.pixels, at: sampleOffset(cellX))
                return SIMD3(Double(pixel.x), Double(pixel.y), Double(pixel.z)) / 255 * scale
            }
        }
        func bytes(_ encoded: SIMD3<Double>) -> [UInt8] {
            (0..<3).map { UInt8(min(255, (encoded[$0] * 255).rounded())) } + [255]
        }
        func mean(_ encoded: [SIMD3<Double>]) -> [UInt8] {
            let linear = linearMean(encoded)
            return bytes(SIMD3(encode(linear.x), encode(linear.y), encode(linear.z)))
        }
        let dry = patch(dryColumns, scale: 1)
        let submerged = patch(submergedColumns, scale: scale)
        let cells = (dry + submerged).flatMap(bytes)
        let meanRow = [mean(dry), mean(submerged)].flatMap { color in
            (0..<dry.count).flatMap { _ in color }
        }
        try write(cells + (0..<7).flatMap { _ in meanRow }, 2 * dry.count, "\(stem)-matched")
    }

    /// Writes RGBA bytes as a deflate-compressed PNG tagged sRGB, the image's
    /// own space, so ImageIO converts nothing (`PNGWriter` does not compress).
    private func writeCompressedPNG(_ pixels: [UInt8], width: Int, height: Int, to url: URL) throws {
        let image = try XCTUnwrap(CGImage(
            width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: width * 4,
            space: try XCTUnwrap(CGColorSpace(name: CGColorSpace.sRGB)),
            bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.last.rawValue),
            provider: try XCTUnwrap(CGDataProvider(data: Data(pixels) as CFData)),
            decode: nil, shouldInterpolate: false, intent: .defaultIntent))
        let destination = try XCTUnwrap(CGImageDestinationCreateWithURL(url as CFURL,
                                                                        UTType.png.identifier as CFString, 1, nil))
        CGImageDestinationAddImage(destination, image, nil)
        XCTAssertTrue(CGImageDestinationFinalize(destination), "write \(url.lastPathComponent)")
    }

    private func line(_ row: Row) -> String {
        let candidate = row.candidate.difference
        let control = row.control.difference
        let reaches = row.isThreshold ? (row.reaches ? "yes" : "no") : "-"
        return "LIGHT_TINT_ROW candidate=\(row.setting.candidate) setting=\(row.setting.name) "
            + "receiver=\(row.receiver == .sand ? "sand" : "rock") depth=\(row.depth) "
            + String(format: "dE00=%.3f da=%+.3f db=%+.3f gain=%.4f ",
                     candidate.dE00, candidate.da, candidate.db, row.candidate.gain)
            + String(format: "control_dE00=%.3f control_da=%+.3f control_db=%+.3f control_gain=%.4f ",
                     control.dE00, control.da, control.db, row.control.gain)
            + String(format: "L_dry=%.2f L_sub=%.2f ", candidate.lDry, candidate.lSub)
            + "sat=\(row.candidate.saturated || row.control.saturated ? 1 : 0) reaches=\(reaches) "
            + "identical_without_translucent=\(row.setting.identicalWithoutTranslucent ? "yes" : "no")"
    }

    /// The stated rule over the sand, depth 11 rows: the first of (a), (c) and
    /// (d) that reaches, else the question for the owner and the (b) result.
    private func recommendation(_ rows: [Row]) throws -> String {
        let threshold = rows.filter(\.isThreshold)
        let baseline = try XCTUnwrap(threshold.first { $0.setting.candidate == "baseline" })
        let ruled: String
        if let first = threshold.first(where: { ["a", "c", "d"].contains($0.setting.candidate) && $0.reaches }) {
            ruled = "recommend candidate=\(first.setting.candidate) setting=\(first.setting.name)"
        } else {
            let water = threshold.first { $0.setting.candidate == "b" && $0.reaches }
            ruled = "none reaches the threshold at 11 cells; "
                + "owner question: may water T exceed R/B 0.75 at 15 cells; "
                + "(b): " + (water.map { "\($0.setting.name) reaches" } ?? "no swept value reaches")
        }
        let prefix = String(format: "baseline_dE00=%.3f; ", baseline.candidate.difference.dE00)
        guard baseline.reaches else { return prefix + ruled }
        return prefix + "2.3 does not separate the baseline from the candidates; "
            + "owner question: which threshold separates them "
            + String(format: "(baseline dE00=%.3f, db=%+.3f); ",
                     baseline.candidate.difference.dE00, baseline.candidate.difference.db)
            + "by the stated rule: \(ruled)"
    }
}

// MARK: - Layout and settings

private let width = 128
private let height = 72
/// The beds' top row and the two 8-cell patches on it.
private let sampleRow = 13
private let dryColumns = 8...15
private let submergedColumns = 64...71
/// The exported texel rows (world y 8 to 47): beds, pool, lava and player.
private let exportRows = 24..<64

/// The attenuation masks measured: the shipped water texel, water with no
/// absorption (depth dimming kept), and water with a stronger red absorption.
private enum MapVariant: CaseIterable {
    case shipped, control, redOverBlue60, redOverBlue45, redOverBlue30

    func waterTexel(shipped: LightAttenuationMask.Texel) -> LightAttenuationMask.Texel {
        let redOverBlueAt15: Float
        switch self {
        case .shipped: return shipped
        case .control: return LightAttenuationMask.Texel(shipped.x, 0, 0, 0)
        case .redOverBlue60: redOverBlueAt15 = 0.60
        case .redOverBlue45: redOverBlueAt15 = 0.45
        case .redOverBlue30: redOverBlueAt15 = 0.30
        }
        // Green keeps the shipped ratio of green to red absorption.
        let red = -log(redOverBlueAt15) / 15
        return LightAttenuationMask.Texel(shipped.x, red, red * (shipped.z / shipped.y), shipped.w)
    }
}

private struct Setting {
    let candidate: String
    let name: String
    var ambient = RenderLightSource.defaultAmbientLevel
    var tintsColumn = false
    var chromaGain: Float?
    var variant = MapVariant.shipped
    let identicalWithoutTranslucent: Bool

    /// File name part, for example "d-ambient025".
    var slug: String {
        "\(candidate)-\(name.lowercased().filter { $0 != "=" && $0 != "." })"
    }

    static let all: [Setting] = [
        Setting(candidate: "baseline", name: "ambient=0.15", identicalWithoutTranslucent: true),
        Setting(candidate: "a", name: "column", tintsColumn: true, identicalWithoutTranslucent: true),
        Setting(candidate: "c", name: "k=2", chromaGain: 2, identicalWithoutTranslucent: false),
        Setting(candidate: "c", name: "k=4", chromaGain: 4, identicalWithoutTranslucent: false),
        Setting(candidate: "c", name: "k=8", chromaGain: 8, identicalWithoutTranslucent: false),
        Setting(candidate: "d", name: "ambient=0.25", ambient: 0.25, identicalWithoutTranslucent: false),
        Setting(candidate: "d", name: "ambient=0.35", ambient: 0.35, identicalWithoutTranslucent: false),
        Setting(candidate: "d", name: "ambient=0.50", ambient: 0.50, identicalWithoutTranslucent: false),
        // Shipped water transmits 0.981^15 = 0.75 of red over blue at 15 cells.
        Setting(candidate: "b", name: "RB15=0.75", identicalWithoutTranslucent: true),
        Setting(candidate: "b", name: "RB15=0.60", variant: .redOverBlue60, identicalWithoutTranslucent: true),
        Setting(candidate: "b", name: "RB15=0.45", variant: .redOverBlue45, identicalWithoutTranslucent: true),
        Setting(candidate: "b", name: "RB15=0.30", variant: .redOverBlue30, identicalWithoutTranslucent: true),
    ]
}

private struct IntegrityFailure: Error {}

private struct Layout {
    let receiver: Material
    let depth: Int
    let base: [UInt8]
    let maps: [MapVariant: [UInt8]]
    /// Every world cell, row major from y = 0.
    let materials: [Material]
    /// The layout's output line.
    let report: String

    var name: String { "\(receiver == .sand ? "sand" : "rock")-\(depth)" }
}

private struct Frame {
    var pixels: [UInt8]
    /// Per texel, whether a clamp of the composite binds.
    var saturated: [Bool]
}

private struct Measurement {
    let difference: PatchDifference
    /// Submerged over dry blue/red light factor.
    let gain: Double
    let saturated: Bool
}

private struct Row {
    let setting: Setting
    let receiver: Material
    let depth: Int
    let candidate: Measurement
    let control: Measurement

    var isThreshold: Bool { receiver == .sand && depth == 11 }
    var reaches: Bool { candidate.difference.dE00 >= 2.3 && control.difference.dE00 <= 1.15 }
}

// MARK: - Colour

/// The submerged patch against the dry one after lightness matching; `da` and
/// `db` are submerged minus dry, `lDry` and `lSub` are L* before matching.
private struct PatchDifference {
    let dE00: Double
    let da: Double
    let db: Double
    let lDry: Double
    let lSub: Double
    /// The encoded-space scale that matched the submerged patch's lightness.
    let scale: Double
}

/// Encoded (byte / 255) RGB of every pixel of an RGBA buffer.
private func encodedPatch(_ pixels: [UInt8]) -> [SIMD3<Double>] {
    stride(from: 0, to: pixels.count, by: 4).map {
        SIMD3(Double(pixels[$0]), Double(pixels[$0 + 1]), Double(pixels[$0 + 2])) / 255
    }
}

/// sRGB decoding without a clamp: values above 1 use the power branch.
private func decode(_ value: Double) -> Double {
    value <= 0.04045 ? value / 12.92 : pow((value + 0.055) / 1.055, 2.4)
}

/// The inverse of `decode`.
private func encode(_ linear: Double) -> Double {
    linear <= 0.0031308 ? linear * 12.92 : 1.055 * pow(linear, 1 / 2.4) - 0.055
}

/// Linear-light mean of encoded pixels, each first scaled by `scale`.
private func linearMean(_ pixels: [SIMD3<Double>], scale: Double = 1) -> SIMD3<Double> {
    pixels.reduce(SIMD3<Double>.zero) { sum, pixel in
        let scaled = pixel * scale
        return sum + SIMD3(decode(scaled.x), decode(scaled.y), decode(scaled.z))
    } / Double(pixels.count)
}

private func luminance(_ linear: SIMD3<Double>) -> Double {
    0.2126729 * linear.x + 0.7151522 * linear.y + 0.0721750 * linear.z
}

/// CIELAB (L, a, b) of linear sRGB, D65.
private func lab(_ linear: SIMD3<Double>) -> SIMD3<Double> {
    let x = 0.4124564 * linear.x + 0.3575761 * linear.y + 0.1804375 * linear.z
    let y = luminance(linear)
    let z = 0.0193339 * linear.x + 0.1191920 * linear.y + 0.9503041 * linear.z
    func f(_ t: Double) -> Double {
        let delta = 6.0 / 29
        return t > delta * delta * delta ? cbrt(t) : t / (3 * delta * delta) + 4.0 / 29
    }
    let fy = f(y)
    return SIMD3(116 * fy - 16, 500 * (f(x / 0.95047) - fy), 200 * (fy - f(z / 1.08883)))
}

/// Matches the submerged patch's luminance to the dry one by scaling its
/// encoded values (the operation the composite darkens with), then compares the
/// two in Lab. Nil for an unlit patch.
private func patchDifference(dry: [SIMD3<Double>], submerged: [SIMD3<Double>]) -> PatchDifference? {
    let dryLinear = linearMean(dry)
    let target = luminance(dryLinear)
    guard target > 0, submerged.contains(where: { $0.max() > 0 }) else { return nil }
    var low = 0.0
    var high = 1.0
    var doublings = 0
    while luminance(linearMean(submerged, scale: high)) < target {
        guard doublings < 64 else { return nil }
        high *= 2
        doublings += 1
    }
    for _ in 0..<200 where high - low > 1e-12 * high {
        let middle = (low + high) / 2
        if luminance(linearMean(submerged, scale: middle)) < target {
            low = middle
        } else {
            high = middle
        }
    }
    let dryLab = lab(dryLinear)
    let scale = (low + high) / 2
    let matched = lab(linearMean(submerged, scale: scale))
    return PatchDifference(dE00: ciede2000(dryLab, matched), da: matched.y - dryLab.y, db: matched.z - dryLab.z,
                           lDry: dryLab.x, lSub: lab(linearMean(submerged)).x, scale: scale)
}

/// CIEDE2000 (Sharma, Wu and Dalal 2005) with kL = kC = kH = 1.
private func ciede2000(_ first: SIMD3<Double>, _ second: SIMD3<Double>) -> Double {
    func radians(_ degrees: Double) -> Double { degrees * .pi / 180 }
    func chromaWeight(_ chroma: Double) -> Double {
        let seventh = pow(chroma, 7)
        return (seventh / (seventh + pow(25, 7))).squareRoot()
    }
    let meanChroma = (hypot(first.y, first.z) + hypot(second.y, second.z)) / 2
    let stretch = 1 + 0.5 * (1 - chromaWeight(meanChroma))
    func chromaAndHue(_ color: SIMD3<Double>) -> (chroma: Double, hue: Double) {
        let a = stretch * color.y
        let chroma = hypot(a, color.z)
        guard chroma > 0 else { return (0, 0) }
        let hue = atan2(color.z, a) * 180 / .pi
        return (chroma, hue < 0 ? hue + 360 : hue)
    }
    let (chroma1, hue1) = chromaAndHue(first)
    let (chroma2, hue2) = chromaAndHue(second)

    var hueStep = 0.0
    var meanHue = hue1 + hue2
    if chroma1 * chroma2 != 0 {
        hueStep = hue2 - hue1
        if hueStep > 180 { hueStep -= 360 }
        if hueStep < -180 { hueStep += 360 }
        if abs(hue1 - hue2) <= 180 {
            meanHue /= 2
        } else {
            meanHue = (meanHue + (meanHue < 360 ? 360 : -360)) / 2
        }
    }
    let lightnessDifference = second.x - first.x
    let chromaDifference = chroma2 - chroma1
    let hueDifference = 2 * (chroma1 * chroma2).squareRoot() * sin(radians(hueStep / 2))

    let meanLightness = (first.x + second.x) / 2
    let meanStretchedChroma = (chroma1 + chroma2) / 2
    let t = 1 - 0.17 * cos(radians(meanHue - 30)) + 0.24 * cos(radians(2 * meanHue))
        + 0.32 * cos(radians(3 * meanHue + 6)) - 0.20 * cos(radians(4 * meanHue - 63))
    let rotationAngle = 30 * exp(-pow((meanHue - 275) / 25, 2))
    let offsetLightness = pow(meanLightness - 50, 2)
    let lightnessScale = 1 + 0.015 * offsetLightness / (20 + offsetLightness).squareRoot()
    let chromaScale = 1 + 0.045 * meanStretchedChroma
    let hueScale = 1 + 0.015 * meanStretchedChroma * t
    let rotation = -sin(radians(2 * rotationAngle)) * 2 * chromaWeight(meanStretchedChroma)

    let lightnessTerm = lightnessDifference / lightnessScale
    let chromaTerm = chromaDifference / chromaScale
    let hueTerm = hueDifference / hueScale
    return (lightnessTerm * lightnessTerm + chromaTerm * chromaTerm + hueTerm * hueTerm
        + rotation * chromaTerm * hueTerm).squareRoot()
}
