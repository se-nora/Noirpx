import Foundation
import SimulationCore

/// Draw positions of creatures and their joints, projectiles, the witch's joints
/// and the light at her wand tip between two published ticks.
/// Alpha: 0 = previous tick, 1 = current tick; clamped to 0...1, NaN reads as 1.
///
/// Pure: the drawn frame is a function of (previous, current, alpha) only. It
/// equals `current` except for the positions of creatures, projectiles and the
/// witch that also appear in `previous`, and of the wand light, which follows the
/// drawn witch; facing, animation, hit flash and every other field come from
/// `current`. An entity only in `previous` is not drawn.
enum EntityInterpolation {
    /// Largest per-axis movement (cells) between the paired ticks that still
    /// interpolates; a larger jump draws at the current position. Above one
    /// tick's travel (speed-up doubles projectile speed, and the pair can span
    /// skipped ticks) and within `ViewportTracker.teleportCells`. Ids restart
    /// with a new level, so a reused id of the same kind within this distance
    /// can glide for at most one tick interval.
    static let teleportCells = 32

    /// The frame to draw: `current` with matched creatures and projectiles and the
    /// witch moved toward their `previous` positions by `1 - alpha`, and the wand
    /// light with her (`RenderFrame.drawnLightSources`). Returns `current` itself
    /// with no previous frame, a previous frame that is not older, or an alpha of 1.
    static func blend(previous: RenderFrame?, current: RenderFrame, alpha: Float) -> RenderFrame {
        guard let (previous, alpha) = pair(previous: previous, current: current, alpha: alpha) else { return current }

        let previousCreatures = Dictionary(
            previous.creatures.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let previousProjectiles = Dictionary(
            previous.projectiles.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })

        let creatures = current.creatures.map { creature -> RenderCreature in
            guard let before = previousCreatures[creature.id], before.kind == creature.kind,
                  let position = blendedCell(from: before.position, to: creature.position, alpha: alpha)
            else { return creature }
            return creature.moved(to: position)
        }
        let projectiles = current.projectiles.map { projectile -> ProjectileSnapshot in
            guard let before = previousProjectiles[projectile.id], before.blueprintId == projectile.blueprintId,
                  let position = blendedPoint(from: before.position, to: projectile.position, alpha: alpha)
            else { return projectile }
            // Every parameter is spelled out (the initializer has no defaults), so a
            // new ProjectileSnapshot field breaks this build instead of being dropped.
            return ProjectileSnapshot(
                id: projectile.id,
                blueprintId: projectile.blueprintId,
                position: position,
                velocity: projectile.velocity,
                gravityFactor: projectile.gravityFactor,
                maxSpeed: projectile.maxSpeed,
                lifetimeTicks: projectile.lifetimeTicks,
                age: projectile.age,
                hasImpacted: projectile.hasImpacted
            )
        }
        let witch = current.witch == nil ? nil : current.drawnWitch(previous: previous, alpha: alpha)
        var drawn = current.replacingEntities(creatures: creatures, projectiles: projectiles, witch: witch)
        drawn.lightSources = current.drawnLightSources(previous: previous, alpha: alpha)
        return drawn
    }

    /// The frame to blend from and the clamped alpha; nil when there is nothing to
    /// blend: no previous frame, one that is not older, or an alpha of 1.
    fileprivate static func pair(previous: RenderFrame?, current: RenderFrame,
                                 alpha: Float) -> (previous: RenderFrame, alpha: Float)? {
        let alpha = clampedAlpha(alpha)
        guard let previous, previous.tick < current.tick, alpha < 1 else { return nil }
        return (previous, alpha)
    }

    /// `current` with every joint moved toward its `previous` position by
    /// `1 - alpha`. Decided once for the whole body, so she is never torn between
    /// two poses: `current` itself when there is no `previous`, when the body was
    /// placed anew between the two, or when its root moved more than
    /// `teleportCells` cells on either axis. A hat off her head is decided with her.
    static func blendedWitch(previous: RenderWitch?, current: RenderWitch, alpha: Float) -> RenderWitch {
        guard let previous,
              previous.discontinuityCount == current.discontinuityCount,
              previous.joints.count == current.joints.count else { return current }
        let root = WitchRig.Joint.root.rawValue
        let limit = teleportCells * 256
        guard abs(Int(current.joints[root].x) - Int(previous.joints[root].x)) <= limit,
              abs(Int(current.joints[root].y) - Int(previous.joints[root].y)) <= limit else { return current }
        var blended = current
        for index in blended.joints.indices {
            blended.joints[index] = point(from: previous.joints[index], to: current.joints[index], alpha: alpha)
        }
        blended.freeHat = blendedHat(previous: previous, current: current, alpha: alpha)
        return blended
    }

    /// The hat of `current` when it is off her head: moved along its flight, or, in
    /// the frame it comes off, from its place on her head. When it was put back and
    /// came off again between the two, it is drawn where `current` has it.
    private static func blendedHat(previous: RenderWitch, current: RenderWitch, alpha: Float) -> RenderFreeHat? {
        guard var hat = current.freeHat else { return nil }
        if let previousHat = previous.freeHat {
            guard previousHat.discontinuityCount == hat.discontinuityCount,
                  previousHat.joints.count == hat.joints.count else { return hat }
            for index in hat.joints.indices {
                hat.joints[index] = point(from: previousHat.joints[index], to: hat.joints[index], alpha: alpha)
            }
        } else if previous.isHatWorn {
            for (index, joint) in WitchRig.hatJoints.enumerated() {
                hat.joints[index] = point(from: previous.joints[joint.rawValue], to: hat.joints[index], alpha: alpha)
            }
        }
        return hat
    }

