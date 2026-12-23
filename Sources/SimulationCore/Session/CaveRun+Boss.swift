/// The boss encounter in the world: `BossEncounter` decides, this carries it
/// out on the run's cells, creatures, pickups and player.
extension CaveRun {
    /// The level whose exit a boss guards.
    public static let bossLevel = 8
    /// What the boss leaves behind. The pickups neither expire nor get evicted.
    static let bossRewardDrops: [LootDrop] = [
        .gold(amount: 150),
        .wandPart(WandPart(partType: .core, tier: 2, partId: "facet-core"))
    ]

    /// Whether the level can be completed: true without a boss, else once it is defeated.
    public var exitIsOpen: Bool {
        guard let boss else { return true }
        return boss.status == .defeated
    }

    /// Whether a generated level must have a boss arena.
    static func requiresBossArena(level: Int, width: Int, height: Int, modifiers: RunModifiers) -> Bool {
        level == bossLevel && !modifiers.contains(.pacifist)
            && width >= BossArena.minimumWorldWidth && height >= BossArena.minimumWorldHeight
    }

    /// Whether an authored `width` x `height` world can hold `arena`: all of it
    /// inside, with its exit well's feet row on the exit band.
    public static func canAttachBoss(arena: BossArena, width: Int, height: Int) -> Bool {
        canAttachBoss(arena: arena,
                      extents: CaveWorldExtents(minX: 0, maxX: width - 1, minY: 0, maxY: height - 1))
    }

    private static func canAttachBoss(arena: BossArena, extents: CaveWorldExtents) -> Bool {
        arena.originX >= extents.minX && arena.originX <= extents.maxX + 1 - BossArena.width
            && arena.originY >= extents.minY && arena.originY <= extents.maxY + 1 - BossArena.height
            && arena.originY == extents.minY + extents.height / completionBandFraction - BossArena.wallThickness
    }

    /// Puts a waiting boss into a run whose cells already hold the arena.
    /// - Throws: `SimulationError.bossArenaPlacementFailed` unless the arena
    ///   lies inside the world's extents, with its exit well's feet row on the
    ///   exit band.
    public mutating func attachBoss(arena: BossArena) throws {
        guard Self.canAttachBoss(arena: arena, extents: world.extents) else {
            throw SimulationError.bossArenaPlacementFailed
        }
        boss = BossEncounter(arena: arena)
    }

    /// Headless tooling only: puts the player on the arena's main floor, two
    /// cells inside the door. False on a level without a boss.
    @discardableResult
    public mutating func placeCharacterInBossArena() -> Bool {
        guard let boss else { return false }
        character = FixtureCharacter(position: boss.arena.bodyOrigin(column: BossArena.wallThickness + 2,
                                                                     row: BossArena.mainFloorRow,
                                                                     bodyWidth: FixtureCharacter.width))
        kickReadyTick = 0
        reapplyActivePerks()
        character.levitationEnergy = character.effectiveMaxLevitationEnergy
        return true
    }

    /// Whether `pickup` is a boss reward the player has not collected yet.
    func isBossReward(_ pickup: PickupEntity) -> Bool {
        boss?.rewardPickupIds.contains(pickup.id) ?? false
    }

    /// Runs the encounter for one tick and carries out its results.
    mutating func advanceBoss() {
        guard var encounter = boss else { return }
        let result = encounter.advance(BossEncounter.TickInput(
            bodyOrigin: character.position,
            glassCannon: activePerks.contains(.glassCannon),
            shots: simulation.lastProjectilePaths.map {
                .init(projectileId: $0.projectileId, cells: $0.cells, damageBonus: $0.damageBonus, owner: $0.owner)
            },
            blasts: simulation.explosionDamageEvents,
            liveProjectileIds: Set(simulation.projectiles.map(\.id)),
            livingCreatureIds: Set(creatures.lazy.filter(\.alive).map(\.id))
        ))
        boss = encounter

        if result.didEngage {
            closeBossDoor(of: encounter.arena)
        }
        dismissCreatures(ids: result.dismissedAddIds)
        if result.didDefeat {
            // A player on the exit band completes the level on this tick and could
            // never fetch the reward, so what they can carry goes to them at once.
            let playerIsLeaving = character.position.y <= exitBandY
            var rewardIds: [UInt64] = []
            for drop in CaveRun.bossRewardDrops {
                if playerIsLeaving, collect(drop) { continue }
                rewardIds.append(appendPickup(drop, at: encounter.arena.rewardPosition))
            }
            boss?.rewardPickupIds = rewardIds
        }
        if let summon = result.summon {
            spawnBossAdds(summon)
        }
        damagePlayer(thousandths: result.playerDamage * 1000, cause: .creatureProjectile)
    }

