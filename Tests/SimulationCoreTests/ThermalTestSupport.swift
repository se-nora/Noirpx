@testable import SimulationCore

extension SplitMix64 {
    /// A value in `range`; the modulo bias does not matter for test data.
    mutating func nextInt(in range: ClosedRange<Int>) -> Int {
        range.lowerBound + Int(next() % UInt64(range.count))
    }
}

/// A rectangle of cells a heat exchange test looks at.
struct ThermalTestRegion {
    let x: ClosedRange<Int>
    let y: ClosedRange<Int>

    var positions: [CellPosition] { y.flatMap { row in x.map { CellPosition(x: $0, y: row) } } }
}

extension Simulation {
    func thermalEnergy(in region: ThermalTestRegion) -> Int {
        region.positions.reduce(0) {
            $0 + ThermalPhase.energy(of: material(at: $1), state: thermalUnchecked(at: $1))
        }
    }

    func materialCounts(in region: ThermalTestRegion) -> [Material: Int] {
        region.positions.reduce(into: [:]) { $0[material(at: $1), default: 0] += 1 }
    }

    mutating func runThermalExchange(ticks: Range<UInt64>, workerCount: Int = 1, activeChunks: ChunkRegion? = nil,
                                     exchangesWithAmbient: Bool = true) {
        for tick in ticks {
            runThermalExchangePass(tick: tick, workerCount: workerCount, activeChunks: activeChunks,
                                   exchangesWithAmbient: exchangesWithAmbient)
        }
    }
}

extension ThermalCellState {
    /// A fuel cell that was heated by `ignitionUnits`, the unit of
    /// `Combustion.ignitionThreshold`. Fuel has heat capacity 1.
    init(ignitionUnits: Int, isBurning: Bool = false, burnElapsed: UInt16 = 0, fireElapsed: UInt16 = 0,
         turnCount: UInt8 = 0) {
        self.init(temperature: Int16(ignitionUnits * ContactHeat.unit), isBurning: isBurning,
                  burnElapsed: burnElapsed, fireElapsed: fireElapsed, turnCount: turnCount)
    }

    /// The heat of a fuel cell in whole units of `Combustion.ignitionThreshold`,
    /// rounded: conduction moves a fraction of a unit a turn.
    var ignitionUnits: Int {
        Int((Double(temperature) / Double(ContactHeat.unit)).rounded())
    }
}

extension ThermalCellState {
    /// A flame of the given age with the full heat of a new one.
    static func flame(fireElapsed: UInt16) -> ThermalCellState {
        ThermalCellState(temperature: temperature(celsius: 770), fireElapsed: fireElapsed)
    }

    /// Whether this is steam boiled at 100 °C that has lost at most 1 °C since.
    var isFreshlyBoiledSteam: Bool {
        let boiling = ThermalCellState.temperature(celsius: 100)
        return (boiling - 16...boiling).contains(temperature)
    }
}

extension ThermalCellState {
    /// Energy fresh lava can give before it hardens: ten boils of water at 20 °C.
    static let freshLavaEnergy = 30_100
    /// Energy that boils one water cell at 20 °C.
    static let waterBoilPrice = 3_010
    /// Energy (capacity 4) at which lava has given its whole latent heat.
    private static let hardenedLavaEnergy = 39_020

    /// Lava that can still give `energy` before it hardens; at least 1.
    static func lava(energyAboveHardening energy: Int, burnElapsed: UInt16 = 0) -> ThermalCellState {
        let total = hardenedLavaEnergy + energy
        let hardening = Int(temperature(celsius: 700))
        let steps = max(hardening, total / 4)
        return ThermalCellState(temperature: Int16(steps), latentHeat: Int16(total - 4 * steps),
                                burnElapsed: burnElapsed)
    }

    /// Energy a lava cell in this state can still give before it hardens.
    var lavaEnergyAboveHardening: Int {
        4 * Int(temperature) + Int(latentHeat) - Self.hardenedLavaEnergy
    }
}
