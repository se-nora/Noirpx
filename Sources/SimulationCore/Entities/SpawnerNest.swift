import Foundation

/// A stationary nest that periodically spawns creatures.
public struct SpawnerNest: Equatable, Sendable {
    /// The kind of nest, determining base stats and resistances.
    public enum NestKind: String, Sendable, CaseIterable, Equatable {
        case organic
        case crystal
        case mechanical

        /// Base maximum health for this nest kind.
        public var baseMaxHealth: Int {
            switch self {
            case .organic: return 120
            case .crystal: return 180
            case .mechanical: return 200
            }
        }

        /// Size of the nest in cells (width × height).
        public var size: CellPosition {
            switch self {
            case .organic: return CellPosition(x: 3, y: 3)
            case .crystal: return CellPosition(x: 5, y: 5)
            case .mechanical: return CellPosition(x: 4, y: 4)
            }
        }

        /// Damage resistance per damage source. Values are flat reduction applied before health loss.
        public var damageResistance: [Creature.DamageSource: Int] {
            switch self {
            case .organic:
                return [
                    .material: 5,
                    .projectile: 0,
                    .explosion: 0,
                    .contact: 2
                ]
            case .crystal:
                return [
                    .material: 10,
                    .projectile: 5,
                    .explosion: 0,
                    .contact: 0
                ]
            case .mechanical:
                return [
                    .material: 0,
                    .projectile: 10,
                    .explosion: 25,
                    .contact: 5
                ]
            }
        }
    }

    /// Unique identifier for this nest.
    public let id: UInt64

    /// Position of the nest's minimum-x, minimum-y cell (bottom-left; y points up).
    public let position: CellPosition

    /// Size of the nest in cells (width × height).
    public let size: CellPosition

    /// The kind of nest.
    public let nestKind: NestKind

    /// Creatures this nest can spawn (subset of biome roster).
    public let roster: [CreatureRosterEntry]

    /// Ticks between spawn attempts.
    public let spawnIntervalTicks: Int

    /// Maximum number of creatures this nest can have alive simultaneously.
    public let maxAliveCreatures: Int

    /// Current health. When this reaches 0, the nest is destroyed.
    public private(set) var health: Int

    /// Maximum health (baseMaxHealth + any override).
    public let maxHealth: Int

    /// Ticks until the next spawn attempt. When this reaches 0, a spawn is attempted and the timer resets.
    public private(set) var spawnTimer: Int

    /// IDs of creatures currently alive that were spawned by this nest.
    public private(set) var aliveCreatureIds: Set<UInt64>

    /// Whether the nest has been destroyed (health reached 0).
    public private(set) var destroyed: Bool

    /// RNG state for deterministic spawn rolls.
    public private(set) var rngState: UInt64

    /// Creates a new spawner nest.
    ///
    /// - Parameters:
    ///   - id: Unique identifier for this nest.
    ///   - position: The minimum-x, minimum-y cell (bottom-left; y points up).
    ///   - nestKind: The kind of nest.
    ///   - roster: Creatures this nest can spawn.
    ///   - spawnIntervalTicks: Ticks between spawn attempts. Must be > 0.
    ///   - maxAliveCreatures: Maximum simultaneous alive creatures. Must be >= 0.
    ///   - initialSpawnTimer: Initial value for the spawn timer. Defaults to spawnIntervalTicks (full interval before first attempt). Clamped to [0, spawnIntervalTicks].
    ///   - maxHealthOverride: Optional override for maximum health. If nil, uses nestKind.baseMaxHealth.
    ///   - rngSeed: Initial RNG seed.
    public init(
        id: UInt64,
        position: CellPosition,
        nestKind: NestKind,
        roster: [CreatureRosterEntry],
        spawnIntervalTicks: Int,
        maxAliveCreatures: Int,
        initialSpawnTimer: Int? = nil,
        maxHealthOverride: Int? = nil,
        rngSeed: UInt64
    ) {
        precondition(spawnIntervalTicks > 0, "spawnIntervalTicks must be > 0")
        precondition(maxAliveCreatures >= 0, "maxAliveCreatures must be >= 0")
        let maxHealth = maxHealthOverride ?? nestKind.baseMaxHealth
        precondition(maxHealth > 0, "maxHealth must be > 0")

        self.id = id
        self.position = position
        self.size = nestKind.size
        self.nestKind = nestKind
        self.roster = roster
        self.spawnIntervalTicks = spawnIntervalTicks
        self.maxAliveCreatures = maxAliveCreatures

        let clampedTimer = max(0, initialSpawnTimer ?? spawnIntervalTicks)
        self.spawnTimer = clampedTimer

        self.health = maxHealth
        self.maxHealth = maxHealth
        self.destroyed = false
        self.aliveCreatureIds = []
        self.rngState = rngSeed
    }

    /// Advances the spawn timer by one tick.
    ///
    /// - Returns: `true` only on the 1→0 transition (i.e., when a spawn should be attempted this tick).
    @discardableResult
    public mutating func tickSpawnTimer() -> Bool {
        if spawnTimer == 1 {
            spawnTimer = 0
            return true
        } else if spawnTimer > 0 {
            spawnTimer -= 1
        }
        return false
    }

    /// Resets the spawn timer to the full interval.
    public mutating func resetSpawnTimer() {
        spawnTimer = spawnIntervalTicks
    }

    /// Advances the internal RNG by one step and returns the next value.
    public mutating func advanceRNG() -> UInt64 {
        var rng = SplitMix64(restoreState: rngState)
        let next = rng.next()
        rngState = rng.stateValue
        return next
    }

    /// Applies damage to the nest, accounting for damage resistance.
    ///
    /// - Parameters:
    ///   - amount: Raw damage amount.
    ///   - source: The damage source, used to look up resistance.
    /// - Returns: `true` only on the killing hit (health transitioned to 0).
    @discardableResult
    public mutating func applyDamage(_ amount: Int, source: Creature.DamageSource) -> Bool {
        guard !destroyed, amount > 0 else { return false }
        let resistance = nestKind.damageResistance[source] ?? 0
        let effective = max(0, amount - resistance)
        if effective >= health {
            health = 0
            destroyed = true
            return true
        }
        health -= effective
        return false
    }

    /// Adds a creature ID to the nest's tracked alive creatures.
    public mutating func addCreature(_ creatureId: UInt64) {
        aliveCreatureIds.insert(creatureId)
    }

    /// Removes a creature ID from the nest's tracked alive creatures.
    public mutating func removeCreature(_ creatureId: UInt64) {
        aliveCreatureIds.remove(creatureId)
    }
}
