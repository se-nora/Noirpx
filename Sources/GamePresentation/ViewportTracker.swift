import SimulationCore

/// Assigns chunk priorities from the camera's distance and direction of motion.
///
/// Results depend only on the sequence of viewports since `init` and the queried
/// region. Call `update` exactly once per simulation tick, and start each run
/// with a fresh tracker.
public struct ViewportTracker: Sendable {
    /// Direction along one axis: of the camera's motion, or of a chunk from the visible range.
    private enum Heading {
        case unknown
        case negative
        case settled
        case positive
    }

    private struct AxisMotion {
        var heading: Heading = .unknown
        var stillUpdates = 0

        mutating func record(delta: Int) {
            if delta != 0 {
                heading = delta < 0 ? .negative : .positive
                stillUpdates = 0
                return
            }
            if stillUpdates < ViewportTracker.stillUpdateLimit {
                stillUpdates += 1
            }
            if stillUpdates == ViewportTracker.stillUpdateLimit {
                heading = .settled
            }
        }
    }

    /// Largest chunk distance in the critical band.
    private static let criticalDistance: UInt = 1
    /// Largest chunk distance in the high band.
    private static let highDistance: UInt = 4
    /// Consecutive still updates after which an axis is settled.
    private static let stillUpdateLimit = 30
    /// Largest per-axis centre change, in cells, that counts as motion.
    private static let teleportCells = 64

    private var previousCenter: CellPosition?
    private var horizontal = AxisMotion()
    private var vertical = AxisMotion()

    public init() {}

    /// Records the viewport's motion and returns one priority per chunk in `region`.
    /// `region` never affects later results.
    public mutating func update(viewport: FixtureViewport,
                                region: ChunkRegion) -> [ChunkPosition: ChunkPriority] {
        recordMotion(to: viewport.center)
        let visible = viewport.visibleChunks
        var priorities: [ChunkPosition: ChunkPriority] = [:]
        priorities.reserveCapacity(region.chunkCount)
        for y in region.y {
            let verticalGap = Self.gap(from: y, to: visible.y)
            for x in region.x {
                priorities[ChunkPosition(x: x, y: y)] = priority(
                    horizontalGap: Self.gap(from: x, to: visible.x),
                    verticalGap: verticalGap
                )
            }
        }
        return priorities
    }

    private mutating func recordMotion(to center: CellPosition) {
        guard let previous = previousCenter else {
            previousCenter = center
            return
        }
        previousCenter = center
        let deltaX = center.x - previous.x
        let deltaY = center.y - previous.y
        guard abs(deltaX) <= Self.teleportCells, abs(deltaY) <= Self.teleportCells else {
            horizontal = AxisMotion()
            vertical = AxisMotion()
            return
        }
        horizontal.record(delta: deltaX)
        vertical.record(delta: deltaY)
    }

    /// Chunks between `coordinate` and the visible range. The magnitude is an exact
    /// `UInt` because it can exceed `Int.max`.
    private static func gap(from coordinate: Int,
                            to visible: ClosedRange<Int>) -> (magnitude: UInt, direction: Heading) {
        if coordinate < visible.lowerBound {
            return (UInt(bitPattern: visible.lowerBound) &- UInt(bitPattern: coordinate), .negative)
        }
        if coordinate > visible.upperBound {
            return (UInt(bitPattern: coordinate) &- UInt(bitPattern: visible.upperBound), .positive)
        }
        return (0, .settled)
    }

    private func priority(horizontalGap: (magnitude: UInt, direction: Heading),
                          verticalGap: (magnitude: UInt, direction: Heading)) -> ChunkPriority {
        let distance = max(horizontalGap.magnitude, verticalGap.magnitude)
        if distance <= Self.criticalDistance { return .critical }
        if distance <= Self.highDistance { return .high }

        // Only an axis at the full distance counts, so an inside (zero) gap never matches.
        func approaches(_ gap: (magnitude: UInt, direction: Heading), _ motion: AxisMotion) -> Bool {
            gap.magnitude == distance
                && (motion.heading == .unknown || motion.heading == gap.direction)
        }
        return approaches(horizontalGap, horizontal) || approaches(verticalGap, vertical) ? .low : .frozen
    }
}
