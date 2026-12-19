/// The player's hit points, outcome and damage causes, with the contact and
/// fall damage rules every run applies. Pure session state: no audio, no
/// clock, no world access; a run feeds it material counts and landings and
/// carries its own side effects (`CaveRun` its hurt and death sounds).
public struct PlayerVitals: Equatable, Sendable {
    public enum Outcome: Equatable, Sendable, CaseIterable {
        case playing
        case died
    }

    /// Cause of the player's death, set at the tick the outcome transitions to .died.
    public enum DamageCause: String, Equatable, Sendable, CaseIterable {
        case contact        // creature contact damage
        case explosion      // explosion damage
        case fire           // standing in fire
        case lava           // standing in lava
        case acid           // standing in acid
        case fallDamage     // fall damage on landing
        case fellBelowLimit // fell below the fall limit
        case fallingIce     // biome hazard: falling ice
        case creatureProjectile // creature-fired projectile
        case poison         // poisoned status damage

        public var displayName: String {
            switch self {
            case .contact: return "crawler contact"
            case .explosion: return "explosion"
            case .fire: return "fire"
            case .lava: return "lava"
            case .acid: return "acid"
            case .fallDamage: return "fall"
            case .fellBelowLimit: return "fell too far"
            case .fallingIce: return "falling ice"
            case .creatureProjectile: return "creature shot"
            case .poison: return "poison"
            }
        }

        /// Damage type of this cause: `.fire` for fire and lava, `.acid`,
        /// `.explosive`, `.poison`, and `.physical` for bites, shots, falls and
        /// falling ice. It names the hit and changes no amount. Exhaustive on
        /// purpose: a new cause must pick its type here.
        public var damageType: DamageType {
            switch self {
            case .fire, .lava: return .fire
            case .acid: return .acid
            case .explosion: return .explosive
            case .poison: return .poison
            case .contact, .fallDamage, .fellBelowLimit, .fallingIce, .creatureProjectile: return .physical
            }
        }
    }

    /// How much a run's damage is raised before it lands (glass cannon raises
    /// it by half). Killing is never scaled.
    enum DamageScale: Equatable, Sendable {
        case normal
        case halfAgain

        /// `thousandths` after the scale; half-again rounds up and saturates
        /// at `Int.max` on overflow.
        func scaled(_ thousandths: Int) -> Int {
            switch self {
            case .normal:
                return thousandths
            case .halfAgain:
                let (tripled, overflowed) = thousandths.multipliedReportingOverflow(by: 3)
                return overflowed ? Int.max : tripled / 2 + tripled % 2
            }
        }
    }

    /// Base player hit-point pool for a new run, before perks.
    public static let baseMaxHealth = 100

    /// Lava, acid and fire cells in the body, together, before lava and acid hurt.
    static let minDamagingCells = 2
    /// Per touching body cell and tick.
    static let lavaThousandthsPerCell = 142
    static let acidThousandthsPerCell = 236
    /// Per tick, however many fire cells touch.
    static let fireThousandthsPerTick = 33

    /// Longest fall, in cells, that does no damage. A flat jump (velocity 12
    /// quarter-cells/tick, gravity 1/tick) rises sum(12...1) / 4 = 19.5 cells, so
    /// landing from a jump on flat ground stays below this; the margin also
    /// covers short drops off ledges.
    static let safeFallCells = 24
    /// Cells fallen beyond `safeFallCells` per hit point.
    static let fallCellsPerHitPoint = 5
    /// Falls longer than this are very high: every further cell also costs
    /// `veryHighFallHitPointsPerCell`, so a fall that fits in a 512-cell level
    /// can still kill (a full `baseMaxHealth` pool at 254 cells).
    static let veryHighFallCells = 200
    static let veryHighFallHitPointsPerCell = 1

    /// Whole hit points shown for `thousandths`. Rounds up, so a living player never shows 0.
    static func displayHealth(thousandths: Int) -> Int { (thousandths + 999) / 1000 }

    /// Fall damage in hit points for `fallDistanceCells` accumulated cells
    /// (`FixtureCharacter.lastLandingFallDistance`). Pure so the curve is
    /// unit-testable. Impact velocity is not used.
    static func fallDamage(fallDistanceCells: Int) -> Int {
        max(0, fallDistanceCells - safeFallCells) / fallCellsPerHitPoint
            + max(0, fallDistanceCells - veryHighFallCells) * veryHighFallHitPointsPerCell
    }

