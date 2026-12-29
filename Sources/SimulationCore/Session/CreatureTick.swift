/// One creature tick, shared by every run that holds creatures. The caller
/// owns the creature list, the counters in `State`, loot and the player's
/// damage; the tick moves and hurts creatures, kills and splits them, calls
/// summoned minions, and queues their excavation, shots, blasts and remains on
/// the simulation.
/// It uses no RNG.
enum CreatureTick {
    /// Counters a run carries from one creature tick to the next.
    struct State {
        /// Id the next spawned creature gets.
        var nextCreatureId: UInt64
        /// Creature shots that have hit the player and are still in flight, so
        /// each hurts once.
        var playerHitProjectileIds: [UInt64]
        /// Cells each burrowing worm has excavated, by creature id.
        var wormExcavationTotals: [UInt64: Int]
        /// Cells all worms have excavated.
        var globalExcavatedCells: Int
        /// The run's path search; nil leaves every creature to its stepper.
        var pathing: CreaturePathing? = nil
    }

    /// The run's rules for one creature tick.
    struct Rules {
        /// The player's own projectile hits count a second time.
        var glassCannon: Bool
        /// Most living creatures; a split child or called minion past it is not
        /// spawned.
        var maxAlive: Int
        /// Most cells all worms may excavate.
        var maxGlobalExcavations: Int
        /// Who fights whom among creatures and which kinds are neutral to the player.
        var relations = CreatureRelations.shipped
        /// Creature shots and blasts hurt creatures that are not hostile to
        /// their shooter.
        var creatureFriendlyFire = false
    }

    /// What one creature tick did to the player and which creatures died.
    struct Outcome {
        /// Bite damage to the player, in thousandths of a hit point.
        var biteThousandths = 0
        /// Creature shot damage to the player, in thousandths of a hit point.
        var shotThousandths = 0
        /// Creatures that died this tick.
        var kills = 0
        /// Copies of the creatures that died this tick, in ascending id order,
        /// still holding their carried flask.
        var deaths: [Creature] = []
        /// Creature blasts queued on the simulation for its next tick.
        var queuedExplosions: [ExplosionInput] = []
        /// Distance checks target selection made against creature candidates.
        var targetCandidateEvaluations = 0
    }

    /// What one creature aims at for a tick.
    private enum Target: Equatable {
        case player
        /// The creature at this index of the creature list.
        case creature(index: Int)
        case none
    }

    /// Who hurt one pack creature this tick, for the alert to its mates.
    private struct AlertSource {
        /// A player projectile or blast hurt the creature.
        var player = false
        /// The ids of the hostile creatures whose bite, shot or blast hurt it,
        /// in the order they landed.
        var creatureIds: [UInt64] = []

        var isEmpty: Bool { !player && creatureIds.isEmpty }

        mutating func addCreature(_ id: UInt64) {
            creatureIds.append(id)
        }
    }

    /// A creature's bite on another creature, applied after every creature moved.
    private struct CreatureBite {
        let attackerId: UInt64
        let victimId: UInt64
        let victimIndex: Int
        let hitPoints: Int
    }

    /// Most cells one worm excavates in a tick.
    static let perWormPerTickCap = 3
    /// Most cells one worm excavates in its life.
    static let perWormTotalCap = 5000
    /// Cells around a living creature's body that a bite death's remains
    /// leave free. A bite needs contact, so the remains land against the
    /// killer, and corpse and bone are powders that slide into its body on
    /// the step that writes them, where the ground death rule kills it. One
    /// cell is not enough: grains still settling reach a killer that steps
    /// toward the pile a few ticks later.
    static let biteRemainsClearance = 3

