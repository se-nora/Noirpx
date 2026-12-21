/// Generates the sanctuary shop inventory deterministically from the run seed,
/// the level index, the unlocked spell pool and the perks already claimed.
///
/// Each offer kind draws from its own SplitMix64 stream derived from the
/// per-level base seed, so a change to one kind never moves another's draws:
/// - spells: shuffle the unlocked pool, pick 3-5, then one price per pick;
/// - wands: 3 wands, each drawing its stats and then its price;
/// - flask fills: shuffle the collectible liquids, take 2, each drawing its
///   cell count and then its price;
/// - perks: shuffle the perks that are neither active, nor in this visit's
///   free choice, nor `craftAnywhere`, take up to 3, then one price each.
/// The offers come out grouped in `SanctuaryShopItem.Kind` order.
///
/// A reroll index of 1 or more draws the candidates of a rerolled shop: the
/// same streams moved by the reroll salt, each kind's list at its maximum
/// length (no count draw), so `rerolled(_:...)` takes a prefix per kind.
public struct SanctuaryShopGenerator: Sendable {
    /// Number of spell offers in the shop.
    public static let spellCountRange: ClosedRange<Int> = 3 ... 5
    /// Number of wand offers in the shop.
    public static let wandCount = 3
    /// Number of flask-fill offers in the shop.
    public static let flaskFillCount = 2
    /// Most perk offers in the shop; fewer only when the perk pool is smaller.
    public static let perkCount = 3
    /// Cells in one flask-fill offer, before the flask's capacity caps it.
    public static let flaskFillCellRange: ClosedRange<Int> = 1 ... 16

    /// Gold price ranges per kind.
    public static let spellPriceRange: ClosedRange<Int> = 10 ... 100
    public static let wandPriceRange: ClosedRange<Int> = 50 ... 200
    public static let flaskFillPriceRange: ClosedRange<Int> = 30 ... 100
    public static let perkPriceRange: ClosedRange<Int> = 100 ... 300

    /// Stream salts added to the per-level base seed. The spell stream uses
    /// the base seed itself. The perk salt differs from `PerkGenerator`'s so the
    /// shop's perk draw never mirrors the free choice's.
    private static let wandSalt: UInt64 = 0x57414E44 // "WAND"
    private static let flaskFillSalt: UInt64 = 0x464C534B // "FLSK"
    private static let perkSalt: UInt64 = 0x5350524B // "SPRK"
    /// Moves every stream of a rerolled shop, once per reroll index.
    private static let rerollSalt: UInt64 = 0x52524F4C // "RROL"

    /// The most offers of `kind` one visit can hold.
    public static func maximumCount(of kind: SanctuaryShopItem.Kind) -> Int {
        switch kind {
        case .spell: return spellCountRange.upperBound
        case .wand: return wandCount
        case .flaskFill: return flaskFillCount
        case .perk: return perkCount
        }
    }

    /// Generates a deterministic shop inventory.
    /// - Parameters:
    ///   - seed: The run seed (mixed with level index internally).
    ///   - level: The level index the sanctuary sits between.
    ///   - rerollIndex: 0 for the shop a visit opens with; 1 or more for the
    ///     candidates of a rerolled shop, each kind at its maximum length.
    ///   - unlockedSpellIds: Ordered list of unlocked spell blueprint ids.
    ///   - activePerks: Perks the run already has; never offered.
    ///   - freeChoicePerks: This visit's free perk choice; never offered.
    /// - Returns: A `SanctuaryShopInventory` identical for the same inputs.
    public static func generate(
        seed: UInt64,
        level: Int,
        rerollIndex: Int = 0,
        unlockedSpellIds: [String],
        activePerks: Set<PerkType>,
        freeChoicePerks: [PerkType]
    ) -> SanctuaryShopInventory {
        let base = seed &+ 0x9e3779b97f4a7c15 &* UInt64(level)
        if rerollIndex > 0 {
            let rerollBase = base &+ rerollSalt &* UInt64(rerollIndex)
            let candidates = drawSpellCandidates(base: rerollBase, unlockedSpellIds: unlockedSpellIds)
                + drawWands(base: rerollBase)
                + drawFlaskFills(base: rerollBase)
                + drawPerks(base: rerollBase, activePerks: activePerks, freeChoicePerks: freeChoicePerks)
            return SanctuaryShopInventory(offers: candidates, generationSeed: seed)
        }
        let offers = drawSpells(base: base, unlockedSpellIds: unlockedSpellIds)
            + drawWands(base: base)
            + drawFlaskFills(base: base)
            + drawPerks(base: base, activePerks: activePerks, freeChoicePerks: freeChoicePerks)
        return SanctuaryShopInventory(offers: offers, generationSeed: seed)
    }

    /// The shop after one reroll: per kind, the first n candidates of the
    /// reroll's list, n being the offers of that kind still in `current`. Counts
    /// never change and a sold slot is never restocked. Wand and flask-fill ids
    /// are numbered from 0 again, so an id of a bought offer can return as a new
    /// offer.
    /// - Parameters:
    ///   - current: The shop being replaced.
    ///   - rerollIndex: The index the shop moves to; 1 or more.
    /// - Returns: A pure function of its inputs; the other parameters are
    ///   those of `generate`.
    public static func rerolled(
        _ current: SanctuaryShopInventory,
        seed: UInt64,
        level: Int,
        rerollIndex: Int,
        unlockedSpellIds: [String],
        activePerks: Set<PerkType>,
        freeChoicePerks: [PerkType]
    ) -> SanctuaryShopInventory {
        let candidates = generate(
            seed: seed, level: level, rerollIndex: rerollIndex, unlockedSpellIds: unlockedSpellIds,
            activePerks: activePerks, freeChoicePerks: freeChoicePerks).offers
        let offers = SanctuaryShopItem.Kind.allCases.flatMap { kind in
            candidates.filter { $0.kind == kind }
                .prefix(current.offers.filter { $0.kind == kind }.count)
        }
        return SanctuaryShopInventory(offers: offers, generationSeed: seed)
    }

