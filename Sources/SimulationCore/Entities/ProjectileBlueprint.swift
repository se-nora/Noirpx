/// Immutable description of a castable spell projectile.
public struct ProjectileBlueprint: Equatable, Sendable {
    public let id: String                    // stable key, matches recipe id
    public let name: String                  // display name
    public let primaryMaterial: Material     // material placed on impact footprint
    public let secondaryMaterial: Material?  // optional trailing material (e.g. steam after fire)
    /// Flight distance in cells after which the projectile expires; `nil` =
    /// no range: it flies until it impacts or leaves the world. Projectiles
    /// have no range by default; set one only for spells designed around it.
    public var maxRange: Int?
    public let budgetPerTick: Int            // cells placed per simulation tick (1…8)
    public let cooldownTicks: UInt16         // ticks before spell can be cast again (0 = no cooldown)
    public let manaCost: UInt8               // 0…255 mana points (0 = free)
    public let flags: Flags                  // behavior modifiers
    public let footprint: SpellFootprint     // deterministic impact footprint
    public let gravityFactor: GravityFactor  // Q8 gravity per tick² (0 = none)
    public var speed: ProjectileSpeed        // Q8 cells per tick (256 = 1.0) — mutated by speed_up / heavy_shot modifiers
    public let explosionRadius: Int          // blast radius in cells (0 = no explosion), max 16
    public let explosionPower: Int           // blast power vs hardness (0 = none), max 500
    public let damageType: DamageType        // damage type for creature pipeline
    public var damageBonus: Int              // flat damage added to creature hits (default 0) — mutated by heavy_shot / damage_plus modifiers
    public var recoil: Int                   // character recoil impulse (default 0) — mutated by heavy_shot modifier
    /// When this projectile releases its payload; set by the trigger / timer /
    /// death modifiers. `nil` = no payload.
    public var payloadTrigger: PayloadTrigger?
    /// Registry id of the spell released as payload; attached by the wand when
    /// the carrier fires. Released only when `payloadTrigger` is set too.
    public var payloadBlueprintId: String?
    /// Stat modifiers the first payload is released with, applied in order over
    /// its registry blueprint.
    public var payloadModifiers: [StatModifier]
    /// Links after the first hop: `nestedPayloads[0]` is the trigger the first
    /// payload flies with and the payload it releases, and so on. Empty for a
    /// single-hop payload or none.
    public var nestedPayloads: [PayloadLink]

    /// Most payload hops a chain releases: a carrier releases its payload, and
    /// that payload releases one more.
    public static let maxPayloadDepth: UInt8 = 2

    /// Lifetime cap for a projectile without a range: the most ticks a
    /// `UInt16` lifetime holds (about 18 minutes at 60 Hz). Not a range — it
    /// only stops a projectile that never impacts (bouncing forever) from
    /// living for the whole run.
    public static let unrangedLifetimeTicks = Int(UInt16.max)

    /// Ticks a projectile of this blueprint lives: the time to fly `maxRange`
    /// cells at launch speed plus one tick, so the range clamp (not the
    /// lifetime) ends the flight at exactly `maxRange`; or
    /// `unrangedLifetimeTicks` without a range. Expiry is also the explosive
    /// fuse. A blueprint without speed cannot fly and gets no lifetime.
    public var lifetimeTicks: Int {
        guard speed > 0 else { return 0 }
        guard let range = maxRange else { return Self.unrangedLifetimeTicks }
        // Clamp before multiplying: `maxRange` is a `var` a modifier may set past the init bound.
        let cells = min(range, Self.unrangedLifetimeTicks)
        let speedQ8 = Int(speed)
        return min(Self.unrangedLifetimeTicks, (cells * 256 + speedQ8 - 1) / speedQ8 + 1)
    }

    public init(id: String,
                name: String,
                primaryMaterial: Material,
                secondaryMaterial: Material? = nil,
                maxRange: Int? = nil,
                budgetPerTick: Int = 3,
                cooldownTicks: UInt16 = 0,
                manaCost: UInt8 = 0,
                flags: Flags = [],
                footprint: SpellFootprint,
                gravityFactor: GravityFactor = 0,
                speed: ProjectileSpeed = 0,
                explosionRadius: Int = 0,
                explosionPower: Int = 0,
                damageType: DamageType = .physical,
                damageBonus: Int = 0,
                recoil: Int = 0,
                payloadTrigger: PayloadTrigger? = nil,
                payloadBlueprintId: String? = nil,
                payloadModifiers: [StatModifier] = [],
                nestedPayloads: [PayloadLink] = []) {
        precondition(maxRange.map { (1...Self.unrangedLifetimeTicks).contains($0) } ?? true,
                     "maxRange must be 1…\(Self.unrangedLifetimeTicks) cells when set")
        precondition(budgetPerTick >= 1 && budgetPerTick <= 8, "budgetPerTick must be 1…8")
        precondition(cooldownTicks <= UInt16.max, "cooldownTicks must fit in UInt16")
        precondition(manaCost <= UInt8.max, "manaCost must fit in UInt8")
        precondition(explosionRadius >= 0 && explosionRadius <= 16, "explosionRadius must be 0…16")
        precondition(explosionPower >= 0 && explosionPower <= 500, "explosionPower must be 0…500")
        if secondaryMaterial != nil {
            precondition(flags.contains(.leavesTrail), "secondaryMaterial requires .leavesTrail flag")
        }
        self.id = id
        self.name = name
        self.primaryMaterial = primaryMaterial
        self.secondaryMaterial = secondaryMaterial
        self.maxRange = maxRange
        self.budgetPerTick = budgetPerTick
        self.cooldownTicks = cooldownTicks
        self.manaCost = manaCost
        self.flags = flags
        self.footprint = footprint
        self.gravityFactor = gravityFactor
        self.speed = speed
        self.explosionRadius = explosionRadius
        self.explosionPower = explosionPower
        self.damageType = damageType
        self.damageBonus = damageBonus
        self.recoil = recoil
        self.payloadTrigger = payloadTrigger
        self.payloadBlueprintId = payloadBlueprintId
        self.payloadModifiers = payloadModifiers
        self.nestedPayloads = nestedPayloads
    }

    public struct Flags: OptionSet, Sendable {
        public let rawValue: UInt8
        public init(rawValue: UInt8) { self.rawValue = rawValue }
        public static let piercing      = Flags(rawValue: 1 << 0)  // passes through non-solid
        public static let explosive     = Flags(rawValue: 1 << 1)  // triggers explosion on impact
        public static let leavesTrail   = Flags(rawValue: 1 << 2)  // places secondaryMaterial along path
        public static let homing        = Flags(rawValue: 1 << 3)  // future: adjusts ray toward nearest target
        public static let isModifier    = Flags(rawValue: 1 << 4)  // marks modifier spells (double cast, speed up, heavy shot)
        public static let digging       = Flags(rawValue: 1 << 5)  // removes soft materials along path, stops at rock
        public static let bounce        = Flags(rawValue: 1 << 6)  // reflects off solid cells instead of stopping
        public static let friendlyFire  = Flags(rawValue: 1 << 7)  // may hit the casting character / own projectiles
    }
}