import XCTest
@testable import GamePresentation
@testable import SimulationCore

final class EmissiveClassificationTests: XCTestCase {
    private static let background: [UInt8] = [0, 0, 0, 0]

    private func pixel(_ lightMap: [UInt8], viewport: FixtureViewport, at p: CellPosition) -> [UInt8] {
        let x = p.x - viewport.center.x + viewport.columns / 2
        let y = viewport.rows / 2 - 1 - p.y + viewport.center.y
        let offset = (y * viewport.columns + x) * 4
        return Array(lightMap[offset..<offset + 4])
    }

    /// `FixturePixels.lightMap` without the self-light floor: the same lights
    /// and masks through the `selfLightFloor: 0` seam.
    private func unflooredLightMap(_ snapshot: SimulationSnapshot, viewport: FixtureViewport) -> [UInt8] {
        let width = viewport.columns
        let height = viewport.rows
        let sources = LightingPass.fixtureLightSources(snapshot: snapshot, viewport: viewport, character: nil)
        let camera = LightingPass.projectionCamera(for: nil, viewport: viewport)
        let packed = LightingPass.packedLights(from: sources, camera: camera, width: width, height: height)
        let masks = LightingPass.lightMasks(snapshot: snapshot, viewport: viewport, residentChunks: nil)
        return LightingPass.lightMap(
            packedLights: packed,
            tileLists: LightTileLists(lights: packed, width: width, height: height),
            attenuationMask: masks.attenuation,
            glintMask: masks.glint,
            width: width,
            height: height,
            selfLightFloor: 0
        )
    }

    /// Emissive cell center pixels must match their material's light color × intensity,
    /// rounded to the nearest byte, before the self-light floor; the shipping map
    /// raises each of them to the floor (128). Cells are spaced farther apart than
    /// the largest light radius so no falloff reaches another cell's center. Cold
    /// pitch/oil and empty cells must not emit and get no floor.
    func testEmissiveClassificationMatchesMaterialAndBurningState() throws {
        let viewport = try XCTUnwrap(FixtureViewport(drawableWidth: 1000, drawableHeight: 600,
                                                     center: .init(x: 0, y: 0), longEdgeCells: 200))
        var simulation = Simulation(seed: 0)
        let fire = CellPosition(x: -60, y: 0)
        let lava = CellPosition(x: 60, y: 0)
        let pitch = CellPosition(x: -60, y: 45)
        let oil = CellPosition(x: 60, y: 45)
        let magic = CellPosition(x: 0, y: -45)
        for (material, position) in [(Material.fire, fire), (.lava, lava), (.pitch, pitch),
                                     (.oil, oil), (.magicLiquid, magic)] {
            try simulation.enqueue(.init(tick: 1, position: position, material: material))
        }
        // Physics disabled far from the test area so placed cells do not move.
        try simulation.advance(activeChunks: ChunkRegion(x: 1000...1000, y: 1000...1000))
        try simulation.setThermalState(.init(temperature: 4000, isBurning: true), at: pitch)
        try simulation.setThermalState(.init(temperature: 4000, isBurning: true), at: oil)
        let snapshot = simulation.snapshot
        let lightMap = FixturePixels.lightMap(snapshot: snapshot, viewport: viewport)
        let unfloored = unflooredLightMap(snapshot, viewport: viewport)

        // Each emissive cell center: color × intensity × 255, rounded to nearest.
        XCTAssertEqual(pixel(unfloored, viewport: viewport, at: fire), [20, 9, 2, 255])
        XCTAssertEqual(pixel(unfloored, viewport: viewport, at: lava), [13, 4, 1, 255])
        XCTAssertEqual(pixel(unfloored, viewport: viewport, at: pitch), [20, 12, 4, 255])
        XCTAssertEqual(pixel(unfloored, viewport: viewport, at: oil), [20, 12, 4, 255])
        XCTAssertEqual(pixel(unfloored, viewport: viewport, at: magic), [14, 4, 20, 255])
        // The shipping map raises every emitting cell to the self-light floor.
        for position in [fire, lava, pitch, oil, magic] {
            XCTAssertEqual(pixel(lightMap, viewport: viewport, at: position), [128, 128, 128, 255], "\(position)")
        }

        // Cold pitch no longer emits; empty cells emit nothing.
        try simulation.setThermalState(.init(temperature: 3960, isBurning: false), at: pitch)
        let coldSnapshot = simulation.snapshot
        let coldMap = FixturePixels.lightMap(snapshot: coldSnapshot, viewport: viewport)
        let coldUnfloored = unflooredLightMap(coldSnapshot, viewport: viewport)
        let cold = CellPosition(x: 0, y: 0)
        for map in [coldMap, coldUnfloored] {
            XCTAssertEqual(pixel(map, viewport: viewport, at: pitch), Self.background)
            XCTAssertEqual(pixel(map, viewport: viewport, at: cold), Self.background)
        }

        // Snapshot is immutable: rasterizing again gives identical bytes.
        let lightMap2 = FixturePixels.lightMap(snapshot: snapshot, viewport: viewport)
        XCTAssertEqual(lightMap, lightMap2)
    }

    /// Player light stays at full intensity through its radius, then smoothly
    /// fades to zero at twice that radius.
    func testPlayerLightFalloffGradient() throws {
        // The body's centre cell is world (0, 0). The viewport is centered 20 cells
        // to the right of it, so the whole falloff, out to twice the light radius,
        // is sampled rather than clipped by the frame edge.
        let character = FixtureCharacter(position: .init(x: -FixtureCharacter.width / 2,
                                                         y: -FixtureCharacter.height / 2))
        let viewport = try XCTUnwrap(FixtureViewport(drawableWidth: 1200, drawableHeight: 720,
                                                     center: .init(x: 20, y: 0)))
        let snapshot = Simulation(seed: 0).snapshot
        // No wand in her hand: the test measures the player light alone.
        var witch = WitchBody(at: character.position)
        witch.isWandHeld = false
        let lightMap = FixturePixels.lightMap(snapshot: snapshot, viewport: viewport,
                                              character: character, witch: RenderWitch(witch))

        let centerX = viewport.columns / 2 - viewport.center.x  // screen x of world (0,0)
        let centerY = viewport.rows / 2 - 1          // screen y of world (0,0)
        // White player intensity is 0.6×255 = 153 through radius 110; at 1.5×
        // radius smoothstep is halfway through its fade: Float(0.6) × 0.5 × 255
        // is exactly 76.5 in Float, which rounds half to even, to 76.
        let samples: [(distance: Int, expected: UInt8)] = [
            (0, 153), (1, 153), (110, 153), (165, 76), (220, 0)
        ]
        for (distance, expected) in samples {
            let px = centerX + distance
            let py = centerY
            let offset = (py * viewport.columns + px) * 4
            let pixel = Array(lightMap[offset..<offset + 4])
            // All channels equal (white light).
            XCTAssertEqual(pixel[0], pixel[1], "distance \(distance)")
            XCTAssertEqual(pixel[0], pixel[2], "distance \(distance)")
            XCTAssertEqual(pixel[0], expected, "distance \(distance)")
            if distance < 220 && expected > 0 {
                XCTAssertEqual(pixel[3], 255, "distance \(distance)")
            } else {
                XCTAssertEqual(pixel[3], 0, "distance \(distance)")
            }
        }
    }
}
