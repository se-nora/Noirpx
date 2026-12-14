import Foundation
import XCTest
@testable import GamePresentation
@testable import SimulationCore

/// The measurement-only emitter light reductions: determinism, pass-through of
/// non-emitter lights, intensity preservation and world anchoring of the block
/// merge, the rim rule, and the `rimFloor` self-light floor.
final class EmitterLightReductionTests: XCTestCase {
    // MARK: - Every variant

    func testEveryVariantIsDeterministic() throws {
        let sources = try SharedLightingCave.lava.get().scene.frame.lightSources
        for reduction in EmitterLightReduction.allCases {
            XCTAssertEqual(reduction.reduce(sources), reduction.reduce(sources), reduction.label)
        }
    }

    func testPerCellReturnsInputUnchanged() throws {
        let sources = try SharedLightingCave.lava.get().scene.frame.lightSources
        XCTAssertGreaterThan(sources.filter { $0.type == .lava }.count, 1000)
        XCTAssertEqual(EmitterLightReduction.perCell.reduce(sources), sources)
    }

    func testListsWithoutEmittersPassThroughInOrder() {
        let spellImpact = RenderLightSource(
            id: UInt64.max - 3, type: .spell, position: CellPosition(x: 4, y: 4),
            color: SIMD3<Float>(0.7, 0.2, 1.0), radius: 8, castsOcclusion: true, intensity: 0.4,
            shadowSoftness: RenderLightSource.defaultShadowSoftness
        )
        let creature = RenderLightSource(
            id: 0x4000_0000_0000_0007, type: .creature, position: CellPosition(x: 5, y: 4),
            color: SIMD3<Float>(1.0, 0.35, 0.08), radius: 14, castsOcclusion: true, intensity: 0.35,
            shadowSoftness: RenderLightSource.defaultShadowSoftness
        )
        let lists: [[RenderLightSource]] = [
            [],
            [Self.player(at: CellPosition(x: 0, y: 0))],
            [creature, Self.player(at: CellPosition(x: 4, y: 5)), spellImpact]
        ]
        for reduction in EmitterLightReduction.allCases {
            for list in lists {
                XCTAssertEqual(reduction.reduce(list), list, reduction.label)
            }
        }
    }

    func testIsolatedEmitterIsKept() {
        let sources = [
            Self.player(at: CellPosition(x: -30, y: 0)),
            Self.emitter(.lava, x: -37, y: -5, id: 1000)
        ]
        for reduction in EmitterLightReduction.allCases {
            XCTAssertEqual(reduction.reduce(sources), sources, reduction.label)
        }
    }

    // MARK: - Blocks

    func testBlockVariantsPreserveTotalIntensityPerKind() throws {
        let lava = try SharedLightingCave.lava.get().scene.frame.lightSources
        // A 2 x 2 checkerboard of fire and lava inside one aligned block of
        // either size.
        let mixed = [
            Self.emitter(.fire, x: 100, y: 100, id: 1),
            Self.emitter(.lava, x: 101, y: 100, id: 2),
            Self.emitter(.lava, x: 100, y: 101, id: 3),
            Self.emitter(.fire, x: 101, y: 101, id: 4)
        ]
        for reduction in [EmitterLightReduction.block2, .block4] {
            for sources in [lava, mixed] {
                let reduced = reduction.reduce(sources)
                XCTAssertLessThanOrEqual(reduced.count, sources.count, reduction.label)
                for type in [RenderLightSource.LightType.lava, .fire] {
                    let before = Self.totalIntensity(sources, type: type)
                    let after = Self.totalIntensity(reduced, type: type)
                    XCTAssertEqual(after, before, accuracy: before * 1e-5, "\(reduction.label) \(type)")
                }
            }
            XCTAssertLessThan(reduction.reduce(lava).count, lava.count, reduction.label)
            let reducedMixed = reduction.reduce(mixed)
            XCTAssertEqual(reducedMixed.filter { $0.type == .fire }.count, 1, reduction.label)
            XCTAssertEqual(reducedMixed.filter { $0.type == .lava }.count, 1, reduction.label)
        }
    }

