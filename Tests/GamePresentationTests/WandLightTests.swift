import CryptoKit
import XCTest
@testable import GamePresentation
@testable import SimulationCore

/// The light at the tip of the drawn wand: where it is, when it exists and that
/// it changes nothing else.
final class WandLightTests: XCTestCase {
    private static let glowCenter: [UInt8] = [240, 252, 255, 128]

    // MARK: - On the drawn tip

    /// The glow is found in the picture's pixels, so the light is checked against
    /// what is drawn and not against the joint it was made from.
    func testTheLightIsInTheCellOfTheDrawnGlow() throws {
        for facing in WitchRasterizerFixtures.facings {
            var walk = try WitchWalk.standing(facing)
            let previous = Self.frame(RenderWitch(walk.body), tick: 9)
            for _ in 0..<12 { try walk.tick(horizontal: facing == .right ? 1 : -1) }
            let current = Self.frame(RenderWitch(walk.body), tick: 10)

            var cells: [CellPosition] = []
            for alpha: Float in [0, 0.5, 1] {
                let drawn = EntityInterpolation.blend(previous: previous, current: current, alpha: alpha)
                let glow = try Self.glowCell(XCTUnwrap(drawn.witch))
                let light = try Self.wandLight(in: current.drawnLightSources(previous: previous, alpha: alpha))
                XCTAssertEqual(light.position, glow, "\(facing), alpha \(alpha)")
                XCTAssertEqual(try Self.wandLight(in: drawn.lightSources), light, "\(facing), alpha \(alpha)")
                cells.append(glow)
            }
            XCTAssertEqual(Set(cells).count, 3, "\(facing): the tip moves between the ticks, \(cells)")
        }
    }

    func testTheTipCellFloorsBelowZero() throws {
        let expected: [(raw: Int32, cell: Int)] = [(-257, -2), (-256, -1), (-1, -1), (0, 0), (255, 0)]
        for x in expected {
            for y in expected {
                let witch = Self.idle(tipAt: FixedPoint(x: x.raw, y: y.raw))
                XCTAssertEqual(witch.wandTipCell, CellPosition(x: x.cell, y: y.cell), "Q8 (\(x.raw), \(y.raw))")
            }
        }
    }

    func testAnOffScreenTipIsStillPacked() throws {
        let light = try XCTUnwrap(RenderLightSource.wandLight(of: .idle(at: CellPosition(x: 0, y: 0))))
        let viewport = try EmitterLightReductionTests.viewport(center: CellPosition(x: 500, y: -300))
        let packed = try XCTUnwrap(Self.packed([light], viewport: viewport).first)
        XCTAssertLessThan(packed.positionRadius.x, 0)
        XCTAssertLessThan(packed.positionRadius.y, 0)
        XCTAssertEqual(packed.positionRadius.z, RenderLightSource.wandLightRadius)
    }

    // MARK: - One light while she holds her wand

    func testAHeldWandIsOneMoreLightInBothCollectors() throws {
        let scene = try Scene()
        let idle = RenderWitch.idle(at: scene.character.position)
        let posed = RenderWitch(scene.body)
        XCTAssertNotEqual(posed.wandTipCell, idle.wandTipCell, "the posed witch is not idle")

        for (name, body) in [("no witch", nil), ("posed", scene.body)] as [(String, WitchBody?)] {
            let built = scene.built(body)
            let fixture = scene.fixture(body)
            for (collector, sources) in [("builder", built), ("fixture", fixture)] {
                XCTAssertEqual(Set(sources.map(\.id)).count, sources.count, "\(name), \(collector): unique ids")
                XCTAssertEqual(sources.map(\.id), sources.map(\.id).sorted(), "\(name), \(collector): sorted")
                let light = try Self.wandLight(in: sources)
                XCTAssertEqual(light.type, .player, "\(name), \(collector)")
                XCTAssertEqual(light.position, (body == nil ? idle : posed).wandTipCell, "\(name), \(collector)")
            }
            XCTAssertEqual(try Self.wandLight(in: built), try Self.wandLight(in: fixture), name)
            XCTAssertEqual(scene.packed(built), scene.packed(fixture), name)
            XCTAssertEqual(
                scene.lightMap(built),
                FixturePixels.lightMap(snapshot: scene.snapshot, viewport: scene.viewport, character: scene.character,
                                       witch: body.map(RenderWitch.init)),
                name
            )
        }

        XCTAssertEqual(scene.packed(scene.built(scene.body)).count, scene.packed(scene.built(scene.wandless)).count + 1)
        XCTAssertEqual(scene.packed(scene.fixture(scene.body)).count,
                       scene.packed(scene.fixture(scene.wandless)).count + 1)
    }

