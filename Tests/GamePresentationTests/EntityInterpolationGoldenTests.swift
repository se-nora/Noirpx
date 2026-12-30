import XCTest
@testable import GamePresentation
import SimulationCore
import Foundation

/// Hand-built scene shared by the entity interpolation suites: every
/// `RenderFrame` field is set, no simulation snapshot.
enum InterpolationScene {
    static let tick: UInt64 = 10
    static let crawlerId: UInt64 = 7
    static let basherId: UInt64 = 8
    static let projectileId: UInt64 = 11
    static let crawlerPosition = CellPosition(x: 8, y: 6)
    static let basherPosition = CellPosition(x: 28, y: 6)
    static let projectilePosition = FixedPoint.fromCells(x: 18, y: 15)
    static let blueprintId = RecipeRegistry.blueprintById.keys.sorted().first!

    static var viewport: FixtureViewport {
        FixtureViewport(
            drawableWidth: 64,
            drawableHeight: 32,
            center: CellPosition(x: 20, y: 10),
            longEdgeCells: 64,
            worldBounds: nil
        )!
    }

    static var camera: RenderCamera {
        RenderCamera(
            position: SIMD2<Float>(20, 10),
            columns: viewport.columns,
            rows: viewport.rows,
            longEdgeCells: 64
        )
    }

    static func crawler(
        id: UInt64 = crawlerId,
        at position: CellPosition = crawlerPosition,
        kind: Creature.Kind = .crawler,
        velocity: SIMD2<Int32> = .zero,
        animationState: CreatureAnimationState = .idle,
        facing: Int = 1,
        hitFlashTicks: UInt8 = 0
    ) -> RenderCreature {
        RenderCreature(
            id: id,
            position: position,
            kind: kind,
            velocity: velocity,
            animationState: animationState,
            animationEntryTick: 0,
            facing: facing,
            hitFlashTicks: hitFlashTicks,
            joints: CreatureFigureFixture.restingJoints(of: kind, at: position, facing: facing),
            isFrozen: false
        )
    }

    static let basher = RenderCreature(
        id: basherId,
        position: basherPosition,
        kind: .basher,
        velocity: .zero,
        animationState: .hurt,
        animationEntryTick: 0,
        facing: -1,
        hitFlashTicks: UInt8(Creature.hitFlashDurationTicks),
        joints: CreatureFigureFixture.restingJoints(of: .basher, at: basherPosition, facing: -1),
        isFrozen: false
    )

    static func projectile(
        id: UInt64 = projectileId,
        at position: FixedPoint = projectilePosition,
        blueprintId: String = blueprintId
    ) -> ProjectileSnapshot {
        ProjectileSnapshot(
            id: id,
            blueprintId: blueprintId,
            position: position,
            velocity: FixedPoint.fromCells(x: 1, y: 0),
            gravityFactor: 128,
            maxSpeed: 512,
            lifetimeTicks: 60,
            age: 4,
            hasImpacted: false
        )
    }

    static let emitter = RenderParticleEmitter(
        id: 3,
        type: .magic,
        position: CellPosition(x: 24, y: 12),
        params: RenderParticleEmitter.EmitterParams(
            radius: 2,
            intensity: 1,
            color: SIMD3<Float>(0.5, 0.3, 1),
            particleCount: 6,
            spread: 1,
            initialVelocity: SIMD2<Float>(0, 0.5),
            gravity: -0.2,
            drag: 0.95,
            size: 0.5,
            emitterType: 2
        ),
        lifetime: 20,
        spawnTick: 8
    )

    static let lights = [
        RenderLightSource(
            id: 1,
            type: .ambient,
            position: CellPosition(x: 0, y: 0),
            color: SIMD3<Float>(1, 1, 1),
            radius: 0,
            castsOcclusion: false,
            intensity: RenderLightSource.defaultAmbientLevel,
            shadowSoftness: 0
        ),
        RenderLightSource(
            id: 2,
            type: .point,
            position: CellPosition(x: 20, y: 12),
            color: SIMD3<Float>(1, 0.8, 0.5),
            radius: 6,
            castsOcclusion: false,
            intensity: 1,
            shadowSoftness: RenderLightSource.defaultShadowSoftness
        )
    ]

    static let debris = [
        debrisSnapshot(id: 1, material: .sand, cell: CellPosition(x: 5, y: 12)),
        debrisSnapshot(id: 2, material: .water, cell: CellPosition(x: 30, y: 14))
    ]