    /// Advances every creature one tick: target selection, movement and
    /// material hazards, projectile and blast damage, charge dashes, ally
    /// healing, bites, deaths and split children, then bites on creatures,
    /// summoned minions, excavation, creature shots and blasts, remains of the dead,
    /// provocation and stale target locks. Reads `simulation`'s projectile
    /// paths and blast events of the completed tick and leaves them for the
    /// caller's player damage. Every write goes through `cells.acceptsWrite`
    /// first.
    ///
    /// Each living creature aims at the player or at one creature hostile to
    /// it (`selectTarget`). Unless `rules.creatureFriendlyFire` is on,
    /// creature shots and blasts hurt only creatures hostile to their shooter.
    ///
    /// - Parameters:
    ///   - bounds: Valid x coordinates for a creature's body and a charge dash.
    ///   - extents: Cells the body of a split child or called minion and a death's
    ///     remains must lie in.
    ///   - tick: The simulation's completed tick; writes are queued for `tick + 1`.
    ///   - territories: The territory each member creature defends, by id.
    static func advance<Cells: CreatureCells>(creatures: inout [Creature], state: inout State,
                                              simulation: inout Simulation, cells: Cells, rules: Rules,
                                              character: FixtureCharacter, bounds: ClosedRange<Int>,
                                              extents: CellRect, tick: UInt64,
                                              territories: [UInt64: TerritoryComponent] = [:]) -> Outcome {
        var outcome = Outcome()
        func materialAt(_ pos: CellPosition) -> Material { cells.material(at: pos, in: simulation) }
        let characterBody = creatures.isEmpty ? [] : character.bodyCells
        let relations = rules.relations
        let creatureFriendlyFire = rules.creatureFriendlyFire

        // Projectiles that traversed a creature body this tick. Each projectile
        // contributes one hit; the path includes the origin and impact cells.
        // Hits and damageBonus are accumulated per damage type so a mixed-type
        // volley in one tick cannot make an earlier hit inherit a later hit's type.
        var projectileHitsByType: [UInt64: [DamageType: Int]] = [:]
        var projectileDamageBonusByType: [UInt64: [DamageType: Int]] = [:]
        // Glass cannon: the player's own hits count a second time. Kept apart so
        // creature-owned shots in the same tick are not doubled.
        var playerHitsByType: [UInt64: [DamageType: Int]] = [:]
        var playerDamageBonusByType: [UInt64: [DamageType: Int]] = [:]
        // Damage types of the player's own hits on each creature: a hit of one
        // that hurts provokes the creature.
        var playerShotTypes: [UInt64: Set<DamageType>] = [:]
        // The ids of the hostile creatures whose shots hit each creature, by
        // damage type: the candidate attackers of an alert.
        var shooterIdsByType: [UInt64: [DamageType: [UInt64]]] = [:]
        let glassCannon = rules.glassCannon
        // Player damage from creature shots that newly crossed the character body.
        let playerBody = simulation.ownerBodyCells
        for path in simulation.lastProjectilePaths {
            var shooterId: UInt64? = nil
            var shooterKind: Creature.Kind? = nil
            if case .creature(let id, let kind) = path.owner {
                shooterId = id
                shooterKind = kind
                if !state.playerHitProjectileIds.contains(path.projectileId),
                   path.cells.contains(where: playerBody.contains) {
                    outcome.shotThousandths += species(for: kind).shotHitPoints * 1000
                    state.playerHitProjectileIds.append(path.projectileId)
                }
            }
            for creature in creatures where creature.alive && creature.id != shooterId {
                if let shooterKind, !creatureFriendlyFire,
                   relations.relation(shooterKind, creature.kind) != .hostile { continue }
                if creature.bodyCells.contains(where: path.cells.contains) {
                    if let shooterId, let shooterKind, relations.relation(shooterKind, creature.kind) == .hostile {
                        shooterIdsByType[creature.id, default: [:]][path.damageType, default: []].append(shooterId)
                    }
                    projectileHitsByType[creature.id, default: [:]][path.damageType, default: 0] += 1
                    projectileDamageBonusByType[creature.id, default: [:]][path.damageType, default: 0] += path.damageBonus
                    if path.owner == .player {
                        playerShotTypes[creature.id, default: []].insert(path.damageType)
                        if glassCannon {
                            playerHitsByType[creature.id, default: [:]][path.damageType, default: 0] += 1
                            playerDamageBonusByType[creature.id, default: [:]][path.damageType, default: 0] += path.damageBonus
                        }
                    }
                }
            }
        }

        // A shot that is gone cannot cross the body again.
        let liveProjectiles = simulation.projectiles
        state.playerHitProjectileIds.removeAll { id in !liveProjectiles.contains { $0.id == id } }

        let explosions = simulation.explosionDamageEvents
        var deathIndices: [Int] = []
        var pendingProjectiles: [Creature.ProjectileSpawn] = []
        var pendingExplosions: [(spawn: Creature.ExplosionSpawn, owner: ProjectileOwner)] = []
        // Excavation tracking for this tick (per worm) and persistent totals.
        var excavationTrackerThisTick: [UInt64: Int] = [:]
        var allExcavations: [(creatureId: UInt64, cells: [CellPosition])] = []
        // Bites on creatures, applied once every creature has moved.
        var pendingBites: [CreatureBite] = []
        pendingBites.reserveCapacity(creatures.count)
        // Summoners that attempt a call this tick, by index, ascending.
        var summonerIndices: [Int] = []
        // Body of a creature target, passed in place of the character's.
        var targetBody: Set<CellPosition> = []
        targetBody.reserveCapacity(creatures.count)
        // Creatures the player hurt this tick, by index.
        var playerHurtIndices: [Int] = []
        // Who hurt each creature of the list at the start of the tick; split
        // children and called minions spawned this tick take no damage in it.
        var alertSources = [AlertSource](repeating: AlertSource(), count: creatures.count)

        // Targets are chosen from positions at the end of the previous tick,
        // before any creature moves, in ascending index order.
        let characterCenter = CellPosition(x: character.position.x + FixtureCharacter.width / 2,
                                           y: character.position.y + FixtureCharacter.height / 2)
        var targets: [Target] = []
        targets.reserveCapacity(creatures.count)
        for index in creatures.indices {
            targets.append(selectTarget(index: index, creatures: &creatures, relations: relations,
                                        characterCenter: characterCenter,
                                        evaluations: &outcome.targetCandidateEvaluations))
        }

        // Path followers get this tick's path, searched from their positions and
        // states at the end of the previous tick, before any of them moves. The
        // player goal column is the one the horizontal stepper aims at; a
        // creature target's goal is its center; a creature without a target
        // asks for no path.
        if state.pathing != nil {
            let playerGoal = CellPosition(x: character.position.x + FixtureCharacter.width / 2,
                                          y: character.position.y)
            var goals: [CellPosition?] = []
            goals.reserveCapacity(targets.count)
            for target in targets {
                switch target {
                case .player: goals.append(playerGoal)
                case .creature(let targetIndex): goals.append(creatures[targetIndex].center)
                case .none: goals.append(nil)
                }
            }
            state.pathing?.step(tick: tick, creatures: &creatures, goal: { goals[$0] }, materialAt: materialAt)
        }

        // Iterate over all creatures to handle both advancement (for alive)
        // and death/split logic (for creatures that died this tick or were already dead).
        for index in creatures.indices {
            var creature = creatures[index]
            let wasAlive = creature.alive

            if creature.alive {
                var target = targets[index]
                // A creature target killed earlier in this loop: aim as if no
                // creature had been chosen.
                if case .creature(let targetIndex) = target, !creatures[targetIndex].alive {
                    target = isPlayerCandidate(creature, relations: relations) ? .player : .none
                    creature.lockedTargetId = nil
                }
                let result: Creature.TickResult
                if case .creature(let targetIndex) = target {
                    // The target stands in for the character: its center sits
                    // where the character's would.
                    let targetCreature = creatures[targetIndex]
                    let pseudoPosition = CellPosition(x: targetCreature.center.x - FixtureCharacter.width / 2,
                                                      y: targetCreature.center.y - FixtureCharacter.height / 2)
                    targetBody.removeAll(keepingCapacity: true)
                    targetBody.formUnion(targetCreature.bodyCells)
                    result = creature.advance(bounds: bounds, materialAt: materialAt,
                                              characterPosition: pseudoPosition, characterBody: targetBody,
                                              territory: territories[creature.id], targetMode: .creature)
                } else {
                    result = creature.advance(bounds: bounds, materialAt: materialAt,
                                              characterPosition: character.position, characterBody: characterBody,
                                              territory: territories[creature.id],
                                              targetMode: target == .player ? .player : .none)
                }
                // A creature that stopped hunting lets go of its target.
                if creature.state == .idle || creature.state == .wander {
                    creature.lockedTargetId = nil
                }
                var hurtByPlayer = false

                // Material-hazard damage (fire, acid, lava, etc.) applied inside creature.advance.
                if result.materialDamage > 0 {
                    let velocity = CellVelocity(dx: Int8(clamping: creature.velocity.x),
                                                dy: Int8(clamping: creature.velocity.y))
                    simulation.emitCreatureHurtAudio(creatureId: creature.id, position: creature.position,
                                                     damage: result.materialDamage, velocity: velocity, kind: creature.kind)
                }

                // Collect attack outputs from the creature.
                pendingProjectiles.append(contentsOf: result.projectileSpawns)
                for spawn in result.explosionSpawns {
                    pendingExplosions.append((spawn, .creature(id: creature.id, kind: creature.kind)))
                }

                // Collect burrower excavations.
                if let excavations = result.excavations, !excavations.isEmpty {
                    allExcavations.append((creature.id, excavations))
                }
                if result.summonRequested {
                    summonerIndices.append(index)
                }

                if creature.alive, let hitsByType = projectileHitsByType[creature.id] {
                    var projectileHurt = false
                    for (type, hits) in hitsByType.sorted(by: { $0.key.rawValue < $1.key.rawValue }) {
                        let bonus = projectileDamageBonusByType[creature.id]?[type] ?? 0
                        let playerHits = playerHitsByType[creature.id]?[type] ?? 0
                        let playerBonus = playerDamageBonusByType[creature.id]?[type] ?? 0
                        let damage = (creature.projectileDamage + bonus) * hits
                            + (creature.projectileDamage + playerBonus) * playerHits
                        let result = creature.applyDamage(damage, type: type,
                                                          source: .projectile, statusSource: .projectile)
                        if result.scaledDamage > 0 {
                            if playerShotTypes[creature.id]?.contains(type) == true {
                                hurtByPlayer = true
                                alertSources[index].player = true
                            } else {
                                for shooterId in shooterIdsByType[creature.id]?[type] ?? [] {
                                    alertSources[index].addCreature(shooterId)
                                }
                            }
                        }
                        if result.healthDamage > 0 {
                            projectileHurt = true
                            let velocity = CellVelocity(dx: Int8(clamping: creature.velocity.x),
                                                        dy: Int8(clamping: creature.velocity.y))
                            simulation.emitCreatureHurtAudio(creatureId: creature.id, position: creature.position,
                                                             damage: result.healthDamage, velocity: velocity, kind: creature.kind)
                        }
                        if !creature.alive { break }
                    }
                    if projectileHurt {
                        simulation.emitSpellHitAudio(position: creature.position)
                    }
                    creature.hitFlashTicksRemaining = Creature.hitFlashDurationTicks
                }

                for explosion in explosions {
                    guard creature.alive else { break }
                    guard explosionReachesCreature(dx: creature.center.x - explosion.center.x,
                                                   dy: creature.center.y - explosion.center.y,
                                                   radius: explosion.radius) else { continue }
                    if case .creature(_, let ownerKind) = explosion.owner, !creatureFriendlyFire,
                       relations.relation(ownerKind, creature.kind) != .hostile { continue }
                    let result = creature.applyDamage(explosion.power, type: explosion.damageType,
                                                      source: .explosion, statusSource: .explosion)
                    if result.scaledDamage > 0 {
                        switch explosion.owner {
                        case .player:
                            hurtByPlayer = true
                            alertSources[index].player = true
                        case .creature(let ownerId, let ownerKind):
                            if relations.relation(ownerKind, creature.kind) == .hostile {
                                alertSources[index].addCreature(ownerId)
                            }
                        default:
                            break
                        }
                    }
                    if result.healthDamage > 0 {
                        let velocity = CellVelocity(dx: Int8(clamping: creature.velocity.x),
                                                    dy: Int8(clamping: creature.velocity.y))
                        simulation.emitCreatureHurtAudio(creatureId: creature.id, position: creature.position,
                                                         damage: result.healthDamage, velocity: velocity, kind: creature.kind)
                    }
                    creature.hitFlashTicksRemaining = Creature.hitFlashDurationTicks
                }

                // Apply charge dash movement with solid collision (step along path).
                if let dash = result.chargeDash, creature.alive {
                    let dir = dash.direction
                    var dashPos = creature.position
                    let spec = species(for: creature.kind)
                    let dashDistance = max(1, spec.dashDistance)
                    for _ in 0..<dashDistance {
                        let nextPos = CellPosition(x: dashPos.x + dir, y: dashPos.y)
                        // Stop if out of bounds.
                        if nextPos.x < bounds.lowerBound || nextPos.x > bounds.upperBound { break }
                        // Stop if solid material in the way.
                        let mat = materialAt(nextPos)
                        if mat.blocksCharacter { break }
                        dashPos = nextPos
                    }
                    creature.position = dashPos
                    creature.chargeDirection = nil // (already nil in executeAttack, but be safe)
                }

                // Heal requested: apply to nearby allies now.
                if result.healRequested, creature.alive {
                    let spec = species(for: creature.kind)
                    for allyIndex in creatures.indices where creatures[allyIndex].id != creature.id && creatures[allyIndex].alive {
                        var ally = creatures[allyIndex]
                        let distance = max(abs(creature.center.x - ally.center.x),
                                           abs(creature.center.y - ally.center.y))
                        if distance <= 8 {
                            ally.health = min(ally.maxHealth, ally.health + spec.healAmount)
                            creatures[allyIndex] = ally
                        }
                    }
                }

                // One bite, then a pause that runs down whether or not the
                // creature still touches or can attack.
                if creature.bitePauseRemaining > 0 {
                    creature.bitePauseRemaining -= 1
                }
                if creature.alive, result.contact, !result.attackBlocked, creature.bitePauseRemaining == 0 {
                    let spec = species(for: creature.kind)
                    if spec.biteHitPoints > 0 {
                        let multiplier = creature.statuses[.berserk] != nil ? 2 : 1
                        if case .creature(let victimIndex) = target {
                            pendingBites.append(CreatureBite(attackerId: creature.id,
                                                             victimId: creatures[victimIndex].id,
                                                             victimIndex: victimIndex,
                                                             hitPoints: multiplier * spec.biteHitPoints))
                        } else {
                            outcome.biteThousandths += multiplier * spec.biteHitPoints * 1000
                        }
                        creature.bitePauseRemaining = spec.bitePauseTicks
                    }
                }
                if hurtByPlayer {
                    playerHurtIndices.append(index)
                }
            }

            // Death handling: runs for creatures that died this tick (wasAlive && !creature.alive)
            // or were already dead at start of tick (!wasAlive && !creature.alive).
            if !creature.alive {
                processDeath(&creature, index: index, wasAlive: wasAlive, creatures: &creatures,
                             state: &state, simulation: &simulation, rules: rules, character: character,
                             extents: extents, outcome: &outcome, deathIndices: &deathIndices)
            }

            creatures[index] = creature
        }

        // Bites on creatures, by victim then attacker id, once every creature
        // has moved: the bite order cannot depend on which creature moved first.
        pendingBites.sort { ($0.victimId, $0.attackerId) < ($1.victimId, $1.attackerId) }
        var biteDeathIds: Set<UInt64> = []
        for bite in pendingBites {
            var victim = creatures[bite.victimIndex]
            guard victim.alive else { continue }
            let result = victim.applyDamage(bite.hitPoints, type: .physical,
                                            source: .contact, statusSource: .contact)
            if result.healthDamage > 0 {
                let velocity = CellVelocity(dx: Int8(clamping: victim.velocity.x),
                                            dy: Int8(clamping: victim.velocity.y))
                simulation.emitCreatureHurtAudio(creatureId: victim.id, position: victim.position,
                                                 damage: result.healthDamage, velocity: velocity, kind: victim.kind)
            }
            victim.hitFlashTicksRemaining = Creature.hitFlashDurationTicks
            if result.scaledDamage > 0 {
                alertSources[bite.victimIndex].addCreature(bite.attackerId)
            }
            if !victim.alive {
                processDeath(&victim, index: bite.victimIndex, wasAlive: true, creatures: &creatures,
                             state: &state, simulation: &simulation, rules: rules, character: character,
                             extents: extents, outcome: &outcome, deathIndices: &deathIndices)
                biteDeathIds.insert(victim.id)
            }
            creatures[bite.victimIndex] = victim
        }

        // Summons come after the bites, so a summoner killed by one calls
        // nothing, and a called minion neither acts nor is bitten this tick.
        for index in summonerIndices {
            callMinion(summonerIndex: index, creatures: &creatures, state: &state, rules: rules,
                       character: character, bounds: bounds, extents: extents, materialAt: materialAt)
        }

        // Enforce excavation caps (per-tick per worm, per-worm total, global run cap)
        // and enqueue spell commands for each allowed excavation.
        let nextTick = tick.addingReportingOverflow(1).partialValue
        for (creatureId, excavatedCells) in allExcavations {
            for cell in excavatedCells {
                guard Simulation.coordinateBounds.contains(cell.x),
                      Simulation.coordinateBounds.contains(cell.y) else { continue }
                guard cells.acceptsWrite(at: cell, in: simulation) else { continue }
                let mat = simulation.material(at: cell)
                guard !mat.isIndestructible, !Material.isPassThrough(mat) else { continue }
                let wormTickCount = excavationTrackerThisTick[creatureId, default: 0]
                let wormTotal = state.wormExcavationTotals[creatureId, default: 0]
                guard wormTickCount < perWormPerTickCap,
                      wormTotal < perWormTotalCap,
                      state.globalExcavatedCells < rules.maxGlobalExcavations else { continue }
                excavationTrackerThisTick[creatureId] = wormTickCount + 1
                state.wormExcavationTotals[creatureId] = wormTotal + 1
                state.globalExcavatedCells += 1
                try? simulation.enqueue(SimulationCommand(tick: nextTick, position: cell, material: .empty,
                                                          isSpellCommand: true))
            }
        }

        // Spawn collected projectiles.
        for spawn in pendingProjectiles where cells.acceptsWrite(at: spawn.origin, in: simulation) {
            if let blueprint = RecipeRegistry.blueprintById[spawn.blueprintId] {
                _ = simulation.spawnProjectile(blueprint: blueprint, origin: spawn.origin,
                                               target: spawn.target, owner: spawn.owner)
            }
        }

        // Queue collected explosions (applied next simulation tick).
        for (explosion, owner) in pendingExplosions where cells.acceptsWrite(at: explosion.center, in: simulation) {
            let input = ExplosionInput(center: explosion.center, radius: explosion.radius, power: explosion.power,
                                       owner: owner)
            simulation.pendingExplosions.append(input)
            outcome.queuedExplosions.append(input)
        }

        // Remains of the dead, in ascending id order. A claimed set keeps
        // same-tick deaths from painting the same cell. A bite death's
        // remains also keep `biteRemainsClearance` cells from every living
        // body and stay within the dead body's height, so the pile is too low
        // to topple into the killer; cells that do not fit are dropped. Every
        // other death's remains are laid out as they always were.
        let characterCells = character.bodyCells
        var claimed: Set<CellPosition> = []
        for index in deathIndices.sorted(by: { creatures[$0].id < creatures[$1].id }) {
            let dead = creatures[index]
            outcome.deaths.append(dead)
            let deadSpecies = species(for: dead.kind)
            let biteDeath = biteDeathIds.contains(dead.id)
            let clearance = biteDeath ? biteRemainsClearance : 0
            let rowLimit = biteDeath ? dead.position.y + deadSpecies.height : Int.max
            let remains = CreatureRemains.layout(species: deadSpecies, origin: dead.position) { cell in
                guard cell.x >= extents.minX, cell.x <= extents.maxX,
                      cell.y >= extents.minY, cell.y <= extents.maxY, cell.y < rowLimit else { return false }
                let material = cells.material(at: cell, in: simulation)
                guard material == .empty || Material.isPassThrough(material) else { return false }
                guard !characterCells.contains(cell), !claimed.contains(cell) else { return false }
                return !creatures.contains { bodyReaches($0, cell, clearance: clearance) }
            }
            for cell in remains {
                claimed.insert(cell.position)
            }
            enqueueRemains(remains, simulation: &simulation, cells: cells, tick: tick)
            creatures[index].carriedFlask = nil
        }

        // A creature that leaves the player alone turns on the player once the
        // player hurts it, and stays turned.
        for index in playerHurtIndices where relations.playerRelation(creatures[index].kind) == .neutral {
            creatures[index].provoked = true
        }

        alertPackMates(creatures: &creatures, sources: alertSources, relations: relations)

        // A lock on a creature that died or is gone, or held by a dead
        // creature, is dropped.
        for index in creatures.indices {
            guard let lockedId = creatures[index].lockedTargetId else { continue }
            if !creatures[index].alive || !creatures.contains(where: { $0.id == lockedId && $0.alive }) {
                creatures[index].lockedTargetId = nil
            }
        }
        return outcome
    }