    func testBlockMergeOfTwoCells() throws {
        let sources = [
            Self.emitter(.lava, x: -2, y: -2, id: 1000),
            Self.emitter(.lava, x: -1, y: -1, id: 1001)
        ]
        let merged = EmitterLightReduction.block2.reduce(sources)
        XCTAssertEqual(merged.count, 1)
        let light = try XCTUnwrap(merged.first)
        // Centroid (-1.5, -1.5) rounds up to (-1, -1); the farther member is
        // sqrt(2) away.
        XCTAssertEqual(light, RenderLightSource(
            id: 1000,
            type: .lava,
            position: CellPosition(x: -1, y: -1),
            color: sources[0].color,
            radius: 6 + Float(2).squareRoot(),
            castsOcclusion: true,
            intensity: 0.1,
            shadowSoftness: RenderLightSource.defaultShadowSoftness
        ))
    }

    func testBlockAlignmentIsWorldAnchored() throws {
        let diagonal = [
            Self.emitter(.lava, x: -2, y: -2, id: 1000),
            Self.emitter(.lava, x: -1, y: -1, id: 1001)
        ]
        let acrossZero = [
            Self.emitter(.lava, x: -1, y: 0, id: 1000),
            Self.emitter(.lava, x: 0, y: 0, id: 1001)
        ]
        for reduction in [EmitterLightReduction.block2, .block4] {
            XCTAssertEqual(reduction.reduce(diagonal).count, 1, reduction.label)
            XCTAssertEqual(reduction.reduce(acrossZero), acrossZero, reduction.label)
        }

        var cells: [(CellPosition, Material)] = []
        for y in -9...6 {
            for x in -21...18 {
                cells.append((CellPosition(x: x, y: y), .lava))
            }
        }
        let snapshot = try LightingFixtureScene.snapshot(cells)
        var reducedPerViewport: [[EmitterLightReduction: [RenderLightSource]]] = []
        for center in [CellPosition(x: 0, y: 0), CellPosition(x: 5, y: -3)] {
            let viewport = try Self.viewport(center: center)
            let range = viewport.visibleCellRange
            XCTAssertTrue(range.contains(CellPosition(x: -21, y: -9)) && range.contains(CellPosition(x: 18, y: 6)))
            let sources = LightingPass.fixtureLightSources(snapshot: snapshot, viewport: viewport, character: nil)
            XCTAssertEqual(sources.filter { $0.type == .lava }.count, 40 * 16)
            var reduced: [EmitterLightReduction: [RenderLightSource]] = [:]
            for reduction in [EmitterLightReduction.block2, .block4] {
                reduced[reduction] = reduction.reduce(sources).filter { $0.type == .lava }.map(Self.withoutID)
            }
            reducedPerViewport.append(reduced)
        }
        for reduction in [EmitterLightReduction.block2, .block4] {
            let first = try XCTUnwrap(reducedPerViewport[0][reduction])
            XCTAssertLessThan(first.count, 40 * 16, reduction.label)
            XCTAssertEqual(first, reducedPerViewport[1][reduction], reduction.label)
        }
    }

    /// Every (material, burning) pair that emits light is recognised from the
    /// real `fixtureLightSources` output, so two such cells of one 2 x 2 block
    /// merge. Fails if an emitter's tuple is missing from the reduction's kinds.
    func testEveryEmittingCellStateMergesInsideABlock() throws {
        let cells = [CellPosition(x: -2, y: -2), CellPosition(x: -1, y: -1)]
        let viewport = try Self.viewport(center: CellPosition(x: 0, y: 0))
        let camera = LightingPass.projectionCamera(for: nil, viewport: viewport)
        var emitting = 0
        for material in Material.allCases where material != .empty {
            for burning in [false, true] {
                let state = "\(material) burning=\(burning)"
                var simulation = Simulation(seed: 817)
                for cell in cells {
                    try simulation.enqueue(.init(tick: 1, position: cell, material: material))
                }
                try simulation.advance(activeChunks: ChunkRegion(x: 1000...1000, y: 1000...1000))
                for cell in cells {
                    try simulation.setThermalState(.init(heat: burning ? 100 : 0, isBurning: burning), at: cell)
                }
                let sources = LightingPass.fixtureLightSources(
                    snapshot: simulation.snapshot, viewport: viewport, character: nil
                )
                guard FixturePixels.emissiveLight(material: material, isBurning: burning) != nil else {
                    XCTAssertEqual(sources, [], state)
                    continue
                }
                emitting += 1
                XCTAssertEqual(sources.map(\.position), cells, state)
                XCTAssertEqual(
                    EmitterLightReduction.emitterTexels(
                        of: sources, camera: camera, width: viewport.columns, height: viewport.rows
                    ).count,
                    2, state
                )
                for reduction in [EmitterLightReduction.block2, .block4] {
                    let merged = reduction.reduce(sources)
                    XCTAssertEqual(merged.count, 1, "\(state) \(reduction.label)")
                    XCTAssertEqual(merged.first?.type, sources.first?.type, "\(state) \(reduction.label)")
                    XCTAssertEqual(merged.first?.color, sources.first?.color, "\(state) \(reduction.label)")
                    XCTAssertEqual(
                        merged.first?.intensity, sources.reduce(0) { $0 + $1.intensity },
                        "\(state) \(reduction.label)"
                    )
                }
            }
        }
        // Fire, lava and magic liquid in both states; pitch and oil burning only.
        XCTAssertEqual(emitting, 8)
    }

