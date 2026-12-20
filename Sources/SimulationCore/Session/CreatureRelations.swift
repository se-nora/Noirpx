/// Who fights whom among creatures, and which species leave the player alone
/// until provoked. A pure function of the species data: it holds no state and
/// uses no RNG, so every run resolves the same pair the same way.
///
/// Two kinds that both have a faction are allied when the factions are equal,
/// hostile when the pair is listed as hostile (in either order) and neutral
/// otherwise. When either kind has no faction, equal kinds are allied and
/// different kinds are hostile.
public struct CreatureRelations: Equatable, Sendable {
    /// Faction pairs the shipped species data keeps at war.
    public static let hostileFactionPairs: [(CreatureFaction, CreatureFaction)] = [(.cavern, .brood)]

    /// The relations the shipped species catalog declares.
    public static let shipped: CreatureRelations = {
        var factions: [Creature.Kind: CreatureFaction] = [:]
        var neutralToPlayer: Set<Creature.Kind> = []
        for kind in Creature.Kind.allCases {
            let kindSpecies = species(for: kind)
            factions[kind] = kindSpecies.faction
            if kindSpecies.neutralToPlayer { neutralToPlayer.insert(kind) }
        }
        return CreatureRelations(factions: factions, neutralToPlayer: neutralToPlayer,
                                 hostilePairs: hostileFactionPairs)
    }()

    /// Relations with no faction on any kind and nobody neutral to the player:
    /// creatures of one kind keep the peace and every other pair fights.
    public static let unaligned = CreatureRelations(factions: [:], neutralToPlayer: [], hostilePairs: [])

    /// Faction index of each kind, by index in `Creature.Kind.allCases`.
    private let factionIndices: [Int?]
    /// Whether each kind is neutral to the player, by kind index.
    private let neutralToPlayer: [Bool]
    /// Whether two factions are hostile; row-major `factionCount * factionCount`,
    /// symmetric.
    private let factionHostility: [Bool]

    private static let factionCount = CreatureFaction.allCases.count

    /// - Parameters:
    ///   - factions: The faction of each kind; a kind without an entry has none.
    ///   - neutralToPlayer: Kinds that leave the player alone until provoked.
    ///   - hostilePairs: Faction pairs at war; the order within a pair does not matter.
    public init(factions: [Creature.Kind: CreatureFaction], neutralToPlayer: Set<Creature.Kind>,
                hostilePairs: [(CreatureFaction, CreatureFaction)]) {
        factionIndices = Creature.Kind.allCases.map { kind in
            factions[kind].map(Self.factionIndex)
        }
        self.neutralToPlayer = Creature.Kind.allCases.map { neutralToPlayer.contains($0) }
        var hostility = [Bool](repeating: false, count: Self.factionCount * Self.factionCount)
        for (first, second) in hostilePairs {
            let firstIndex = Self.factionIndex(first)
            let secondIndex = Self.factionIndex(second)
            hostility[firstIndex * Self.factionCount + secondIndex] = true
            hostility[secondIndex * Self.factionCount + firstIndex] = true
        }
        factionHostility = hostility
    }

    /// How `first` regards `second`; the answer is the same in both directions.
    public func relation(_ first: Creature.Kind, _ second: Creature.Kind) -> CreatureRelation {
        if let firstFaction = factionIndices[Self.kindIndex(first)],
           let secondFaction = factionIndices[Self.kindIndex(second)] {
            if firstFaction == secondFaction { return .allied }
            return factionHostility[firstFaction * Self.factionCount + secondFaction] ? .hostile : .neutral
        }
        return first == second ? .allied : .hostile
    }

    /// How a creature of `kind` regards the player: `.neutral` for a kind that
    /// leaves the player alone until provoked, `.hostile` otherwise.
    public func playerRelation(_ kind: Creature.Kind) -> CreatureRelation {
        neutralToPlayer[Self.kindIndex(kind)] ? .neutral : .hostile
    }

    public static func == (lhs: CreatureRelations, rhs: CreatureRelations) -> Bool {
        lhs.factionIndices == rhs.factionIndices
            && lhs.neutralToPlayer == rhs.neutralToPlayer
            && lhs.factionHostility == rhs.factionHostility
    }

    /// Index of each kind in `Creature.Kind.allCases`, built once.
    private static let kindIndices: [Creature.Kind: Int] = {
        var indices: [Creature.Kind: Int] = [:]
        for (index, kind) in Creature.Kind.allCases.enumerated() {
            indices[kind] = index
        }
        return indices
    }()

    private static func kindIndex(_ kind: Creature.Kind) -> Int {
        guard let index = kindIndices[kind] else {
            preconditionFailure("\(kind) is not in Creature.Kind.allCases")
        }
        return index
    }

    private static func factionIndex(_ faction: CreatureFaction) -> Int {
        guard let index = CreatureFaction.allCases.firstIndex(of: faction) else {
            preconditionFailure("\(faction) is not in CreatureFaction.allCases")
        }
        return index
    }
}
