/// How a creature tick sees the world's cells: the material a creature walks
/// on, and whether a creature may write a cell (excavation, remains, a shot's
/// origin or a blast's centre). Passed by value, so it never holds the
/// simulation that the tick mutates.
protocol CreatureCells {
    /// The material a creature sees at `position`.
    func material(at position: CellPosition, in simulation: Simulation) -> Material
    /// Whether a creature may write `position`.
    func acceptsWrite(at position: CellPosition, in simulation: Simulation) -> Bool
}

/// A Cave Run's cells: every cell is loaded, so a creature sees the gameplay
/// material and may write anywhere.
struct CaveCreatureCells: CreatureCells {
    func material(at position: CellPosition, in simulation: Simulation) -> Material {
        simulation.materialForGameplay(at: position)
    }

    func acceptsWrite(at position: CellPosition, in simulation: Simulation) -> Bool {
        true
    }
}

/// A streamed world's cells: a cell outside the resident chunks reads as
/// `.sanctuaryWall`, which nothing walks into or digs, and refuses writes.
struct StreamedCreatureCells: CreatureCells {
    func material(at position: CellPosition, in simulation: Simulation) -> Material {
        simulation.isResident(ChunkPosition(cell: position)) ? simulation.materialForGameplay(at: position) : .sanctuaryWall
    }

    func acceptsWrite(at position: CellPosition, in simulation: Simulation) -> Bool {
        simulation.isResident(ChunkPosition(cell: position))
    }
}

