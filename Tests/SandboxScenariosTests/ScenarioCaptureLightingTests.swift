@testable import CaptureComparison
import GamePresentation
@testable import SandboxScenarios
import SimulationCore
import XCTest

/// Scenario captures are lit by the light sources of the game's render frame.
/// Each test compares them with the fixture lights (emissive cells in view and
/// the player light), at the default video size.
final class ScenarioCaptureLightingTests: XCTestCase {
    private let width = ScenarioCommand.defaultWidth
    private let height = ScenarioCommand.defaultHeight

    func testExplosionFlashTickTenLightsOnlyWithinTheSpellLightReach() throws {
        let (runner, viewport) = try caveRunner(.explosionFlash, atTick: 10)
        let run = runner.run
        let snapshot = run.simulation.snapshot
        XCTAssertFalse(snapshot.blastFlash.cells.isEmpty)
        let lights = ScenarioRender.renderFrame(snapshot: snapshot, character: run.character, witch: nil,
                                                creatures: run.creatures).lightSources
        XCTAssertFalse(lights.contains { $0.type == .creature })
        let spellLights = lights.filter { $0.type == .spell }
        XCTAssertEqual(spellLights.count, 1)
        let spell = try reach(of: XCTUnwrap(spellLights.first), viewport: viewport)
        XCTAssertEqual(spell.radius, 8)

        let fixture = FixturePixels.lightMap(snapshot: snapshot, viewport: viewport, character: run.character)
        let light = ScenarioRender.frameLightMap(snapshot: snapshot, viewport: viewport, character: run.character, witch: nil,
                                                 creatures: run.creatures, residentChunks: nil)
        var brighterInside = 0
        var outside = 0
        for texel in 0..<(viewport.columns * viewport.rows) {
            let distanceSquared = spell.distanceSquared(texel: texel, columns: viewport.columns)
            for channel in (texel * 4)..<(texel * 4 + 3) {
                XCTAssertGreaterThanOrEqual(light[channel], fixture[channel], "texel \(texel)")
                if distanceSquared <= spell.radius * spell.radius, light[channel] > fixture[channel] {
                    brighterInside += 1
                }
            }
            if distanceSquared >= (2 * spell.radius) * (2 * spell.radius) {
                let bytes = (texel * 4)..<(texel * 4 + 4)
                XCTAssertEqual(Array(light[bytes]), Array(fixture[bytes]), "texel \(texel)")
                outside += 1
            }
        }
        XCTAssertGreaterThan(brighterInside, 0)
        XCTAssertGreaterThan(outside, 0)

        let cells = ScenarioRender.litCells(run, viewport: viewport, frame: 4, ambient: ScenarioRender.ambientLevel).cells
        let fixtureCells = fixtureLitCells(snapshot: snapshot, viewport: viewport, character: run.character,
                                           witch: RenderWitch(run.witchBody),
                                           creatures: run.creatures, pickups: run.pickups,
                                           background: .cave(run.biomeName), residentChunks: nil, frame: 4)
        var brighterCells = 0
        for texel in 0..<(viewport.columns * viewport.rows) {
            let inside = spell.distanceSquared(texel: texel, columns: viewport.columns) <= spell.radius * spell.radius
            for channel in (texel * 4)..<(texel * 4 + 3) {
                XCTAssertGreaterThanOrEqual(cells[channel], fixtureCells[channel], "texel \(texel)")
                if inside, cells[channel] > fixtureCells[channel] { brighterCells += 1 }
            }
        }
        XCTAssertGreaterThan(brighterCells, 0)
    }

    func testCreaturePaletteLineupEmberwingBrightensCellsNearIt() throws {
        let (runner, viewport) = try caveRunner(.creaturePaletteLineup, atTick: 2)
        let run = runner.run
        let snapshot = run.simulation.snapshot
        let emberwing = try XCTUnwrap(run.creatures.first { $0.kind == .emberwing })
        XCTAssertTrue(emberwing.alive)
        XCTAssertEqual(emberwing.position, CellPosition(x: 20, y: 11))
        let creatureLights = ScenarioRender.renderFrame(snapshot: snapshot, character: run.character, witch: nil,
                                                        creatures: run.creatures)
            .lightSources.filter { $0.type == .creature }
        XCTAssertEqual(creatureLights.count, 1)
        let glow = try reach(of: XCTUnwrap(creatureLights.first), viewport: viewport)

        let fixture = FixturePixels.lightMap(snapshot: snapshot, viewport: viewport, character: run.character)
        let light = ScenarioRender.frameLightMap(snapshot: snapshot, viewport: viewport, character: run.character, witch: nil,
                                                 creatures: run.creatures, residentChunks: nil)
        var brighterNear = 0
        for texel in 0..<(viewport.columns * viewport.rows) {
            let near = glow.distanceSquared(texel: texel, columns: viewport.columns) <= glow.radius * glow.radius
            for channel in (texel * 4)..<(texel * 4 + 3) {
                XCTAssertGreaterThanOrEqual(light[channel], fixture[channel], "texel \(texel)")
                if near, light[channel] > fixture[channel] { brighterNear += 1 }
            }
        }
        XCTAssertGreaterThan(brighterNear, 0)
    }