    // MARK: - Rim

    func testRimKeepsExactlyTheBorderOfA3x3Pool() {
        var pool: [RenderLightSource] = [Self.player(at: CellPosition(x: 1, y: 8))]
        var id: UInt64 = 1000
        for y in 0...2 {
            for x in 0...2 {
                pool.append(Self.emitter(.lava, x: x, y: y, id: id))
                id += 1
            }
        }
        let center = CellPosition(x: 1, y: 1)
        let border = pool.filter { $0.position != center }
        XCTAssertEqual(border.filter { $0.type == .lava }.count, 8)
        for reduction in [EmitterLightReduction.rimDark, .rimFloor] {
            XCTAssertEqual(reduction.reduce(pool), border, reduction.label)

            let otherKind = pool.map { source in
                source.position == CellPosition(x: 2, y: 1) ? Self.emitter(.fire, x: 2, y: 1, id: source.id) : source
            }
            XCTAssertEqual(reduction.reduce(otherKind), otherKind, reduction.label)

            let missing = pool.filter { $0.position != CellPosition(x: 1, y: 0) }
            XCTAssertEqual(reduction.reduce(missing), missing, reduction.label)
        }
    }

    func testRimVariantsShareTheLightList() throws {
        let sources = try SharedLightingCave.lava.get().scene.frame.lightSources
        let rimDark = EmitterLightReduction.rimDark.reduce(sources)
        XCTAssertLessThan(rimDark.count, sources.count)
        XCTAssertEqual(EmitterLightReduction.rimFloor.reduce(sources), rimDark)
        XCTAssertNil(EmitterLightReduction.rimDark.selfLightFloor)
        XCTAssertEqual(EmitterLightReduction.rimFloor.selfLightFloor, EmitterLightReduction.spikeSelfLightFloor)
    }

    func testRimFloorRaisesOnlyEmitterTexels() throws {
        var cells: [(CellPosition, Material)] = []
        for y in -1...6 {
            for x in -1...8 {
                let inPool = (0...7).contains(x) && (0...5).contains(y)
                cells.append((CellPosition(x: x, y: y), inPool ? .lava : .solid))
            }
        }
        let snapshot = try LightingFixtureScene.snapshot(cells)
        let viewport = try Self.viewport(center: CellPosition(x: 0, y: 0))
        let width = viewport.columns
        let height = viewport.rows
        let camera = LightingPass.projectionCamera(for: nil, viewport: viewport)
        let masks = LightingPass.lightMasks(snapshot: snapshot, viewport: viewport, residentChunks: nil)
        let sources = LightingPass.fixtureLightSources(snapshot: snapshot, viewport: viewport, character: nil)
        XCTAssertEqual(sources.count, 48)
        let reduced = EmitterLightReduction.rimFloor.reduce(sources)
        XCTAssertEqual(reduced.count, 48 - 6 * 4)
        let rimDarkMap = LightingPass.lightMap(
            packedLights: LightingPass.packedLights(from: reduced, camera: camera, width: width, height: height),
            attenuationMask: masks.attenuation,
            glintMask: masks.glint,
            width: width,
            height: height
        )
        let texels = EmitterLightReduction.emitterTexels(of: sources, camera: camera, width: width, height: height)
        XCTAssertEqual(texels.count, 48)
        var floored = rimDarkMap
        EmitterLightReduction.applySelfLightFloor(
            EmitterLightReduction.spikeSelfLightFloor, texels: texels, to: &floored
        )

        let emitterTexels = Set(texels)
        for texel in 0..<(width * height) where !emitterTexels.contains(texel) {
            let offset = texel * 4
            XCTAssertEqual(floored[offset..<(offset + 4)], rimDarkMap[offset..<(offset + 4)], "texel \(texel)")
        }
        for texel in texels {
            let offset = texel * 4
            XCTAssertGreaterThanOrEqual(floored[offset], 128)
            XCTAssertGreaterThanOrEqual(floored[offset + 1], 128)
            XCTAssertGreaterThanOrEqual(floored[offset + 2], 128)
            XCTAssertEqual(floored[offset + 3], 255)
        }
        let interior = (1...4).flatMap { y in
            (1...6).map { x in (height / 2 - 1 - y) * width + x + width / 2 }
        }
        XCTAssertTrue(interior.contains { texel in
            floored[(texel * 4)..<(texel * 4 + 4)] != rimDarkMap[(texel * 4)..<(texel * 4 + 4)]
        })
    }

