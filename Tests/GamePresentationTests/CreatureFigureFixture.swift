@testable import GamePresentation
@testable import SimulationCore

/// Creatures and their figures as frames publish them.
enum CreatureFigureFixture {
    /// The joints of a creature that stands still in its reference pose.
    static func restingJoints(of kind: Creature.Kind, at position: CellPosition, facing: Int = 1) -> [FixedPoint] {
        let origin = CreatureAnatomy.boxOrigin(of: kind, at: position)
        return CreatureAnatomy.anatomy(for: kind).referencePose.map {
            origin + FixedPoint(x: facing < 0 ? -$0.x : $0.x, y: $0.y)
        }
    }

    /// The pose the simulation gives `creature`, without any ease.
    static func pose(_ creature: Creature) -> [FixedPoint] {
        var joints = [FixedPoint](repeating: .zero, count: CreatureAnatomy.anatomy(for: creature.kind).joints.count)
        CreatureMotion.writeWorldPose(of: creature, into: &joints)
        return joints
    }

    /// One window of a layer with its pixels, to compare two layers.
    struct WindowPicture: Equatable {
        let column, row: Int
        let pixels: [UInt8]
    }

    static func windowPictures(of layer: CreatureFigureLayer) -> [WindowPicture] {
        zip(layer.windows.indices, layer.windows).map { slot, window in
            WindowPicture(column: window.column, row: window.row, pixels: layer.pixels(slot: slot))
        }
    }

    /// The frame of `creatures` at `tick` in an empty world, from the real builder.
    static func frame(_ creatures: [Creature], tick: UInt64,
                      tracking: inout CreatureAnimationTracking) -> RenderFrame {
        let snapshot = SimulationSnapshot(tick: tick, seed: 1, randomState: 1, chunks: [ChunkSnapshot](),
                                          blastFlash: BlastFlash(cells: [], tick: 0), projectiles: [],
                                          debris: [], rigidBodies: [])
        return RenderFrameBuilder.make(
            snapshot: snapshot,
            character: FixtureCharacter(position: CellPosition(x: 40, y: 40)), witch: nil, creatures: creatures,
            blastFlash: snapshot.blastFlash, projectileSnapshots: snapshot.projectiles,
            debrisSnapshots: snapshot.debris, rigidBodySnapshots: snapshot.rigidBodies,
            animationTracking: &tracking
        )
    }
}
