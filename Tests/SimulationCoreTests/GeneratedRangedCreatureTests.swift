/// Ranged creatures (spitling, burstback, turretmoth) in generated Cave Runs:
/// they are placed by the real spawn path from level 3, and one of them shoots
/// the player in a seeded run.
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

    /// Seed 253 on level 6, a generated Cave Run with no perk and an idle player
    /// (`advance(horizontal: 0, jump: false)` every tick): a generated
    /// burstback hits the player with its shot at tick 29.
    /// Health is full through tick 28. At tick 29 the drop is one burstback
    /// shot (`shotHitPoints * 1000` thousandths, cause `.creatureProjectile`), and
    /// the only projectile whose path crosses the body this tick is a
    /// burstback's. The hit is the first damage of any kind.
    func testSeed253Level6BurstbackShootsPlayerByTick29() throws {
        let hitTick: UInt64 = 29
        var run = try CaveRun(seed: 253, level: 6)
        XCTAssertTrue(run.activePerks.isEmpty)
        let fullHealth = run.healthThousandths
        XCTAssertTrue(CaveBiomeRoster.config(forLevel: 6, height: 512).creatureRoster.map(\.kind).contains(.burstback))

        var healthBefore = fullHealth
        while run.currentTick < hitTick {
            healthBefore = run.healthThousandths
            try run.advance(horizontal: 0, jump: false)
            if run.currentTick < hitTick {
                XCTAssertEqual(run.healthThousandths, fullHealth, "damage before tick \(hitTick), at tick \(run.currentTick)")
            }
        }

        XCTAssertEqual(run.currentTick, hitTick)
        XCTAssertEqual(healthBefore, fullHealth, "health is full through tick \(hitTick - 1)")
        XCTAssertLessThan(run.healthThousandths, healthBefore)
        XCTAssertEqual(run.lastDamageCause, .creatureProjectile)
        XCTAssertTrue(run.activePerks.isEmpty)

        let body = try XCTUnwrap(run.simulation.ownerBody)
        let hitters = run.simulation.projectiles.filter { entity in
            guard case .creature(_, let kind) = entity.owner, kind == .burstback else { return false }
            return entity.lastPath.contains(where: body.contains)
        }
        XCTAssertEqual(hitters.count, 1, "exactly one burstback projectile crossed the body at tick \(hitTick)")
        XCTAssertEqual(healthBefore - run.healthThousandths, species(for: .burstback).shotHitPoints * 1000)
    }
}