    func testFrameLightMapForwardsResidency() throws {
        let scenario = SandboxScenario.lavaMeetsWater
        var runner = try SandboxRunner(scenario: scenario)
        let viewport = try XCTUnwrap(ScenarioRender.caveViewport(runner.cave, width: width, height: height))
        var checked = false
        while !runner.isFinished, !checked {
            try runner.step()
            guard runner.tick % ScenarioRender.ticksPerFrame == 0 || runner.isFinished else { continue }
            let run = runner.run
            let snapshot = run.simulation.snapshot
            guard snapshot.fullChunks.contains(where: { $0.cells.contains(.lava) }) else { continue }
            func map(_ residentChunks: Set<ChunkPosition>?) -> [UInt8] {
                ScenarioRender.frameLightMap(snapshot: snapshot, viewport: viewport, character: run.character, witch: nil,
                                             creatures: run.creatures, residentChunks: residentChunks)
            }
            XCTAssertNotEqual(map([]), map(nil), "tick \(runner.tick)")
            checked = true
        }
        XCTAssertTrue(checked, "a captured frame held lava")
    }

    func testCatalogSweepReportsFrameLightSourceKinds() throws {
        var magic: [String] = []
        var explosion: [String] = []
        var emberwing: [String] = []
        for scenario in SandboxCatalog.all {
            var hasMagic = false
            var hasExplosion = false
            var hasEmberwing = false
            func inspect(snapshot: SimulationSnapshot, character: FixtureCharacter, creatures: [Creature]) {
                let frame = ScenarioRender.renderFrame(snapshot: snapshot, character: character, witch: nil, creatures: creatures)
                if frame.particleEmitters.contains(where: { $0.type == .magic }) { hasMagic = true }
                if frame.particleEmitters.contains(where: { $0.type == .explosion }) {
                    hasExplosion = true
                    XCTAssertFalse(snapshot.blastFlash.cells.isEmpty,
                                   "\(scenario.id) tick \(snapshot.tick): an explosion emitter without a blast flash")
                }
                if frame.lightSources.contains(where: { $0.type == .creature }) { hasEmberwing = true }
            }
            switch scenario.world {
            case .cave:
                var runner = try SandboxRunner(scenario: scenario)
                while !runner.isFinished {
                    try runner.step()
                    guard runner.tick % ScenarioRender.ticksPerFrame == 0 || runner.isFinished else { continue }
                    let run = runner.run
                    inspect(snapshot: run.simulation.snapshot, character: run.character, creatures: run.creatures)
                }
            case .streamed:
                var runner = try StreamedSandboxRunner(scenario: scenario, residency: StreamedRunCamera())
                while !runner.isFinished {
                    try runner.step()
                    guard runner.tick % ScenarioRender.ticksPerFrame == 0 || runner.isFinished else { continue }
                    let run = runner.run
                    inspect(snapshot: run.snapshot, character: run.character, creatures: run.creatures)
                }
            }
            if hasMagic { magic.append(scenario.id) }
            if hasExplosion { explosion.append(scenario.id) }
            if hasEmberwing { emberwing.append(scenario.id) }
        }
        for (kind, ids) in [("magic", magic), ("explosion", explosion), ("emberwing", emberwing)] {
            print("capture-light-sweep \(kind): \(ids.isEmpty ? "none" : ids.joined(separator: " "))")
        }

        XCTAssertTrue(explosion.contains("explosion-flash"))
        XCTAssertTrue(emberwing.contains("creature-palette-lineup"))
        for ids in [magic, explosion, emberwing] {
            XCTAssertFalse(ids.contains("lava-meets-water"))
        }
        XCTAssertEqual(magic, [],
                       "spell impacts are never published: Simulation.swift:1786, 1813 and 1831 drop impacted "
                       + "projectiles from the snapshot's list. Update this when "
                       + "projectile-impact-light-publication lands.")
    }

