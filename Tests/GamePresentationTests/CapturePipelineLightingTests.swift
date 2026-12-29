import XCTest
import GamePresentation
@testable import SimulationCore

final class CapturePipelineLightingTests: XCTestCase {
    /// The combined pipeline (rasterize + lightMap + applyLightMap with ambient 0.15)
    /// must produce darker pixels than unlit rasterization when no emissive light
    /// reaches a cell. This verifies darkness/ambient is applied in the capture path.
    func testCapturePipelineAppliesAmbientDarkness() throws {
        let viewport = try XCTUnwrap(FixtureViewport(drawableWidth: 1000, drawableHeight: 600,
                                                     center: .init(x: 0, y: 0), longEdgeCells: 200))
        var simulation = Simulation(seed: 12345)
        // Place a non-emissive material (sand) at world origin so base color is non-zero.
        try simulation.enqueue(.init(tick: 1, position: .init(x: 0, y: 0), material: .sand))
        try simulation.advance(activeChunks: ChunkRegion(x: 1000...1000, y: 1000...1000))
        let snapshot = simulation.snapshot

        // Unlit rasterization (base color at cell resolution).
        let (basePixels, _, _) = FixturePixels.rasterize(snapshot: snapshot, viewport: viewport, character: nil)

        // Lit pipeline: lightMap (no character = emissive only) + applyLightMap(ambient: 0.15).
        let light = FixturePixels.lightMap(snapshot: snapshot, viewport: viewport, character: nil)
        var litPixels = basePixels
        FixturePixels.applyLightMap(to: &litPixels, lightMap: light, width: viewport.columns, height: viewport.rows, ambient: 0.15)

        // At a cell with sand but no emissive light, lit should be base * 0.15 (darker).
        let screenCenter = (viewport.columns / 2, viewport.rows / 2 - 1)
        let idx = (screenCenter.1 * viewport.columns + screenCenter.0) * 4
        let baseR = Float(basePixels[idx]) / 255.0
        let baseG = Float(basePixels[idx + 1]) / 255.0
        let baseB = Float(basePixels[idx + 2]) / 255.0
        let litR = Float(litPixels[idx]) / 255.0
        let litG = Float(litPixels[idx + 1]) / 255.0
        let litB = Float(litPixels[idx + 2]) / 255.0

        // With no light contribution, out = base * clamp(ambient + 0, 0, 1) ≈ base * 0.15
        XCTAssertLessThan(litR, baseR * 0.2, "Red channel not darkened by ambient")
        XCTAssertLessThan(litG, baseG * 0.2, "Green channel not darkened by ambient")
        XCTAssertLessThan(litB, baseB * 0.2, "Blue channel not darkened by ambient")
        XCTAssertGreaterThan(litR, 0, "Should not be fully black (ambient > 0)")
    }

