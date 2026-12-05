/// Generates deterministic starting wands from a run seed.
/// Pure function of the seed — never touches simulation or world-gen RNG.
public struct WandFactory: Sendable {
    /// Pool of simple projectile spell ids eligible for starting wands.
    /// Excludes explosive, digging, homing, and modifier spells.
    public static let startingSpellPool: [String] = [
        "firebolt",
        "waterjet",
        "ice_shard",
        "steam_cloud",
        "acid_spray",
    ]

    /// Generates the active starting wand (wands[0]) from a run seed.
    ///
    /// Uses its own `SplitMix64` seeded from `seed ^ 0x57414E44` (ASCII "WAND"),
    /// so it never consumes the simulation or world-gen RNG stream.
    ///
    /// - Parameter seed: The run seed.
    /// - Returns: A `Wand` with 1–3 spells from `startingSpellPool` and stats
    ///   in starting ranges. Always castable (manaMax ≥ cheapest spell cost).
    public static func startingWand(seed: UInt64) -> Wand {
        var rng = SplitMix64(seed: seed ^ 0x5741_4E44)

        // 1. Spell count: 1…3
        let spellCount = 1 + Int(rng.next() % 3) // 1…3

        // 2. Shuffle pool and pick spells
        var pool = startingSpellPool
        for i in pool.indices.reversed() where i > 0 {
            let j = Int(rng.next() % UInt64(i + 1))
            pool.swapAt(i, j)
        }
        let selectedIds = Array(pool.prefix(spellCount))

        // 3. Build spells from blueprints
        let spells: [Spell] = selectedIds.compactMap { id in
            guard let bp = RecipeRegistry.blueprintById[id] else { return nil }
            return Spell(blueprint: bp)
        }

        // 4. Stats
        let capacity = max(spellCount, 3 + Int(rng.next() % 4)) // 3…6, at least spellCount
        let castDelay = 2 + Int(rng.next() % 7)                  // 2…8 ticks
        let rechargeTime = 10 + Int(rng.next() % 21)              // 10…30 ticks
        let manaRegen = UInt8(1 + Int(rng.next() % 2))             // 1…2 per tick
        let spread = Int(rng.next() % 3)                           // 0…2 degrees

        // 5. Mana: guarantee castability — at least cheapest spell cost, up to 120
        let cheapestCost = spells.map(\.blueprint.manaCost).min() ?? 10
        let manaFloor = Int(cheapestCost) + 10                      // headroom
        let manaCeiling = 120
        let manaRange = max(1, manaCeiling - manaFloor)
        let manaMax = UInt8(min(manaCeiling, manaFloor + Int(rng.next() % UInt64(manaRange + 1))))

        // 6. Assemble slots: spells first, nil-filled to capacity
        var slots: [Spell?] = spells.map { Optional($0) }
        while slots.count < capacity { slots.append(nil) }

        return Wand(
            slots: slots,
            activeSlotIndex: 0,
            capacity: capacity,
            castDelayTicks: castDelay,
            rechargeTimeTicks: rechargeTime,
            manaMax: manaMax,
            manaRegenPerTick: manaRegen,
            spreadDegrees: spread
        )
    }
}
