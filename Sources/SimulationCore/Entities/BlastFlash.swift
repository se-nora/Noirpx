/// Presentation-only blast flash sidecar. Excluded from SimulationSnapshot.digest.
/// Cell count is capped to prevent unbounded growth. Renderer computes age from
/// `snapshot.tick - blastFlash.tick` and fades over maxLifetimeTicks.
public struct BlastFlash: Equatable, Sendable {
    public static let maxCells = 128
    public static let maxLifetimeTicks: UInt64 = 12   // ~0.2s at 60fps; visible but brief

    public let cells: [CellPosition]
    public let tick: UInt64                  // creation tick; render-only

    public init(cells: [CellPosition], tick: UInt64) {
        self.cells = Array(cells.sorted { ($0.y, $0.x) < ($1.y, $1.x) }.prefix(Self.maxCells))
        self.tick = tick
    }
}