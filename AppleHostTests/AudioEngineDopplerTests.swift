import XCTest
@testable import SimulationCore
@testable import Noirpx

final class AudioEngineDopplerTests: XCTestCase {

    private func makeEngine() -> AudioEngine {
        AudioEngine(router: AudioRouter(storage: InMemoryAudioSettingsStorage()), engineStartMode: .skipped)
    }

    // MARK: - Doppler rate tests (.skipped mode with drain disabled)

    /// Explosion with velocity and listener set → rate equals mix3D dopplerShift
    func testExplosionWithVelocityListenerSetRateMatchesMix3D() async throws {
        let engine = makeEngine()
        engine.setDrainEnabled(false)
        engine.router.setMasterVolume(1.0)
        engine.router.setSfxVolume(1.0)

        engine.listenerPosition = CellPosition(x: 10, y: 10)
        engine.listenerVelocity = CellVelocity.zero

        // Event 24 cells to the right, approaching at 20 cells/tick
        // dx = 24, u = (-1, 0), vs = dot((-20, 0), (-1, 0)) = 20
        // shift = 60 / (60 - 20) = 1.5
        engine.play(.explosion(center: CellPosition(x: 34, y: 10), power: 50, velocity: CellVelocity(dx: -20, dy: 0), tick: 1))

        // Inspect pendingItems directly (drain disabled)
        let items = engine.pendingItems
        XCTAssertEqual(items.count, 1)
        XCTAssertEqual(items[0].soundID, .explosionLow)
        XCTAssertEqual(items[0].rate, 1.5, accuracy: 0.001, "Rate should match mix3D dopplerShift for approaching explosion")
    }

    /// Spell cast with velocity and listener set → rate equals mix3D dopplerShift
    func testSpellCastWithVelocityListenerSetRateMatchesMix3D() async throws {
        let engine = makeEngine()
        engine.setDrainEnabled(false)
        engine.router.setMasterVolume(1.0)
        engine.router.setSfxVolume(1.0)

        engine.listenerPosition = CellPosition(x: 10, y: 10)
        engine.listenerVelocity = CellVelocity.zero

        // Event 24 cells to the right, receding at 20 cells/tick
        // dx = 24, u = (-1, 0), vs = dot((20, 0), (-1, 0)) = -20
        // shift = 60 / (60 - (-20)) = 0.75
        engine.play(.spellCast(origin: CellPosition(x: 34, y: 10), spellId: "fireball", velocity: CellVelocity(dx: 20, dy: 0), tick: 1))

        let items = engine.pendingItems
        XCTAssertEqual(items.count, 1)
        XCTAssertEqual(items[0].soundID, .spellCast)
        XCTAssertEqual(items[0].rate, 0.75, accuracy: 0.001, "Rate should match mix3D dopplerShift for receding spell cast")
    }

    /// Creature hurt with velocity and listener set → rate equals mix3D dopplerShift
    func testCreatureHurtWithVelocityListenerSetRateMatchesMix3D() async throws {
        let engine = makeEngine()
        engine.setDrainEnabled(false)
        engine.router.setMasterVolume(1.0)
        engine.router.setSfxVolume(1.0)

        engine.listenerPosition = CellPosition(x: 10, y: 10)
        engine.listenerVelocity = CellVelocity.zero

        // Creature 24 cells to the right, approaching at 20 cells/tick → 1.5
        engine.play(.creatureHurt(creatureId: 1, position: CellPosition(x: 34, y: 10), damage: 5, velocity: CellVelocity(dx: -20, dy: 0), kind: .crawler, tick: 1))

        let items = engine.pendingItems
        XCTAssertEqual(items.count, 1)
        XCTAssertEqual(items[0].soundID, .creatureHurt)
        XCTAssertEqual(items[0].rate, 1.5, accuracy: 0.001, "Rate should match mix3D dopplerShift for approaching creature")
    }

    /// Creature death with velocity and listener set → rate equals mix3D dopplerShift
    func testCreatureDeathWithVelocityListenerSetRateMatchesMix3D() async throws {
        let engine = makeEngine()
        engine.setDrainEnabled(false)
        engine.router.setMasterVolume(1.0)
        engine.router.setSfxVolume(1.0)

        let listener = CellPosition(x: 10, y: 10)
        let position = CellPosition(x: 34, y: 10)
        let velocity = CellVelocity(dx: -20, dy: 0) // Approaching the listener
        engine.listenerPosition = listener
        engine.listenerVelocity = CellVelocity.zero

        engine.play(.creatureDeath(creatureId: 1, position: position, velocity: velocity, kind: .crawler, tick: 1))

        let expected = SpatialAudio.mix3D(eventPos: position, eventVel: velocity, listenerPos: listener, listenerVel: .zero).dopplerShift
        XCTAssertNotEqual(expected, 1.0, accuracy: 0.001)

        let items = engine.pendingItems
        XCTAssertEqual(items.count, 1)
        XCTAssertEqual(items[0].soundID, .creatureDeath)
        XCTAssertEqual(items[0].rate, expected, accuracy: 0.001, "Rate should match mix3D dopplerShift for approaching creature death")
    }

