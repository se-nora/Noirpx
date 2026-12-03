import XCTest
import GamePresentation
@testable import SimulationCore

final class LightingTests: XCTestCase {
    private let viewport = FixtureViewport(
        drawableWidth: 41,
        drawableHeight: 41,
        center: CellPosition(x: 0, y: 0),
        longEdgeCells: 41
    )!

    func testPointLightStaysFullThroughRadiusThenSmoothlyFadesToDoubleRadius() throws {
        let snapshot = try makeSnapshot([])
        let light = makeLight(position: CellPosition(x: 0, y: 0), radius: 5, intensity: 0.4)
        let map = lightMap([light], snapshot: snapshot)
        let source = pixel(map, at: CellPosition(x: 0, y: 0))
        let atRadius = pixel(map, at: CellPosition(x: 5, y: 0))
        let nearFade = pixel(map, at: CellPosition(x: 6, y: 0))
        let middleFade = pixel(map, at: CellPosition(x: 7, y: 0))
        let atOuterRadius = pixel(map, at: CellPosition(x: 10, y: 0))
        let beyondOuterRadius = pixel(map, at: CellPosition(x: 11, y: 0))

        XCTAssertEqual(source.red, 102)
        XCTAssertEqual(atRadius.red, source.red, "Configured intensity holds through the radius")
        XCTAssertGreaterThan(nearFade.red, middleFade.red)
        XCTAssertGreaterThan(middleFade.red, atOuterRadius.red)
        XCTAssertGreaterThan(nearFade.red, 0)
        XCTAssertEqual(atOuterRadius.red, 0)
        XCTAssertEqual(beyondOuterRadius.red, 0)
    }

    func testEverySemanticPointLightKindAccumulatesButAmbientDoesNot() throws {
        let snapshot = try makeSnapshot([])
        let pointKinds: [RenderLightSource.LightType] = [.point, .fire, .lava, .spell, .player, .creature]
        for type in pointKinds {
            let map = lightMap([makeLight(position: CellPosition(x: 0, y: 0), radius: 5, type: type)],
                               snapshot: snapshot)
            XCTAssertEqual(pixel(map, at: CellPosition(x: 0, y: 0)).red, 255, "\(type) should accumulate")
        }
        let ambient = makeLight(position: CellPosition(x: 0, y: 0), radius: 5, type: .ambient)
        XCTAssertEqual(pixel(lightMap([ambient], snapshot: snapshot), at: CellPosition(x: 0, y: 0)).red, 0)
    }

    func testSolidMaterialBlocksLightBeyondIt() throws {
        let snapshot = try makeSnapshot([(CellPosition(x: -4, y: 0), .solid)])
        let light = makeLight(position: CellPosition(x: -8, y: 0), radius: 16)
        let map = lightMap([light], snapshot: snapshot)

        XCTAssertGreaterThan(pixel(map, at: CellPosition(x: -5, y: 0)).red, 0)
        XCTAssertEqual(pixel(map, at: CellPosition(x: 0, y: 0)).red, 0)
    }

    func testLiquidAttenuatesLightWithoutBlockingIt() throws {
        let clearSnapshot = try makeSnapshot([])
        let liquidSnapshot = try makeSnapshot([(CellPosition(x: -1, y: 0), .water)])
        let light = makeLight(position: CellPosition(x: -2, y: 0), radius: 16)
        let clear = pixel(lightMap([light], snapshot: clearSnapshot), at: CellPosition(x: 0, y: 0)).red
        let throughLiquid = pixel(lightMap([light], snapshot: liquidSnapshot), at: CellPosition(x: 0, y: 0)).red

        XCTAssertGreaterThan(throughLiquid, 0)
        XCTAssertEqual(Double(throughLiquid) / Double(clear), 0.7, accuracy: 0.02)
    }

    func testRepeatedLightingOutputIsDeterministic() throws {
        let snapshot = try makeSnapshot([
            (CellPosition(x: -3, y: 0), .water),
            (CellPosition(x: 2, y: 1), .solid)
        ])
        let lights = [
            makeLight(position: CellPosition(x: -8, y: 0), radius: 16),
            makeLight(position: CellPosition(x: 8, y: 4), radius: 12, color: SIMD3<Float>(0.3, 0.7, 1))
        ]

        XCTAssertEqual(lightMap(lights, snapshot: snapshot), lightMap(lights, snapshot: snapshot))
    }