    static func debrisSnapshot(id: UInt64, material: Material, cell: CellPosition) -> DebrisParticleSnapshot {
        DebrisParticleSnapshot(
            from: DebrisParticle(
                id: id,
                material: material,
                position: FixedPoint.fromCells(x: cell.x, y: cell.y),
                velocity: .init(x: 0, y: 0),
                gravityFactor: 128,
                lifetimeTicks: 120
            )
        )
    }

    static let blastFlash = BlastFlash(
        cells: (16...18).flatMap { y in (12...14).map { x in CellPosition(x: x, y: y) } },
        tick: 10
    )

    static let pickup = RenderPickup(
        PickupEntity(id: 21, drop: .gold(amount: 5), position: CellPosition(x: 22, y: 20))
    )

    /// The scene at `tick` with the given creatures, projectiles and camera
    /// target; every other field is the same in every frame.
    static func frame(
        tick: UInt64 = tick,
        creatures: [RenderCreature] = [crawler(), basher],
        projectiles: [ProjectileSnapshot] = [projectile()],
        cameraTarget: SIMD2<Float> = SIMD2<Float>(20, 10)
    ) -> RenderFrame {
        RenderFrame(
            creatures: creatures,
            particleEmitters: [emitter],
            lightSources: lights,
            camera: CameraData(targetCenter: cameraTarget, zoom: 1, events: []),
            tick: tick,
            projectiles: projectiles,
            debris: debris,
            blastFlash: blastFlash,
            pickups: [pickup],
            exitBoundaryRow: 3
        )
    }

    /// `frame` with every creature and projectile moved by (dx, dy) cells, at `tick`.
    static func shifted(_ frame: RenderFrame, dx: Int, dy: Int, tick: UInt64) -> RenderFrame {
        let creatures = frame.creatures.map {
            RenderCreature(
                id: $0.id,
                position: CellPosition(x: $0.position.x + dx, y: $0.position.y + dy),
                kind: $0.kind,
                velocity: $0.velocity,
                animationState: $0.animationState,
                animationEntryTick: $0.animationEntryTick,
                facing: $0.facing,
                hitFlashTicks: $0.hitFlashTicks,
                joints: $0.joints.map { $0 + FixedPoint(x: Int32(dx * 256), y: Int32(dy * 256)) },
                isFrozen: $0.isFrozen
            )
        }
        let projectiles = frame.projectiles.map {
            ProjectileSnapshot(
                id: $0.id,
                blueprintId: $0.blueprintId,
                position: FixedPoint(x: $0.position.x + Int32(dx * 256), y: $0.position.y + Int32(dy * 256)),
                velocity: $0.velocity,
                gravityFactor: $0.gravityFactor,
                maxSpeed: $0.maxSpeed,
                lifetimeTicks: $0.lifetimeTicks,
                age: $0.age,
                hasImpacted: $0.hasImpacted
            )
        }
        return RenderFrame(
            creatures: creatures,
            particleEmitters: frame.particleEmitters,
            lightSources: frame.lightSources,
            camera: frame.camera,
            tick: tick,
            projectiles: projectiles,
            debris: frame.debris,
            blastFlash: frame.blastFlash,
            pickups: frame.pickups,
            exitBoundaryRow: frame.exitBoundaryRow
        )
    }

    /// What `render` returns: the seven layers and both composites, at one pixel
    /// per cell, and the whole lit picture with the figures, at
    /// `FigureCanvas.pixelsPerCell` pixels per cell.
    typealias Drawing = (layers: [[UInt8]], unlit: [UInt8], lit: [UInt8], image: [UInt8])

    /// `frame` drawn by `RenderGraph.defaultGraph`.
    static func render(
        _ frame: RenderFrame,
        previous: RenderFrame? = nil,
        alpha: Float = 1
    ) -> Drawing {
        let layers = RenderGraph.defaultGraph.execute(
            frame: frame,
            viewport: viewport,
            camera: camera,
            previousFrame: previous,
            interpolationAlpha: alpha
        )
        let image = RenderGraph.image(
            layers, viewport: viewport, frame: frame, camera: camera, snapshot: nil, ambient: frame.ambientLevel,
            width: viewport.columns * FigureCanvas.pixelsPerCell, height: viewport.rows * FigureCanvas.pixelsPerCell,
            previousFrame: previous, interpolationAlpha: alpha
        )
        return (layers.map(\.pixels), composite(layers, frame: frame, lighting: .unlit),
                composite(layers, frame: frame, lighting: .lit(ambient: frame.ambientLevel)), image)
    }