    /// Pack alerts of the end of a tick, by ascending victim id. A creature
    /// with a pack id that a hostile source hurt this tick (`sources`, by
    /// index) alerts every living mate of its pack, other than itself,
    /// within `Creature.packAlertRadius` of its center (Chebyshev). The
    /// attacker is the player if a player projectile or blast hurt it,
    /// otherwise the lowest-id creature among those that hurt it by bite,
    /// shot or blast and are still alive; with none alive there is no alert.
    /// A creature attacker becomes the lock of each mate hostile to it that
    /// aims at creatures (a melee biter; no other mate reads a lock); a
    /// player attacker provokes each mate that is neutral to the player. An
    /// idle or wandering mate then starts chasing. Alerts come only from
    /// damage taken this tick, so a mate acts on one from the next tick and
    /// never relays it.
    private static func alertPackMates(creatures: inout [Creature], sources: [AlertSource],
                                       relations: CreatureRelations) {
        for victimIndex in sources.indices where !sources[victimIndex].isEmpty {
            let victim = creatures[victimIndex]
            guard let packId = victim.packId else { continue }
            let source = sources[victimIndex]
            var attacker: (id: UInt64, kind: Creature.Kind)? = nil
            if !source.player {
                for candidate in creatures where candidate.alive && source.creatureIds.contains(candidate.id) {
                    if attacker.map({ candidate.id < $0.id }) ?? true {
                        attacker = (candidate.id, candidate.kind)
                    }
                }
                guard attacker != nil else { continue }
            }
            let center = victim.center
            for mateIndex in creatures.indices where mateIndex != victimIndex {
                let mate = creatures[mateIndex]
                guard mate.alive, mate.packId == packId, mate.id != attacker?.id,
                      max(abs(mate.center.x - center.x), abs(mate.center.y - center.y)) <= Creature.packAlertRadius
                else { continue }
                if source.player {
                    if relations.playerRelation(mate.kind) == .neutral {
                        creatures[mateIndex].provoked = true
                    }
                } else if let attacker {
                    guard relations.relation(attacker.kind, mate.kind) == .hostile else { continue }
                    let spec = species(for: mate.kind)
                    if spec.attackMode == .melee, spec.biteHitPoints > 0 {
                        creatures[mateIndex].lockedTargetId = attacker.id
                    }
                }
                if mate.state == .idle || mate.state == .wander {
                    creatures[mateIndex].state = .chase
                    creatures[mateIndex].stateTicks = 0
                }
            }
        }
    }

