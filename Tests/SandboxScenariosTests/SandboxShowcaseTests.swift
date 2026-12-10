import Foundation
import GamePresentation
@testable import SandboxScenarios
@testable import SimulationCore
import XCTest

/// Each catalog scenario's advertised interaction happens inside its time box,
/// and the player stays alive (a dead player would freeze the world), with full
/// health unless the scenario is about damage.
final class SandboxShowcaseTests: XCTestCase {
    private func materialCounts(_ snapshot: SimulationSnapshot) -> [Material: Int] {
        var counts: [Material: Int] = [:]
        for chunk in snapshot.fullChunks {
            for material in chunk.cells where material != .empty {
                counts[material, default: 0] += 1
            }
        }
        return counts
    }

    private func cells(x: ClosedRange<Int>, y: ClosedRange<Int>) -> [CellPosition] {
        y.flatMap { cellY in x.map { CellPosition(x: $0, y: cellY) } }
    }

    private func assertPlayerUnharmed(_ runner: SandboxRunner, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertEqual(runner.run.outcome, .playing, "tick \(runner.tick)", file: file, line: line)
        XCTAssertEqual(runner.run.health, runner.run.maxHealth, "tick \(runner.tick)", file: file, line: line)
    }

    // MARK: - lava-meets-water

    func testLavaMeetsWaterMakesSteamAndStone() throws {
        var runner = try SandboxRunner(scenario: .lavaMeetsWater)
        let basin = cells(x: 44...83, y: 11...22)
        let snapshot = runner.run.simulation.snapshot
        XCTAssertTrue(try basin.allSatisfy { try snapshot.material(at: $0) == .water }, "basin starts all water")
        let initialWater = materialCounts(snapshot)[.water, default: 0]
        XCTAssertEqual(initialWater, basin.count)

        var sawSteam = false
        var sawWaterLoss = false
        while !runner.isFinished {
            try runner.step()
            let counts = materialCounts(runner.run.simulation.snapshot)
            sawSteam = sawSteam || counts[.steam, default: 0] > 0
            sawWaterLoss = sawWaterLoss || counts[.water, default: 0] < initialWater
            assertPlayerUnharmed(runner)
        }
        XCTAssertTrue(sawSteam, "water boiled into steam")
        XCTAssertTrue(sawWaterLoss, "water was consumed")
        let final = runner.run.simulation.snapshot
        // Lava no longer cools into stone on its own: it hardens only against
        // the water, as a crust on the basin surface (row 23), measured whole.
        let crust = cells(x: 44...83, y: 23...23)
        XCTAssertTrue(try crust.allSatisfy { try final.material(at: $0) == .solid }, "lava hardened to a stone crust over the basin")
        XCTAssertTrue(try cells(x: 44...83, y: 24...25).contains { try final.material(at: $0) == .lava }, "unquenched lava stays molten above the crust")
    }

    // MARK: - braked-fall

    func testBrakedFallStopsOnFloor() throws {
        var runner = try SandboxRunner(scenario: .brakedFall)
        var hitFloor = false
        while !runner.isFinished {
            try runner.step()
            if runner.run.character.position.y == 10 {
                hitFloor = true
                break
            }
        }
        XCTAssertTrue(hitFloor)
        XCTAssertEqual(runner.run.character.position.y, 10)
        XCTAssertEqual(runner.run.character.velocity, .zero)
        XCTAssertEqual(runner.run.outcome, .playing)
    }

    // MARK: - firebolt-oil-pool

    func testFireboltIgnitesOilPool() throws {
        var runner = try SandboxRunner(scenario: .fireboltOilPool)
        var sawFire = false
        while !runner.isFinished {
            try runner.step()
            let counts = materialCounts(runner.run.simulation.snapshot)
            if counts[.fire, default: 0] > 0 {
                sawFire = true
            }
            assertPlayerUnharmed(runner)
        }
        XCTAssertTrue(sawFire, "oil pool ignited")
        let final = runner.run.simulation.snapshot
        let leftBank = cells(x: 0...39, y: 10...20)
        let rightBank = cells(x: 84...127, y: 10...20)
        let pool = cells(x: 40...83, y: 10...20)
        XCTAssertTrue(try leftBank.allSatisfy { try final.material(at: $0) == .sand }, "left bank unchanged")
        XCTAssertTrue(try rightBank.allSatisfy { try final.material(at: $0) == .sand }, "right bank unchanged")
        XCTAssertTrue(try pool.allSatisfy { try final.material(at: $0) == .fire }, "pool is all fire")
    }

