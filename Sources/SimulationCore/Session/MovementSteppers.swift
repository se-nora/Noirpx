/// Per-mode movement steppers for creatures.
///
/// Each stepper is a pure function of `(position, materialAt, bounds)` -> cell
/// delta. It never mutates the world and never reads the wall clock, so ticks
/// are deterministic and replay-stable. A stepper is resolved once per creature
/// at creation (from `CreatureSpecies.movementMode`) and stored on the creature,
/// so the hot tick loop pays no per-cell dispatch cost.

import Foundation

/// A hopper jump arc: a fixed sequence of cell-position offsets applied once
/// per hop tick from launch to landing. Replay-stable: no RNG involved.
public struct HopperJump: Equatable, Sendable {
    /// Offsets applied each hop tick, in order from launch to landing.
    public let offsets: [CellPosition]
}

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

// MARK: - Factory

/// Resolves the stepper for a species catalog entry, configured with its
/// body dimensions so support checks are exact per species.
public struct MovementStepperFactory {
    public static func stepper(for species: CreatureSpecies) -> any CreatureMovementStepper {
        switch species.movementMode {
        case .ground:
            return GroundWalkerStepper(width: species.width, height: species.height)
        case .hopper:
            return HopperStepper(width: species.width, height: species.height,
                                 hopInterval: species.moveInterval)
        case .flyer, .swimmer, .climber, .burrower:
            // Modes deferred to follow-up goals fall back to ground semantics
            // so the creature remains supported instead of silently dying.
            return GroundWalkerStepper(width: species.width, height: species.height)
        }
    }
}

// MARK: - Ground walker

/// Ground walker stepper: replicates the original crawler movement exactly.
///
/// Dies when unsupported (current universal `canStand` death), walks on solid
/// floor, reverses at walls and ledges. Body dimensions are per-species.
public struct GroundWalkerStepper: Sendable {
    public let width: Int
    public let height: Int

    public init(width: Int, height: Int) {
        self.width = width
        self.height = height
    }
}

extension GroundWalkerStepper: CreatureMovementStepper {
    public func canStand(at p: CellPosition, bounds: ClosedRange<Int>,
                         materialAt: (CellPosition) -> Material) -> Bool {
        for dx in 0..<width {
            let x = p.x + dx
            guard bounds.contains(x) else { return false }
            guard materialAt(CellPosition(x: x, y: p.y - 1)).blocksCharacter else { return false }
            for dy in 0..<height where materialAt(CellPosition(x: x, y: p.y + dy)).blocksCharacter {
                return false
            }
        }
        return true
    }

    public func deathRule(at p: CellPosition, bounds: ClosedRange<Int>,
                          materialAt: (CellPosition) -> Material) -> Bool {
        !canStand(at: p, bounds: bounds, materialAt: materialAt)
    }

    public func step(into position: CellPosition, direction: inout Int, movementPhase: inout Int,
                     bounds: ClosedRange<Int>, materialAt: (CellPosition) -> Material,
                     characterPosition: CellPosition, state: Creature.State) -> CellPosition {
        _ = movementPhase
        var moveDirection = direction
        if state == .chase {
            let dx = characterCenter(characterPosition).x - center(position).x
            moveDirection = dx == 0 ? 0 : (dx > 0 ? 1 : -1)
            if moveDirection != 0 { direction = moveDirection }
        }
        guard moveDirection != 0 else { return position }

        let candidate = CellPosition(x: position.x + moveDirection, y: position.y)
        if canStand(at: candidate, bounds: bounds, materialAt: materialAt) {
            return candidate
        }
        // Reverse at a wall or ledge so the patrol does not stall.
        if state == .wander {
            direction = -direction
        }
        return position
    }

    private func characterCenter(_ position: CellPosition) -> CellPosition {
        CellPosition(x: position.x + FixtureCharacter.width / 2,
                     y: position.y + FixtureCharacter.height / 2)
    }

    private func center(_ position: CellPosition) -> CellPosition {
        CellPosition(x: position.x + width / 2, y: position.y + height / 2)
    }
}