    /// MaterialContact with listener set → rate = 1.0 (no velocity in event)
    func testMaterialContactWithListenerSetRateIsOne() async throws {
        let engine = makeEngine()
        engine.setDrainEnabled(false)
        engine.router.setMasterVolume(1.0)
        engine.router.setSfxVolume(1.0)

        engine.listenerPosition = CellPosition(x: 10, y: 10)
        engine.listenerVelocity = CellVelocity.zero

        // materialContact has no velocity → event.velocity returns nil
        engine.play(.materialContact(material: .water, secondaryMaterial: nil, position: CellPosition(x: 34, y: 10), intensity: 255, tick: 1))

        let items = engine.pendingItems
        XCTAssertEqual(items.count, 1)
        XCTAssertEqual(items[0].soundID, .materialContact)
        XCTAssertEqual(items[0].rate, 1.0, accuracy: 0.001, "materialContact has no velocity, rate should be 1.0")
    }

    /// MaterialContact with non-zero listener velocity → rate follows mix3D (Doppler from listener motion)
    func testMaterialContactWithListenerVelocityRateFollowsMix3D() async throws {
        let engine = makeEngine()
        engine.setDrainEnabled(false)
        engine.router.setMasterVolume(1.0)
        engine.router.setSfxVolume(1.0)

        engine.listenerPosition = CellPosition(x: 10, y: 10)
        // Listener moving right toward stationary source at x=34
        engine.listenerVelocity = CellVelocity(dx: 30, dy: 0)

        // Stationary source at x=34 (24 cells right of listener)
        // u = (-1, 0), vl = -dot((30, 0), (-1, 0)) = 30
        // shift = (60 + 30) / (60 - 0) = 1.5
        engine.play(.materialContact(material: .water, secondaryMaterial: nil, position: CellPosition(x: 34, y: 10), intensity: 255, tick: 1))

        let items = engine.pendingItems
        XCTAssertEqual(items.count, 1)
        XCTAssertEqual(items[0].soundID, .materialContact)
        XCTAssertEqual(items[0].rate, 1.5, accuracy: 0.001, "Listener moving toward stationary materialContact should change rate")
    }

    /// ambientBed → rate = 1.0 (positionless)
    func testAmbientBedRateIsOne() async throws {
        let engine = makeEngine()
        engine.setDrainEnabled(false)
        engine.router.setMasterVolume(1.0)
        engine.router.setMusicVolume(1.0)

        engine.listenerPosition = CellPosition(x: 10, y: 10)
        engine.listenerVelocity = CellVelocity.zero

        // ambientBed is positionless
        engine.play(.ambientBed(biome: "Surface", tick: 1))

        let items = engine.pendingItems
        XCTAssertEqual(items.count, 1)
        XCTAssertEqual(items[0].soundID, .ambientBed)
        XCTAssertEqual(items[0].rate, 1.0, accuracy: 0.001, "ambientBed is positionless, rate should be 1.0")
    }

    /// Any event with no listener set → rate = 1.0 (legacy behavior)
    func testNoListenerSetRateIsOne() async throws {
        let engine = makeEngine()
        engine.setDrainEnabled(false)
        engine.router.setMasterVolume(1.0)
        engine.router.setSfxVolume(1.0)

        // No listener position set
        // listenerPosition remains nil
        engine.play(.explosion(center: CellPosition(x: 34, y: 10), power: 50, velocity: CellVelocity(dx: -20, dy: 0), tick: 1))

        let items = engine.pendingItems
        XCTAssertEqual(items.count, 1)
        XCTAssertEqual(items[0].rate, 1.0, accuracy: 0.001, "No listener set → rate should be 1.0 (legacy)")
    }

    /// Setting listenerVelocity changes rate as mix3D predicts
    func testListenerVelocityChangesRate() async throws {
        let engine = makeEngine()
        engine.setDrainEnabled(false)
        engine.router.setMasterVolume(1.0)
        engine.router.setSfxVolume(1.0)

        engine.listenerPosition = CellPosition(x: 10, y: 10)
        engine.listenerVelocity = CellVelocity(dx: 30, dy: 0) // Listener moving right toward source

        // Stationary source at x=34 (24 cells right of listener)
        // u = (-1, 0), vl = -dot((30, 0), (-1, 0)) = 30
        // shift = (60 + 30) / (60 - 0) = 1.5
        engine.play(.explosion(center: CellPosition(x: 34, y: 10), power: 50, velocity: CellVelocity.zero, tick: 1))

        let items = engine.pendingItems
        XCTAssertEqual(items.count, 1)
        XCTAssertEqual(items[0].rate, 1.5, accuracy: 0.001, "Listener moving toward stationary source should change rate")
    }
}