    // MARK: - Private

    /// Spell candidates of a rerolled shop: every unlocked id with a blueprint,
    /// shuffled, the first `spellCountRange.upperBound` priced. No count draw.
    private static func drawSpellCandidates(base: UInt64, unlockedSpellIds: [String]) -> [SanctuaryShopOffer] {
        var rng = SplitMix64(seed: base)
        var pool = unlockedSpellIds.compactMap { RecipeRegistry.blueprintById[$0] }
        shuffle(&pool, rng: &rng)
        return pool.prefix(spellCountRange.upperBound).map { blueprint in
            SanctuaryShopOffer(
                id: SanctuaryShopOffer.spellId(blueprintId: blueprint.id),
                item: .spell(Spell(blueprint: blueprint)),
                price: drawPrice(in: spellPriceRange, rng: &rng)
            )
        }
    }

    /// Spell offers. Every selected id draws its price, even one without a
    /// blueprint, which is then dropped, so later prices never shift.
    private static func drawSpells(base: UInt64, unlockedSpellIds: [String]) -> [SanctuaryShopOffer] {
        var rng = SplitMix64(seed: base)
        var pool = unlockedSpellIds
        shuffle(&pool, rng: &rng)
        let spellCount = Int(rng.next() % UInt64(spellCountRange.count)) + spellCountRange.lowerBound
        let selectedSpells = Array(pool.prefix(min(spellCount, pool.count)))
        let pricedSpells = selectedSpells.map { spellId in
            (spellId: spellId, price: drawPrice(in: spellPriceRange, rng: &rng))
        }
        return pricedSpells.compactMap { spellId, price in
            RecipeRegistry.blueprintById[spellId].map { blueprint in
                SanctuaryShopOffer(
                    id: SanctuaryShopOffer.spellId(blueprintId: spellId),
                    item: .spell(Spell(blueprint: blueprint)),
                    price: price
                )
            }
        }
    }

    private static func drawWands(base: UInt64) -> [SanctuaryShopOffer] {
        var rng = SplitMix64(seed: base &+ wandSalt)
        return (0 ..< wandCount).map { makeWand(rng: &rng, ordinal: $0) }
    }

    /// Builds one wand offer: capacity, cast delay and mana, then the price.
    /// Firebolt sits in slot 0.
    private static func makeWand(rng: inout SplitMix64, ordinal: Int) -> SanctuaryShopOffer {
        let capacity = 3 + Int(rng.next() % 3) // 3...5
        let castDelay = 2 + Int(rng.next() % 6) // 2...7 ticks
        let manaMax = UInt8(80 + Int(rng.next() % 100)) // 80...179
        let price = drawPrice(in: wandPriceRange, rng: &rng)

        var slots: [Spell?] = Array(repeating: nil, count: capacity)
        slots[0] = RecipeRegistry.blueprintById["firebolt"].map { Spell(blueprint: $0) }

        let wand = Wand(
            slots: slots,
            activeSlotIndex: 0,
            capacity: capacity,
            castDelayTicks: castDelay,
            rechargeTimeTicks: 20,
            manaMax: manaMax,
            manaRegenPerTick: 1,
            spreadDegrees: 0
        )
        return SanctuaryShopOffer(id: SanctuaryShopOffer.wandId(ordinal: ordinal), item: .wand(wand), price: price)
    }

    private static func drawFlaskFills(base: UInt64) -> [SanctuaryShopOffer] {
        var rng = SplitMix64(seed: base &+ flaskFillSalt)
        var liquids = Flask.collectibleLiquids.sorted { $0.rawValue < $1.rawValue }
        shuffle(&liquids, rng: &rng)
        return liquids.prefix(flaskFillCount).enumerated().map { ordinal, material in
            let cells = min(
                flaskFillCellRange.lowerBound + Int(rng.next() % UInt64(flaskFillCellRange.count)),
                Flask.defaultCapacity
            )
            let price = drawPrice(in: flaskFillPriceRange, rng: &rng)
            return SanctuaryShopOffer(
                id: SanctuaryShopOffer.flaskFillId(ordinal: ordinal),
                item: .flaskFill(FlaskFill(material: material, cells: cells)),
                price: price
            )
        }
    }

    private static func drawPerks(
        base: UInt64,
        activePerks: Set<PerkType>,
        freeChoicePerks: [PerkType]
    ) -> [SanctuaryShopOffer] {
        var rng = SplitMix64(seed: base &+ perkSalt)
        var pool = PerkType.allCases.filter { perk in
            perk != .craftAnywhere && !activePerks.contains(perk) && !freeChoicePerks.contains(perk)
        }
        shuffle(&pool, rng: &rng)
        return pool.prefix(perkCount).map { perk in
            SanctuaryShopOffer(
                id: SanctuaryShopOffer.perkId(perk),
                item: .perk(perk),
                price: drawPrice(in: perkPriceRange, rng: &rng)
            )
        }
    }

    /// Deterministic Fisher-Yates shuffle.
    private static func shuffle<Element>(_ elements: inout [Element], rng: inout SplitMix64) {
        for i in elements.indices.reversed() where i > 0 {
            let j = Int(rng.next() % UInt64(i + 1))
            elements.swapAt(i, j)
        }
    }

    /// One price drawn uniformly from `range`.
    private static func drawPrice(in range: ClosedRange<Int>, rng: inout SplitMix64) -> Int {
        range.lowerBound + Int(rng.next() % UInt64(range.count))
    }
}