    /// Walls the door up for good. The write is direct, so no command budget can
    /// drop it, and what stood in the door is gone.
    private mutating func closeBossDoor(of arena: BossArena) {
        let doorCells = arena.doorCells
        let door = Set(doorCells)
        dismissCreatures(ids: Set(creatures.lazy.filter { CaveRun.body(of: $0, touches: door) }.map(\.id)))
        simulation.sealCells(doorCells, with: .sanctuaryWall)
    }

    /// Whether a creature's body, dead or alive, covers one of `cells`.
    private static func body(of creature: Creature, touches cells: Set<CellPosition>) -> Bool {
        if let segments = creature.segmentedBody {
            return segments.allCells.contains(where: cells.contains)
        }
        let rect = CellRect(minX: creature.position.x, minY: creature.position.y,
                            maxX: creature.position.x + creature.width - 1,
                            maxY: creature.position.y + creature.height - 1)
        return cells.contains(where: rect.contains)
    }

    /// Takes creatures out of the run without loot, credit or remains, and
    /// clears every reference to them: a pack id and a locked target must name a
    /// creature that is there.
    mutating func dismissCreatures(ids: Set<UInt64>) {
        guard !ids.isEmpty else { return }
        creatures.removeAll { ids.contains($0.id) }
        for index in creatures.indices {
            if let packId = creatures[index].packId, ids.contains(packId) {
                creatures[index].packId = nil
            }
            if let targetId = creatures[index].lockedTargetId, ids.contains(targetId) {
                creatures[index].lockedTargetId = nil
            }
        }
        for id in ids {
            wormExcavationTotals[id] = nil
        }
    }

    /// Spawns the adds of a summon on the first free spots, facing the player.
    /// They come on top of the level's own creatures, so a full roster cannot
    /// keep them out.
    private mutating func spawnBossAdds(_ summon: BossEncounter.SummonRequest) {
        var spawnedIds: [UInt64] = []
        for spot in summon.spots where spawnedIds.count < summon.count && bossAddFits(at: spot) {
            if let id = CreatureTick.requestSpawn(kind: .bounder, at: spot,
                                                  direction: character.position.x < spot.x ? -1 : 1,
                                                  creatures: &creatures, nextCreatureId: &nextCreatureId,
                                                  character: character, bounds: worldCells,
                                                  maxAlive: maxAliveCreatures + BossEncounter.maxAdds) {
                spawnedIds.append(id)
            }
        }
        boss?.addIds += spawnedIds
    }

    /// Whether no cell under an add's body at `spot` blocks it.
    private func bossAddFits(at spot: CellPosition) -> Bool {
        (0..<BossArena.addBodySide).allSatisfy { dy in
            (0..<BossArena.addBodySide).allSatisfy { dx in
                !simulation.materialForGameplay(at: CellPosition(x: spot.x + dx, y: spot.y + dy)).blocksCharacter
            }
        }
    }

    /// Folds every saved value of the encounter into a session digest: a tag,
    /// the arena, status, health, position, stage (tag, then attack kind),
    /// stage ticks, pattern index, target (presence, then cell), flash ticks,
    /// add ids and reward pickup ids (count, then ids). Remembered projectile
    /// ids are not saved and stay out.
    static func appendBoss(_ initial: UInt64, _ boss: BossEncounter) -> UInt64 {
        var digest = fnv1aAppendWord(initial, 0x424F_5353) // "BOSS"
        func append(_ value: Int) {
            digest = fnv1aAppendWord(digest, UInt64(bitPattern: Int64(value)))
        }
        append(boss.arena.originX)
        append(boss.arena.originY)
        append(boss.arena.mirrored ? 1 : 0)
        append(Int(boss.status.rawValue))
        append(boss.health)
        append(boss.position.x)
        append(boss.position.y)
        switch boss.stage {
        case .recover:
            append(0)
        case .windup(let kind):
            append(1)
            append(Int(kind.rawValue))
        case .strike(let kind):
            append(2)
            append(Int(kind.rawValue))
        }
        append(boss.stageTicksRemaining)
        append(boss.patternIndex)
        append(boss.target == nil ? 0 : 1)
        if let target = boss.target {
            append(target.x)
            append(target.y)
        }
        append(boss.hitFlashTicksRemaining)
        for ids in [boss.addIds, boss.rewardPickupIds] {
            append(ids.count)
            for id in ids {
                digest = fnv1aAppendWord(digest, id)
            }
        }
        return digest
    }
}
