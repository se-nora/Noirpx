import Foundation

/// Flammable building material — burns in place.
final class WoodBehavior: FlammableStaticBehavior, @unchecked Sendable {
    /// Burning turns before burnout: the row's combustion burnoutAge.
    final var burnoutAge: UInt16 {
        material.properties.combustion?.burnoutAge ?? 0
    }

    /// Heat deposited into water when quenched to steam.
    static let steamQuenchHeat: UInt16 = 200

    private func isCardinal(_ target: CellPosition, to source: CellPosition) -> Bool {
        abs(target.x - source.x) + abs(target.y - source.y) == 1
    }

    // Water-quench logic shared with FlammableBehavior
    override func receiveHeat(at target: CellPosition, state: ThermalCellState, amount: UInt16,
                              canVisit: (CellPosition) -> Bool,
                              material: (CellPosition) -> Material) -> MaterialAction {
        // Scan cardinal neighbors directly (destinations is empty for static materials)
        let cardinalOffsets = [(-1, 0), (1, 0), (0, -1), (0, 1)]
        if let water = cardinalOffsets.compactMap({ dx, dy in
            let n = CellPosition(x: target.x + dx, y: target.y + dy)
            return canVisit(n) && material(n) == .water ? n : nil
        }).first {
            // Heat + adjacent water creates steam at the water position and extinguishes
            // the heated target (preserving burnElapsed for reignition).
            var targetState = state
            targetState.isBurning = false
            targetState.heat = 0
            return MaterialAction(writes: [(water, .steam)], moved: [water, target],
                                  thermalWrites: [(water, ThermalCellState(heat: Self.steamQuenchHeat)), (target, targetState)])
        }
        return super.receiveHeat(at: target, state: state, amount: amount,
                                 canVisit: canVisit, material: material)
    }

    // Inherits static behavior + flammable logic from FlammableStaticBehavior
    // Override resolve to add burnout handling + burnElapsed increment + fire spread + water quench
    override func resolve(source: CellPosition, current: Material, destinations: [CellPosition],
                          direction: Int, maximumY: Int, canVisit: (CellPosition) -> Bool,
                          material: (CellPosition) -> Material,
                          moved: MovedTracker,
                          secondary: [CellPosition],
                          thermal: (CellPosition) -> ThermalCellState,
                          rng: () -> Bool = { false }) -> MaterialAction {
        var action = MaterialAction()
        let tState = thermal(source)

        // Water quench: if burning/hot and adjacent to water (cardinal), create steam and extinguish.
        // Scan cardinal neighbors directly (destinations is empty for static materials).
        let cardinalOffsets = [(-1, 0), (1, 0), (0, -1), (0, 1)]
        if let water = cardinalOffsets.compactMap({ dx, dy in
            let n = CellPosition(x: source.x + dx, y: source.y + dy)
            return canVisit(n) && material(n) == .water ? n : nil
        }).first,
           tState.isBurning || tState.heat > 0 {
            // Burning/hot flammable + water creates steam at water position.
            // Water takes priority: the source neither spreads nor chars this turn.
            action.writes.append((water, .steam))
            action.moved.append(water)
            action.moved.append(source)
            action.thermalWrites.append((water, ThermalCellState(heat: Self.steamQuenchHeat)))
            if tState.isBurning {
                // Extinguish: clear heat and isBurning, but preserve burnElapsed for reignition
                // Do NOT increment burnElapsed on the extinguish turn
                var newState = tState
                newState.isBurning = false
                newState.heat = 0
                action.thermalWrites.append((source, newState))
            } else {
                // Hot but not burning: clear heat
                var newState = tState
                newState.heat = 0
                action.thermalWrites.append((source, newState))
            }
            return action
        }

        // If burning, increment burnElapsed and spread fire to neighbors
        if tState.isBurning {
            // Increment burnElapsed (saturating)
            var newThermal = tState
            newThermal.burnElapsed = tState.burnElapsed == .max ? .max : tState.burnElapsed + 1
            action.thermalWrites.append((source, newThermal))

            // Spread fire to 4-connected neighbors (cardinal) that can burn
            let neighbors4 = [(-1,0),(1,0),(0,-1),(0,1)]
            for (dx, dy) in neighbors4 {
                let n = CellPosition(x: source.x + dx, y: source.y + dy)
                guard canVisit(n) else { continue }
                let nMat = material(n)
                if let nCombustion = nMat.properties.combustion,
                   !thermal(n).isBurning,
                   nCombustion.ignitionThreshold <= tState.heat {
                    action.thermalWrites.append((n, ThermalCellState(heat: tState.heat, isBurning: true, burnElapsed: 0, fireElapsed: 0, steamDragPhase: 0)))
                }
            }
        }

        // Burnout check: if incremented burnElapsed >= burnoutAge, turn to empty
        if let combustion = current.properties.combustion,
           tState.isBurning {
            // We need to check the incremented burnElapsed (saturating)
            let incrementedBurnElapsed = tState.burnElapsed == .max ? .max : tState.burnElapsed + 1
            if incrementedBurnElapsed >= combustion.burnoutAge {
                action.writes.append((source, .empty))
                action.moved.append(source)
                action.thermalWrites.append((source, .zero))
                return action
            }
        }

        // If not burning but heat >= ignitionThreshold, ignite
        if !tState.isBurning, let combustion = current.properties.combustion, tState.heat >= combustion.ignitionThreshold {
            action.thermalWrites.append((source, ThermalCellState(heat: tState.heat, isBurning: true, burnElapsed: 0, fireElapsed: 0, steamDragPhase: 0)))
        }

        // No movement (static) - FlammableStaticBehavior inherits from MaterialBehavior (acts=true, usesDirection=false)
        return action
    }
}