    static func composite(_ layers: [LayerOutput], frame: RenderFrame, lighting: CompositeLighting) -> [UInt8] {
        RenderGraph.composite(layers, viewport: viewport, frame: frame, camera: camera, lighting: lighting)
    }

    /// FNV-1a 64-bit hash of a byte buffer (stable across runs, unlike `hashValue`).
    static func fnv1a64(_ bytes: [UInt8]) -> UInt64 {
        var hash: UInt64 = 0xcbf2_9ce4_8422_2325
        for byte in bytes {
            hash ^= UInt64(byte)
            hash = hash &* 0x0000_0100_0000_01b3
        }
        return hash
    }
}

final class EntityInterpolationGoldenTests: XCTestCase {

    /// Hashes of layer 2 (projectiles), layer 4 (boss and pickups), the `.unlit`
    /// composite and the figures of `InterpolationScene.frame()`. A deliberate
    /// tripwire: the pass-level oracle test is the primary proof that a frame
    /// without a previous one is drawn as published.
    static let golden: [UInt64] = [0xc66be8ef732036ce, 0x6fe818876b70c4b5, 0x3beb7da30f851ffd, 0xbd99557faf12467f]

    func testTripwireHashes() {
        let frame = InterpolationScene.frame()
        let layers = RenderGraph.defaultGraph.execute(
            frame: frame,
            viewport: InterpolationScene.viewport,
            camera: InterpolationScene.camera
        )
        let composite = RenderGraph.composite(
            layers,
            viewport: InterpolationScene.viewport,
            frame: frame,
            camera: InterpolationScene.camera,
            lighting: .unlit
        )
        let figures = RenderGraph.figureLayer(
            layers, viewport: InterpolationScene.viewport, frame: frame, camera: InterpolationScene.camera, flash: nil)
        let figurePixels = figures.windows.indices.flatMap { figures.pixels(slot: $0) }
        let actual = [layers[2].pixels, layers[4].pixels, composite, figurePixels].map(InterpolationScene.fnv1a64)
        if actual != Self.golden {
            let literal = actual.map { String(format: "0x%016llx", $0) }.joined(separator: ", ")
            XCTFail("tripwire hashes changed; actual: [\(literal)]")
        }
    }

    /// Every pass run directly on the unblended scene is the reference: the graph
    /// matches it byte for byte whenever it must draw the current tick as is.
    func testPassLevelOracle() {
        let frame = InterpolationScene.frame()
        let context = RenderContext(
            viewport: InterpolationScene.viewport,
            frameIndex: InterpolationScene.tick,
            camera: InterpolationScene.camera,
            snapshot: nil
        )
        let referenceLayers = RenderGraph.defaultGraph.passes.map { $0.execute(context: context, frame: frame) }
        let reference = (
            layers: referenceLayers.map(\.pixels),
            unlit: InterpolationScene.composite(referenceLayers, frame: frame, lighting: .unlit),
            lit: InterpolationScene.composite(referenceLayers, frame: frame, lighting: .lit(ambient: frame.ambientLevel))
        )
        XCTAssertEqual(reference.layers.count, 7)

        let shifted = InterpolationScene.shifted(frame, dx: -3, dy: 2, tick: 9)
        let cases: [(name: String, previous: RenderFrame?, alpha: Float)] = [
            ("no previous, alpha 0", nil, 0),
            ("no previous, alpha 0.5", nil, 0.5),
            ("no previous, alpha 1", nil, 1),
            ("shifted previous, alpha 1", shifted, 1),
            ("previous at the same tick, alpha 0.5", InterpolationScene.shifted(frame, dx: -3, dy: 2, tick: 10), 0.5),
            ("previous at a later tick, alpha 0.5", InterpolationScene.shifted(frame, dx: -3, dy: 2, tick: 11), 0.5)
        ]
        for testCase in cases {
            let drawn = InterpolationScene.render(frame, previous: testCase.previous, alpha: testCase.alpha)
            for index in 0..<7 {
                XCTAssertTrue(drawn.layers[index] == reference.layers[index], "\(testCase.name): layer \(index)")
            }
            XCTAssertTrue(drawn.unlit == reference.unlit, "\(testCase.name): unlit composite")
            XCTAssertTrue(drawn.lit == reference.lit, "\(testCase.name): lit composite")
        }
    }
}
