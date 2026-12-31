@testable import SimulationCore

extension CaveRun {
    /// Whether a creature of `kind` placed at `position` keeps its footing: it
    /// can stand there on firm ground, with open cells around and above its
    /// body. A ground walker dies when a loose grain slides into its body or
    /// out from under it, or when magic liquid touching the ground, as in a
    /// sealed vault below a cave floor, turns that ground into something else.
    func hasFirmFooting(for kind: Creature.Kind, at position: CellPosition) -> Bool {
        let entry = species(for: kind)
        let materialAt = simulation.materialForGameplay
        return MovementStepperFactory.stepper(for: entry)
            .canStand(at: position, bounds: world.extents.minX...world.extents.maxX, materialAt: materialAt)
            && (0..<entry.width).allSatisfy {
                !materialAt(CellPosition(x: position.x + $0, y: position.y - 1)).isPowder
            }
            && (-1...entry.width).allSatisfy { dx in
                (-2...0).allSatisfy { dy in
                    materialAt(CellPosition(x: position.x + dx, y: position.y + dy)) != .magicLiquid
                }
            }
            && (-1...entry.width).allSatisfy { dx in
                (0..<entry.height + 8).allSatisfy { dy in
                    materialAt(CellPosition(x: position.x + dx, y: position.y + dy)) == .empty
                }
            }
    }
}
