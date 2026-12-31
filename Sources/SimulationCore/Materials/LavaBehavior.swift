/// Lava flows, ignites and hardens. It pays for what it heats, boils and melts
/// from its own heat: a cardinal water neighbour is boiled to steam at once and
/// costs the lava that cell's boil price, about a tenth of what a fresh cell can
/// give. Lava past its hardening point becomes rock, that much cooler.
final class LavaBehavior: MaterialBehavior, @unchecked Sendable {
    override var acts: Bool { true }
    override var usesDirection: Bool { true }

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

    /// The neighbours lava boils water in, in order.
    private static let cardinals = [(0, -1), (-1, 0), (1, 0), (0, 1)]

    /// Energy the cell can give before it is rock at its hardening temperature.
    private static func energyAboveHardening(_ state: ThermalCellState) -> Int {
        let row = ThermalPropertyTable.rows[Int(Material.lava.rawValue)]
        guard let edge = row.cooling else { preconditionFailure("The lava row has no cooling edge") }
        return ContactHeat.storedEnergy(of: .lava, state: state)
            - Int(row.heatCapacity) * Int(edge.temperature) + Int(edge.latentHeat)
    }

    override func resolve(source: CellPosition, current: Material, destinations: [CellPosition],
                          direction: Int, maximumY: Int, canVisit: (CellPosition) -> Bool,
                          material: (CellPosition) -> Material,
                          moved: MovedTracker,
                          secondary: [CellPosition],
                          thermal: (CellPosition) -> ThermalCellState,
                          ambient: Int16,
                          rng: () -> Bool = { false }) -> MaterialAction {
        var action = MaterialAction()
        var state = thermal(source)
        if let waterPos = Self.cardinals.map({ CellPosition(x: source.x + $0.0, y: source.y + $0.1) })
            .first(where: { canVisit($0) && material($0) == .water }),
           let price = ContactHeat.warmingPrice(of: .water, state: thermal(waterPos)) {
            let left = Self.energyAboveHardening(state) - price
            let paid = left > 0 && left <= ContactHeat.lastBoilLimit ? price + left : price
            if let steam = ContactHeat.boiled(thermal(waterPos), price: paid),
               let rest = ContactHeat.adding(-paid, to: .lava, state: state) {
                if rest.material != .lava {
                    action.writes.append((source, rest.material))
                    action.moved.append(source)
                }
                action.writes.append((waterPos, .steam))
                action.moved.append(waterPos)
                action.thermalWrites.append((waterPos, steam))
                action.thermalWrites.append((source, rest.state))
                action.phaseChange = .quenched
                return action
            }
        }
        for (dx, dy) in FlameBehavior.neighborOffsets {
            let target = CellPosition(x: source.x + dx, y: source.y + dy)
            guard canVisit(target) else { continue }
            let m = material(target)
            if m == .empty {
                action.writes.append((target, .fire))
                action.moved.append(target)
                action.thermalWrites.append((target, nil))
            } else if m.properties.isFlammable {
                // Water an earlier neighbour had boiled this turn is steam already.
                let (reaction, cost) = MaterialBehavior.forMaterial(m).receiveHeat(
                    at: target, state: thermal(target), energy: ContactHeat.gift,
                    canVisit: { position in canVisit(position) && !action.writes.contains { $0.0 == position } },
                    material: material, thermal: thermal)
                guard let rest = ContactHeat.adding(-cost, to: .lava, state: state) else { continue }
                action.writes.append(contentsOf: reaction.writes)
                action.thermalTransfers.append(contentsOf: reaction.thermalTransfers)
                action.thermalWrites.append(contentsOf: reaction.thermalWrites)
                action.moved.append(contentsOf: reaction.moved)
                action.phaseChange = reaction.phaseChange ?? action.phaseChange
                state = rest.state
                if rest.material != .lava {
                    action.writes.append((source, rest.material))
                    action.moved.append(source)
                    action.thermalWrites.append((source, state))
                    action.phaseChange = .hardened
                    return action
                }
            }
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
            action.restingThermalWrite = (source, state)
        }
        return action
    }
}
