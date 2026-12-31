/// One tile's turn in the heat exchange pass. It owns the pairs from each of its
/// cells to the right and upper neighbour, so it writes its own tile, the first
/// column of the tile to its right and the first row of the tile above. Tiles of
/// one colour stay out of each other's cells, so units run in any order.
struct ThermalExchangeUnit {
    /// Which tile of the unit a cell lies in.
    enum Side: UInt8 {
        case own, right, upper
    }

    /// A tile's cells inside its chunk's arrays: `row * chunkSize + column` from here.
    struct TileCells {
        let cells: UnsafeMutablePointer<Material>
        let thermalStates: UnsafeMutablePointer<ThermalCellState>
        let ambient: Int16
    }

    /// One phase change for the owner to apply to the chunk's metadata.
    struct MaterialChange {
        let side: Side
        /// Column and row within its tile.
        let column: UInt8
        let row: UInt8
        let previous: Material
        let material: Material
    }

    struct Result {
        var counts = ThermalExchangeCounts()
        var phaseChanges = PhaseChangeCounts()
        /// Warm rows of the own tile, and those newly warm in the other two.
        var ownRows: UInt32 = 0
        var rightRows: UInt32 = 0
        var upperRows: UInt32 = 0
        var changedOwn = false
        var changedRight = false
        var changedUpper = false
        var materialChangeCount = 0
    }

    let window: ThermalExchangeWindow
    let own: TileCells
    /// nil when the tile is missing, inactive or not entered this turn.
    let right: TileCells?
    let upper: TileCells?
    /// Warm rows at the start of the turn.
    let ownRows: UInt32
    let rightRows: UInt32
    let upperRows: UInt32
    /// Room for `ThermalExchangeRules.phaseChangesPerTile` changes.
    let materialChanges: UnsafeMutablePointer<MaterialChange>
    let result: UnsafeMutablePointer<Result>

    private struct Cell {
        let materials: UnsafeMutablePointer<Material>
        let thermalState: UnsafeMutablePointer<ThermalCellState>
        let ambient: Int16
        let windowIndex: Int
        let side: Side
        let column: Int
        let row: Int
    }

    @inline(__always)
    private func cell(in tile: TileCells, _ side: Side, column: Int, row: Int) -> Cell {
        let offset = row * SimulationGrid.chunkSize + column
        let tileSize = PhasedChunkTable.tileSize
        return Cell(materials: tile.cells + offset, thermalState: tile.thermalStates + offset, ambient: tile.ambient,
                    windowIndex: ThermalExchangeWindow.index(x: side == .right ? tileSize : column,
                                                             y: side == .upper ? tileSize : row),
                    side: side, column: column, row: row)
    }

    /// Whether row `row` can hold a warm cell or lies beside one that the
    /// row's pairs reach.
    @inline(__always)
    static func visits(row: Int, ownRows: UInt32, rightRows: UInt32, upperRows: UInt32) -> Bool {
        let bit = UInt32(1) << UInt32(row)
        if (ownRows | rightRows) & bit != 0 { return true }
        return row == PhasedChunkTable.tileSize - 1 ? upperRows & 1 != 0 : ownRows & (bit << 1) != 0
    }

    func run(turn: UInt64, exchangesWithAmbient: Bool, rows: UnsafePointer<ThermalProperties>) {
        var result = Result()
        result.ownRows = ownRows
        result.rightRows = rightRows
        result.upperRows = upperRows
        let last = PhasedChunkTable.tileSize - 1
        let isReversed = ThermalExchangeRules.isReversed(turn: turn)
        for step in 0...last {
            let row = ThermalExchangeRules.row(atStep: step, turn: turn)
            guard Self.visits(row: row, ownRows: result.ownRows, rightRows: result.rightRows,
                              upperRows: result.upperRows) else { continue }
            for columnStep in 0...last {
                let column = isReversed ? last - columnStep : columnStep
                let cell = cell(in: own, .own, column: column, row: row)
                guard cell.materials.pointee != .empty else { continue }
                startNucleation(cell, rows, &result)
                if column < last {
                    exchange(cell, self.cell(in: own, .own, column: column + 1, row: row), rows, &result)
                } else if let right {
                    exchange(cell, self.cell(in: right, .right, column: 0, row: row), rows, &result)
                }
                if row < last {
                    exchange(cell, self.cell(in: own, .own, column: column, row: row + 1), rows, &result)
                } else if let upper {
                    exchange(cell, self.cell(in: upper, .upper, column: column, row: 0), rows, &result)
                }
                if exchangesWithAmbient {
                    exchangeWithAmbient(cell, rows, &result)
                }
            }
        }
        self.result.initialize(to: result)
    }

