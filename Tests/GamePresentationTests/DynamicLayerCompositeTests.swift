import XCTest
@testable import GamePresentation

/// `RenderGraph.compositeDynamicLayers`: projectiles (2), particles (3) and
/// creatures (4) over a base buffer. Expected values are literal bytes, so a
/// change to the blend arithmetic or its rounding fails here.
final class DynamicLayerCompositeTests: XCTestCase {

    private let base: [UInt8] = [200, 50, 0, 255]
    private let clearBase: [UInt8] = [200, 50, 0, 0]
    private let translucentParticle: [UInt8] = [0, 100, 255, 128]
    private let opaqueParticle: [UInt8] = [10, 20, 30, 255]
    private let projectile: [UInt8] = [60, 70, 80, 255]
    private let creature: [UInt8] = [1, 2, 3, 255]

    /// Seven layers; 2, 3 and 4 are transparent unless given. The layers the
    /// function must not read as dynamic (0, 1, 5, 6) are opaque.
    private func makeLayers(
        projectiles: [UInt8]? = nil,
        particles: [UInt8]? = nil,
        creatures: [UInt8]? = nil,
        pixelCount: Int = 1
    ) -> [LayerOutput] {
        let other = LayerOutput(pixels: Array((0..<pixelCount).map { _ in [9, 9, 9, 255] as [UInt8] }.joined()))
        let transparent = [UInt8](repeating: 0, count: pixelCount * 4)
        return [
            other, other,
            LayerOutput(pixels: projectiles ?? transparent),
            LayerOutput(pixels: particles ?? transparent),
            LayerOutput(pixels: creatures ?? transparent),
            other, other
        ]
    }

    private func composite(_ layers: [LayerOutput], over rgba: [UInt8], pixelCount: Int = 1) -> [UInt8] {
        var result = rgba
        RenderGraph.compositeDynamicLayers(layers, onto: &result, pixelCount: pixelCount)
        return result
    }

    // MARK: - Particles

    func testTransparentParticleLeavesTheBaseUntouched() {
        let layers = makeLayers(particles: [7, 8, 9, 0])
        XCTAssertEqual(composite(layers, over: base), [200, 50, 0, 255])
        XCTAssertEqual(composite(layers, over: clearBase), [200, 50, 0, 0])
    }

    func testOpaqueParticleCopiesItsColour() {
        XCTAssertEqual(composite(makeLayers(particles: opaqueParticle), over: base), [10, 20, 30, 255])
    }

    func testTranslucentParticleBlendsSourceOverTruncated() {
        XCTAssertEqual(composite(makeLayers(particles: translucentParticle), over: base), [99, 75, 128, 255])
    }

    func testDrawnParticleWritesOpaqueAlpha() {
        XCTAssertEqual(composite(makeLayers(particles: translucentParticle), over: clearBase), [99, 75, 128, 255])
        XCTAssertEqual(composite(makeLayers(particles: opaqueParticle), over: clearBase), [10, 20, 30, 255])
    }

    func testParticleAlphaNextToTheLimitsStillBlends() {
        XCTAssertEqual(composite(makeLayers(particles: [0, 0, 0, 1]), over: base), [199, 49, 0, 255])
        XCTAssertEqual(
            composite(makeLayers(particles: [200, 200, 200, 254]), over: [0, 0, 0, 255]), [199, 199, 199, 255]
        )
    }

    // MARK: - Order

    func testCreatureOverwritesParticle() {
        for particle in [translucentParticle, opaqueParticle] {
            let layers = makeLayers(particles: particle, creatures: creature)
            XCTAssertEqual(composite(layers, over: base), [1, 2, 3, 255], "particle \(particle)")
        }
    }

    func testParticleDrawsOverProjectile() {
        let opaque = makeLayers(projectiles: projectile, particles: opaqueParticle)
        XCTAssertEqual(composite(opaque, over: base), [10, 20, 30, 255])
        let translucent = makeLayers(projectiles: [200, 50, 0, 255], particles: translucentParticle)
        XCTAssertEqual(composite(translucent, over: [5, 5, 5, 255]), [99, 75, 128, 255])
    }

    // MARK: - Projectiles and creatures

    func testProjectilesAndCreaturesDoNotBlendBelowFullAlpha() {
        for alpha: UInt8 in [0, 128, 254] {
            let pixel: [UInt8] = [1, 2, 3, alpha]
            XCTAssertEqual(
                composite(makeLayers(projectiles: pixel), over: base), [200, 50, 0, 255], "projectile alpha \(alpha)"
            )
            XCTAssertEqual(
                composite(makeLayers(creatures: pixel), over: base), [200, 50, 0, 255], "creature alpha \(alpha)"
            )
        }
    }

    // MARK: - Bounds

    func testShortLayerListDrawsOnlyTheLayersItHolds() {
        let layers = makeLayers(projectiles: projectile, particles: opaqueParticle, creatures: creature)
        XCTAssertEqual(composite(Array(layers.prefix(2)), over: base), [200, 50, 0, 255])
        XCTAssertEqual(composite(Array(layers.prefix(3)), over: base), [60, 70, 80, 255])
        XCTAssertEqual(composite(Array(layers.prefix(4)), over: base), [10, 20, 30, 255])
    }

    func testPixelsAreIndependentAndStopAtPixelCount() {
        let clear: [UInt8] = [0, 0, 0, 0]
        let layers = makeLayers(
            projectiles: projectile + clear + clear + projectile,
            particles: clear + translucentParticle + clear + opaqueParticle,
            creatures: clear + clear + creature + creature,
            pixelCount: 4
        )
        let expected: [UInt8] = [
            60, 70, 80, 255,
            99, 75, 128, 255,
            1, 2, 3, 255,
            200, 50, 0, 255
        ]
        XCTAssertEqual(composite(layers, over: base + base + base + base, pixelCount: 3), expected)
    }
}