    // MARK: - creatures-lava-trench

    func testCreatureLavaTrenchCreatureFallsAndBurns() throws {
        var runner = try SandboxRunner(scenario: .creaturesLavaTrench)
        var fell = false
        var burned = false
        while !runner.isFinished {
            try runner.step()
            for creature in runner.run.creatures where creature.kind == .crawler {
                if creature.position.y > 20 {
                    fell = true
                }
                if creature.health < creature.maxHealth {
                    burned = true
                }
            }
        }
        XCTAssertTrue(fell, "crawler fell into the trench")
        XCTAssertTrue(burned, "crawler burned in lava")
    }

    // MARK: - lava-through-fire

    func testLavaThroughFireCreatesBasaltAndSteam() throws {
        var runner = try SandboxRunner(scenario: .lavaThroughFire)
        var sawSteam = false
        var sawBasalt = false
        while !runner.isFinished {
            try runner.step()
            let counts = materialCounts(runner.run.simulation.snapshot)
            sawSteam = sawSteam || counts[.steam, default: 0] > 0
            sawBasalt = sawBasalt || counts[.basalt, default: 0] > 0
        }
        XCTAssertTrue(sawSteam, "steam created")
        XCTAssertTrue(sawBasalt, "basalt created")
    }

    // MARK: - explosion-flash

    func testExplosionFlashTiming() throws {
        var runner = try SandboxRunner(scenario: .explosionFlash)
        var flashOn: [Bool] = []
        var release = -1, explosion = -1
        while !runner.isFinished {
            try runner.step()
            let snap = runner.run.simulation.snapshot
            if snap.blastFlash > 0 { flashOn.append(true) }
            if release < 0 && snap.projectiles.first?.ownerId == 1 { release = runner.tick }
            if explosion < 0 && snap.blastFlash > 0 { explosion = runner.tick }
        }
        let lastInFlightTick = runner.run.simulation.snapshot.projectiles.last?.ownerId ?? 0
        let lastFlashTick = flashOn.lastIndex { $0 } ?? 0
        XCTAssertEqual(runner.run.outcome, .playing)
        XCTAssertEqual(scenario.durationTicks, max(lastInFlightTick, lastFlashTick) + 1,
                       "the time box ends on the first tick with nothing in flight and no flash")
        XCTAssertEqual(release, 71)
        XCTAssertEqual(explosion, 77)
    }

    // MARK: - light-through-liquids

    /// Every cell's material with fire read as empty (lava keeps lighting and
    /// dropping fire above itself), in chunk order.
    private func materialsIgnoringFire(_ snapshot: SimulationSnapshot) -> [Material] {
        snapshot.fullChunks.flatMap { chunk in chunk.cells.map { $0 == .fire ? .empty : $0 } }
    }

    /// Per-channel RGB sums of `pixels` (128 texels per row) over world cells
    /// `x` at row `y`; the camera maps world (x, y) to texel (x, 71 - y).
    private func channelSums(_ pixels: [UInt8], x: ClosedRange<Int>, y: Int) -> SIMD3<Double> {
        x.reduce(SIMD3<Double>.zero) { sum, cellX in
            let offset = ((71 - y) * 128 + cellX) * 4
            return sum + SIMD3(Double(pixels[offset]), Double(pixels[offset + 1]), Double(pixels[offset + 2]))
        }
    }

