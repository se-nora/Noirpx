/// Lava flows, ignites and cools. A cardinal water neighbour is boiled to steam
/// and costs the lava `quenchHeatCost` of its own heat; lava with that much heat
/// or less hardens to solid on the same turn.
final class LavaBehavior: MaterialBehavior, @unchecked Sendable {
    override var acts: Bool { true }
    override var usesDirection: Bool { true }

    /// Heat deposited into water when lava quenches it to steam.
    static let quenchSteamHeat: UInt16 = 200

    /// Heat transferred to a neighbor per processing tick.
    static let heatingAmount: UInt16 = 40

    /// Heat a freshly seeded lava cell starts with.
    static let initialHeat: UInt16 = 30000

    /// Water cells one fresh lava cell boils before it hardens.
    static let quenchesPerFreshCell: UInt16 = 10

    /// Heat one quench costs; lava at or below it hardens on its next quench.
    static let quenchHeatCost: UInt16 = initialHeat / quenchesPerFreshCell

    /// Processed turns per point of heat lost while hot. The cooling phase is
    /// stored in `burnElapsed` and travels with the cell.
    static let coolingInterval: UInt16 = 4

    override func initialThermalState() -> ThermalCellState {
        ThermalCellState(heat: Self.initialHeat)
    }

    /// Lava flows into empty cells and consumes fire.
    private static func passable(_ m: Material) -> Bool { m == .empty || m == .fire }

    override func destinations(source: CellPosition, direction: Int,
                               canVisit: (CellPosition) -> Bool,
                               material: (CellPosition) -> Material,
                               rng: () -> Bool = { false }) -> [CellPosition] {
        let down = CellPosition(x: source.x, y: source.y - 1)
        if canVisit(down) && Self.passable(material(down)) { return [down] }
        let diagLeft = CellPosition(x: source.x - 1, y: source.y - 1)
        let diagRight = CellPosition(x: source.x + 1, y: source.y - 1)
        let left = CellPosition(x: source.x - 1, y: source.y)
        let right = CellPosition(x: source.x + 1, y: source.y)

        var ordered: [CellPosition] = [down]
        if rng() {
            ordered.append(contentsOf: [diagLeft, diagRight])
        } else {
            ordered.append(contentsOf: [diagRight, diagLeft])
        }
        if rng() {
            ordered.append(contentsOf: [left, right])
        } else {
            ordered.append(contentsOf: [right, left])
        }

        return ordered.compactMap { target in
            guard canVisit(target), Self.passable(material(target)) else { return nil }
            let dx = target.x - source.x, dy = target.y - source.y
            if dx != 0 && dy != 0 {
                let side = CellPosition(x: source.x + dx, y: source.y)
                guard canVisit(side), Self.passable(material(side)) else { return nil }
            }
            return target
        }
    }

    override func resolve(source: CellPosition, current: Material, destinations: [CellPosition],
                          direction: Int, maximumY: Int, canVisit: (CellPosition) -> Bool,
                          material: (CellPosition) -> Material,
                          moved: MovedTracker,
                          secondary: [CellPosition],
                          thermal: (CellPosition) -> ThermalCellState,
                          rng: () -> Bool = { false }) -> MaterialAction {
        var action = MaterialAction()
        var state = thermal(source)
        let cardinals = [(0, -1), (-1, 0), (1, 0), (0, 1)]
        if let waterPos = cardinals.map({ CellPosition(x: source.x + $0.0, y: source.y + $0.1) })
            .first(where: { canVisit($0) && material($0) == .water }) {
            let hardens = state.heat <= Self.quenchHeatCost
            if hardens {
                action.writes.append((source, .solid))
                action.moved.append(source)
            }
            action.writes.append((waterPos, .steam))
            action.moved.append(waterPos)
            action.thermalWrites.append((waterPos, ThermalCellState(heat: Self.quenchSteamHeat)))
            if hardens {
                action.thermalWrites.append((source, .zero))
            } else {
                state.heat -= Self.quenchHeatCost
                action.thermalWrites.append((source, state))
            }
            return action
        }
        let neighbors = [(-1, -1), (0, -1), (1, -1), (-1, 0), (1, 0), (-1, 1), (0, 1), (1, 1)]
        for (dx, dy) in neighbors {
            let target = CellPosition(x: source.x + dx, y: source.y + dy)
            guard canVisit(target) else { continue }
            let m = material(target)
            if m == .empty {
                action.writes.append((target, .fire))
                action.moved.append(target)
                action.thermalWrites.append((target, ThermalCellState()))
            } else if m.properties.isFlammable {
                let reaction = MaterialBehavior.forMaterial(m).receiveHeat(
                    at: target, state: thermal(target), amount: Self.heatingAmount,
                    canVisit: canVisit, material: material)
                action.writes.append(contentsOf: reaction.writes)
                action.thermalTransfers.append(contentsOf: reaction.thermalTransfers)
                action.thermalWrites.append(contentsOf: reaction.thermalWrites)
                action.moved.append(contentsOf: reaction.moved)
            }
        }
        if state.burnElapsed >= Self.coolingInterval - 1 {
            state.burnElapsed = 0
            if state.heat > 0 { state.heat -= 1 }
        } else {
            state.burnElapsed += 1
        }
        if state.heat == 0 {
            action.writes.append((source, .solid))
            action.moved.append(source)
            action.thermalWrites.append((source, .zero))
            return action
        }
        let dests = self.destinations(source: source, direction: direction,
                                      canVisit: canVisit, material: material, rng: rng)
        if let dest = dests.first {
            action.writes.append((source, .empty))
            action.writes.append((dest, .lava))
            action.moved.append(dest)
            action.thermalTransfers.append((source, dest))
            action.thermalWrites.append((dest, state))
        } else {
            action.thermalWrites.append((source, state))
        }
        return action
    }
}
