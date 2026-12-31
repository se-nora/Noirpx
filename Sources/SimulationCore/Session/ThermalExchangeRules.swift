/// Constants and transfer formulas of the heat exchange pass, shared by the
/// owner's scan (does anything move?) and the units (move it), so the two cannot
/// disagree. Integer only.
enum ThermalExchangeRules {
    /// A tile gets one turn every this many ticks: one tile colour per tick.
    static let ticksPerTurn = 4
    /// Most transfers between neighbouring cells in one tile's turn.
    static let exchangesPerTile = 512
    /// Most phase changes in one tile's turn.
    static let phaseChangesPerTile = 128
    /// Most energy in one transfer.
    static let largestTransfer = 64
    /// The part of an energy difference two neighbours pass on in a turn. Fewer
    /// temperature steps than this off ambient, a cell passes nothing to a
    /// neighbour at rest that has the smallest capacity, 1.
    static let transferDivisor = 8
    /// Rows by which a tile's first row moves on each turn. The exchange cap
    /// covers this many full rows (32 cells with two pairs each), so a capped
    /// tile reaches every row within four turns.
    static let rowsPerRotation = 8

    /// Energy from cell `a` to its neighbour `b` in a turn; negative when `b` is
    /// the warmer one. Each temperature counts from its own cell's ambient, so
    /// two cells at rest in places with different ambients exchange nothing.
    /// Condensing steam beside something hot is the exception: see `reheatTransfer`.
    @inline(__always)
    static func pairTransfer(_ a: ThermalCellState, _ aRow: ThermalProperties, ambient aAmbient: Int16,
                             _ b: ThermalCellState, _ bRow: ThermalProperties, ambient bAmbient: Int16) -> Int {
        if b.latentHeat < 0, let amount = reheatTransfer(to: b, bRow, from: a, aRow) { return amount }
        if a.latentHeat < 0, let amount = reheatTransfer(to: a, aRow, from: b, bRow) { return -amount }
        let difference = (Int(a.temperature) - Int(aAmbient)) - (Int(b.temperature) - Int(bAmbient))
        guard difference != 0 else { return 0 }
        let rate = min(largestTransfer, Int(min(aRow.conductivity, bRow.conductivity)))
        let amount = min(rate, abs(difference) * Int(min(aRow.heatCapacity, bRow.heatCapacity)) / transferDivisor)
        return difference > 0 ? amount : -amount
    }

    /// Energy that steam which has begun to condense takes from a neighbour hotter
    /// than the condensation point: the latent heat it lost, at the largest rate
    /// instead of the low one of a vapour. nil for any other pair.
    ///
    /// Without it steam trapped beside lava condenses, and the lava's touch boils
    /// that water on its next turn, again and again. Steam next to steam keeps the
    /// low rate, so a cloud still condenses from its cool side.
    @inline(__always)
    private static func reheatTransfer(to vapour: ThermalCellState, _ vapourRow: ThermalProperties,
                                       from source: ThermalCellState, _ sourceRow: ThermalProperties) -> Int? {
        guard let edge = vapourRow.cooling, edge.kind == .condensed, source.temperature > edge.temperature,
              sourceRow.cooling?.kind != .condensed else { return nil }
        let excess = Int(source.temperature) - Int(edge.temperature)
        let capacity = Int(min(vapourRow.heatCapacity, sourceRow.heatCapacity))
        return min(largestTransfer, -Int(vapour.latentHeat), max(1, excess * capacity / transferDivisor))
    }

    /// Whether the cell is alight: combustion keeps up its heat, so it gives to
    /// neighbours for free and takes no part in the exchange with its surroundings.
    @inline(__always)
    static func isAlight(_ state: ThermalCellState, _ row: ThermalProperties) -> Bool {
        state.isBurning || row.isFlame
    }

    /// Energy the cell gains from its surroundings in a turn: its own loss plus
    /// one transfer for each of its `openFaces` to empty cells, never past the
    /// ambient temperature. A remainder below one temperature step at ambient
    /// goes too, so the cell comes to rest. A cell with neither a loss of its own
    /// nor an open face gives its last energy, which a neighbour of the smallest
    /// capacity would not take, one unit a turn.
    @inline(__always)
    static func ambientTransfer(_ state: ThermalCellState, _ row: ThermalProperties, ambient: Int16,
                                openFaces: Int, emptyConductivity: UInt8) -> Int {
        guard !isAlight(state, row) else { return 0 }
        let capacity = Int(row.heatCapacity)
        let difference = Int(state.temperature) - Int(ambient)
        guard row.ambientLoss > 0 || openFaces > 0 else {
            let excess = capacity * difference + Int(state.latentHeat)
            return abs(excess) < transferDivisor * capacity ? -excess.signum() : 0
        }
        guard difference != 0 else {
            let remainder = Int(state.latentHeat)
            return abs(remainder) < capacity ? -remainder : 0
        }
        let excess = abs(difference) * capacity
        let own = row.ambientLoss == 0 ? 0 : min(Int(row.ambientLoss), max(1, excess >> 6))
        let face = min(Int(min(row.conductivity, emptyConductivity)), max(1, excess >> 3))
        let amount = min(excess, largestTransfer, own + openFaces * face)
        return difference > 0 ? -amount : amount
    }

    /// The row a unit visits at `step` 0...31 of its turn, and whether it goes
    /// through columns right to left. The start moves on by `rowsPerRotation`
    /// rows a turn. The direction flips on every turn and once more after each
    /// round, so each start row is used in both directions.
    @inline(__always)
    static func row(atStep step: Int, turn: UInt64) -> Int {
        let block = Int(turn & 3) * rowsPerRotation
        return isReversed(turn: turn)
            ? (block + rowsPerRotation - 1 - step) & (PhasedChunkTable.tileSize - 1)
            : (block + step) & (PhasedChunkTable.tileSize - 1)
    }

    @inline(__always)
    static func isReversed(turn: UInt64) -> Bool { ((turn >> 2) ^ turn) & 1 == 1 }
}
