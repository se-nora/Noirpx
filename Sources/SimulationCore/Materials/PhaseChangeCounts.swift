/// How many applied actions carried each `PhaseChangeKind`. Fixed-size, so a
/// phased worker counts without allocating.
public struct PhaseChangeCounts: Equatable, Sendable {
    public private(set) var melted = 0
    public private(set) var frozen = 0
    public private(set) var boiled = 0
    public private(set) var condensed = 0
    public private(set) var hardened = 0
    public private(set) var quenched = 0

    public init() {}

    public subscript(kind: PhaseChangeKind) -> Int {
        switch kind {
        case .melted: melted
        case .frozen: frozen
        case .boiled: boiled
        case .condensed: condensed
        case .hardened: hardened
        case .quenched: quenched
        }
    }

    mutating func record(_ kind: PhaseChangeKind) {
        switch kind {
        case .melted: melted += 1
        case .frozen: frozen += 1
        case .boiled: boiled += 1
        case .condensed: condensed += 1
        case .hardened: hardened += 1
        case .quenched: quenched += 1
        }
    }

    mutating func add(_ other: PhaseChangeCounts) {
        melted += other.melted
        frozen += other.frozen
        boiled += other.boiled
        condensed += other.condensed
        hardened += other.hardened
        quenched += other.quenched
    }
}
