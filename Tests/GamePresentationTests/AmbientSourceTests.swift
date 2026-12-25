import XCTest
@testable import GamePresentation
import SimulationCore
import Foundation

/// The composite's ambient comes from the frame's ambient light source.
final class AmbientSourceTests: XCTestCase {

    func testLitFixtureCompositeMatchesBaseCapture() throws {
        let viewport = try XCTUnwrap(FixtureViewport(drawableWidth: 4, drawableHeight: 2, longEdgeCells: 4))
        let ambient = builtFrame().ambientLevel
        let expected: [UInt8] = [
            30, 18, 10, 255, 38, 38, 38, 255, 200, 120, 64, 255, 255, 38, 38, 255,
            36, 72, 12, 255, 11, 10, 234, 255, 0, 0, 0, 255, 48, 29, 0, 255
        ]

        let pixels = RenderGraph.composite(
            fixtureLayers(base: fixtureBase, light: fixtureLight),
            viewport: viewport,
            frame: builtFrame(),
            camera: nil,
            lighting: .lit(ambient: ambient)
        )

        XCTAssertEqual(pixels, expected, "actual bytes: \(pixels)")
    }

    func testBuiltFrameAmbientLevelIsDefaultConstant() throws {
        let frame = builtFrame()
        let source = try XCTUnwrap(frame.lightSources.first { $0.type.isAmbient })

        XCTAssertEqual(frame.ambientLevel.bitPattern, RenderLightSource.defaultAmbientLevel.bitPattern)
        XCTAssertEqual(source.color, SIMD3<Float>(repeating: RenderLightSource.defaultAmbientLevel))
        XCTAssertEqual(source.intensity, 1)
    }

    func testHalfAmbientSourceCompositesUnlitCellAtHalfBase() throws {
        let frame = makeFrame(lightSources: [ambientSource(id: 1, color: SIMD3(repeating: 0.5), intensity: 1)])
        XCTAssertEqual(frame.ambientLevel, 0.5)

        let pixels = try compositeUnlitAndFullyLitCell(frame: frame)

        XCTAssertEqual(Array(pixels[0..<4]), [100, 60, 32, 255])
    }

    func testFrameWithoutAmbientSourceHasZeroAmbient() throws {
        let point = RenderLightSource(
            id: 2,
            type: .point,
            position: CellPosition(x: 0, y: 0),
            color: SIMD3(repeating: 1),
            radius: 8,
            castsOcclusion: true,
            intensity: 1,
            shadowSoftness: RenderLightSource.defaultShadowSoftness
        )
        for lightSources in [[], [point]] {
            let frame = makeFrame(lightSources: lightSources)
            XCTAssertEqual(frame.ambientLevel, 0)
            XCTAssertNotEqual(frame.ambientLevel, RenderLightSource.defaultAmbientLevel)

            let pixels = try compositeUnlitAndFullyLitCell(frame: frame)

            XCTAssertEqual(Array(pixels[0..<4]), [0, 0, 0, 255], "unlit cell, \(lightSources.count) sources")
            XCTAssertEqual(Array(pixels[4..<8]), [200, 120, 64, 255], "lit cell, \(lightSources.count) sources")
        }
    }

    func testAmbientLevelSumsAmbientSourcesOnly() {
        let point = RenderLightSource(
            id: 3,
            type: .point,
            position: CellPosition(x: 0, y: 0),
            color: SIMD3(repeating: 1),
            radius: 8,
            castsOcclusion: true,
            intensity: 1,
            shadowSoftness: RenderLightSource.defaultShadowSoftness
        )
        let summed = makeFrame(lightSources: [
            ambientSource(id: 1, color: SIMD3(repeating: 0.25), intensity: 1),
            point,
            ambientSource(id: 2, color: SIMD3(repeating: 0.25), intensity: 1)
        ])
        XCTAssertEqual(summed.ambientLevel, 0.5)

        let tinted = makeFrame(lightSources: [ambientSource(id: 1, color: SIMD3(0.2, 0.5, 0.1), intensity: 0.5)])
        XCTAssertEqual(tinted.ambientLevel, 0.25)
    }
}