    func testWithoutHerWandTheLightingIsTheOneWithoutTheWandLight() throws {
        let scene = try Scene()
        for (collector, held, notHeld) in [
            ("builder", scene.built(scene.body), scene.built(scene.wandless)),
            ("fixture", scene.fixture(scene.body), scene.fixture(scene.wandless))
        ] {
            let others = held.filter { $0.id != RenderLightSource.wandLightId }
            XCTAssertEqual(notHeld, others, collector)
            XCTAssertEqual(scene.packed(notHeld), scene.packed(others), collector)
            let dark = scene.lightMap(notHeld)
            XCTAssertEqual(dark, scene.lightMap(others), collector)
            XCTAssertNotEqual(dark, scene.lightMap(held), "\(collector): the wand lights the scene")
        }
    }

    /// The cave frame without the wand light has its own digest, so that a change
    /// of the wand light alone leaves it as it was. A change of the light model or
    /// of the scene moves it together with the cave golden of `LightingMetalTests`.
    func testTheCaveWithoutTheWandLightKeepsItsEarlierBytes() throws {
        let cave = try SharedLightingCave.plain.get()
        let others = cave.scene.frame.lightSources.filter { $0.id != RenderLightSource.wandLightId }
        XCTAssertEqual(others.count, cave.scene.frame.lightSources.count - 1)
        let map = LightingPass.lightMap(lightSources: others, snapshot: cave.scene.snapshot,
                                        viewport: cave.scene.viewport, camera: cave.scene.camera)
        XCTAssertEqual(SHA256.hash(data: map).map { String(format: "%02x", $0) }.joined(),
                       "473f39502e3a327786ab1a88ee4ec4d5f7d56791f76a246f3e082e3787c4b5b2")
    }

    // MARK: - Between two ticks

    /// Where the sprite is not blended, neither is the light.
    func testWithoutABlendTheLightIsAtTheCurrentTick() throws {
        let previous = RenderWitch.idle(at: CellPosition(x: 0, y: 0))
        let current = Self.shifted(previous, cells: 6)
        let frame = Self.frame(current, tick: 10)
        let placed = RenderWitch(joints: previous.joints, facing: .right, isHatWorn: true, isWandHeld: true,
                                 discontinuityCount: previous.discontinuityCount + 1)
        let far = Self.shifted(current, cells: -33)

        func cell(_ previousFrame: RenderFrame?, alpha: Float) throws -> CellPosition {
            try Self.wandLight(in: frame.drawnLightSources(previous: previousFrame, alpha: alpha)).position
        }
        let tip = try XCTUnwrap(current.wandTipCell)
        XCTAssertEqual(try cell(Self.frame(previous, tick: 9), alpha: 0.5), CellPosition(x: tip.x - 3, y: tip.y),
                       "a plain pair of ticks is blended")
        for alpha: Float in [0, 0.5] {
            XCTAssertEqual(try cell(Self.frame(placed, tick: 9), alpha: alpha), tip, "placed anew, alpha \(alpha)")
            XCTAssertEqual(try cell(Self.frame(far, tick: 9), alpha: alpha), tip, "moved 33 cells, alpha \(alpha)")
            XCTAssertEqual(try cell(Self.frame(previous, tick: 10), alpha: alpha), tip, "the same tick, alpha \(alpha)")
            XCTAssertEqual(try cell(Self.frame(previous, tick: 11), alpha: alpha), tip, "a later tick, alpha \(alpha)")
            XCTAssertEqual(try cell(nil, alpha: alpha), tip, "no previous frame, alpha \(alpha)")
        }
        XCTAssertEqual(try cell(Self.frame(previous, tick: 9), alpha: .nan), tip, "NaN alpha")
    }

