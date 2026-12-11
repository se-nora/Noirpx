/// Potency due from the damaging statuses for one tick, read before their
/// durations count down. nil means the status is absent; a present status
/// reports its potency even when it is 0.
struct StatusPeriodicDamage: Equatable, Sendable {
    var fire: Int?
    var poison: Int?
}
