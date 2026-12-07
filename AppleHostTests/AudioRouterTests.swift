import XCTest
import SimulationCore
@testable import Noirpx

final class AudioRouterTests: XCTestCase {

    private let center = CellPosition(x: 1, y: 2)

    func testSoundIDMapping() {
        let router = AudioRouter(storage: InMemoryAudioSettingsStorage())

XCTAssertEqual(router.soundID(for: .explosion(center: center, power: 10, velocity: nil, tick: 1)), .explosionLow)
        XCTAssertEqual(router.soundID(for: .explosion(center: center, power: 99, velocity: nil, tick: 1)), .explosionLow)
        XCTAssertEqual(router.soundID(for: .explosion(center: center, power: 100, velocity: nil, tick: 1)), .explosionMedium)
        XCTAssertEqual(router.soundID(for: .explosion(center: center, power: 299, velocity: nil, tick: 1)), .explosionMedium)
        XCTAssertEqual(router.soundID(for: .explosion(center: center, power: 300, velocity: nil, tick: 1)), .explosionHigh)
        XCTAssertEqual(router.soundID(for: .explosion(center: center, power: 9999, velocity: nil, tick: 1)), .explosionHigh)
        XCTAssertEqual(router.soundID(for: .spellCast(origin: center, spellId: "fireball", velocity: nil, tick: 1)), .spellCast)
        XCTAssertEqual(router.soundID(for: .creatureHurt(creatureId: 7, position: center, damage: 3, velocity: nil, kind: .crawler, tick: 1)), .creatureHurt)
        XCTAssertEqual(router.soundID(for: .creatureDeath(creatureId: 7, position: center, velocity: nil, kind: .crawler, tick: 1)), .creatureDeath)
        XCTAssertEqual(router.soundID(for: .materialContact(material: .sand, secondaryMaterial: nil, position: center, intensity: 4, tick: 1)), .materialContact)
        XCTAssertEqual(router.soundID(for: .ambientBed(biome: "cave", tick: 1)), .ambientBed)
        XCTAssertEqual(router.soundID(for: .ambientStop(tick: 1)), .ambientStop)
    }

    func testSoundIDMappingIncludesAmbientStop() {
        let router = AudioRouter(storage: InMemoryAudioSettingsStorage())
        XCTAssertEqual(router.soundID(for: .ambientStop(tick: 0)), .ambientStop)
        XCTAssertEqual(router.soundID(for: .ambientStop(tick: 1234)), .ambientStop)
    }

    func testEffectiveVolumeAmbientStopUsesMusicChannel() {
        let router = AudioRouter(storage: InMemoryAudioSettingsStorage())
        router.setMasterVolume(0.5)
        router.setSfxVolume(0.2) // must NOT affect ambientStop
        router.setMusicVolume(0.6)
        // ambientStop is a music-channel control event: master * music.
        XCTAssertEqual(router.effectiveVolume(for: .ambientStop), 0.3, accuracy: 0.001)
        XCTAssertEqual(router.effectiveVolume(for: .ambientBed), 0.3, accuracy: 0.001)
    }

    func testEffectiveVolume() {
        let router = AudioRouter(storage: InMemoryAudioSettingsStorage())

        // Defaults: fresh storage reads as 1.0 (silent-default fix).
        XCTAssertEqual(router.masterVolume, 1.0, accuracy: 0.001)
        XCTAssertEqual(router.sfxVolume, 1.0, accuracy: 0.001)
        XCTAssertEqual(router.musicVolume, 1.0, accuracy: 0.001)
        XCTAssertEqual(router.isMuted, false)
        XCTAssertEqual(router.effectiveVolume(for: .spellCast), 1.0, accuracy: 0.001)
        XCTAssertEqual(router.effectiveVolume(for: .ambientBed), 1.0, accuracy: 0.001)

        // master × channel (sfx for most, music for ambientBed).
        router.setMasterVolume(0.5)
        XCTAssertEqual(router.effectiveVolume(for: .spellCast), 0.5, accuracy: 0.001)
        XCTAssertEqual(router.effectiveVolume(for: .ambientBed), 0.5, accuracy: 0.001)

        router.setSfxVolume(0.4)
        XCTAssertEqual(router.effectiveVolume(for: .spellCast), 0.2, accuracy: 0.001) // 0.5 * 0.4
        XCTAssertEqual(router.effectiveVolume(for: .ambientBed), 0.5, accuracy: 0.001) // music untouched

        router.setMusicVolume(0.5)
        XCTAssertEqual(router.effectiveVolume(for: .ambientBed), 0.25, accuracy: 0.001) // 0.5 * 0.5
    }

    func testClamping() {
        let router = AudioRouter(storage: InMemoryAudioSettingsStorage())

        router.setMasterVolume(-0.5)
        XCTAssertEqual(router.masterVolume, 0, accuracy: 0.001)
        router.setMasterVolume(2.0)
        XCTAssertEqual(router.masterVolume, 1, accuracy: 0.001)
        router.setSfxVolume(-1)
        XCTAssertEqual(router.sfxVolume, 0, accuracy: 0.001)
        router.setMusicVolume(3)
        XCTAssertEqual(router.musicVolume, 1, accuracy: 0.001)
    }

    func testMuteSilences() {
        let router = AudioRouter(storage: InMemoryAudioSettingsStorage())
        router.setMasterVolume(1)
        router.setSfxVolume(1)
        router.setMusicVolume(1)
        router.setMuted(true)

        XCTAssertEqual(router.isMuted, true)
        XCTAssertEqual(router.effectiveVolume(for: .spellCast), 0, accuracy: 0.001)
        XCTAssertEqual(router.effectiveVolume(for: .ambientBed), 0, accuracy: 0.001)
        XCTAssertEqual(router.effectiveVolume(for: .explosionHigh), 0, accuracy: 0.001)
    }

    func testPersistenceRoundTrip() {
        let storage = InMemoryAudioSettingsStorage()
        let router1 = AudioRouter(storage: storage)
        router1.setMasterVolume(0.3)
        router1.setSfxVolume(0.7)
        router1.setMuted(true)

        // New router over the same storage reads persisted state back.
        let router2 = AudioRouter(storage: storage)
        XCTAssertEqual(router2.masterVolume, 0.3, accuracy: 0.001)
        XCTAssertEqual(router2.sfxVolume, 0.7, accuracy: 0.001)
        XCTAssertEqual(router2.isMuted, true)
        XCTAssertEqual(router2.effectiveVolume(for: .spellCast), 0, accuracy: 0.001)
    }

    func testEffectiveVolumeComputedAtPlayTime() {
        // effectiveVolume reflects the state at call time, so two calls
        // around a volume change return different values.
        let router = AudioRouter(storage: InMemoryAudioSettingsStorage())
        router.setMasterVolume(1.0)
        router.setSfxVolume(1.0)

        let first = router.effectiveVolume(for: .spellCast) // 1.0
        router.setMasterVolume(0.25)
        let second = router.effectiveVolume(for: .spellCast) // 0.25

        XCTAssertEqual(first, 1.0, accuracy: 0.001)
        XCTAssertEqual(second, 0.25, accuracy: 0.001)
    }
}
