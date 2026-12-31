/// Thermal data attached to one occupied material cell. `.zero` is a cell at
/// rest at 20 °C; it is an ordinary value, not a request for a material's start
/// state.
///
/// The two-byte fields come first: 12 bytes per cell without padding.
public struct ThermalCellState: Equatable, Sendable {
    /// Temperature relative to 20 °C, in 1/16 °C: 0 is 20 °C, 16 is 21 °C.
    public var temperature: Int16
    /// Energy the temperature does not show, in the unit heat capacity times
    /// temperature step: progress of a phase change (positive toward melting and
    /// boiling, negative toward freezing and condensing), or a remainder smaller
    /// than one temperature step.
    public var latentHeat: Int16
    public var burnElapsed: UInt16
    public var fireElapsed: UInt16
    public var steamDragPhase: UInt16
    public var isBurning: Bool
    /// Turns counted by a material that acts on a count of its own turns (slime,
    /// magic liquid); always below `MaterialBehavior.turnCountLimit`, so 0 for
    /// every other material.
    public var turnCount: UInt8

    public init(temperature: Int16 = 0, latentHeat: Int16 = 0, isBurning: Bool = false,
                burnElapsed: UInt16 = 0, fireElapsed: UInt16 = 0, steamDragPhase: UInt16 = 0,
                turnCount: UInt8 = 0) {
        self.temperature = temperature
        self.latentHeat = latentHeat
        self.burnElapsed = burnElapsed
        self.fireElapsed = fireElapsed
        self.steamDragPhase = steamDragPhase
        self.isBurning = isBurning
        self.turnCount = turnCount
    }

    public static let zero = ThermalCellState()

    /// The cell's temperature in °C. Exact, since a step is 1/16 °C.
    public var temperatureCelsius: Double { 20 + Double(temperature) / 16 }

    /// The stored temperature of `celsius` whole degrees.
    @inline(__always)
    static func temperature(celsius: Int) -> Int16 { Int16((celsius - 20) * 16) }

    /// Whether the cell has nothing to exchange with surroundings at `ambient`.
    @inline(__always)
    func isAtRest(ambient: Int16) -> Bool { temperature == ambient && latentHeat == 0 }

    /// The bytes every world digest hashes for this cell: 10, two-byte fields
    /// little-endian. `steamDragPhase` is left out.
    @inline(__always)
    func forEachDigestedByte(_ body: (UInt8) -> Void) {
        func word(_ value: UInt16) {
            body(UInt8(truncatingIfNeeded: value))
            body(UInt8(truncatingIfNeeded: value >> 8))
        }
        body(isBurning ? 1 : 0)
        word(burnElapsed)
        word(fireElapsed)
        word(UInt16(bitPattern: temperature))
        word(UInt16(bitPattern: latentHeat))
        body(turnCount)
    }
}