    func testLightThroughLiquidsTintsSubmergedSand() throws {
        let scenario = SandboxScenario.lightThroughLiquids
        var runner = try SandboxRunner(scenario: scenario)
        let initialCounts = materialCounts(runner.run.simulation.snapshot)
        var previousMaterials = materialsIgnoringFire(runner.run.simulation.snapshot)
        var previousPlayer = runner.run.character.position
        var lastChange = 0
        while !runner.isFinished {
            try runner.step()
            assertPlayerUnharmed(runner)
            let materials = materialsIgnoringFire(runner.run.simulation.snapshot)
            XCTAssertFalse(materials.contains(.steam), "steam at tick \(runner.tick)")
            if materials != previousMaterials || runner.run.character.position != previousPlayer {
                lastChange = runner.tick
            }
            previousMaterials = materials
            previousPlayer = runner.run.character.position
        }
        // Measured: nothing but fire changes after tick 0, so the time box is
        // only the 120-tick hold.
        let stableTick = lastChange
        XCTAssertLessThanOrEqual(stableTick, scenario.durationTicks - 120,
                                 "the layout holds still for the 120-tick capture hold")

        let run = runner.run
        let snapshot = run.simulation.snapshot
        let finalCounts = materialCounts(snapshot)
        for material in [Material.water, .sand, .lava] {
            XCTAssertEqual(finalCounts[material, default: 0], initialCounts[material, default: 0], "\(material) count")
        }
        XCTAssertNil(finalCounts[.steam], "no steam")

        let dry = 8...15, submerged = 64...71, sandRow = 13
        let receiver = 100...119, receiverRow = 20
        for cellX in Array(dry) + Array(submerged) {
            XCTAssertEqual(try snapshot.material(at: CellPosition(x: cellX, y: sandRow)), .sand)
        }
        for cellX in receiver {
            XCTAssertEqual(try snapshot.material(at: CellPosition(x: cellX, y: receiverRow)), .sand)
        }

        let worldBounds = FixtureViewport.CellRange(x: 0...scenario.worldWidth - 1, y: 0...scenario.worldHeight - 1)
        let viewport = try XCTUnwrap(FixtureViewport(drawableWidth: 800, drawableHeight: 450,
                                                     center: scenario.camera.center,
                                                     longEdgeCells: scenario.camera.longEdgeCells,
                                                     worldBounds: worldBounds))
        XCTAssertEqual(viewport.columns, 128)
        XCTAssertEqual(viewport.rows, 72)
        let base = FixturePixels.rasterize(snapshot: snapshot, viewport: viewport,
                                           character: run.character, creatures: run.creatures).pixels
        var deadTracking: RenderFrameBuilder.DeadCreatureTracking = [:]
        let frame = RenderFrameBuilder.make(
            snapshot: snapshot,
            previousSnapshot: nil,
            character: run.character,
            creatures: run.creatures,
            blastFlash: snapshot.blastFlash,
            projectileSnapshots: snapshot.projectiles,
            debrisSnapshots: snapshot.debris,
            rigidBodySnapshots: snapshot.rigidBodies,
            deadCreatureTracking: &deadTracking
        )
        let ambient = frame.ambientLevel
        let lightMap = FixturePixels.lightMapFromRenderFrame(renderFrame: frame, viewport: viewport, snapshot: snapshot)
        var lit = base
        FixturePixels.applyLightMap(to: &lit, lightMap: lightMap, width: 128, height: 72, ambient: ambient)
        let playerMap = LightingPass.lightMap(lightSources: frame.lightSources.filter { $0.type == .player },
                                              snapshot: snapshot, viewport: viewport)

        let baseDry = channelSums(base, x: dry, y: sandRow)
        let baseSubmerged = channelSums(base, x: submerged, y: sandRow)
        let baseReceiver = channelSums(base, x: receiver, y: receiverRow)
        let litDry = channelSums(lit, x: dry, y: sandRow)
        let litSubmerged = channelSums(lit, x: submerged, y: sandRow)
        let litReceiver = channelSums(lit, x: receiver, y: receiverRow)
        // Light factor per channel, lit over unlit: independent of the sand palette.
        let factorDry = litDry / baseDry
        let factorSubmerged = litSubmerged / baseSubmerged
        let factorReceiver = litReceiver / baseReceiver
        let blueOverRedDry = factorDry.z / factorDry.x
        let gain = (factorSubmerged.z / factorSubmerged.x) / blueOverRedDry
        let rawGain = (litSubmerged.z / litSubmerged.x) / (litDry.z / litDry.x)
        let playerReceiver = channelSums(playerMap, x: receiver, y: receiverRow)
        let lavaPlayerBlueOverRed = playerReceiver.z / playerReceiver.x

        print("LIGHT_TINT_M3 T_stable=\(stableTick) gain=\(gain) raw_gain=\(rawGain) lava_player_BR=\(lavaPlayerBlueOverRed)")
        for (name, sums) in [("dry", baseDry), ("submerged", baseSubmerged), ("receiver", baseReceiver)] {
            print("LIGHT_TINT_BASE rect=\(name) R=\(Int(sums.x)) G=\(Int(sums.y)) B=\(Int(sums.z))")
        }
        if let path = ProcessInfo.processInfo.environment["NOIRPX_LIGHT_TINT_PNG"] {
            try PNGWriter.write(lit, width: 128, height: 72, to: path)
        }

        // (a) Both beds show the same sand colours unlit.
        XCTAssertLessThanOrEqual(abs((baseSubmerged.z / baseSubmerged.x) / (baseDry.z / baseDry.x) - 1), 0.01,
                                 "unlit dry and submerged sand have the same blue/red")
        // (b) The dry bed is lit white: sand stays red-dominant and its light is untinted.
        XCTAssertGreaterThan(litDry.x, litDry.z, "dry sand stays red-dominant")
        XCTAssertLessThanOrEqual(abs(blueOverRedDry - 1), 0.01, "light on the dry bed is untinted")
        // (c) Light through the water reaches the submerged bed bluer.
        XCTAssertGreaterThanOrEqual(gain, 1.08, "light under water is bluer than on the dry bed")
        XCTAssertGreaterThanOrEqual(rawGain, 1.08, "submerged sand looks bluer than dry sand")
        for cellX in Array(dry) + Array(submerged) {
            let offset = ((71 - sandRow) * 128 + cellX) * 4
            for channel in offset..<offset + 3 {
                // (d) No channel saturates, so the factors measure the light.
                XCTAssertLessThan(ambient + Float(lightMap[channel]) / 255, 1, "x \(cellX) channel \(channel - offset)")
            }
        }
        // (e) No sample cell is in a shadow: one blocked disc ray costs 25%.
        for rect in [dry, submerged] {
            let blues = rect.map { Double(playerMap[((71 - sandRow) * 128 + $0) * 4 + 2]) }
            let median = blues.sorted()[blues.count / 2]
            for (cellX, blue) in zip(rect, blues) {
                XCTAssertGreaterThanOrEqual(blue, 0.85 * median, "player light blue at x \(cellX)")
            }
        }
        // (f) Under the lava the player's light is orange: blue well below red.
        XCTAssertLessThanOrEqual(playerReceiver.z, 0.5 * playerReceiver.x, "player light under lava is red-dominant")
        XCTAssertGreaterThanOrEqual(playerReceiver.x / Double(receiver.count), 10, "player light reaches the receiver")
        XCTAssertLessThanOrEqual(factorReceiver.z, factorReceiver.x, "receiver composite is not bluer than red")
    }

    // MARK: - turretmoth-bolt-hits-player

    func testTurretmothBoltLowersPlayerHealthOnce() throws {
        let scenario = SandboxScenario.turretmothBoltHitsPlayer
        var runner = try SandboxRunner(scenario: scenario)
        var health = runner.run.health
        var drops: [(tick: Int, amount: Int, cause: CaveRun.DamageCause?)] = []

        while !runner.isFinished {
            try runner.step()
            if runner.run.health < health {
                drops.append((runner.tick, health - runner.run.health, runner.run.lastDamageCause))
            }
            health = runner.run.health
        }

        XCTAssertEqual(drops.map(\.amount), [60], "exactly one hit")
        let hit = try XCTUnwrap(drops.first)
        XCTAssertEqual(hit.cause, .creatureProjectile)
        XCTAssertLessThanOrEqual(hit.tick, scenario.durationTicks - 15, "time box shows the aftermath of the hit")
        XCTAssertLessThanOrEqual(scenario.durationTicks - hit.tick, 30, "no idle tail")
        XCTAssertEqual(runner.run.outcome, .playing)
        let turret = try XCTUnwrap(runner.run.creatures.first { $0.kind == .turretmoth })
        XCTAssertEqual(turret.health, turret.maxHealth)
    }
}