    /// Counts a death once, plays its sound, and spawns the split children of
    /// its species. `creature` is the dead creature at `index`, not yet
    /// written back to `creatures`.
    private static func processDeath(_ creature: inout Creature, index: Int, wasAlive: Bool,
                                     creatures: inout [Creature], state: inout State,
                                     simulation: inout Simulation, rules: Rules,
                                     character: FixtureCharacter, extents: CellRect,
                                     outcome: inout Outcome, deathIndices: inout [Int]) {
        // Only process death effects once - use diedThisTick for creatures that died this tick,
        // and a separate flag for creatures that were already dead.
        // For manually killed creatures (tests), we process split on first advance call.
        let shouldProcessDeath = wasAlive || (creature.diedThisTick == false && creature.health <= 0)
        guard shouldProcessDeath else { return }
        outcome.kills += 1

        // Death audio for alive->dead transition (wasAlive && !creature.alive)
        if wasAlive {
            let velocity = CellVelocity(dx: Int8(clamping: creature.velocity.x),
                                        dy: Int8(clamping: creature.velocity.y))
            simulation.emitCreatureDeathAudio(creatureId: creature.id, position: creature.position, velocity: velocity, kind: creature.kind)
        }

        deathIndices.append(index)

        // Split-on-death: spawn children of this species' split profile.
        let speciesProfile = species(for: creature.kind).splitProfile
        if let profile = speciesProfile {
            let parentPos = creature.position
            var childrenSpawned = 0
            for offset in profile.childOffsets where childrenSpawned < profile.childCount {
                let childPos = CellPosition(x: parentPos.x + offset.x, y: parentPos.y + offset.y)
                if requestSpawn(kind: profile.childKind, at: childPos, creatures: &creatures,
                                nextCreatureId: &state.nextCreatureId, character: character,
                                bounds: extents, maxAlive: rules.maxAlive) != nil {
                    childrenSpawned += 1
                }
            }
        }
        // Mark as processed so we don't double-split if the tick runs again.
        creature.diedThisTick = true
    }