    /// With a character, player light brightens pixels around the character body
    /// center toward (never past) their base colour. At twice the player light
    /// radius (220 cells), pixels equal base * ambient.
    func testCapturePipelinePlayerLightRadius() throws {
        let character = FixtureCharacter(position: .init(x: -2, y: 6)) // default spawn
        let viewport = try XCTUnwrap(FixtureViewport(drawableWidth: 1200, drawableHeight: 720,
                                                     center: .init(x: 0, y: 0), longEdgeCells: 500))
        var simulation = Simulation(seed: 12345)
        // Fill with sand so base color is consistent and non-zero.
        for x in -20...20 {
            for y in -20...20 {
                try simulation.enqueue(.init(tick: 1, position: .init(x: x, y: y), material: .sand))
            }
        }
        try simulation.advance(activeChunks: ChunkRegion(x: 1000...1000, y: 1000...1000))
        let snapshot = simulation.snapshot

        // No wand in her hand: the test measures the player light alone.
        var witch = WitchBody(at: character.position)
        witch.isWandHeld = false
        let (basePixels, _, _) = FixturePixels.rasterize(snapshot: snapshot, viewport: viewport, character: character)
        let light = FixturePixels.lightMap(snapshot: snapshot, viewport: viewport, character: character,
                                           witch: RenderWitch(witch))
        var litPixels = basePixels
        FixturePixels.applyLightMap(to: &litPixels, lightMap: light, width: viewport.columns, height: viewport.rows, ambient: 0.15)

        // Character body center in screen coordinates (world -> screen transform).
        let centerX = character.cameraCenter.x - viewport.center.x + viewport.columns / 2
        let centerY = viewport.rows / 2 - 1 - character.cameraCenter.y + viewport.center.y

        // The sampled texel is the player light's own: falloff 1, white, intensity
        // 0.6. Its four soft-shadow rays start up to 1.4 cells away in the
        // surrounding sand (depth 1.5) and cross 0.030, 0.241, 0.684, and 0.773
        // cells of it before reaching the unattenuated light cell, so
        // transmission is the mean of 1 / (1 + (path / 1.5)^2) = 0.898 and
        // lit = base * (0.15 + 0.6 * 0.898), within 1/255 for byte rounding of
        // the light map and the composite.
        let nearIdx = (centerY * viewport.columns + centerX) * 4
        let baseNearR = Float(basePixels[nearIdx]) / 255.0
        let litNearR = Float(litPixels[nearIdx]) / 255.0
        XCTAssertGreaterThan(baseNearR, 0.1, "The sample needs a visible base colour")
        XCTAssertEqual(
            litNearR,
            baseNearR * (0.15 + 0.6 * 0.898),
            accuracy: 1.0 / 255.0,
            "Near the player light, lit follows ambient plus the player light"
        )

        // At the outer fade boundary (220 cells), there is no player light.
        let farX = centerX + 220
        let farY = centerY
        guard farX < viewport.columns else {
            throw XCTSkip("Viewport not wide enough for far sample")
        }
        let farIdx = (farY * viewport.columns + farX) * 4
        let baseFarR = Float(basePixels[farIdx]) / 255.0
        let litFarR = Float(litPixels[farIdx]) / 255.0
        // With no player light contribution, out = base * clamp(0.15 + 0) = base * 0.15
        XCTAssertEqual(litFarR, baseFarR * 0.15, accuracy: 0.02, "At the outer radius, only ambient light remains")
    }

    /// Pipeline is deterministic: same snapshot always produces identical lit frames.
    func testCapturePipelineDeterministic() throws {
        let viewport = try XCTUnwrap(FixtureViewport(drawableWidth: 800, drawableHeight: 450,
                                                     center: .init(x: 0, y: 0), longEdgeCells: 200))
        var simulation = Simulation(seed: 42)
        try simulation.enqueue(.init(tick: 1, position: .init(x: 5, y: 5), material: .sand))
        try simulation.enqueue(.init(tick: 1, position: .init(x: -5, y: -5), material: .fire))
        try simulation.advance(activeChunks: ChunkRegion(x: 1000...1000, y: 1000...1000))
        let snapshot = simulation.snapshot

        let (base1, _, _) = FixturePixels.rasterize(snapshot: snapshot, viewport: viewport, character: nil)
        let light1 = FixturePixels.lightMap(snapshot: snapshot, viewport: viewport, character: nil)
        var lit1 = base1
        FixturePixels.applyLightMap(to: &lit1, lightMap: light1, width: viewport.columns, height: viewport.rows, ambient: 0.15)

        let (base2, _, _) = FixturePixels.rasterize(snapshot: snapshot, viewport: viewport, character: nil)
        let light2 = FixturePixels.lightMap(snapshot: snapshot, viewport: viewport, character: nil)
        var lit2 = base2
        FixturePixels.applyLightMap(to: &lit2, lightMap: light2, width: viewport.columns, height: viewport.rows, ambient: 0.15)

        XCTAssertEqual(lit1, lit2, "Pipeline must be deterministic for replay/digest stability")
    }

    /// applyLightMap with ambient=1.0 + no light = identity (base unchanged) for
    /// every byte value in every channel: the loading-screen draw.
    func testApplyLightMapAmbientIdentity() throws {
        let width = 256
        let height = 1
        var pixels = [UInt8](repeating: 0, count: width * height * 4)
        for value in 0..<width {
            let idx = value * 4
            pixels[idx] = UInt8(value)
            pixels[idx + 1] = UInt8(255 - value)
            pixels[idx + 2] = UInt8((value * 7) & 0xff)
            pixels[idx + 3] = UInt8(value)
        }
        let base = pixels
        let light = [UInt8](repeating: 0, count: width * height * 4)

        FixturePixels.applyLightMap(to: &pixels, lightMap: light, width: width, height: height, ambient: 1.0)

        XCTAssertEqual(pixels, base, "Ambient 1 with a black light map leaves every byte unchanged")
    }
}