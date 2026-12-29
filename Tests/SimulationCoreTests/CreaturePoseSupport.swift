import XCTest
@testable import SimulationCore

/// Creatures in chosen situations and the figures they make, for the anatomy and
/// motion suites.
enum CreaturePoseSupport {
    static func flatGround(_ cell: CellPosition) -> Material { cell.y < 0 ? .solid : .empty }

    static func anatomy(_ kind: Creature.Kind) -> CreatureAnatomy { CreatureAnatomy.anatomy(for: kind) }

    /// A creature that has been in `state` for a while.
    static func creature(_ kind: Creature.Kind, _ state: Creature.State = .idle, direction: Int = 1,
                         at position: CellPosition = CellPosition(x: 40, y: 10)) -> Creature {
        var creature = Creature(id: 1, kind: kind, position: position, direction: direction)
        creature.state = state
        creature.stateTicks = 40
        return creature
    }

    static func pose(_ creature: Creature) -> [FixedPoint] {
        var buffer = [FixedPoint](repeating: .zero, count: anatomy(creature.kind).joints.count)
        CreatureMotion.writeWorldPose(of: creature, into: &buffer)
        return buffer
    }

    /// The pose relative to where the figure is, glide included.
    static func localPose(_ creature: Creature) -> [FixedPoint] {
        let origin = figureOrigin(creature)
        return pose(creature).map { $0 - origin }
    }

    static func figureOrigin(_ creature: Creature) -> FixedPoint {
        let anatomy = anatomy(creature.kind)
        return anatomy.boxOrigin(at: creature.position) + CreatureGlide.shift(of: creature, manner: anatomy.manner)
    }

    /// The joint and its parent for every segment whose length differs from the
    /// reference pose by more than `tolerance`.
    static func stretchedSegments(_ pose: [FixedPoint], _ anatomy: CreatureAnatomy, tolerance: Int = 3) -> [String] {
        anatomy.joints.indices.compactMap { index in
            guard let parent = anatomy.joints[index].parent else { return nil }
            let length = RagdollGeometry.distance(pose[parent], pose[index])
            let expected = RagdollGeometry.distance(anatomy.referencePose[parent], anatomy.referencePose[index])
            return abs(length - expected) <= Double(tolerance)
                ? nil : "\(anatomy.joints[index].name): \(length) instead of \(expected)"
        }
    }
}

/// A figure drawn as filled capsules at 4 pixels per cell, the size it has on
/// screen, as the set of its pixels.
struct CreatureSilhouette {
    private struct Pixel: Hashable {
        let x: Int
        let y: Int
    }

    private let pixels: Set<Pixel>

    /// `pose` is relative to the box origin.
    init(_ pose: [FixedPoint], _ anatomy: CreatureAnatomy) {
        let size = 64
        var pixels: Set<Pixel> = []
        for (index, joint) in anatomy.joints.enumerated() {
            let end = pose[index]
            let start = joint.parent.map { pose[$0] } ?? end
            let reach = Int(max(joint.radius, joint.segmentRadius)) + size
            let columns = (Int(min(start.x, end.x)) - reach) / size - 1 ... (Int(max(start.x, end.x)) + reach) / size + 1
            let rows = (Int(min(start.y, end.y)) - reach) / size - 1 ... (Int(max(start.y, end.y)) + reach) / size + 1
            for row in rows {
                for column in columns {
                    let center = FixedPoint(x: Int32(column * size + size / 2), y: Int32(row * size + size / 2))
                    if Self.squaredDistance(center, end, end) <= Self.square(joint.radius)
                        || Self.squaredDistance(center, start, end) <= Self.square(joint.segmentRadius) {
                        pixels.insert(Pixel(x: column, y: row))
                    }
                }
            }
        }
        self.pixels = pixels
    }

    /// Shared pixels over all pixels of both.
    func overlap(with other: CreatureSilhouette) -> Double {
        Double(pixels.intersection(other.pixels).count) / Double(pixels.union(other.pixels).count)
    }

    private static func square(_ value: Int32) -> Double { Double(value) * Double(value) }

    /// From `point` to the nearest point of the segment.
    private static func squaredDistance(_ point: FixedPoint, _ start: FixedPoint, _ end: FixedPoint) -> Double {
        let (lineX, lineY) = (Double(end.x - start.x), Double(end.y - start.y))
        let (x, y) = (Double(point.x - start.x), Double(point.y - start.y))
        let squared = lineX * lineX + lineY * lineY
        let along = squared == 0 ? 0 : min(max((x * lineX + y * lineY) / squared, 0), 1)
        let (restX, restY) = (x - along * lineX, y - along * lineY)
        return restX * restX + restY * restY
    }
}
