/// The creatures of a streamed run: the generator's spawn plan, populated
/// into the simulated chunks and stepped with `CreatureTick`.
///
/// Each step evicts the creatures whose anchor (the chunk of the body's
/// lower-left cell) is no longer simulated and the dead past their death
/// pose, populates every simulated resident chunk that is not yet populated
/// from its plan (`StreamedWorld.creatureSpawns(in:)`, the generator's plan
/// kept while the chunk is resident), steps the creatures,
/// records the deaths and evicts the creatures the step carried out of the
/// simulated chunks. A planned creature is identified by its chunk and plan
/// index: eviction forgets it, so it returns when its chunk is populated
/// again, while a killed one stays away until the killed record forgets it.
/// Split children and called minions have no identity and never return. Uses
/// no RNG and no dictionary order.
public struct StreamedCreatures {
    /// A planned creature: its chunk and its index in the chunk's plan.
    /// Ordered by chunk row, chunk column, then index.
    public struct SpawnIdentity: Hashable, Comparable, Sendable {
        public let chunk: ChunkPosition
        public let index: Int

        public init(chunk: ChunkPosition, index: Int) {
            self.chunk = chunk
            self.index = index
        }

        public static func < (lhs: SpawnIdentity, rhs: SpawnIdentity) -> Bool {
            (lhs.chunk.y, lhs.chunk.x, lhs.index) < (rhs.chunk.y, rhs.chunk.x, rhs.index)
        }
    }

    /// The player damage of one step, in thousandths of a hit point.
    public struct Damage: Equatable, Sendable {
        public var bite = 0
        public var blast = 0
        public var shot = 0
    }

    /// Most living creatures: 9 × 9 simulated chunks ×
    /// `StreamedWorldGenerator.maxCreatureSpawnsPerChunk`.
    public static let maxLiveCreatures = 162
    /// Most killed spawns remembered; more than three full simulated regions
    /// of spawns.
    public static let maxKilledSpawns = 512
    /// Most creatures one territory lists as members.
    public static let maxTerritoryMembers = 4
    /// Ticks a dead creature stays listed: the renderer's death animation.
    static let deathRetentionTicks: UInt64 = 6

    let maxLive: Int
    let maxKilled: Int

    /// Listed creatures, in ascending id order.
    public private(set) var creatures: [Creature] = []
    /// The creatures that died in the last step, in ascending id order.
    private(set) var stepDeaths: [Creature] = []
    /// The planned identity of each listed planned creature, by id.
    private var identities: [UInt64: SpawnIdentity] = [:]
    /// The territory of each listed creature that joined one, by id. Joined
    /// only at spawn, in `populate`.
    private var territoryMemberships: [UInt64: TerritoryComponent] = [:]
    /// Killed spawns, oldest first.
    private(set) var killed: [SpawnIdentity] = []
    private var killedSet: Set<SpawnIdentity> = []
    /// Chunks populated since they last became simulated.
    private(set) var populatedChunks: Set<ChunkPosition> = []
    /// The tick each recorded dead creature died, by id.
    private var deathTicks: [UInt64: UInt64] = [:]
    private var tickState = CreatureTick.State(nextCreatureId: 1, playerHitProjectileIds: [],
                                               wormExcavationTotals: [:], globalExcavatedCells: 0)
    /// Creature blasts the previous step queued on the simulation.
    private var pendingBlasts: [ExplosionInput] = []
    /// Creature shots and blasts also hurt creatures that are not hostile to
    /// their shooter. Off in every shipped run; tests turn it on. Not saved.
    internal var creatureFriendlyFire = false
    /// Whether `populate` skips the spawns near the player: true only between
    /// a load and the run's first population pass. Not digested, because a
    /// word would move every pinned digest. Not saved, because a save made
    /// before that pass sets it again when it loads.
    private var skipsSpawnsNearPlayer = false

    public init() {
        self.init(maxLive: Self.maxLiveCreatures, maxKilled: Self.maxKilledSpawns)
    }

    /// The population of a run restored from a save: no creature, and
    /// `killed`, the saved killed record, oldest kill first. Its first
    /// population pass skips every planned spawn whose body has
    /// `StreamedWorldGenerator.creatureSafeDistance` or fewer empty cells to
    /// the player's, so that a load never puts a creature beside her. A
    /// skipped spawn is not killed and returns when its chunk is populated
    /// again.
    static func restored(killed: [SpawnIdentity]) -> StreamedCreatures {
        var population = StreamedCreatures()
        population.killed = killed
        population.killedSet = Set(killed)
        population.skipsSpawnsNearPlayer = true
        return population
    }

