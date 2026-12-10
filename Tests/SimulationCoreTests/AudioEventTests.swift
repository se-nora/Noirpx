import XCTest
@testable import SimulationCore

final class AudioEventTests: XCTestCase {
    private func p(_ x: Int, _ y: Int) -> CellPosition { .init(x: x, y: y) }
    private func v(_ dx: Int8, _ dy: Int8) -> CellVelocity { .init(dx: dx, dy: dy) }

    func testExplosionEventConstruction() {
        let center = p(10, 20)
        let power = 150
        let tick: UInt64 = 42
        let velocity = v(3, -1)

        let event = AudioEvent.explosion(center: center, power: power, velocity: velocity, tick: tick)

        if case .explosion(let c, let p, let vel, let t) = event {
            XCTAssertEqual(c, center)
            XCTAssertEqual(p, power)
            XCTAssertEqual(vel, velocity)
            XCTAssertEqual(t, tick)
        } else {
            XCTFail("Event should be .explosion case")
        }
    }

    func testExplosionEventZeroVelocity() {
        let event = AudioEvent.explosion(center: p(0, 0), power: 10, velocity: CellVelocity.zero, tick: 1)
        if case .explosion(_, _, let vel, _) = event {
            XCTAssertEqual(vel, CellVelocity.zero)
        } else {
            XCTFail("Event should be .explosion case")
        }
    }

    func testSpellCastEventConstruction() {
        let origin = p(5, 5)
        let spellId = "fireball"
        let tick: UInt64 = 100
        let velocity = v(10, 0)

        let event = AudioEvent.spellCast(origin: origin, spellId: spellId, velocity: velocity, tick: tick)

        if case .spellCast(let o, let s, let vel, let t) = event {
            XCTAssertEqual(o, origin)
            XCTAssertEqual(s, spellId)
            XCTAssertEqual(vel, velocity)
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
        let velocity = v(1, 2)
        let kind = Creature.Kind.crawler

        let event = AudioEvent.creatureHurt(creatureId: creatureId, position: position, damage: damage, velocity: velocity, kind: kind, tick: tick)

        if case .creatureHurt(let id, let pos, let dmg, let vel, let k, let t) = event {
            XCTAssertEqual(id, creatureId)
            XCTAssertEqual(pos, position)
            XCTAssertEqual(dmg, damage)
            XCTAssertEqual(vel, velocity)
            XCTAssertEqual(k, kind)
            XCTAssertEqual(t, tick)
        } else {
            XCTFail("Event should be .creatureHurt case")
        }
    }

    func testCreatureDeathEventConstruction() {
        let creatureId: UInt64 = 99
        let position = p(100, -50)
        let tick: UInt64 = 200
        let velocity = v(-5, 3)
        let kind = Creature.Kind.basher

        let event = AudioEvent.creatureDeath(creatureId: creatureId, position: position, velocity: velocity, kind: kind, tick: tick)

        if case .creatureDeath(let id, let pos, let vel, let k, let t) = event {
            XCTAssertEqual(id, creatureId)
            XCTAssertEqual(pos, position)
            XCTAssertEqual(vel, velocity)
            XCTAssertEqual(k, kind)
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

let event = AudioEvent.materialContact(material: material, secondaryMaterial: nil, position: position, intensity: intensity, tick: tick)

        if case .materialContact(let m, let sec, let pos, let i, let t) = event {
            XCTAssertEqual(m, material)
            XCTAssertNil(sec)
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

    func testAmbientBedHasNoVelocity() {
        let event = AudioEvent.ambientBed(biome: "test", tick: 1)
        if case .ambientBed = event {
            // ambientBed has no velocity field (no velocity associated value)
        } else {
            XCTFail("Event should be .ambientBed case")
        }
    }

    func testEquality() {
        let e1 = AudioEvent.explosion(center: p(1, 2), power: 10, velocity: v(1, 0), tick: 1)
        let e2 = AudioEvent.explosion(center: p(1, 2), power: 10, velocity: v(1, 0), tick: 1)
        let e3 = AudioEvent.explosion(center: p(1, 2), power: 11, velocity: v(1, 0), tick: 1)

        XCTAssertEqual(e1, e2, "Identical events should be equal")
        XCTAssertNotEqual(e1, e3, "Events with different power should not be equal")
    }

    func testEqualityDifferentVelocity() {
        let e1 = AudioEvent.spellCast(origin: p(0, 0), spellId: "test", velocity: v(1, 0), tick: 1)
        let e2 = AudioEvent.spellCast(origin: p(0, 0), spellId: "test", velocity: v(2, 0), tick: 1)

        XCTAssertNotEqual(e1, e2, "Events with different velocity should not be equal")
    }

    func testHashing() {
        let e1 = AudioEvent.spellCast(origin: p(0, 0), spellId: "test", velocity: v(1, 0), tick: 1)
        let e2 = AudioEvent.spellCast(origin: p(0, 0), spellId: "test", velocity: v(1, 0), tick: 1)
        let e3 = AudioEvent.spellCast(origin: p(0, 0), spellId: "other", velocity: v(1, 0), tick: 1)

        var set = Set<AudioEvent>()
        set.insert(e1)
        set.insert(e2)
        set.insert(e3)

        XCTAssertEqual(set.count, 2, "Equal events should hash to same bucket")
    }

    func testPlayerFlaskAndSpellHitEventConstructionAndEquality() {
        func events(tick: UInt64) -> [AudioEvent] {
            [.playerHurt(position: p(1, 2), damage: 30, tick: tick),
             .playerDeath(position: p(1, 2), tick: tick),
             .goldPickup(position: p(1, 2), cells: 3, tick: tick),
             .flaskCollect(position: p(1, 2), material: .water, tick: tick),
             .flaskPour(position: p(1, 2), material: .water, tick: tick),
             .flaskThrow(impact: p(1, 2), tick: tick),
             .spellHit(position: p(1, 2), tick: tick)]
        }
        XCTAssertEqual(events(tick: 1), events(tick: 1))
        XCTAssertEqual(Set(events(tick: 1)).count, 7, "each case is distinct")
        for (first, second) in zip(events(tick: 1), events(tick: 2)) {
            XCTAssertNotEqual(first, second)
        }
    }

    func testSendableConformance() {
        // If this compiles, AudioEvent is Sendable.
        let event: any Sendable = AudioEvent.explosion(center: p(0, 0), power: 1, velocity: CellVelocity.zero, tick: 1)
        XCTAssertNotNil(event)
    }
}