    /// Calls the minion of the living summoner at `summonerIndex` at the first
    /// offset of its summon profile where it can stand and spawn. With no such
    /// offset, or at the creature cap, the attempt is lost and no id is used.
    private static func callMinion(summonerIndex: Int, creatures: inout [Creature], state: inout State,
                                   rules: Rules, character: FixtureCharacter, bounds: ClosedRange<Int>,
                                   extents: CellRect, materialAt: (CellPosition) -> Material) {
        let summoner = creatures[summonerIndex]
        guard summoner.alive, let profile = species(for: summoner.kind).summonProfile else { return }
        // Never listed and takes no id: it only answers whether a minion can stand.
        let probe = Creature(id: state.nextCreatureId, kind: profile.minionKind, position: summoner.position,
                             direction: 1)
        for offset in profile.offsets {
            let corner = CellPosition(x: summoner.position.x + offset.x, y: summoner.position.y + offset.y)
            guard probe.isSafeFooting(at: corner, bounds: bounds, materialAt: materialAt) else { continue }
            if requestSpawn(kind: profile.minionKind, at: corner, creatures: &creatures,
                            nextCreatureId: &state.nextCreatureId, character: character,
                            bounds: extents, maxAlive: rules.maxAlive) != nil {
                return
            }
        }
    }