    init(maxLive: Int, maxKilled: Int) {
        precondition(maxLive >= 0, "maxLive must not be negative")
        precondition(maxKilled >= 1, "maxKilled must be at least 1")
        self.maxLive = maxLive
        self.maxKilled = maxKilled
    }

    /// Id the next spawned creature gets.
    var nextCreatureId: UInt64 { tickState.nextCreatureId }

    /// Creature blasts queued on the simulation for its next tick.
    var queuedBlastCount: Int { pendingBlasts.count }

    func identity(of id: UInt64) -> SpawnIdentity? { identities[id] }

    func isKilled(_ identity: SpawnIdentity) -> Bool { killedSet.contains(identity) }

    func territory(of id: UInt64) -> TerritoryComponent? { territoryMemberships[id] }

    /// Ids of the creatures that belong to a territory, ascending.
    var territoryMemberIds: [UInt64] { territoryMemberships.keys.sorted() }

    func territoryMemberCount(center: ChunkPosition) -> Int {
        territoryMemberships.values.reduce(0) { $0 + ($1.center == center ? 1 : 0) }
    }

    /// The chunks a step populates and keeps creatures in: the world's
    /// simulated region's resident chunks, in ascending (y, x) order.
    static func eligibleChunks(of world: StreamedWorld) -> [ChunkPosition] {
        guard let region = world.simulatedRegion else { return [] }
        return region.positions.filter { world.isResident($0) }
    }

    /// One creature step after the world's tick: evict, populate, step the
    /// creatures (only when `stepCreatures`), record deaths, evict again.
    /// Returns the bites and shots of the step and the blasts of the world's
    /// tick that the previous step queued and that reach `character`.
    public mutating func advance(world: inout StreamedWorld, character: FixtureCharacter,
                                 stepCreatures: Bool) -> Damage {
        stepDeaths = []
        let tick = world.currentTick
        let region = world.simulatedRegion
        /// Whether `chunk` is one of `eligibleChunks(of: world)`.
        func isEligible(_ chunk: ChunkPosition) -> Bool {
            guard let region else { return false }
            return region.contains(chunk) && world.isResident(chunk)
        }

        // Evict creatures outside the simulated chunks and the dead past
        // their death pose. Eviction is not a kill.
        let recordedDeathTicks = deathTicks
        removeCreatures { creature in
            if !isEligible(ChunkPosition(cell: creature.position)) { return true }
            guard let deathTick = recordedDeathTicks[creature.id] else { return false }
            return tick &- deathTick >= Self.deathRetentionTicks
        }

        // As many populated chunks as the region holds, all of them eligible,
        // are the whole region: none to forget and none to populate.
        if populatedChunks.count != region?.chunkCount || !populatedChunks.allSatisfy(isEligible) {
            let eligibleList = Self.eligibleChunks(of: world)
            populatedChunks.formIntersection(eligibleList)

            // Populate every newly simulated chunk from the plan.
            let heldIdentities = Set(identities.values)
            var territories: TerritoryGenerator?
            for chunk in eligibleList where !populatedChunks.contains(chunk) {
                let plan = world.creatureSpawns(in: chunk)
                var territory: TerritoryComponent?
                if !plan.isEmpty {
                    let generator = territories ?? TerritoryGenerator(generator: world.generator)
                    territories = generator
                    territory = generator.territory(containing: chunk)
                }
                populate(chunk, plan: plan, territory: territory, held: heldIdentities, character: character)
            }
        }
        if region != nil { skipsSpawnsNearPlayer = false }

        guard stepCreatures else { return Damage() }

        let cells = StreamedWorld.worldCells
        let rules = CreatureTick.Rules(glassCannon: false, maxAlive: maxLive, maxGlobalExcavations: .max,
                                       creatureFriendlyFire: creatureFriendlyFire)
        let memberships = territoryMemberships
        let outcome = world.withSimulation { simulation in
            CreatureTick.advance(creatures: &creatures, state: &tickState, simulation: &simulation,
                                 cells: StreamedCreatureCells(), rules: rules, character: character,
                                 bounds: cells.minX...cells.maxX, extents: cells, tick: tick,
                                 territories: memberships)
        }

        stepDeaths = outcome.deaths
        for dead in outcome.deaths {
            deathTicks[dead.id] = tick
            guard let identity = identities[dead.id], !killedSet.contains(identity) else { continue }
            while killed.count >= maxKilled {
                killedSet.remove(killed.removeFirst())
            }
            killed.append(identity)
            killedSet.insert(identity)
        }

        removeCreatures { !isEligible(ChunkPosition(cell: $0.position)) }

        // Only the blasts the previous step queued hurt the player.
        var damage = Damage(bite: outcome.biteThousandths, blast: 0, shot: outcome.shotThousandths)
        world.withSimulation { simulation in
            var unmatched = pendingBlasts
            for event in simulation.explosionDamageEvents {
                guard let index = unmatched.firstIndex(where: {
                    $0.center == event.center && $0.radius == event.radius && $0.power == event.power
                        && $0.owner == event.owner
                }) else { continue }
                unmatched.remove(at: index)
                guard CreatureTick.blastReachesBody(center: event.center, radius: event.radius,
                                                    characterPosition: character.position) else { continue }
                damage.blast += min(CaveRun.maxExplosionHitPoints,
                                    CaveRun.explosionHitPointsPerRadiusCell * event.radius) * 1000
            }
            simulation.explosionDamageEvents.removeAll(keepingCapacity: true)
            simulation.lastProjectilePaths.removeAll(keepingCapacity: true)
        }
        pendingBlasts = outcome.queuedExplosions
        return damage
    }