    /// `current` with every joint moved toward its `previous` position by
    /// `1 - alpha`. Decided once for the whole figure: `current` itself when there
    /// is no `previous` of the same id, kind and joint count, when its root moved
    /// more than `teleportCells` cells on either axis, or when it turned around,
    /// which mirrors every joint: halfway, the figure would be folded onto its
    /// axis. A worm has no mirrored side and blends through a turn.
    static func blendedCreature(previous: RenderCreature?, current: RenderCreature, alpha: Float) -> RenderCreature {
        guard let previous, previous.id == current.id, previous.kind == current.kind,
              previous.joints.count == current.joints.count,
              let from = previous.joints.first, let to = current.joints.first,
              previous.facing == current.facing || CreatureAnatomy.anatomy(for: current.kind).plan == .worm
        else { return current }
        let limit = teleportCells * 256
        guard abs(Int(to.x) - Int(from.x)) <= limit, abs(Int(to.y) - Int(from.y)) <= limit else { return current }
        var blended = current
        for index in blended.joints.indices {
            blended.joints[index] = point(from: previous.joints[index], to: current.joints[index], alpha: alpha)
        }
        return blended
    }

    /// `alpha` clamped to 0...1; NaN reads as 1 (draw at the current tick).
    static func clampedAlpha(_ alpha: Float) -> Float {
        alpha.isNaN ? 1 : min(1, max(0, alpha))
    }

    /// `delta * alpha` rounded half away from zero, with `alpha` clamped: 0 at
    /// alpha 0, `delta` at alpha 1, monotonic in alpha and symmetric in sign.
    static func offset(delta: Int, alpha: Float) -> Int {
        // Double(Float alpha) * delta is exact for |delta| < 2^29, so ties round away from zero deterministically.
        Int((Double(delta) * Double(clampedAlpha(alpha))).rounded(.toNearestOrAwayFromZero))
    }

    /// The cell `alpha` of the way from `from` to `to`; nil when either axis
    /// moved more than `teleportCells` or the difference overflows.
    static func blendedCell(from: CellPosition, to: CellPosition, alpha: Float) -> CellPosition? {
        let (dx, overflowX) = to.x.subtractingReportingOverflow(from.x)
        let (dy, overflowY) = to.y.subtractingReportingOverflow(from.y)
        guard !overflowX, !overflowY,
              dx.magnitude <= UInt(teleportCells), dy.magnitude <= UInt(teleportCells) else { return nil }
        return CellPosition(x: from.x + offset(delta: dx, alpha: alpha), y: from.y + offset(delta: dy, alpha: alpha))
    }

    /// The Q8 point `alpha` of the way from `from` to `to`, per raw axis; nil when
    /// either axis moved more than `teleportCells` cells.
    static func blendedPoint(from: FixedPoint, to: FixedPoint, alpha: Float) -> FixedPoint? {
        let limit = teleportCells * 256
        let dx = Int(to.x) - Int(from.x)
        let dy = Int(to.y) - Int(from.y)
        guard abs(dx) <= limit, abs(dy) <= limit else { return nil }
        return point(from: from, to: to, alpha: alpha)
    }

    /// The Q8 point `alpha` of the way from `from` to `to`, per raw axis, however
    /// far apart they are.
    private static func point(from: FixedPoint, to: FixedPoint, alpha: Float) -> FixedPoint {
        FixedPoint(
            x: Int32(Int(from.x) + offset(delta: Int(to.x) - Int(from.x), alpha: alpha)),
            y: Int32(Int(from.y) + offset(delta: Int(to.y) - Int(from.y), alpha: alpha))
        )
    }
}

extension RenderFrame {
    /// The witch to draw for this frame, `alpha` of the way from `previous`: the
    /// only source of drawn joints. Blended as `EntityInterpolation.blend` does.
    /// A frame that publishes no witch draws her idle at `playerPosition`,
    /// facing right.
    public func drawnWitch(previous: RenderFrame?, alpha: Float) -> RenderWitch {
        guard let witch else { return .idle(at: playerPosition) }
        guard let (previous, alpha) = EntityInterpolation.pair(previous: previous, current: self, alpha: alpha)
        else { return witch }
        return EntityInterpolation.blendedWitch(previous: previous.witch, current: witch, alpha: alpha)
    }

    /// The creatures of this frame with their joints `alpha` of the way from
    /// `previous`: the only source of drawn creature joints. Every other field,
    /// `position` included, is that of this frame. Both frames list their
    /// creatures in ascending order of `id`.
    public func drawnCreatures(previous: RenderFrame?, alpha: Float) -> [RenderCreature] {
        guard let (previous, alpha) = EntityInterpolation.pair(previous: previous, current: self, alpha: alpha)
        else { return creatures }
        var index = 0
        return creatures.map { creature in
            while index < previous.creatures.count, previous.creatures[index].id < creature.id { index += 1 }
            let before = index < previous.creatures.count ? previous.creatures[index] : nil
            return EntityInterpolation.blendedCreature(previous: before, current: creature, alpha: alpha)
        }
    }
}