/// One creature tick, shared by every run that holds creatures. The caller
/// owns the creature list, the counters in `State`, loot and the player's
/// damage; the tick moves and hurts creatures, kills and splits them, and
/// queues their excavation, shots, blasts and remains on the simulation.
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
    }

    /// The run's rules for one creature tick.
    struct Rules {
        /// The player's own projectile hits count a second time.
        var glassCannon: Bool
        /// Most living creatures; a split child past it is not spawned.
        var maxAlive: Int
        /// Most cells all worms may excavate.
        var maxGlobalExcavations: Int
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
    }

    /// Most cells one worm excavates in a tick.
    static let perWormPerTickCap = 3
    /// Most cells one worm excavates in its life.
    static let perWormTotalCap = 5000

    /// Advances every creature one tick: movement and material hazards,
    /// projectile and blast damage, charge dashes, ally healing, bites, deaths
    /// and split children, then excavation, creature shots and blasts, and
    /// remains of the dead. Reads `simulation`'s projectile paths and blast
    /// events of the completed tick and leaves them for the caller's player
    /// damage. Every write goes through `cells.acceptsWrite` first.
    ///
    /// - Parameters:
    ///   - bounds: Valid x coordinates for a creature's body and a charge dash.
    ///   - extents: Cells a split child's body and a death's remains must lie in.
    ///   - tick: The simulation's completed tick; writes are queued for `tick + 1`.
    static func advance<Cells: CreatureCells>(creatures: inout [Creature], state: inout State,
                                              simulation: inout Simulation, cells: Cells, rules: Rules,
                                              character: FixtureCharacter, bounds: ClosedRange<Int>,
                                              extents: CellRect, tick: UInt64) -> Outcome {
        var outcome = Outcome()
        func materialAt(_ pos: CellPosition) -> Material { cells.material(at: pos, in: simulation) }
        let characterBody = creatures.isEmpty ? [] : character.bodyCells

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
        let glassCannon = rules.glassCannon
        // Player damage from creature shots that newly crossed the character body.
        let playerBody = simulation.ownerBodyCells
        for path in simulation.lastProjectilePaths {
            var shooterId: UInt64? = nil
            if case .creature(let id, let kind) = path.owner {
                shooterId = id
                if !state.playerHitProjectileIds.contains(path.projectileId),
                   path.cells.contains(where: playerBody.contains) {
                    outcome.shotThousandths += species(for: kind).shotHitPoints * 1000
                    state.playerHitProjectileIds.append(path.projectileId)
                }
            }
            for creature in creatures where creature.alive && creature.id != shooterId {
                if creature.bodyCells.contains(where: path.cells.contains) {
                    projectileHitsByType[creature.id, default: [:]][path.damageType, default: 0] += 1
                    projectileDamageBonusByType[creature.id, default: [:]][path.damageType, default: 0] += path.damageBonus
                    if glassCannon && path.owner == .player {
                        playerHitsByType[creature.id, default: [:]][path.damageType, default: 0] += 1
                        playerDamageBonusByType[creature.id, default: [:]][path.damageType, default: 0] += path.damageBonus
                    }
                }
            }
        }

        // A shot that is gone cannot cross the body again.
        let liveProjectiles = simulation.projectiles
        state.playerHitProjectileIds.removeAll { id in !liveProjectiles.contains { $0.id == id } }

        let explosion = simulation.lastExplosionDamage
        var deathIndices: [Int] = []
        var pendingProjectiles: [Creature.ProjectileSpawn] = []
        var pendingExplosions: [Creature.ExplosionSpawn] = []
        // Excavation tracking for this tick (per worm) and persistent totals.
        var excavationTrackerThisTick: [UInt64: Int] = [:]
        var allExcavations: [(creatureId: UInt64, cells: [CellPosition])] = []

        // Iterate over all creatures to handle both advancement (for alive)
        // and death/split logic (for creatures that died this tick or were already dead).
        for index in creatures.indices {
            var creature = creatures[index]
            let wasAlive = creature.alive

            if creature.alive {
                let result = creature.advance(
                    bounds: bounds,
                    materialAt: materialAt,
                    characterPosition: character.position,
                    characterBody: characterBody
                )

                // Material-hazard damage (fire, acid, lava, etc.) applied inside creature.advance.
                if result.materialDamage > 0 {
                    let velocity = CellVelocity(dx: Int8(clamping: creature.velocity.x),
                                                dy: Int8(clamping: creature.velocity.y))
                    simulation.emitCreatureHurtAudio(creatureId: creature.id, position: creature.position,
                                                     damage: result.materialDamage, velocity: velocity, kind: creature.kind)
                }

                // Collect attack outputs from the creature.
                pendingProjectiles.append(contentsOf: result.projectileSpawns)
                pendingExplosions.append(contentsOf: result.explosionSpawns)

                // Collect burrower excavations.
                if let excavations = result.excavations, !excavations.isEmpty {
                    allExcavations.append((creature.id, excavations))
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

                if creature.alive, let explosion {
                    if explosionReachesCreature(dx: creature.center.x - explosion.center.x,
                                                dy: creature.center.y - explosion.center.y,
                                                radius: explosion.radius) {
                        let result = creature.applyDamage(explosion.power, type: explosion.damageType,
                                                          source: .explosion, statusSource: .explosion)
                        if result.healthDamage > 0 {
                            let velocity = CellVelocity(dx: Int8(clamping: creature.velocity.x),
                                                        dy: Int8(clamping: creature.velocity.y))
                            simulation.emitCreatureHurtAudio(creatureId: creature.id, position: creature.position,
                                                             damage: result.healthDamage, velocity: velocity, kind: creature.kind)
                        }
                        creature.hitFlashTicksRemaining = Creature.hitFlashDurationTicks
                    }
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
                        outcome.biteThousandths += multiplier * spec.biteHitPoints * 1000
                        creature.bitePauseRemaining = spec.bitePauseTicks
                    }
                }
            }

            // Death handling: runs for creatures that died this tick (wasAlive && !creature.alive)
            // or were already dead at start of tick (!wasAlive && !creature.alive).
            if !creature.alive {
                // Only process death effects once - use diedThisTick for creatures that died this tick,
                // and a separate flag for creatures that were already dead.
                // For manually killed creatures (tests), we process split on first advance call.
                let shouldProcessDeath = wasAlive || (creature.diedThisTick == false && creature.health <= 0)
                if shouldProcessDeath {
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
            }

            creatures[index] = creature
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
        for explosion in pendingExplosions where cells.acceptsWrite(at: explosion.center, in: simulation) {
            let input = ExplosionInput(center: explosion.center, radius: explosion.radius, power: explosion.power)
            simulation.pendingExplosions.append(input)
            outcome.queuedExplosions.append(input)
        }

        // Remains of the dead, in ascending id order. A claimed set keeps
        // same-tick deaths from painting the same cell.
        let characterCells = character.bodyCells
        var claimed: Set<CellPosition> = []
        for index in deathIndices.sorted(by: { creatures[$0].id < creatures[$1].id }) {
            let dead = creatures[index]
            outcome.deaths.append(dead)
            let remains = CreatureRemains.layout(species: species(for: dead.kind), origin: dead.position) { cell in
                guard cell.x >= extents.minX, cell.x <= extents.maxX,
                      cell.y >= extents.minY, cell.y <= extents.maxY else { return false }
                let material = cells.material(at: cell, in: simulation)
                guard material == .empty || Material.isPassThrough(material) else { return false }
                guard !characterCells.contains(cell), !claimed.contains(cell) else { return false }
                return !creatures.contains { $0.contains(cell) }
            }
            for cell in remains {
                claimed.insert(cell.position)
            }
            enqueueRemains(remains, simulation: &simulation, cells: cells, tick: tick)
            creatures[index].carriedFlask = nil
        }
        return outcome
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
    ///     bitePauseRemaining (word), then its statuses (`appendStatuses`)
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
        }
        return digest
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