/// Base RGB per pixel of the 4x2 fixture.
private let fixtureBase: [SIMD3<UInt8>] = [
    SIMD3(200, 120, 64), SIMD3(255, 255, 255), SIMD3(200, 120, 64), SIMD3(255, 255, 255),
    SIMD3(90, 180, 30), SIMD3(17, 33, 250), SIMD3(0, 0, 0), SIMD3(255, 128, 1)
]

/// Light map RGB per pixel of the 4x2 fixture.
private let fixtureLight: [SIMD3<UInt8>] = [
    SIMD3(0, 0, 0), SIMD3(0, 0, 0), SIMD3(255, 255, 255), SIMD3(255, 0, 0),
    SIMD3(64, 64, 64), SIMD3(128, 40, 200), SIMD3(255, 255, 255), SIMD3(10, 20, 30)
]

/// Opaque RGBA bytes for `colors`.
private func opaqueRGBA(_ colors: [SIMD3<UInt8>]) -> [UInt8] {
    colors.flatMap { [$0.x, $0.y, $0.z, 255] }
}

/// The seven composite layers: background `base`, lighting `light`, the rest empty.
private func fixtureLayers(base: [SIMD3<UInt8>], light: [SIMD3<UInt8>]) -> [LayerOutput] {
    let empty = LayerOutput(pixels: [UInt8](repeating: 0, count: base.count * 4))
    var layers = [LayerOutput](repeating: empty, count: 7)
    layers[0] = LayerOutput(pixels: opaqueRGBA(base))
    layers[5] = LayerOutput(pixels: opaqueRGBA(light))
    return layers
}

/// A frame built by the game's `RenderFrameBuilder`.
private func builtFrame() -> RenderFrame {
    var tracking: RenderFrameBuilder.DeadCreatureTracking = [:]
    return RenderFrameBuilder.make(
        snapshot: Simulation(seed: 1).snapshot,
        previousSnapshot: nil,
        character: FixtureCharacter(position: CellPosition(x: 0, y: 0)),
        witch: nil,
        creatures: [],
        blastFlash: nil,
        projectileSnapshots: [],
        debrisSnapshots: [],
        rigidBodySnapshots: [],
        deadCreatureTracking: &tracking
    )
}

/// A hand-built frame carrying only `lightSources`.
private func makeFrame(lightSources: [RenderLightSource]) -> RenderFrame {
    RenderFrame(
        materialDirtyRects: [],
        creatures: [],
        particleEmitters: [],
        lightSources: lightSources,
        camera: CameraData(targetCenter: SIMD2<Float>(0, 0)),
        tick: 0
    )
}

/// An ambient light source shaped like the one the game builds.
private func ambientSource(id: UInt64, color: SIMD3<Float>, intensity: Float) -> RenderLightSource {
    RenderLightSource(
        id: id,
        type: .ambient,
        position: CellPosition(x: 0, y: 0),
        color: color,
        radius: 0,
        castsOcclusion: false,
        intensity: intensity,
        shadowSoftness: 0
    )
}

/// Composites a 2x1 scene of base 200,120,64 lit with `frame.ambientLevel`:
/// cell 0 has no light, cell 1 has full white light.
private func compositeUnlitAndFullyLitCell(frame: RenderFrame) throws -> [UInt8] {
    let viewport = try XCTUnwrap(FixtureViewport(drawableWidth: 2, drawableHeight: 1, longEdgeCells: 2))
    XCTAssertEqual(viewport.columns * viewport.rows, 2)
    return RenderGraph.composite(
        fixtureLayers(
            base: [SIMD3(200, 120, 64), SIMD3(200, 120, 64)],
            light: [SIMD3(0, 0, 0), SIMD3(255, 255, 255)]
        ),
        viewport: viewport,
        frame: frame,
        camera: nil,
        lighting: .lit(ambient: frame.ambientLevel)
    )
}
