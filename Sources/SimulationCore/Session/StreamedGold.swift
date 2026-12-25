/// Gold of one streamed run: the total and the drops not yet collected.
/// Drops spread, fall, are reached and expire as Cave Run's gold pickups do.
struct StreamedGold: Equatable, Sendable {
    /// Horizontal offsets from the dead creature's center for drop k of a
    /// death, as Cave Run spreads them.
    private static let dropOffsets = [0, 1, -1, 2]

    /// Gold collected, saturating at `Int.max`.
    private(set) var total = 0
    /// Uncollected drops in ascending id order: gold only, at most
    /// `CaveRun.maxLivePickups`.
    private(set) var pickups: [PickupEntity] = []
    /// Id the next pickup gets.
    private(set) var nextPickupId: UInt64 = 1

    init() {}

    /// Saved gold, as the codec validated it.
    init(total: Int, pickups: [PickupEntity], nextPickupId: UInt64) {
        self.total = total
        self.pickups = pickups
        self.nextPickupId = nextPickupId
    }

    /// Chebyshev reach, in cells, for gold cells and pickups.
    static func collectRadius(of character: FixtureCharacter) -> Int {
        Int((1.0 * character.perkGoldMagnetMultiplier).rounded())
    }

    mutating func credit(_ amount: Int) {
        let (sum, overflow) = total.addingReportingOverflow(amount)
        total = overflow ? Int.max : sum
    }

    /// Appends the gold drops of `deaths`, which are in ascending creature id
    /// order, above each dead creature. Its other drops are discarded; they
    /// still take their place in the spread. Beyond `CaveRun.maxLivePickups`
    /// the oldest pickup goes first.
    mutating func spawnDrops(of deaths: [Creature], runSeed: UInt64, deathTick: UInt64) {
        let cells = StreamedWorld.worldCells
        for dead in deaths {
            let lootSeed = LootTable.seed(runSeed: runSeed, creatureId: dead.id, deathTick: deathTick)
            let drops = LootTable.drops(for: species(for: dead.kind), carriedFlask: dead.carriedFlask,
                                        seed: lootSeed)
            for (k, drop) in drops.enumerated() {
                guard case .gold(let amount) = drop, amount > 0 else { continue }
                let x = dead.center.x + Self.dropOffsets[k % Self.dropOffsets.count]
                let y = dead.position.y + dead.height
                if pickups.count >= CaveRun.maxLivePickups {
                    pickups.removeFirst()
                }
                let position = CellPosition(x: min(max(x, cells.minX), cells.maxX),
                                            y: min(max(y, cells.minY), cells.maxY))
                pickups.append(PickupEntity(id: nextPickupId, drop: drop, position: position))
                // Wraps as CaveRun's id add does; only a hand-made save at
                // UInt64.max reaches it.
                nextPickupId &+= 1
            }
        }
    }

    /// One tick of the pickups, in id order. Fall: one cell down when the cell
    /// below is inside the world, resident and does not block the character.
    /// Collect: within Chebyshev `radius` of `body` the amount is credited and
    /// the pickup removed. Age: removed when its lifetime ends, also while it
    /// holds still. `material` is nil when the cell is not resident; never
    /// `.empty` for that case.
    mutating func advancePickups(body: CellRect, radius: Int, material: (CellPosition) -> Material?) {
        let cells = StreamedWorld.worldCells
        var remaining: [PickupEntity] = []
        remaining.reserveCapacity(pickups.count)
        for var pickup in pickups {
            let below = CellPosition(x: pickup.position.x, y: pickup.position.y - 1)
            if cells.contains(below), let under = material(below), !under.blocksCharacter {
                pickup.position = below
            }
            let dx = max(body.minX - pickup.position.x, 0, pickup.position.x - body.maxX)
            let dy = max(body.minY - pickup.position.y, 0, pickup.position.y - body.maxY)
            if max(dx, dy) <= radius, case .gold(let amount) = pickup.drop {
                credit(amount)
                continue
            }
            pickup.remainingTicks -= 1
            if pickup.remainingTicks > 0 {
                remaining.append(pickup)
            }
        }
        pickups = remaining
    }
}