    /// Water off rest and already colder than 0 °C starts to freeze once ice
    /// touches it, before it passes on any heat. Water at rest below 0 °C is
    /// started by the ice's own turn (`IceBehavior`).
    @inline(__always)
    private func startNucleation(_ cell: Cell, _ rows: UnsafePointer<ThermalProperties>, _ result: inout Result) {
        let row = rows[Int(cell.materials.pointee.rawValue)]
        guard window.startsNucleation(at: cell.windowIndex, cell.thermalState.pointee, row),
              let outcome = ThermalPhase.outcome(adding: 0, to: cell.materials.pointee,
                                                 state: cell.thermalState.pointee, nucleated: true, rows: rows),
              admitsPhaseChanges(outcome.changeCount, &result) else { return }
        store(outcome, in: cell, &result)
    }

    /// Moves heat between two neighbours: what one gives, the other gets. A cell
    /// that is alight gives without losing. If either cell cannot take its part,
    /// both keep their energy.
    @inline(__always)
    private func exchange(_ a: Cell, _ b: Cell, _ rows: UnsafePointer<ThermalProperties>, _ result: inout Result) {
        let aMaterial = a.materials.pointee
        let bMaterial = b.materials.pointee
        guard bMaterial != .empty else { return }
        let aRow = rows[Int(aMaterial.rawValue)]
        let bRow = rows[Int(bMaterial.rawValue)]
        let aState = a.thermalState.pointee
        let bState = b.thermalState.pointee
        let transfer = ThermalExchangeRules.pairTransfer(aState, aRow, ambient: a.ambient,
                                                         bState, bRow, ambient: b.ambient)
        guard transfer != 0 else { return }
        guard result.counts.exchanges < ThermalExchangeRules.exchangesPerTile else {
            result.counts.exchangeCapHits = 1
            return
        }
        let aNucleated = window.isNucleated(at: a.windowIndex, aRow)
        let bNucleated = window.isNucleated(at: b.windowIndex, bRow)
        let aGives = transfer > 0
        let aGain = aGives && ThermalExchangeRules.isAlight(aState, aRow) ? 0 : -transfer
        let bGain = !aGives && ThermalExchangeRules.isAlight(bState, bRow) ? 0 : transfer
        guard let aOutcome = ThermalPhase.outcome(adding: aGain, to: aMaterial, state: aState,
                                                  nucleated: aNucleated, rows: rows),
              let bOutcome = ThermalPhase.outcome(adding: bGain, to: bMaterial, state: bState,
                                                  nucleated: bNucleated, rows: rows),
              admitsPhaseChanges(aOutcome.changeCount + bOutcome.changeCount, &result) else { return }
        store(aOutcome, in: a, &result)
        store(bOutcome, in: b, &result)
        result.counts.exchanges += 1
    }

    @inline(__always)
    private func exchangeWithAmbient(_ cell: Cell, _ rows: UnsafePointer<ThermalProperties>, _ result: inout Result) {
        let state = cell.thermalState.pointee
        guard !state.isAtRest(ambient: cell.ambient) else { return }
        let material = cell.materials.pointee
        let row = rows[Int(material.rawValue)]
        let transfer = ThermalExchangeRules.ambientTransfer(
            state, row, ambient: cell.ambient, openFaces: window.openFaces(at: cell.windowIndex),
            emptyConductivity: rows[Int(Material.empty.rawValue)].conductivity)
        guard transfer != 0,
              let outcome = ThermalPhase.outcome(adding: transfer, to: material, state: state,
                                                 nucleated: window.isNucleated(at: cell.windowIndex, row), rows: rows),
              admitsPhaseChanges(outcome.changeCount, &result) else { return }
        store(outcome, in: cell, &result)
        result.counts.ambientExchanges += 1
    }

    /// Whether `count` more phase changes fit in this turn; notes the cap when not.
    @inline(__always)
    private func admitsPhaseChanges(_ count: Int, _ result: inout Result) -> Bool {
        guard count > 0 else { return true }
        guard result.counts.phaseChanges + count <= ThermalExchangeRules.phaseChangesPerTile else {
            result.counts.phaseChangeCapHits = 1
            return false
        }
        return true
    }

    @inline(__always)
    private func store(_ outcome: ThermalPhase.Outcome, in cell: Cell, _ result: inout Result) {
        cell.thermalState.pointee = outcome.state
        let rowBit = outcome.state.isAtRest(ambient: cell.ambient) ? 0 : UInt32(1) << UInt32(cell.row)
        switch cell.side {
        case .own:
            result.ownRows |= rowBit
            result.changedOwn = true
        case .right:
            result.rightRows |= rowBit
            result.changedRight = true
        case .upper:
            result.upperRows |= rowBit
            result.changedUpper = true
        }
        guard let firstChange = outcome.firstChange else { return }
        result.phaseChanges.record(firstChange)
        if let secondChange = outcome.secondChange { result.phaseChanges.record(secondChange) }
        result.counts.phaseChanges += outcome.changeCount
        (materialChanges + result.materialChangeCount).initialize(
            to: MaterialChange(side: cell.side, column: UInt8(cell.column), row: UInt8(cell.row),
                               previous: cell.materials.pointee, material: outcome.material))
        result.materialChangeCount += 1
        cell.materials.pointee = outcome.material
        window.materials[cell.windowIndex] = outcome.material.rawValue
    }
}