    /// Every fourth captured frame and the last one.
    func testLavaMeetsWaterLitCellsMatchTheFixturePathOnSampledFrames() throws {
        var runner = try SandboxRunner(scenario: .lavaMeetsWater)
        let viewport = try XCTUnwrap(ScenarioRender.caveViewport(runner.cave, width: width, height: height))
        XCTAssertEqual(runner.cave.worldWidth, 128)
        XCTAssertEqual(runner.cave.worldHeight, 72)
        let visible = viewport.visibleCellRange
        XCTAssertLessThanOrEqual(visible.x.lowerBound, 0)
        XCTAssertGreaterThanOrEqual(visible.x.upperBound, 127)
        XCTAssertLessThanOrEqual(visible.y.lowerBound, 0)
        XCTAssertGreaterThanOrEqual(visible.y.upperBound, 71)
        var frames = 0
        var emissiveFrames = 0
        while !runner.isFinished {
            try runner.step()
            guard runner.tick % ScenarioRender.ticksPerFrame == 0 || runner.isFinished else { continue }
            defer { frames += 1 }
            guard frames % 4 == 0 || runner.isFinished else { continue }
            let run = runner.run
            let snapshot = run.simulation.snapshot
            XCTAssertNotEqual(viewport.center, run.character.cameraCenter, "tick \(runner.tick)")
            let lights = ScenarioRender.renderFrame(snapshot: snapshot, character: run.character, witch: nil,
                                                    creatures: run.creatures).lightSources
            XCTAssertFalse(lights.contains { $0.type == .spell || $0.type == .creature }, "tick \(runner.tick)")
            if lights.contains(where: { $0.type == .lava || $0.type == .fire }) { emissiveFrames += 1 }
            XCTAssertEqual(
                ScenarioRender.frameLightMap(snapshot: snapshot, viewport: viewport, character: run.character, witch: nil,
                                             creatures: run.creatures, residentChunks: nil),
                FixturePixels.lightMap(snapshot: snapshot, viewport: viewport, character: run.character),
                "tick \(runner.tick)")
            XCTAssertEqual(
                ScenarioRender.litCells(run, viewport: viewport, frame: UInt64(frames), ambient: ScenarioRender.ambientLevel).cells,
                fixtureLitCells(snapshot: snapshot, viewport: viewport, character: run.character,
                                witch: RenderWitch(run.witchBody),
                                creatures: run.creatures, pickups: run.pickups,
                                background: .cave(run.biomeName), residentChunks: nil, frame: UInt64(frames)),
                "tick \(runner.tick)")
        }
        XCTAssertGreaterThan(frames, 0)
        XCTAssertGreaterThan(emissiveFrames, 0)
    }

    func testStreamedLavaBandLitCellsUseTheBuilderLightsWithResidency() throws {
        let scenario = SandboxScenario.streamedLavaBand
        let streamed = try XCTUnwrap(scenario.streamed)
        XCTAssertEqual(streamed.cameraLongEdgeCells, 160)
        var runner = try StreamedSandboxRunner(scenario: scenario, residency: StreamedRunCamera())
        var frames = 0
        while !runner.isFinished {
            try runner.step()
            guard runner.tick % ScenarioRender.ticksPerFrame == 0 || runner.isFinished else { continue }
            let run = runner.run
            let snapshot = run.snapshot
            let viewport = try XCTUnwrap(ScenarioRender.streamedViewport(
                center: run.character.cameraCenter, longEdgeCells: streamed.cameraLongEdgeCells,
                width: width, height: height))

            let background = BackgroundBiomeSource.streamed(generator: run.world.generator,
                                                            residentChunks: run.residentChunks)
            var animationTracking = CreatureAnimationTracking()
            let renderFrame = RenderFrameBuilder.make(
                snapshot: snapshot,
                previousSnapshot: nil,
                character: run.character,
                witch: run.witchBody,
                creatures: run.creatures,
                blastFlash: snapshot.blastFlash,
                projectileSnapshots: snapshot.projectiles,
                debrisSnapshots: snapshot.debris,
                rigidBodySnapshots: snapshot.rigidBodies,
                animationTracking: &animationTracking,
                background: background
            )
            var expected = FixturePixels.rasterize(snapshot: snapshot, viewport: viewport, character: run.character,
                                                   creatures: run.creatures, frame: UInt64(frames),
                                                   background: background).pixels
            let light = FixturePixels.lightMapFromRenderFrame(renderFrame: renderFrame, viewport: viewport,
                                                              snapshot: snapshot,
                                                              residentChunks: run.residentChunks)
            FixturePixels.applyLightMap(to: &expected, lightMap: light, width: viewport.columns,
                                        height: viewport.rows, ambient: ScenarioRender.ambientLevel)
            XCTAssertEqual(ScenarioRender.streamedLitCells(run: run, viewport: viewport, frame: UInt64(frames),
                                                           ambient: ScenarioRender.ambientLevel).cells,
                           expected, "tick \(runner.tick)")
            frames += 1
        }
        XCTAssertEqual(frames, (scenario.durationTicks + 1) / 2)
    }

