/// How one material stores heat, passes it on and changes phase: plain values
/// only. The default value is the row of rock, soil, metal and glass.
///
/// Units: a temperature is `ThermalCellState.temperature` (1/16 °C relative to
/// 20 °C). An energy unit is heat capacity times one temperature step. A turn is
/// one visit by the heat exchange pass, every fourth tick.
struct ThermalProperties: Equatable, Sendable {
    /// One phase change by temperature. The temperature stays at the edge until
    /// the latent heat has flowed.
    struct PhaseEdge: Equatable, Sendable {
        let product: Material
        let kind: PhaseChangeKind
        /// Temperature at which the latent heat flows.
        let temperature: Int16
        /// Energy the whole change takes (warming) or gives (cooling).
        let latentHeat: Int16
        /// Non-nil when a cooling change starts at the edge only beside its own
        /// product: without one the material cools on to this temperature first.
        var unnucleatedTemperature: Int16? = nil
    }

    /// Energy units per temperature step; 0 only for an empty cell, which stores no heat.
    var heatCapacity: UInt8 = 2
    /// Most energy one face passes in a turn.
    var conductivity: UInt8 = 2
    /// Most energy the cell itself gives to or takes from its surroundings in a
    /// turn, on top of its faces to empty cells.
    var ambientLoss: UInt8 = 64
    /// A flame: like a burning cell it gives heat without losing any.
    var isFlame = false
    /// Temperature of a freshly placed cell; see `startState`.
    var startTemperature: Int16? = nil
    /// Added to capacity times temperature, so that a phase change leaves
    /// `ThermalPhase.energy(of:state:)` unchanged.
    var phaseOffset: Int32 = 0
    /// The change on warming.
    var warming: PhaseEdge? = nil
    /// The change on cooling.
    var cooling: PhaseEdge? = nil
}

extension ThermalProperties {
    /// The state of a freshly placed cell in surroundings at `ambient`: the
    /// material's own start temperature, or the ambient one when it has none.
    ///
    /// A material that would start colder than its surroundings although it is
    /// stable at their temperature starts at that temperature: ice is at -5 °C in
    /// a cave of -5 °C, and at -20 °C where it melts.
    @inline(__always)
    func startState(ambient: Int16) -> ThermalCellState {
        guard let startTemperature, startTemperature >= ambient || !isStable(at: ambient) else {
            return ThermalCellState(temperature: ambient)
        }
        return ThermalCellState(temperature: startTemperature)
    }

    /// Whether a cell at `temperature` keeps its phase and carries no latent heat.
    @inline(__always)
    func isStable(at temperature: Int16) -> Bool {
        if let warming, temperature >= warming.temperature { return false }
        if let cooling, temperature <= cooling.temperature { return false }
        return true
    }

    /// Whether a solid of this kind turns liquid by itself in surroundings at `ambient`.
    func melts(at ambient: Int16) -> Bool {
        guard let warming, warming.kind == .melted else { return false }
        return ambient >= warming.temperature
    }

    /// An empty cell: it stores no heat, and a face to it passes at most one unit.
    @inline(__always)
    static var empty: ThermalProperties {
        ThermalProperties(heatCapacity: 0, conductivity: 1, ambientLoss: 0)
    }

    /// A flammable material. Its own cooling belongs to its material turn, so it
    /// has no ambient loss here.
    @inline(__always)
    static var fuel: ThermalProperties {
        ThermalProperties(heatCapacity: 1, conductivity: 4, ambientLoss: 0)
    }

    @inline(__always)
    static var fire: ThermalProperties {
        ThermalProperties(heatCapacity: 1, conductivity: 4, ambientLoss: 0, isFlame: true,
                          startTemperature: ThermalCellState.temperature(celsius: 770))
    }

    @inline(__always)
    static var ice: ThermalProperties {
        ThermalProperties(heatCapacity: 1, conductivity: 64, ambientLoss: 0,
                          startTemperature: ThermalCellState.temperature(celsius: -20),
                          warming: PhaseEdge(product: .water, kind: .melted,
                                             temperature: ThermalCellState.temperature(celsius: 0), latentHeat: 1_280))
    }

    @inline(__always)
    static var water: ThermalProperties {
        ThermalProperties(heatCapacity: 2, conductivity: 64, ambientLoss: 2, phaseOffset: 1_600,
                          warming: PhaseEdge(product: .steam, kind: .boiled,
                                             temperature: ThermalCellState.temperature(celsius: 100), latentHeat: 450),
                          cooling: PhaseEdge(product: .ice, kind: .frozen,
                                             temperature: ThermalCellState.temperature(celsius: 0), latentHeat: 1_280,
                                             unnucleatedTemperature: ThermalCellState.temperature(celsius: -10)))
    }

    /// Painted steam starts at 250 °C; steam boiled from water starts at 100 °C.
    @inline(__always)
    static var steam: ThermalProperties {
        ThermalProperties(heatCapacity: 1, conductivity: 1, ambientLoss: 8,
                          startTemperature: ThermalCellState.temperature(celsius: 250), phaseOffset: 3_330,
                          cooling: PhaseEdge(product: .water, kind: .condensed,
                                             temperature: ThermalCellState.temperature(celsius: 100), latentHeat: 450))
    }

    /// Lava hardens to rock; rock does not melt.
    @inline(__always)
    static var lava: ThermalProperties {
        ThermalProperties(heatCapacity: 4, conductivity: 64, ambientLoss: 1,
                          startTemperature: ThermalCellState.temperature(celsius: 1_100), phaseOffset: -17_260,
                          cooling: PhaseEdge(product: .solid, kind: .hardened,
                                             temperature: ThermalCellState.temperature(celsius: 700), latentHeat: 4_500))
    }

    /// Permafrost melts to water; water does not freeze back to permafrost. It
    /// conducts like ice and has no loss of its own: with the loss of rock it
    /// would never reach its melting point beside hot rock or hot water.
    @inline(__always)
    static var permafrost: ThermalProperties {
        ThermalProperties(heatCapacity: 2, conductivity: 64, ambientLoss: 0, phaseOffset: 320,
                          warming: PhaseEdge(product: .water, kind: .melted,
                                             temperature: ThermalCellState.temperature(celsius: 60), latentHeat: 1_280))
    }
}