    func testOnlyTheWandLightMovesBetweenTicks() throws {
        let previous = RenderWitch.idle(at: CellPosition(x: 0, y: 0))
        let current = Self.shifted(previous, cells: 6)
        let wandLight = try XCTUnwrap(RenderLightSource.wandLight(of: current))
        let player = Self.light(id: 0, type: .player)
        let ambient = Self.light(id: 1, type: .ambient)
        let sameId = Self.light(id: RenderLightSource.wandLightId, type: .point)
        let fire = Self.light(id: 1000, type: .fire)

        let frame = Self.frame(current, tick: 10, lights: [player, ambient, sameId, wandLight, fire])
        let drawn = frame.drawnLightSources(previous: Self.frame(previous, tick: 9), alpha: 0.5)
        XCTAssertEqual(drawn.count, 5)
        XCTAssertNotEqual(drawn[3], wandLight)
        XCTAssertEqual(drawn[3], RenderLightSource.wandLight(of: Self.shifted(previous, cells: 3)))
        XCTAssertEqual([drawn[0], drawn[1], drawn[2], drawn[4]], [player, ambient, sameId, fire])

        let plain = Self.frame(current, tick: 10, lights: [player, ambient, sameId, fire])
        XCTAssertEqual(plain.drawnLightSources(previous: Self.frame(previous, tick: 9), alpha: 0.5),
                       plain.lightSources, "a frame without a wand light gets none")
    }

    func testTheRenderGraphLightsFromTheBlendedTip() throws {
        let previous = RenderWitch.idle(at: CellPosition(x: 0, y: 0))
        let current = Self.shifted(previous, cells: 6)
        let snapshot = try LightSelfFloorTests.snapshot([(CellPosition(x: 8, y: 4), .solid)])
        let viewport = try EmitterLightReductionTests.viewport(center: CellPosition(x: 0, y: 0))
        let frame = Self.frame(current, tick: 10)
        let graph = RenderGraph(passes: [LightingPass()])
        let lit = try XCTUnwrap(graph.execute(
            frame: frame, viewport: viewport, snapshot: snapshot,
            previousFrame: Self.frame(previous, tick: 9), interpolationAlpha: 0.5
        ).first).pixels

        let blended = try XCTUnwrap(RenderLightSource.wandLight(of: Self.shifted(previous, cells: 3)))
        XCTAssertEqual(lit, LightingPass.lightMap(lightSources: [blended], snapshot: snapshot, viewport: viewport))
        XCTAssertNotEqual(lit, LightingPass.lightMap(lightSources: frame.lightSources, snapshot: snapshot,
                                                     viewport: viewport), "not from the current tick's tip")
    }

    // MARK: - Visible

    /// At the game's ambient and inside the player's light, plain air beside the
    /// tip turns visibly blue.
    func testTheTipLightIsVisiblyBlueInThePlayersLight() throws {
        let scene = try Scene(cells: [])
        var animationTracking = CreatureAnimationTracking()
        let frame = scene.frame(scene.body, animationTracking: &animationTracking)
        XCTAssertEqual(frame.ambientLevel, 0.15, accuracy: 1e-6, "game ambient")
        let tip = try XCTUnwrap(RenderWitch(scene.body).wandTipCell)
        let cell = CellPosition(x: tip.x + 3, y: tip.y)

        func blueOverRed(_ lights: [RenderLightSource]) -> Float {
            let map = scene.lightMap(lights)
            let offset = LightSelfFloorTests.texel(scene.viewport, at: cell) * 4
            func factor(_ channel: Int) -> Float {
                min(max(frame.ambientLevel + Float(map[offset + channel]) / 255, 0), 1)
            }
            return factor(2) - factor(0)
        }
        let measured = blueOverRed(frame.lightSources)
        print("WAND_LIGHT cell=(\(cell.x),\(cell.y)) blue_minus_red=\(measured)")
        XCTAssertGreaterThanOrEqual(measured, 0.12)
        XCTAssertEqual(blueOverRed(frame.lightSources.filter { $0.id != RenderLightSource.wandLightId }), 0)
    }

    // MARK: - Helpers

    /// A witch in mid-stride among an emitter, water and a wall.
    private struct Scene {
        let snapshot: SimulationSnapshot
        let viewport: FixtureViewport
        let character: FixtureCharacter
        let body: WitchBody
        /// `body` with an empty hand.
        let wandless: WitchBody

        init(cells: [(CellPosition, Material)] = [
            (CellPosition(x: -20, y: 2), .lava), (CellPosition(x: -12, y: 4), .water), (CellPosition(x: 12, y: 6), .solid)
        ]) throws {
            var walk = try WitchWalk.standing(.left)
            for _ in 0..<6 { try walk.tick(horizontal: -1) }
            snapshot = try LightSelfFloorTests.snapshot(cells)
            character = walk.character
            viewport = try EmitterLightReductionTests.viewport(center: walk.character.cameraCenter)
            body = walk.body
            var wandless = walk.body
            wandless.isWandHeld = false
            self.wandless = wandless
        }

