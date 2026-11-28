/// Creature status effects with durations, sources, and deterministic ticks.
///
/// One slot per status case → max 7 concurrent, no overflow path. Stacking rule:
/// refresh, never stack — reapplying a status sets `remainingTicks = max(old,
/// new)` and `potency = max(old, new)`.
public enum CreatureStatus: UInt8, CaseIterable, Sendable {
    case burning = 0
    case wet = 1
    case frozen = 2
    case poisoned = 3
    case electrified = 4
    case stunned = 5
    case berserk = 6
}

/// Origin of a status application.
public enum StatusSource: UInt8, Sendable {
    case materialFire
    case materialLava
    case materialAcid
    case materialWater
    case materialIce
    case projectile
    case explosion
    case contact
    case spell
}

/// A single active status effect on a creature.
public struct StatusEffect: Equatable, Sendable {
    public let status: CreatureStatus
    public var remainingTicks: Int
    public let source: StatusSource
    public let potency: Int          // damage/tick for burning/poisoned; unused otherwise

    public init(status: CreatureStatus, remainingTicks: Int, source: StatusSource, potency: Int) {
        self.status = status
        self.remainingTicks = remainingTicks
        self.source = source
        self.potency = potency
    }
}

/// Fixed-capacity inline storage for up to 7 status effects — one slot per
/// `CreatureStatus.rawValue`. No heap allocation; indexed access is O(1).
public struct StatusSlots: Sendable {
    private var storage: (StatusEffect?, StatusEffect?, StatusEffect?, StatusEffect?,
                          StatusEffect?, StatusEffect?, StatusEffect?)

    public init() {
        storage = (nil, nil, nil, nil, nil, nil, nil)
    }

    /// Number of currently active statuses (non-nil slots).
    public var count: Int {
        var c = 0
        if storage.0 != nil { c += 1 }
        if storage.1 != nil { c += 1 }
        if storage.2 != nil { c += 1 }
        if storage.3 != nil { c += 1 }
        if storage.4 != nil { c += 1 }
        if storage.5 != nil { c += 1 }
        if storage.6 != nil { c += 1 }
        return c
    }

    /// Returns the effect at `status.rawValue`, or nil if absent.
    public subscript(_ status: CreatureStatus) -> StatusEffect? {
        get {
            switch status {
            case .burning: return storage.0
            case .wet: return storage.1
            case .frozen: return storage.2
            case .poisoned: return storage.3
            case .electrified: return storage.4
            case .stunned: return storage.5
            case .berserk: return storage.6
            }
        }
        set {
            switch status {
            case .burning: storage.0 = newValue
            case .wet: storage.1 = newValue
            case .frozen: storage.2 = newValue
            case .poisoned: storage.3 = newValue
            case .electrified: storage.4 = newValue
            case .stunned: storage.5 = newValue
            case .berserk: storage.6 = newValue
            }
        }
    }

    /// Apply/refresh a status using the refresh rule: `remainingTicks = max(old,
    /// new)`, `potency = max(old, new)`. No-op when slot is empty (sets it).
    public mutating func apply(_ effect: StatusEffect) {
        if let existing = self[effect.status] {
            self[effect.status] = StatusEffect(
                status: effect.status,
                remainingTicks: max(existing.remainingTicks, effect.remainingTicks),
                source: existing.source,   // keep original source on refresh
                potency: max(existing.potency, effect.potency)
            )
        } else {
            self[effect.status] = effect
        }
    }

    /// Removes the status at `status.rawValue`, if present.
    public mutating func remove(_ status: CreatureStatus) {
        self[status] = nil
    }

    /// Iterates active statuses in rawValue order.
    public func forEach(_ body: (CreatureStatus, StatusEffect) throws -> Void) rethrows {
        for status: CreatureStatus in CreatureStatus.allCases {
            if let effect = self[status] {
                try body(status, effect)
            }
        }
    }

    // Manual Equatable conformance since tuple of optionals doesn't auto-synthesize
    public static func == (lhs: StatusSlots, rhs: StatusSlots) -> Bool {
        lhs.storage.0 == rhs.storage.0 &&
        lhs.storage.1 == rhs.storage.1 &&
        lhs.storage.2 == rhs.storage.2 &&
        lhs.storage.3 == rhs.storage.3 &&
        lhs.storage.4 == rhs.storage.4 &&
        lhs.storage.5 == rhs.storage.5 &&
        lhs.storage.6 == rhs.storage.6
    }
}

/// Result of a status tick, consumed by `Creature.advance` after movement.
public struct StatusTickResult: Equatable, Sendable {
    /// Movement is blocked this tick (frozen or stunned).
    public var movementBlocked: Bool = false
    /// Attack is blocked this tick (frozen).
    public var attackBlocked: Bool = false
    /// Periodic damage by damage type (burning → .fire, poisoned → .poison).
    /// Applied via `applyPeriodicDamage` which skips status side effects.
    public var periodicDamageByType: [DamageType: Int] = [:]
}
