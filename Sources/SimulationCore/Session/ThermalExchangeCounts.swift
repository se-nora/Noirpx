/// Work of the heat exchange pass since a simulation was made or loaded. A
/// diagnostic: no rule reads it, it is the same for every worker count, and it is
/// in no digest, snapshot or save.
public struct ThermalExchangeCounts: Equatable, Sendable {
    /// Tiles the owner examined because a warm bit was set in or beside them.
    public internal(set) var tilesScanned = 0
    /// Tiles with something to exchange, which a worker then visited.
    public internal(set) var tilesVisited = 0
    /// Transfers between two neighbouring cells.
    public internal(set) var exchanges = 0
    /// Transfers between a cell and its surroundings.
    public internal(set) var ambientExchanges = 0
    /// Phase changes the pass made; `Simulation.phaseChangeCounts` has the kinds.
    public internal(set) var phaseChanges = 0
    /// Tile visits that left an exchange for a later turn at the exchange cap.
    public internal(set) var exchangeCapHits = 0
    /// Tile visits that left a phase change for a later turn at its cap.
    public internal(set) var phaseChangeCapHits = 0

    public init() {}

    mutating func add(_ other: ThermalExchangeCounts) {
        tilesScanned += other.tilesScanned
        tilesVisited += other.tilesVisited
        exchanges += other.exchanges
        ambientExchanges += other.ambientExchanges
        phaseChanges += other.phaseChanges
        exchangeCapHits += other.exchangeCapHits
        phaseChangeCapHits += other.phaseChangeCapHits
    }
}
