/// Requirements for a per-mode movement stepper.
///
/// Conformers implement movement, support, and death rules for one
/// `CreatureSpecies.MovementMode`.
public protocol CreatureMovementStepper: Sendable {
    /// Species body width in cells.
    var width: Int { get }
    /// Species body height in cells.
    var height: Int { get }

    /// Whether the creature's body is supported at `p` (solid floor under the
    /// full width, body cells not overlapping solid terrain).
    func canStand(at p: CellPosition, bounds: ClosedRange<Int>,
                  materialAt: (CellPosition) -> Material) -> Bool

    /// Whether the creature dies at this position this tick.
    ///
    /// Ground walkers die when unsupported. Hoppers die only when trapped in
    /// solid terrain. Called every tick, before movement.
    func deathRule(at p: CellPosition, bounds: ClosedRange<Int>,
                   materialAt: (CellPosition) -> Material) -> Bool

    /// Proposes the creature's next cell for this tick.
    ///
    /// - Parameters:
    ///   - position: Current lower-left cell.
    ///   - direction: In/out facing (-1 left, +1 right). Updated during chase.
    ///   - movementPhase: In/out cadence/hop state owned by the creature.
    ///   - bounds: Valid x coordinates for the creature's body.
    ///   - materialAt: Material lookup for the completed tick.
    ///   - characterPosition: The character's lower-left cell.
    ///   - state: AI state (idle/wander/chase/attack).
    /// - Returns: The proposed next cell (the caller assigns it to position).
    func step(into position: CellPosition, direction: inout Int, movementPhase: inout Int,
              bounds: ClosedRange<Int>, materialAt: (CellPosition) -> Material,
              characterPosition: CellPosition, state: Creature.State) -> CellPosition
}