    func testEmitterTexelsSkipsEmittersOutsideTheGrid() {
        // Camera (0, 0) on a 10 x 6 grid: texel x = cell x + 5, texel y = 2 - cell y.
        let camera = RenderCamera(position: SIMD2<Float>(0, 0), columns: 10, rows: 6, longEdgeCells: 10)
        let sources = [
            Self.emitter(.lava, x: -6, y: 0, id: 1000),  // x = -1
            Self.emitter(.lava, x: 5, y: 0, id: 1001),   // x = width
            Self.emitter(.lava, x: 0, y: 3, id: 1002),   // y = -1
            Self.emitter(.lava, x: 0, y: -4, id: 1003),  // y = height
            Self.emitter(.lava, x: 0, y: 0, id: 1004),   // (5, 2)
            Self.emitter(.fire, x: -5, y: 2, id: 1005),  // (0, 0)
            Self.emitter(.lava, x: 4, y: -3, id: 1006),  // (9, 5)
            Self.player(at: CellPosition(x: 1, y: 1))
        ]
        XCTAssertEqual(
            EmitterLightReduction.emitterTexels(of: sources, camera: camera, width: 10, height: 6),
            [25, 0, 59]
        )
    }

    func testSelfLightFloorRoundsHalfToByte128() {
        var map: [UInt8] = [10, 200, 0, 0, 1, 2, 3, 4]
        EmitterLightReduction.applySelfLightFloor(0.5, texels: [0], to: &map)
        XCTAssertEqual(map, [128, 200, 128, 255, 1, 2, 3, 4])
    }

    // MARK: - Helpers

    /// The light `RenderFrameBuilder` builds for one emitting cell.
    static func emitter(_ material: Material, x: Int, y: Int, id: UInt64) -> RenderLightSource {
        let emission = FixturePixels.emissiveLight(material: material, isBurning: false)!
        return RenderLightSource(
            id: id,
            type: RenderLightSource.LightType.emissiveMaterialType(material) ?? .point,
            position: CellPosition(x: x, y: y),
            color: SIMD3<Float>(emission.r, emission.g, emission.b),
            radius: emission.radius,
            castsOcclusion: true,
            intensity: emission.intensity,
            shadowSoftness: RenderLightSource.defaultShadowSoftness
        )
    }

    static func player(at position: CellPosition) -> RenderLightSource {
        RenderLightSource(
            id: 0, type: .player, position: position, color: SIMD3<Float>(repeating: 1), radius: 110,
            castsOcclusion: true, intensity: 0.6, shadowSoftness: RenderLightSource.defaultShadowSoftness
        )
    }

    /// 128 x 72 viewport centred on `center`.
    static func viewport(center: CellPosition) throws -> FixtureViewport {
        try XCTUnwrap(FixtureViewport(drawableWidth: 1280, drawableHeight: 720, center: center, longEdgeCells: 128))
    }

    private static func totalIntensity(_ sources: [RenderLightSource], type: RenderLightSource.LightType) -> Double {
        sources.filter { $0.type == type }.reduce(0) { $0 + Double($1.intensity) }
    }

    private static func withoutID(_ source: RenderLightSource) -> RenderLightSource {
        RenderLightSource(
            id: 0, type: source.type, position: source.position, color: source.color, radius: source.radius,
            castsOcclusion: source.castsOcclusion, intensity: source.intensity, shadowSoftness: source.shadowSoftness
        )
    }
}
