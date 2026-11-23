import XCTest
@testable import SimulationCore

final class AudioEventTests: XCTestCase {
    private func p(_ x: Int, _ y: Int) -> CellPosition { .init(x: x, y: y) }

    func testExplosionEventConstruction() {
        let center = p(10, 20)
        let power = 150
        let tick: UInt64 = 42

        let event = AudioEvent.explosion(center: center, power: power, tick: tick)

        if case .explosion(let c, let p, let t) = event {
            XCTAssertEqual(c, center)
            XCTAssertEqual(p, power)
            XCTAssertEqual(t, tick)
        } else {
            XCTFail("Event should be .explosion case")
        }
    }

    func testSpellCastEventConstruction() {
        let origin = p(5, 5)
        let spellId = "fireball"
        let tick: UInt64 = 100

        let event = AudioEvent.spellCast(origin: origin, spellId: spellId, tick: tick)

        if case .spellCast(let o, let s, let t) = event {
            XCTAssertEqual(o, origin)
            XCTAssertEqual(s, spellId)
            XCTAssertEqual(t, tick)
        } else {
            XCTFail("Event should be .spellCast case")
        }
    }

    func testCreatureHurtEventConstruction() {
        let creatureId: UInt64 = 42
        let position = p(-3, 7)
        let damage = 2
        let tick: UInt64 = 7

        let event = AudioEvent.creatureHurt(creatureId: creatureId, position: position, damage: damage, tick: tick)

        if case .creatureHurt(let id, let pos, let dmg, let t) = event {
            XCTAssertEqual(id, creatureId)
            XCTAssertEqual(pos, position)
            XCTAssertEqual(dmg, damage)
            XCTAssertEqual(t, tick)
        } else {
            XCTFail("Event should be .creatureHurt case")
        }
    }

    func testCreatureDeathEventConstruction() {
        let creatureId: UInt64 = 99
        let position = p(100, -50)
        let tick: UInt64 = 200

        let event = AudioEvent.creatureDeath(creatureId: creatureId, position: position, tick: tick)

        if case .creatureDeath(let id, let pos, let t) = event {
            XCTAssertEqual(id, creatureId)
            XCTAssertEqual(pos, position)
            XCTAssertEqual(t, tick)
        } else {
            XCTFail("Event should be .creatureDeath case")
        }
    }

    func testMaterialContactEventConstruction() {
        let material = Material.water
        let position = p(0, 0)
        let intensity: UInt8 = 127
        let tick: UInt64 = 55

        let event = AudioEvent.materialContact(material: material, position: position, intensity: intensity, tick: tick)

        if case .materialContact(let m, let pos, let i, let t) = event {
            XCTAssertEqual(m, material)
            XCTAssertEqual(pos, position)
            XCTAssertEqual(i, intensity)
            XCTAssertEqual(t, tick)
        } else {
            XCTFail("Event should be .materialContact case")
        }
    }

    func testAmbientBedEventConstruction() {
        let biome = "collapsed mine"
        let tick: UInt64 = 300

        let event = AudioEvent.ambientBed(biome: biome, tick: tick)

        if case .ambientBed(let b, let t) = event {
            XCTAssertEqual(b, biome)
            XCTAssertEqual(t, tick)
        } else {
            XCTFail("Event should be .ambientBed case")
        }
    }

    func testEquality() {
        let e1 = AudioEvent.explosion(center: p(1, 2), power: 10, tick: 1)
        let e2 = AudioEvent.explosion(center: p(1, 2), power: 10, tick: 1)
        let e3 = AudioEvent.explosion(center: p(1, 2), power: 11, tick: 1)

        XCTAssertEqual(e1, e2, "Identical events should be equal")
        XCTAssertNotEqual(e1, e3, "Events with different power should not be equal")
    }

    func testHashing() {
        let e1 = AudioEvent.spellCast(origin: p(0, 0), spellId: "test", tick: 1)
        let e2 = AudioEvent.spellCast(origin: p(0, 0), spellId: "test", tick: 1)
        let e3 = AudioEvent.spellCast(origin: p(0, 0), spellId: "other", tick: 1)

        var set = Set<AudioEvent>()
        set.insert(e1)
        set.insert(e2)
        set.insert(e3)

        XCTAssertEqual(set.count, 2, "Equal events should hash to same bucket")
    }

    func testSendableConformance() {
        // If this compiles, AudioEvent is Sendable.
        let event: any Sendable = AudioEvent.explosion(center: p(0, 0), power: 1, tick: 1)
        XCTAssertNotNil(event)
    }
}