    /// Whether `creature` aims at the player when no creature target wins:
    /// it is hostile to the player, or the player provoked it.
    private static func isPlayerCandidate(_ creature: Creature, relations: CreatureRelations) -> Bool {
        relations.playerRelation(creature.kind) == .hostile || creature.provoked
    }

    /// Chooses the target of the creature at `index` from positions at the
    /// end of the previous tick, and keeps its `lockedTargetId` current:
    /// 1. A living lock that is still hostile and within the holder's
    ///    lose-interest radius (Chebyshev between centers) wins.
    /// 2. Otherwise the nearest candidate within the detection radius wins:
    ///    the player if it is a candidate, and every living creature hostile
    ///    to the holder. On a tie the player wins, then the lower id. A
    ///    creature winner becomes the new lock.
    /// 3. Without a winner the creature aims at the player if it is a
    ///    candidate (its own chase rules decide whether it notices), else at
    ///    nothing.
    /// 4. Only melee biters aim at creatures; the rest aim as in rule 3.
    /// Each distance check against a creature candidate adds one to
    /// `evaluations`.
    private static func selectTarget(index: Int, creatures: inout [Creature], relations: CreatureRelations,
                                     characterCenter: CellPosition, evaluations: inout Int) -> Target {
        let holder = creatures[index]
        guard holder.alive else { return .none }
        let fallback: Target = isPlayerCandidate(holder, relations: relations) ? .player : .none
        let spec = species(for: holder.kind)
        guard spec.attackMode == .melee, spec.biteHitPoints > 0 else { return fallback }
        let center = holder.center

        if let lockedId = holder.lockedTargetId {
            if let lockedIndex = creatures.firstIndex(where: { $0.id == lockedId }), lockedIndex != index {
                let locked = creatures[lockedIndex]
                let distance = max(abs(locked.center.x - center.x), abs(locked.center.y - center.y))
                if locked.alive, relations.relation(holder.kind, locked.kind) == .hostile,
                   distance <= spec.loseInterestRadius {
                    return .creature(index: lockedIndex)
                }
            }
            creatures[index].lockedTargetId = nil
        }

        var nearest: (target: Target, distance: Int, id: UInt64)? = nil
        if fallback == .player {
            let distance = max(abs(characterCenter.x - center.x), abs(characterCenter.y - center.y))
            if distance <= spec.detectionRadius {
                nearest = (.player, distance, 0)
            }
        }
        for candidateIndex in creatures.indices where candidateIndex != index {
            let candidate = creatures[candidateIndex]
            guard candidate.alive, relations.relation(holder.kind, candidate.kind) == .hostile else { continue }
            evaluations += 1
            let distance = max(abs(candidate.center.x - center.x), abs(candidate.center.y - center.y))
            guard distance <= spec.detectionRadius else { continue }
            if let current = nearest {
                let closer = distance < current.distance
                let tieWin = distance == current.distance && current.target != .player && candidate.id < current.id
                guard closer || tieWin else { continue }
            }
            nearest = (.creature(index: candidateIndex), distance, candidate.id)
        }

        guard let winner = nearest else { return fallback }
        if case .creature(let winnerIndex) = winner.target {
            creatures[index].lockedTargetId = creatures[winnerIndex].id
        }
        return winner.target
    }

