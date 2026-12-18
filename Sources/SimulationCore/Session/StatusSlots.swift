/// Fixed-capacity inline storage for up to 7 status effects — one slot per
/// `CreatureStatus.rawValue`. No heap allocation; indexed access is O(1).
public struct StatusSlots: Equatable, Sendable {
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

    /// Ticks a creature or the player stays wet after touching water.
    static let waterWetTicks = 120

    /// Body contact with water: puts out burning, then applies wet through the
    /// refresh rule. The one water rule creatures and the player share.
    public mutating func applyWaterContact() {
        remove(.burning)
        apply(StatusEffect(status: .wet, remainingTicks: Self.waterWetTicks, source: .materialWater, potency: 0))
    }

    /// What `status` stops while it is present: movement and attack. The one
    /// blocking table creatures and the player share.
    public static func blocks(_ status: CreatureStatus) -> (movement: Bool, attack: Bool) {
        switch status {
        case .frozen: return (movement: true, attack: true)
        case .stunned: return (movement: true, attack: false)
        case .burning, .wet, .poisoned, .electrified, .berserk: return (movement: false, attack: false)
        }
    }

    /// Whether any present status blocks movement.
    public var movementBlocked: Bool {
        for status in CreatureStatus.allCases where self[status] != nil && Self.blocks(status).movement {
            return true
        }
        return false
    }

    /// Whether any present status blocks attacks.
    public var attackBlocked: Bool {
        for status in CreatureStatus.allCases where self[status] != nil && Self.blocks(status).attack {
            return true
        }
        return false
    }

    /// Reads the burning and poisoned potencies, then counts every duration down
    /// by one tick and removes the statuses that reach 0. A status with
    /// `remainingTicks <= 0` never expires. Does not allocate.
    mutating func tickDurations() -> StatusPeriodicDamage {
        // Read BEFORE decrementing, so the final tick (remainingTicks 1→0) still
        // deals its damage before the status expires.
        let periodic = StatusPeriodicDamage(fire: self[.burning]?.potency, poison: self[.poisoned]?.potency)
        for status in CreatureStatus.allCases {
            if var effect = self[status], effect.remainingTicks > 0 {
                effect.remainingTicks -= 1
                self[status] = effect.remainingTicks == 0 ? nil : effect
            }
        }
        return periodic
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