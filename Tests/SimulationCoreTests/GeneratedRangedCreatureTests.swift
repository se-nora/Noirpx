/// Ranged creatures (spitling, burstback, turretmoth) in generated Cave Runs:
/// they are placed by the real spawn path from level 3, and one of them shoots
/// a player who stands in its sight.
@testable import SimulationCore
import WorldTestSupport
import XCTest

final class GeneratedRangedCreatureTests: XCTestCase {
    private static let rangedKinds: [Creature.Kind] = [.spitling, .burstback, .turretmoth]

    /// Levels 1-2 spawn no ranged creature; every level 3-8 spawns at least one
    /// per seed; every ranged kind rostered at a level spawns for at least one
    /// seed at that level, and no kind spawns at a level that does not roster it.
    func testGeneratedCaveRunsPlaceRangedKindsFromLevelThree() throws {
        try skipUnlessSlowTier()
        var seedsByLevelAndKind: [Int: [Creature.Kind: [UInt64]]] = [:]
        var report: [String] = []
        for seed in DailyWorld.seeds {
            for level in 1...8 {
                let run = try CaveRun(seed: seed, level: level)
                let rostered = Set(CaveBiomeRoster.config(forLevel: level, height: 512).creatureRoster.map(\.kind))
                var counts: [Creature.Kind: Int] = [:]
                for creature in run.creatures where Self.rangedKinds.contains(creature.kind) {
                    counts[creature.kind, default: 0] += 1
                }
                report.append("seed \(seed) level \(level): " + Self.rangedKinds.map { "\($0) \(counts[$0] ?? 0)" }
                    .joined(separator: ", "))
                if level < 3 {
                    XCTAssertTrue(counts.isEmpty, "seed \(seed) level \(level) holds ranged creatures: \(counts)")
                } else {
                    XCTAssertFalse(counts.isEmpty, "seed \(seed) level \(level) holds no ranged creature")
                }
                for kind in counts.keys {
                    XCTAssertTrue(rostered.contains(kind), "seed \(seed) level \(level): \(kind) is not rostered")
                    seedsByLevelAndKind[level, default: [:]][kind, default: []].append(seed)
                }
            }
        }
        for level in 3...8 {
            let rostered = Set(CaveBiomeRoster.config(forLevel: level, height: 512).creatureRoster.map(\.kind))
            for kind in Self.rangedKinds where rostered.contains(kind) {
                XCTAssertFalse((seedsByLevelAndKind[level]?[kind] ?? []).isEmpty,
                               "level \(level): \(kind) spawns for no seed:\n" + report.joined(separator: "\n"))
            }
        }
    }

    // MARK: - A generated creature shoots the player

    /// A ranged creature placed by the real spawn path in a generated Cave Run
    /// hits an idle player who stands in its sight. The first damage is its own
    /// shots, cause `.creatureProjectile`: as much as its projectiles that cross
    /// the body on that tick deal, one or a few of a burst.
    /// About half of the worlds hold a creature in such a place, so the test goes
    /// through levels 4 to 7 of today's seeds and stops at the first hit.
    func testAGeneratedRangedCreatureShootsThePlayerInItsSight() throws {
        for level in 4...7 {
            for seed in DailyWorld.seeds {
                let base = try CaveRun(seed: seed, level: level)
                for creature in base.creatures where Self.rangedKinds.contains(creature.kind) {
                    if try shotHitsPlayer(in: base, creature: creature) { return }
                }
            }
        }
        XCTFail("no generated ranged creature of today's worlds shot a player in its sight")
    }

    /// Runs `base` with `creature` alone and the idle player on a floor in its
    /// sight. False when there is no such floor, or the first damage within two
    /// seconds is not its shot.
    func shotHitsPlayer(in base: CaveRun, creature: Creature) throws -> Bool {
        guard let position = standingPlace(inSightOf: creature, in: base.world) else { return false }
        var run = CaveRun(seed: base.seed, size: base.size, world: base.world,
                          character: FixtureCharacter(position: position), outcome: .playing,
                          simulation: base.simulation, fallLimit: base.fallLimit,
                          creatures: [creature], nextCreatureId: base.nextCreatureId, wands: base.wands,
                          level: base.level, biomeName: base.biomeName)
        let fullHealth = run.healthThousandths
        while run.healthThousandths == fullHealth, run.currentTick < 120 {
            try run.advance(horizontal: 0, jump: false)
        }
        guard run.lastDamageCause == .creatureProjectile else { return false }
        let body = try XCTUnwrap(run.simulation.ownerBody)
        let hitters = run.simulation.projectiles.filter { entity in
            guard case .creature(creature.id, creature.kind) = entity.owner else { return false }
            return entity.lastPath.contains(where: body.contains)
        }
        XCTAssertFalse(hitters.isEmpty, "a shot of \(creature.kind) crossed the body at tick \(run.currentTick)")
        XCTAssertEqual(fullHealth - run.healthThousandths, hitters.count * species(for: creature.kind).shotHitPoints * 1000,
                       "\(hitters.count) shots of \(creature.kind) at tick \(run.currentTick)")
        return true
    }

    /// The nearest place, 12 to 24 columns from `creature`, where the body stands
    /// on a whole floor in open air and a straight line to its middle is open.
    private func standingPlace(inSightOf creature: Creature, in world: CaveWorld) -> CellPosition? {
        func isOpen(_ x: Int, _ y: Int) -> Bool { world.material(at: CellPosition(x: x, y: y)) == .empty }
        let eye = creature.center
        for distance in 12...24 {
            for x in [eye.x - distance, eye.x + distance] {
                for y in (eye.y - 24)...(eye.y + 8) {
                    let columns = x..<(x + FixtureCharacter.width)
                    guard columns.allSatisfy({ world.material(at: CellPosition(x: $0, y: y - 1)) == .solid }),
                          (y..<(y + FixtureCharacter.height)).allSatisfy({ row in columns.allSatisfy { isOpen($0, row) } })
                    else { continue }
                    let middle = CellPosition(x: x + FixtureCharacter.width / 2, y: y + FixtureCharacter.height / 2)
                    let steps = max(abs(middle.x - eye.x), abs(middle.y - eye.y))
                    if (1...steps).allSatisfy({ isOpen(eye.x + (middle.x - eye.x) * $0 / steps,
                                                       eye.y + (middle.y - eye.y) * $0 / steps) }) {
                        return CellPosition(x: x, y: y)
                    }
                }
            }
        }
        return nil
    }
}