    /// Whether `cell` lies in `creature`'s living body or within `clearance`
    /// cells of it (Chebyshev); a clearance of 0 is the body alone.
    private static func bodyReaches(_ creature: Creature, _ cell: CellPosition, clearance: Int) -> Bool {
        guard clearance > 0 else { return creature.contains(cell) }
        for dy in -clearance...clearance {
            for dx in -clearance...clearance where creature.contains(CellPosition(x: cell.x + dx, y: cell.y + dy)) {
                return true
            }
        }
        return false
    }

    /// Writes a death's remains through the ordinary material command path
    /// (tick+1 paint commands, subject to the per-tick command truncation).
    private static func enqueueRemains<Cells: CreatureCells>(_ remains: [RemainsCell], simulation: inout Simulation,
                                                             cells: Cells, tick: UInt64) {
        guard !remains.isEmpty else { return }
        let (nextTick, overflow) = tick.addingReportingOverflow(1)
        guard !overflow else { return }
        for cell in remains where cells.acceptsWrite(at: cell.position, in: simulation) {
            try? simulation.enqueue(SimulationCommand(tick: nextTick, position: cell.position, material: cell.material))
        }
    }

    /// Spawns a creature of `kind` with its body's lower-left cell at
    /// `position`, unless `maxAlive` creatures are alive, the body leaves
    /// `bounds`, or it overlaps the character or a living creature. The id
    /// comes from `nextCreatureId`. Uses no RNG.
    /// - Returns: The new creature's id, or nil when the spawn is refused.
    @discardableResult
    static func requestSpawn(kind: Creature.Kind, at position: CellPosition, direction: Int = 1,
                             creatures: inout [Creature], nextCreatureId: inout UInt64,
                             character: FixtureCharacter, bounds: CellRect, maxAlive: Int) -> UInt64? {
        // Cap check: count alive creatures
        var aliveCount = 0
        for c in creatures where c.alive { aliveCount += 1 }
        guard aliveCount < maxAlive else { return nil }

        let speciesEntry = species(for: kind)

        // Bounds check per body rect against world extents
        for dy in 0..<speciesEntry.height {
            for dx in 0..<speciesEntry.width {
                let cell = CellPosition(x: position.x + dx, y: position.y + dy)
                guard cell.x >= bounds.minX && cell.x <= bounds.maxX &&
                      cell.y >= bounds.minY && cell.y <= bounds.maxY else { return nil }
            }
        }

        // Exclude character body overlap
        let characterBody = character.bodyCells
        for dy in 0..<speciesEntry.height {
            for dx in 0..<speciesEntry.width {
                let cell = CellPosition(x: position.x + dx, y: position.y + dy)
                if characterBody.contains(cell) { return nil }
            }
        }

        // Exclude overlap with existing alive creatures
        for existing in creatures where existing.alive {
            let existingSpecies = species(for: existing.kind)
            let overlap = position.x < existing.position.x + existingSpecies.width
                && existing.position.x < position.x + speciesEntry.width
                && position.y < existing.position.y + existingSpecies.height
                && existing.position.y < position.y + speciesEntry.height
            if overlap { return nil }
        }

        let id = nextCreatureId
        nextCreatureId &+= 1
        var c = Creature(id: id, kind: kind, position: position, direction: direction)
        c.movementStepper = MovementStepperFactory.stepper(for: speciesEntry)
        creatures.append(c)
        return id
    }

    /// Whether a blast of `radius` cells around `center` reaches any cell of
    /// the character body whose lower-left cell is `characterPosition`.
    static func blastReachesBody(center: CellPosition, radius: Int, characterPosition: CellPosition) -> Bool {
        let origin = characterPosition
        let dx = center.x - min(max(center.x, origin.x), origin.x + FixtureCharacter.width - 1)
        let dy = center.y - min(max(center.y, origin.y), origin.y + FixtureCharacter.height - 1)
        return dx * dx + dy * dy <= radius * radius
    }

