@testable import SandboxScenarios
import SimulationCore
import XCTest

final class AudioEngineFoundationTests: XCTestCase {
    private let scenario = SandboxScenario.audioEngineFoundation
    /// The completed ticks on which the sand splashes into the pool, as measured.
    private let splashTicks = [7, 8]
    /// The completed tick on which the scuttler bites the player, as measured.
    private let biteTick = 48
    /// The player's health after that bite, as measured.
    private let bittenHealth = 94
    /// The input tick on which the bomb is cast, as measured.
    private let castTick = 48
    /// The completed tick on which the bomb projectile hurts the scuttler, as measured.
    private let hurtTick = 52
    /// The completed tick on which the bomb explodes and the scuttler dies, as measured.
    private let deathTick = 53
    /// The player's health after their own blast, as measured.
    private let blastedHealth = 70
    /// The completed tick on which the blast flash's cells clear, as measured.
    private let flashClearedTick = 65

    private final class EventRecorder: AudioPlayback, @unchecked Sendable {
        private var _events: [AudioEvent] = []
        private let lock = NSLock()
        var events: [AudioEvent] { lock.withLock { _events } }

        func play(_ event: AudioEvent) {
            lock.withLock { _events.append(event) }
        }
    }

    /// The replay emits exactly these events on these completed ticks. An
    /// event's `tick` is one ahead of the completed tick it arrives on, except
    /// the cast's, which is played before the tick advances. The bed starts
    /// when the sink is installed. The blast also costs the player health, but
    /// within the hurt sound's spacing of the bite, so it plays no second hurt.
    func testReplayPlaysTheMeasuredAudioEvents() throws {
        var runner = try SandboxRunner(scenario: scenario)
        let recorder = EventRecorder()
        runner.run.setAudioPlayback(recorder)
        var played: [Int: [AudioEvent]] = [0: recorder.events]
        var count = recorder.events.count
        while !runner.isFinished {
            try runner.step()
            let events = recorder.events
            if events.count > count {
                played[runner.tick] = Array(events[count...])
                count = events.count
            }
        }

        let player = CellPosition(x: 75, y: 19)
        let scuttler = CellPosition(x: 70, y: 11)
        let still = CellVelocity(dx: 0, dy: 0)
        let knockback = CellVelocity(dx: 1, dy: 0)
        func splash(x: Int, tick: UInt64) -> AudioEvent {
            .materialContact(material: .sand, secondaryMaterial: .water,
                             position: CellPosition(x: x, y: 19), intensity: 128, tick: tick)
        }
        XCTAssertEqual(played, [
            0: [.ambientBed(biome: "Mossy Surface", tick: 1)],
            splashTicks[0]: [splash(x: 106, tick: 8)],
            splashTicks[1]: [splash(x: 105, tick: 9)],
            biteTick: [.playerHurt(position: player, damage: 6, tick: 49)],
            castTick + 1: [.spellCast(origin: player, spellId: "bomb", velocity: still, tick: 49)],
            hurtTick: [
                .creatureHurt(creatureId: 1, position: scuttler, damage: 1, velocity: knockback,
                              kind: .scuttler, tick: 53),
                .spellHit(position: scuttler, tick: 53),
            ],
            deathTick: [
                .explosion(center: CellPosition(x: 71, y: 10), power: 140, velocity: still, tick: 54),
                .creatureDeath(creatureId: 1, position: scuttler, velocity: knockback,
                               kind: .scuttler, tick: 54),
                .goldPickup(position: player, cells: 3, tick: 54),
            ],
        ])
    }

    /// The player is bitten by the scuttler on the measured tick, casts a bomb
    /// just above its upper left corner, and the bomb hurts it, then explodes and kills it while
    /// costing the player health; the flash clears before the time box ends.
    func testPlayerIsBittenAndBombsTheScuttlerAtTheMeasuredTicks() throws {
        XCTAssertEqual(scenario.runKind, .cave)
        XCTAssertEqual(scenario.id, "audio-engine-foundation")
        XCTAssertTrue(scenario.showsPlayerHealth)
        for tick in splashTicks + [biteTick, castTick, hurtTick, deathTick, flashClearedTick] {
            XCTAssertTrue(scenario.durationRationale.contains("\(tick)"), "tick \(tick)")
        }
        XCTAssertEqual(scenario.durationTicks, flashClearedTick + 6, "a 6-tick aftermath")
        XCTAssertTrue(scenario.durationRationale.contains("tick \(scenario.durationTicks)"))
        XCTAssertEqual(scenario.inputs.map(\.tick), [castTick])
        guard case .cast(let spell, let aim) = try XCTUnwrap(scenario.inputs.first).action else {
            return XCTFail("the input is not a cast")
        }
        XCTAssertEqual(spell, "bomb")

        var runner = try SandboxRunner(scenario: scenario)
        while !runner.isFinished {
            try runner.step()
            let tick = runner.tick
            let health = tick < biteTick ? 100 : tick < deathTick ? bittenHealth : blastedHealth
            XCTAssertEqual(runner.run.health, health, "tick \(tick)")
            XCTAssertEqual(runner.run.outcome, .playing, "tick \(tick)")
            let creature = try XCTUnwrap(runner.run.creatures.first, "tick \(tick)")
            XCTAssertEqual(creature.alive, tick < deathTick, "tick \(tick)")
            if tick == castTick {
                let box = creature.position
                XCTAssertTrue((box.x - 2...box.x + creature.width + 1).contains(aim.x)
                              && (box.y - 2...box.y + creature.height + 1).contains(aim.y),
                              "the cast aims within two cells of the scuttler's box")
            }
            XCTAssertEqual(!runner.run.simulation.snapshot.projectiles.isEmpty,
                           tick > castTick && tick < deathTick, "tick \(tick)")
            XCTAssertEqual(!runner.run.simulation.snapshot.blastFlash.cells.isEmpty,
                           tick >= deathTick && tick < flashClearedTick, "tick \(tick)")
        }
        XCTAssertEqual(runner.tick, scenario.durationTicks)
        XCTAssertTrue(runner.run.simulation.snapshot.debris.isEmpty)
    }

    /// Two fresh runs agree on the session digest every tick and on the
    /// fingerprint at the end of the time box.
    func testTwoFreshRunnersMatchDigestsEveryTickAndFingerprintAtTheEnd() throws {
        var first = try SandboxRunner(scenario: scenario)
        var second = try SandboxRunner(scenario: scenario)
        while !first.isFinished {
            try first.step()
            try second.step()
            XCTAssertEqual(first.run.sessionDigest, second.run.sessionDigest, "tick \(first.tick)")
            XCTAssertEqual(first.run.health, second.run.health, "tick \(first.tick)")
        }
        XCTAssertTrue(second.isFinished)
        XCTAssertEqual(first.fingerprint, second.fingerprint)
    }
}