    /// Spawns `chunk`'s `plan` in plan index order, skipping killed and `held`
    /// identities and, in the first pass after a load, the spawns near the
    /// player, and marks the chunk populated. Each new creature joins
    /// `territory`, the one holding `chunk`, while it has a place.
    mutating func populate(_ chunk: ChunkPosition, plan: [StreamedCreatureSpawn], territory: TerritoryComponent?,
                           held: Set<SpawnIdentity>, character: FixtureCharacter) {
        precondition(territory?.contains(chunk) ?? true, "the territory must hold the populated chunk")
        var members = territory.map { territoryMemberCount(center: $0.center) } ?? 0
        for (index, spawn) in plan.enumerated() {
            let identity = SpawnIdentity(chunk: chunk, index: index)
            guard !killedSet.contains(identity), !held.contains(identity) else { continue }
            if skipsSpawnsNearPlayer {
                let species = species(for: spawn.kind)
                let body = CellRect(minX: spawn.cell.x, minY: spawn.cell.y,
                                    maxX: spawn.cell.x + species.width - 1, maxY: spawn.cell.y + species.height - 1)
                guard StartExclusion.gap(body, character.bodyRect) > StreamedWorldGenerator.creatureSafeDistance else {
                    continue
                }
            }
            if let id = CreatureTick.requestSpawn(kind: spawn.kind, at: spawn.cell, creatures: &creatures,
                                                  nextCreatureId: &tickState.nextCreatureId,
                                                  character: character, bounds: StreamedWorld.worldCells,
                                                  maxAlive: maxLive) {
                identities[id] = identity
                if let territory, members < Self.maxTerritoryMembers {
                    territoryMemberships[id] = territory
                    members += 1
                }
            }
        }
        populatedChunks.insert(chunk)
    }

    /// Forgets the creature blasts the simulation's queue no longer holds.
    mutating func discardPendingBlasts() {
        pendingBlasts.removeAll()
    }