    /// Folds `creatures` into an FNV-1a 64 digest (`fnv1aAppendWord`, one
    /// little-endian word per call):
    ///   - creature count (word)
    ///   - per creature, ascending id:
    ///     id (word), kind index (word), state index (word),
    ///     position.x (word, two's-complement Int64 bit pattern),
    ///     position.y (word, two's-complement Int64 bit pattern),
    ///     direction (word, two's-complement Int64 bit pattern),
    ///     health (word), armor (word),
    ///     damageCooldown (word), stateTicks (word), phase (word), movementPhase (word),
    ///     bitePauseRemaining (word), then its statuses (`appendStatuses`),
    ///     then, only for a creature that is provoked or holds a target lock,
    ///     the tag `0x5245_4C54` ("RELT"), provoked (1 or 0) and
    ///     lockedTargetId (0 for none; creature ids start at 1),
    ///     then, only for a living creature with a wand, `appendWandState`
    /// `packId` is not hashed: it is spawn data, fixed for the creature's life.
    /// `currentPath` and `pathGoal` are deliberately not hashed. They change
    /// future ticks only through positions, which are hashed; they are session
    /// state that a restore resets (`resetCreaturePathing()`).
    /// `patrolStep` is not hashed here either, although it changes future
    /// ticks through `direction`: it is always 0 in Cave Run, which has no
    /// territories, and in streamed runs `StreamedCreatures.appendCreatureDigest`
    /// folds it.
    static func appendCreatures(_ hash: UInt64, _ creatures: [Creature]) -> UInt64 {
        var digest = fnv1aAppendWord(hash, UInt64(creatures.count))
        for creature in creatures.sorted(by: { $0.id < $1.id }) {
            digest = fnv1aAppendWord(digest, creature.id)
            digest = fnv1aAppendWord(digest, UInt64(Creature.Kind.allCases.firstIndex(of: creature.kind) ?? 0))
            digest = fnv1aAppendWord(digest, UInt64(Creature.State.allCases.firstIndex(of: creature.state) ?? 0))
            // Signed fields are hashed via their two's-complement bit pattern so
            // negative coordinates and direction == -1 do not trap.
            digest = fnv1aAppendWord(digest, UInt64(bitPattern: Int64(creature.position.x)))
            digest = fnv1aAppendWord(digest, UInt64(bitPattern: Int64(creature.position.y)))
            digest = fnv1aAppendWord(digest, UInt64(bitPattern: Int64(creature.direction)))
            digest = fnv1aAppendWord(digest, UInt64(bitPattern: Int64(creature.health)))
            digest = fnv1aAppendWord(digest, UInt64(bitPattern: Int64(creature.armor)))
            // Fields that drive future ticks so replay equality cannot hold while
            // movement/damage diverges.
            digest = fnv1aAppendWord(digest, UInt64(bitPattern: Int64(creature.damageCooldown)))
            digest = fnv1aAppendWord(digest, UInt64(bitPattern: Int64(creature.stateTicks)))
            digest = fnv1aAppendWord(digest, UInt64(bitPattern: Int64(creature.phase)))
            digest = fnv1aAppendWord(digest, UInt64(bitPattern: Int64(creature.movementPhase)))
            digest = fnv1aAppendWord(digest, UInt64(bitPattern: Int64(creature.bitePauseRemaining)))
            digest = appendStatuses(digest, creature.statuses)
            if creature.provoked || creature.lockedTargetId != nil {
                digest = fnv1aAppendWord(digest, 0x5245_4C54)
                digest = fnv1aAppendWord(digest, creature.provoked ? 1 : 0)
                digest = fnv1aAppendWord(digest, creature.lockedTargetId ?? 0)
            }
            if creature.alive, let controller = creature.wandController {
                digest = appendWandState(digest, controller, windUpRemaining: creature.windUpRemaining)
            }
        }
        return digest
    }

    /// The tag `0x5741_4E44` ("WAND"), mana, cast state tag (idle 0, casting 1,
    /// recharging 2), spell index (0 unless casting), ticks left in that state
    /// (0 when idle), next slot, the cooldown count and each cooldown, the RNG
    /// state, then windUpRemaining. The modifier queue and pending aim offsets
    /// stay empty for creature loadouts; hash them if a creature wand ever
    /// holds modifiers.
    private static func appendWandState(_ hash: UInt64, _ controller: WandController,
                                        windUpRemaining: Int) -> UInt64 {
        let runtime = controller.saveRuntimeState()
        let cast: (tag: UInt64, spellIndex: Int, ticksLeft: Int) = switch runtime.castState {
        case .idle: (0, 0, 0)
        case .casting(let spellIndex, let delayRemaining): (1, spellIndex, delayRemaining)
        case .recharging(let remaining): (2, 0, remaining)
        }
        var digest = fnv1aAppendWord(hash, 0x5741_4E44)
        digest = fnv1aAppendWord(digest, UInt64(runtime.manaCurrent))
        digest = fnv1aAppendWord(digest, cast.tag)
        digest = fnv1aAppendWord(digest, UInt64(bitPattern: Int64(cast.spellIndex)))
        digest = fnv1aAppendWord(digest, UInt64(bitPattern: Int64(cast.ticksLeft)))
        digest = fnv1aAppendWord(digest, UInt64(bitPattern: Int64(runtime.nextSlotIndex)))
        digest = fnv1aAppendWord(digest, UInt64(runtime.cooldowns.count))
        for cooldown in runtime.cooldowns {
            digest = fnv1aAppendWord(digest, UInt64(cooldown))
        }
        digest = fnv1aAppendWord(digest, runtime.rngState)
        return fnv1aAppendWord(digest, UInt64(bitPattern: Int64(windUpRemaining)))
    }

    /// The status count, then four words per active status in rawValue order:
    /// status rawValue (word), remainingTicks (word, two's-complement),
    /// source rawValue (word), potency (word, two's-complement).
    static func appendStatuses(_ hash: UInt64, _ statuses: StatusSlots) -> UInt64 {
        var digest = fnv1aAppendWord(hash, UInt64(statuses.count))
        for status in CreatureStatus.allCases {
            if let effect = statuses[status] {
                digest = fnv1aAppendWord(digest, UInt64(effect.status.rawValue))
                digest = fnv1aAppendWord(digest, UInt64(bitPattern: Int64(effect.remainingTicks)))
                digest = fnv1aAppendWord(digest, UInt64(effect.source.rawValue))
                digest = fnv1aAppendWord(digest, UInt64(bitPattern: Int64(effect.potency)))
            }
        }
        return digest
    }
}