    func testFractionalCameraUsesTheSharedRoundedProjection() throws {
        let snapshot = try makeSnapshot([(CellPosition(x: 1, y: 0), .solid)])
        let fractionalCamera = RenderCamera(
            position: SIMD2<Float>(0.6, 0.6),
            columns: viewport.columns,
            rows: viewport.rows,
            longEdgeCells: FixtureViewport.longEdgeCells
        )
        let roundedCamera = RenderCamera(
            position: SIMD2<Float>(1, 1),
            columns: viewport.columns,
            rows: viewport.rows,
            longEdgeCells: FixtureViewport.longEdgeCells
        )
        let light = makeLight(position: CellPosition(x: 0, y: 0), radius: 15)

        XCTAssertEqual(
            LightingPass.projectionCamera(for: fractionalCamera, viewport: viewport),
            roundedCamera
        )
        XCTAssertEqual(
            LightingPass.materialOpacityMask(snapshot: snapshot, viewport: viewport, camera: fractionalCamera),
            LightingPass.materialOpacityMask(snapshot: snapshot, viewport: viewport, camera: roundedCamera)
        )
        XCTAssertEqual(
            LightingPass.lightMap(
                lightSources: [light],
                snapshot: snapshot,
                viewport: viewport,
                camera: fractionalCamera
            ),
            LightingPass.lightMap(
                lightSources: [light],
                snapshot: snapshot,
                viewport: viewport,
                camera: roundedCamera
            )
        )
    }

    func testBuiltLightsUseSemanticKindsAndCastOcclusion() throws {
        let snapshot = try makeSnapshot([
            (CellPosition(x: -8, y: 0), .fire),
            (CellPosition(x: -4, y: 0), .lava),
            (CellPosition(x: 0, y: 4), .magicLiquid)
        ])
        let character = FixtureCharacter(position: CellPosition(x: 0, y: 0))
        let emberwing = Creature(id: 77, kind: .emberwing, position: CellPosition(x: 8, y: 0))
        let impact = ProjectileSnapshot(
            id: 8,
            blueprintId: "lava_lob",
            position: .fromCells(x: 4, y: 0),
            velocity: .zero,
            gravityFactor: 0,
            maxSpeed: 384,
            lifetimeTicks: 20,
            age: 1,
            hasImpacted: true
        )
        var deathTracking: RenderFrameBuilder.DeadCreatureTracking = [:]
        let frame = RenderFrameBuilder.make(
            snapshot: snapshot,
            previousSnapshot: nil,
            character: character,
            creatures: [emberwing],
            blastFlash: nil,
            projectileSnapshots: [impact],
            debrisSnapshots: [],
            rigidBodySnapshots: [],
            deadCreatureTracking: &deathTracking
        )

        XCTAssertTrue(frame.lightSources.filter { !$0.type.isAmbient }.allSatisfy(\.castsOcclusion))
        XCTAssertEqual(frame.lightSources.first(where: { $0.type == .ambient })?.color, SIMD3<Float>(repeating: 0.15))
        XCTAssertTrue(frame.lightSources.contains { $0.type == .fire && $0.position == CellPosition(x: -8, y: 0) })
        XCTAssertTrue(frame.lightSources.contains { $0.type == .lava && $0.position == CellPosition(x: -4, y: 0) })
        XCTAssertTrue(frame.lightSources.contains { $0.type == .spell && $0.position == CellPosition(x: 4, y: 0) })
        XCTAssertTrue(frame.lightSources.contains { $0.type == .player && $0.id == 0 })
        XCTAssertTrue(frame.lightSources.contains {
            $0.type == .creature && $0.id == 0x4000_0000_0000_004D
                && $0.position == emberwing.center
        })
        for index in 1..<frame.lightSources.count {
            XCTAssertLessThan(frame.lightSources[index - 1].id, frame.lightSources[index].id)
        }
    }

    private func makeSnapshot(_ materials: [(CellPosition, Material)]) throws -> SimulationSnapshot {
        var simulation = Simulation(seed: 817)
        for (position, material) in materials {
            try simulation.enqueue(.init(tick: 1, position: position, material: material))
        }
        try simulation.advance(activeChunks: ChunkRegion(x: 1000...1000, y: 1000...1000))
        return simulation.snapshot
    }

    private func makeLight(
        position: CellPosition,
        radius: Float,
        intensity: Float = 1,
        color: SIMD3<Float> = SIMD3<Float>(repeating: 1),
        type: RenderLightSource.LightType = .point
    ) -> RenderLightSource {
        RenderLightSource(
            id: 1,
            type: type,
            position: position,
            color: color,
            radius: radius,
            castsOcclusion: true,
            intensity: intensity
        )
    }

    private func lightMap(_ sources: [RenderLightSource], snapshot: SimulationSnapshot) -> [UInt8] {
        LightingPass.lightMap(lightSources: sources, snapshot: snapshot, viewport: viewport)
    }

    private func pixel(_ bytes: [UInt8], at position: CellPosition) -> (red: UInt8, green: UInt8, blue: UInt8) {
        let x = position.x - viewport.center.x + viewport.columns / 2
        let y = viewport.rows / 2 - 1 - position.y + viewport.center.y
        let offset = (y * viewport.columns + x) * 4
        return (bytes[offset], bytes[offset + 1], bytes[offset + 2])
    }
}