    /// Counts the lava, acid and fire cells in the body rectangle at `origin`.
    /// `ChimeWarden.Hazard` has its own shield rule; the two are not unified.
    static func hazardCellCounts(origin: CellPosition,
                                 materialAt: (CellPosition) -> Material) -> (lava: Int, acid: Int, fire: Int) {
        var counts = (lava: 0, acid: 0, fire: 0)
        for y in origin.y..<(origin.y + FixtureCharacter.height) {
            for x in origin.x..<(origin.x + FixtureCharacter.width) {
                guard Simulation.coordinateBounds.contains(x), Simulation.coordinateBounds.contains(y) else { continue }
                switch materialAt(CellPosition(x: x, y: y)) {
                case .lava: counts.lava += 1
                case .acid: counts.acid += 1
                case .fire: counts.fire += 1
                default: break
                }
            }
        }
        return counts
    }

    /// Whether lava and acid in `cells` hurt: lava, acid and fire together reach
    /// `minDamagingCells`. Fire hurts from one cell regardless.
    static func contactIsDamaging(_ cells: (lava: Int, acid: Int, fire: Int)) -> Bool {
        cells.lava + cells.acid + cells.fire >= minDamagingCells
    }

    /// Player health in thousandths of a hit point, so damage below 1 HP
    /// accumulates exactly. The run ends exactly when it reaches 0.
    public internal(set) var healthThousandths: Int
    public internal(set) var outcome: Outcome = .playing
    /// Cause of death, set when outcome transitions to .died.
    public internal(set) var causeOfDeath: DamageCause? = nil
    /// Most recent damage source applied; set at each damage-application site.
    public internal(set) var lastDamageCause: DamageCause? = nil

    /// Whole hit points shown to the player.
    public var health: Int { Self.displayHealth(thousandths: healthThousandths) }

    public init(healthThousandths: Int = PlayerVitals.baseMaxHealth * 1000) {
        self.healthThousandths = healthThousandths
    }

    /// The only way health goes down, in thousandths of a hit point, raised by
    /// `scale`. Records the cause and dies at 0; does nothing for a zero
    /// amount or once dead. Callers keep their own immunity checks.
    mutating func damage(thousandths: Int, cause: DamageCause, scale: DamageScale = .normal) {
        guard thousandths > 0, outcome == .playing else { return }
        healthThousandths = max(healthThousandths - scale.scaled(thousandths), 0)
        lastDamageCause = cause
        if healthThousandths == 0 {
            kill(cause: cause)
        }
    }

    /// Raises health to `baseMaxHealth` and clears the last damage cause while
    /// playing and below it. Never lowers health and never revives.
    mutating func restoreFullHealth() {
        let full = Self.baseMaxHealth * 1000
        guard outcome == .playing, healthThousandths < full else { return }
        healthThousandths = full
        lastDamageCause = nil
    }

    /// Dies of `cause`; the first cause is final.
    mutating func kill(cause: DamageCause) {
        guard outcome == .playing else { return }
        lastDamageCause = cause
        causeOfDeath = cause
        outcome = .died
    }

    /// One tick of material contact for the body's `cells` (`hazardCellCounts`):
    /// lava then acid per cell once the contact is damaging, then fire flat
    /// whenever a fire cell touches. Each amount is raised by `scale` on its own.
    mutating func applyMaterialContact(_ cells: (lava: Int, acid: Int, fire: Int), scale: DamageScale = .normal) {
        if Self.contactIsDamaging(cells) {
            damage(thousandths: cells.lava * Self.lavaThousandthsPerCell, cause: .lava, scale: scale)
            damage(thousandths: cells.acid * Self.acidThousandthsPerCell, cause: .acid, scale: scale)
        }
        if cells.fire > 0 {
            damage(thousandths: Self.fireThousandthsPerTick, cause: .fire, scale: scale)
        }
    }

    /// Fall damage for a landing after `distanceCells` accumulated cells.
    mutating func applyFall(distanceCells: Int, scale: DamageScale = .normal) {
        damage(thousandths: Self.fallDamage(fallDistanceCells: distanceCells) * 1000, cause: .fallDamage,
               scale: scale)
    }

    /// Fall damage for `character`'s landing event, if it landed this tick.
    mutating func applyLanding(of character: FixtureCharacter, scale: DamageScale = .normal) {
        if character.landedThisTick {
            applyFall(distanceCells: character.lastLandingFallDistance, scale: scale)
        }
    }
}

/// FNV-1a 64-bit over one word: xor then multiply by prime, modulo 2^64.
/// Run digests fold their state one word per call, starting from 0.
func fnv1aAppendWord(_ hash: UInt64, _ word: UInt64) -> UInt64 {
    var h = hash ^ word
    h &*= 0x100000001b3
    return h
}