// MARK: - Hopper

/// Hopper stepper: arcs forward on a fixed jump cadence, clears small gaps and
/// ledges, falls when unsupported, dies only when trapped in solid terrain.
public struct HopperStepper: Sendable {
    public let width: Int
    public let height: Int
    /// Ticks on the ground between hops.
    public let hopInterval: Int
    /// Fixed hop arc offsets (launch → apex → land).
    public let jumpArc: [CellPosition]
    /// Ticks a hopper may still hop after walking off a ledge (coyote time).
    public let coyoteTicks: Int

    public init(width: Int, height: Int, hopInterval: Int,
                jumpArc: [CellPosition]? = nil, coyoteTicks: Int = 0) {
        self.width = width
        self.height = height
        self.hopInterval = hopInterval
        self.jumpArc = jumpArc ?? Self.defaultJumpArc
        self.coyoteTicks = coyoteTicks
    }

    public static let defaultJumpArc: [CellPosition] = [
        CellPosition(x: 0, y: 1),   // launch: +1
        CellPosition(x: 0, y: 1),   // rise: +1 (apex +2)
        CellPosition(x: 0, y: 0),   // hold at apex
        CellPosition(x: 0, y: -1),  // descend: -1
        CellPosition(x: 0, y: -1),  // descend: -1 (back to ground level)
        CellPosition(x: 0, y: 0),   // settle
    ]
}

extension HopperStepper: CreatureMovementStepper {
    public func canStand(at p: CellPosition, bounds: ClosedRange<Int>,
                         materialAt: (CellPosition) -> Material) -> Bool {
        for dx in 0..<width {
            let x = p.x + dx
            guard bounds.contains(x) else { return false }
            guard materialAt(CellPosition(x: x, y: p.y - 1)).blocksCharacter else { return false }
        }
        return true
    }

    public func deathRule(at p: CellPosition, bounds: ClosedRange<Int>,
                          materialAt: (CellPosition) -> Material) -> Bool {
        // Trapped in solid: no empty cell in any adjacent direction.
        let neighbors = [
            CellPosition(x: p.x - 1, y: p.y), CellPosition(x: p.x + 1, y: p.y),
            CellPosition(x: p.x, y: p.y - 1), CellPosition(x: p.x, y: p.y + 1),
        ]
        return neighbors.allSatisfy { materialAt($0).blocksCharacter }
    }

    public func step(into position: CellPosition, direction: inout Int, movementPhase: inout Int,
                     bounds: ClosedRange<Int>, materialAt: (CellPosition) -> Material,
                     characterPosition: CellPosition, state: Creature.State) -> CellPosition {
        var pos = position
        _ = characterPosition
        _ = state

        if movementPhase < 0 {
            // Mid-hop: apply the fixed arc.
            let idx = jumpArc.count + movementPhase  // 0 at launch, count-1 at land
            guard idx >= 0, idx < jumpArc.count else {
                movementPhase = 0
                return pos
            }
            let delta = jumpArc[idx]
            pos = CellPosition(x: pos.x, y: pos.y + delta.y)
            // Horizontal travel during the hop (bound forward over gaps/ledges).
            if direction != 0 {
                let nx = pos.x + direction
                if bounds.contains(nx) { pos = CellPosition(x: nx, y: pos.y) }
            }
            movementPhase += 1
            return pos
        }

        // On ground (or coyote window): count toward the next hop.
        if canStand(at: pos, bounds: bounds, materialAt: materialAt) {
            movementPhase += 1
            if movementPhase == hopInterval {
                // Launch: apply first arc offset immediately.
                let delta = jumpArc[0]
                pos = CellPosition(x: pos.x, y: pos.y + delta.y)
                if direction != 0 {
                    let nx = pos.x + direction
                    if bounds.contains(nx) { pos = CellPosition(x: nx, y: pos.y) }
                }
                movementPhase = -jumpArc.count + 1
            }
            return pos
        }

        // Unsupported on ground: fall one cell this tick.
        movementPhase = 0
        return CellPosition(x: pos.x, y: pos.y - 1)
    }
}