        func frame(_ witch: WitchBody?, animationTracking: inout CreatureAnimationTracking) -> RenderFrame {
            RenderFrameBuilder.make(
                snapshot: snapshot, character: character, witch: witch, creatures: [],
                blastFlash: nil, projectileSnapshots: [], debrisSnapshots: [], rigidBodySnapshots: [],
                animationTracking: &animationTracking
            )
        }

        func built(_ witch: WitchBody?) -> [RenderLightSource] {
            var animationTracking = CreatureAnimationTracking()
            return frame(witch, animationTracking: &animationTracking).lightSources
        }

        func fixture(_ witch: WitchBody?) -> [RenderLightSource] {
            LightingPass.fixtureLightSources(snapshot: snapshot, viewport: viewport, character: character,
                                             witch: witch.map(RenderWitch.init))
        }

        func packed(_ sources: [RenderLightSource]) -> [GPULight] {
            WandLightTests.packed(sources, viewport: viewport)
        }

        func lightMap(_ sources: [RenderLightSource]) -> [UInt8] {
            LightingPass.lightMap(lightSources: sources, snapshot: snapshot, viewport: viewport)
        }
    }

    private static func packed(_ sources: [RenderLightSource], viewport: FixtureViewport) -> [GPULight] {
        LightingPass.packedLights(from: sources, camera: LightingPass.projectionCamera(for: nil, viewport: viewport),
                                  width: viewport.columns, height: viewport.rows)
    }

    /// The only wand light of `sources`.
    private static func wandLight(in sources: [RenderLightSource]) throws -> RenderLightSource {
        let lights = sources.filter { $0.id == RenderLightSource.wandLightId }
        XCTAssertEqual(lights.count, 1)
        return try XCTUnwrap(lights.first)
    }

    /// The world cell of the middle of the glow: the only pixel in its centre
    /// colour with that colour on all four sides.
    private static func glowCell(_ witch: RenderWitch) throws -> CellPosition {
        let picture = WitchRasterizerFixtures.draw(witch.joints, facing: witch.facing, isHatWorn: witch.isHatWorn,
                                                   isWandHeld: witch.isWandHeld)
        var cells: [CellPosition] = []
        for row in 1..<(WitchRasterizer.height - 1) {
            for column in 1..<(WitchRasterizer.width - 1) where [(0, 0), (-1, 0), (1, 0), (0, -1), (0, 1)].allSatisfy({
                picture.rgba(column: column + $0.0, row: row + $0.1) == glowCenter
            }) {
                cells.append(CellPosition(x: picture.origin.x + column / 4,
                                          y: picture.origin.y + (WitchRasterizer.height - 1 - row) / 4))
            }
        }
        XCTAssertEqual(cells.count, 1, "one glow centre")
        return try XCTUnwrap(cells.first)
    }

    private static func frame(_ witch: RenderWitch, tick: UInt64, lights: [RenderLightSource]? = nil) -> RenderFrame {
        RenderFrame(creatures: [], particleEmitters: [],
                    lightSources: lights ?? RenderLightSource.wandLight(of: witch).map { [$0] } ?? [],
                    camera: CameraData(targetCenter: .zero), tick: tick, witch: witch)
    }

    private static func light(id: UInt64, type: RenderLightSource.LightType) -> RenderLightSource {
        RenderLightSource(id: id, type: type, position: CellPosition(x: 4, y: 5), color: SIMD3<Float>(repeating: 1),
                          radius: 10, castsOcclusion: true, intensity: 0.5,
                          shadowSoftness: RenderLightSource.defaultShadowSoftness)
    }

    private static func shifted(_ witch: RenderWitch, cells: Int32) -> RenderWitch {
        var copy = witch
        copy.joints = witch.joints.map { FixedPoint(x: $0.x + cells * 256, y: $0.y) }
        return copy
    }

    private static func idle(tipAt tip: FixedPoint) -> RenderWitch {
        var witch = RenderWitch.idle(at: CellPosition(x: 0, y: 0))
        witch.joints[WitchRig.Joint.wandTip.rawValue] = tip
        return witch
    }
}