    /// Folds the population into an FNV-1a 64 digest (`fnv1aAppendWord`):
    /// `CreatureTick.appendCreatures` over the listed creatures, then the
    /// next creature id, the identity count and (id, chunk x, chunk y, plan
    /// index) per identity in ascending id, the killed count and (chunk x,
    /// chunk y, plan index) per killed spawn oldest first, the death tick
    /// count and (id, tick) per entry in ascending id, the queued blast
    /// count and (center x, center y, radius, power) per blast, then the
    /// territory membership count and (id, center x, center y, radius,
    /// patrol step) per member in ascending id; every member is a listed
    /// creature, since removal drops membership with the creature. A
    /// territory's waypoints follow from (seed, center) and are left out.
    /// Signed values are hashed via their two's-complement bit pattern.
    public func appendCreatureDigest(_ hash: UInt64) -> UInt64 {
        func signed(_ value: Int) -> UInt64 { UInt64(bitPattern: Int64(value)) }
        var digest = CreatureTick.appendCreatures(hash, creatures)
        digest = fnv1aAppendWord(digest, tickState.nextCreatureId)
        digest = fnv1aAppendWord(digest, UInt64(identities.count))
        for id in identities.keys.sorted() {
            guard let identity = identities[id] else { continue }
            digest = fnv1aAppendWord(digest, id)
            digest = fnv1aAppendWord(digest, signed(identity.chunk.x))
            digest = fnv1aAppendWord(digest, signed(identity.chunk.y))
            digest = fnv1aAppendWord(digest, signed(identity.index))
        }
        digest = fnv1aAppendWord(digest, UInt64(killed.count))
        for identity in killed {
            digest = fnv1aAppendWord(digest, signed(identity.chunk.x))
            digest = fnv1aAppendWord(digest, signed(identity.chunk.y))
            digest = fnv1aAppendWord(digest, signed(identity.index))
        }
        digest = fnv1aAppendWord(digest, UInt64(deathTicks.count))
        for id in deathTicks.keys.sorted() {
            guard let deathTick = deathTicks[id] else { continue }
            digest = fnv1aAppendWord(digest, id)
            digest = fnv1aAppendWord(digest, deathTick)
        }
        digest = fnv1aAppendWord(digest, UInt64(pendingBlasts.count))
        for blast in pendingBlasts {
            digest = fnv1aAppendWord(digest, signed(blast.center.x))
            digest = fnv1aAppendWord(digest, signed(blast.center.y))
            digest = fnv1aAppendWord(digest, signed(blast.radius))
            digest = fnv1aAppendWord(digest, signed(blast.power))
        }
        var patrolSteps: [UInt64: Int] = [:]
        if !territoryMemberships.isEmpty {
            patrolSteps.reserveCapacity(territoryMemberships.count)
            for creature in creatures where territoryMemberships[creature.id] != nil {
                patrolSteps[creature.id] = creature.patrolStep
            }
        }
        digest = fnv1aAppendWord(digest, UInt64(territoryMemberships.count))
        for (id, territory) in territoryMemberships.sorted(by: { $0.key < $1.key }) {
            digest = fnv1aAppendWord(digest, id)
            digest = fnv1aAppendWord(digest, signed(territory.center.x))
            digest = fnv1aAppendWord(digest, signed(territory.center.y))
            digest = fnv1aAppendWord(digest, signed(territory.radius))
            if let step = patrolSteps[id] {
                digest = fnv1aAppendWord(digest, signed(step))
            }
        }
        return digest
    }

    /// Removes the listed creatures `shouldRemove` picks with their identity,
    /// territory membership, death tick and excavation total. Leaves the list
    /// untouched when it picks none.
    private mutating func removeCreatures(where shouldRemove: (Creature) -> Bool) {
        guard creatures.contains(where: shouldRemove) else { return }
        var kept: [Creature] = []
        kept.reserveCapacity(creatures.count)
        for creature in creatures {
            guard shouldRemove(creature) else {
                kept.append(creature)
                continue
            }
            identities[creature.id] = nil
            territoryMemberships[creature.id] = nil
            deathTicks[creature.id] = nil
            tickState.wormExcavationTotals[creature.id] = nil
        }
        creatures = kept
    }

    /// Test helper: spawns a creature with no planned identity through the
    /// run's spawn rules, in the pack `packId` if given. Returns its id, or 0
    /// when the spawn is refused.
    mutating func testAdd(kind: Creature.Kind, position: CellPosition, character: FixtureCharacter,
                          packId: UInt64? = nil) -> UInt64 {
        guard let id = CreatureTick.requestSpawn(kind: kind, at: position, creatures: &creatures,
                                                 nextCreatureId: &tickState.nextCreatureId, character: character,
                                                 bounds: StreamedWorld.worldCells, maxAlive: maxLive),
              let index = creatures.firstIndex(where: { $0.id == id }) else { return 0 }
        creatures[index].packId = packId
        return id
    }

    /// Test helper: moves the listed creature `id` to `position`.
    mutating func testMove(id: UInt64, to position: CellPosition) {
        guard let index = creatures.firstIndex(where: { $0.id == id }) else { return }
        creatures[index].position = position
    }

    /// Test helper: sets the patrol step of the listed creature `id`.
    mutating func testSetPatrolStep(id: UInt64, to step: Int) {
        guard let index = creatures.firstIndex(where: { $0.id == id }) else { return }
        creatures[index].patrolStep = step
    }

    /// Test helper: kills the listed creature `id`; the next creature step
    /// records the death.
    mutating func testKill(id: UInt64) {
        guard let index = creatures.firstIndex(where: { $0.id == id }) else { return }
        creatures[index].health = 0
        creatures[index].remove()
    }

    /// Test helper: adds to `populatedChunks` a chunk position no region can
    /// hold, so the next `advance` takes the full population pass, whose
    /// `formIntersection` drops it again.
    mutating func testForceFullPopulationPass() {
        populatedChunks.insert(ChunkPosition(x: .min, y: .min))
    }
}