    func testRenderFrameTurnsAnImpactedProjectileIntoASpellLight() throws {
        let impact = ProjectileSnapshot(
            id: 8,
            blueprintId: "lava_lob",
            position: .fromCells(x: 2, y: 0),
            velocity: .zero,
            gravityFactor: 0,
            maxSpeed: 384,
            lifetimeTicks: 20,
            age: 1,
            hasImpacted: true
        )
        let snapshot = SimulationSnapshot(tick: 1, seed: 1, randomState: 1, chunks: [],
                                          blastFlash: BlastFlash(cells: [], tick: 0), projectiles: [impact],
                                          debris: [], rigidBodies: [])
        let character = FixtureCharacter(position: CellPosition(x: 0, y: 0))
        let spellLights = ScenarioRender.renderFrame(snapshot: snapshot, character: character, witch: nil, creatures: [])
            .lightSources.filter { $0.type == .spell }
        XCTAssertEqual(spellLights.map(\.position), [CellPosition(x: 2, y: 0)])

        let viewport = try XCTUnwrap(FixtureViewport(drawableWidth: 64, drawableHeight: 36,
                                                     center: CellPosition(x: 2, y: 0), longEdgeCells: 64))
        XCTAssertNotEqual(
            ScenarioRender.frameLightMap(snapshot: snapshot, viewport: viewport, character: character, witch: nil,
                                         creatures: [], residentChunks: nil),
            FixturePixels.lightMap(snapshot: snapshot, viewport: viewport, character: character))
    }

    func testScenarioFramesCarryTheRunsWitch() throws {
        let cave = try caveRunner(.jumpBufferLanding, atTick: 12).0.run
        XCTAssertNotEqual(cave.witchBody, WitchBody(at: cave.character.position), "she has fallen and jumped")
        let caveFrame = ScenarioRender.renderFrame(snapshot: cave.simulation.snapshot, character: cave.character,
                                                   witch: cave.witchBody, creatures: cave.creatures)
        XCTAssertEqual(caveFrame.witch, RenderWitch(cave.witchBody))

        var runner = try StreamedSandboxRunner(scenario: .streamedFallThenHazard, residency: StreamedRunCamera())
        while runner.tick < 12 { try runner.step() }
        let streamed = runner.run
        XCTAssertNotEqual(streamed.witchBody, WitchBody(at: streamed.character.position), "she has walked")
        let streamedFrame = ScenarioRender.renderFrame(snapshot: streamed.snapshot, character: streamed.character,
                                                       witch: streamed.witchBody, creatures: streamed.creatures)
        XCTAssertEqual(streamedFrame.witch, RenderWitch(streamed.witchBody))
    }

    /// A light's position and full-intensity radius in the texels of a light map.
    private struct LightReach {
        let x: Float
        let y: Float
        let radius: Float

        func distanceSquared(texel: Int, columns: Int) -> Float {
            let deltaX = Float(texel % columns) - x
            let deltaY = Float(texel / columns) - y
            return deltaX * deltaX + deltaY * deltaY
        }
    }

    private func reach(of light: RenderLightSource, viewport: FixtureViewport) throws -> LightReach {
        let packed = try XCTUnwrap(LightingPass.packedLights(
            from: [light], camera: LightingPass.projectionCamera(for: nil, viewport: viewport),
            width: viewport.columns, height: viewport.rows).first)
        return LightReach(x: packed.positionRadius.x, y: packed.positionRadius.y, radius: packed.positionRadius.z)
    }

    private func caveRunner(_ scenario: SandboxScenario, atTick tick: Int) throws -> (SandboxRunner, FixtureViewport) {
        var runner = try SandboxRunner(scenario: scenario)
        while runner.tick < tick { try runner.step() }
        let viewport = try XCTUnwrap(ScenarioRender.caveViewport(runner.cave, width: width, height: height))
        return (runner, viewport)
    }

    /// The cells under the fixture lights: emissive cells in view, the player
    /// light and `witch`'s wand light over the capture ambient, with
    /// `background` behind empty cells.
    private func fixtureLitCells(snapshot: SimulationSnapshot, viewport: FixtureViewport, character: FixtureCharacter,
                                 witch: RenderWitch, creatures: [Creature], pickups: [PickupEntity],
                                 background: BackgroundBiomeSource, residentChunks: Set<ChunkPosition>?,
                                 frame: UInt64) -> [UInt8] {
        var cells = FixturePixels.rasterize(snapshot: snapshot, viewport: viewport, character: character,
                                            creatures: creatures, pickups: pickups, frame: frame,
                                            background: background).pixels
        let light = FixturePixels.lightMap(snapshot: snapshot, viewport: viewport, character: character,
                                           witch: witch, residentChunks: residentChunks)
        FixturePixels.applyLightMap(to: &cells, lightMap: light, width: viewport.columns, height: viewport.rows,
                                    ambient: ScenarioRender.ambientLevel)
        return cells
    }
}
