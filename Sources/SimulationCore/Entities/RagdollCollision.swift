/// Swept cell queries for ragdolls. Everything here is a pure function of its
/// arguments and the answers of the caller's cell closure.
///
/// A cell covers `[c * 256, c * 256 + 255]` in Q8 on each axis, and `value >> 8`
/// floors to it for negative values too.
enum RagdollCollision {
    /// What ended a sweep.
    enum Stop: Equatable {
        case none
        /// The next cell along x, or along y, is blocked.
        case x, y
        /// The path runs exactly through a cell corner with a blocked cell at
        /// it. The flags say whether the next cell along each axis is free.
        case corner(xIsFree: Bool, yIsFree: Bool)
    }

    struct Sweep {
        let position: FixedPoint
        let stop: Stop
    }

    static func cell(_ value: Int32) -> Int { Int(value) >> 8 }

    static func isInBounds(_ position: FixedPoint) -> Bool {
        isInBounds(x: cell(position.x), y: cell(position.y))
    }

    static func isInBounds(x: Int, y: Int) -> Bool {
        Simulation.coordinateBounds.contains(x) && Simulation.coordinateBounds.contains(y)
    }

    /// The only caller of the cell closure: cells outside the world are blocked
    /// without asking it.
    static func blocked(x: Int, y: Int, isBlocked: (CellPosition) -> Bool) -> Bool {
        guard isInBounds(x: x, y: y) else { return true }
        return isBlocked(CellPosition(x: x, y: y))
    }

    static func blocked(at position: FixedPoint, isBlocked: (CellPosition) -> Bool) -> Bool {
        blocked(x: cell(position.x), y: cell(position.y), isBlocked: isBlocked)
    }

    /// Moves from `start` by `displacement` and stops inside the last cell
    /// before a blocked one. The start cell is not tested.
    ///
    /// - Parameter leavingBlockedCells: ignore blocked cells until the first
    ///   free one, for a joint that starts in a blocked cell.
    static func sweep(from start: FixedPoint, by displacement: RagdollVector,
                      leavingBlockedCells: Bool = false,
                      isBlocked: (CellPosition) -> Bool) -> Sweep {
        var path = RagdollCellPath(from: start, by: displacement)
        var isLeaving = leavingBlockedCells
        while true {
            let crossing = path.nextCrossing
            if crossing == .none { break }
            if !isLeaving {
                let stop = path.stop(at: crossing, isBlocked: isBlocked)
                if stop != .none {
                    return Sweep(position: path.stopPoint(stop), stop: stop)
                }
            }
            path.cross(crossing)
            if isLeaving {
                isLeaving = blocked(x: path.cellX, y: path.cellY, isBlocked: isBlocked)
            }
        }
        return Sweep(position: path.end, stop: .none)
    }

    /// A sweep that, when stopped, sweeps what is left of the displacement once
    /// along the axis that is not blocked.
    static func slide(from start: FixedPoint, by displacement: RagdollVector,
                      isBlocked: (CellPosition) -> Bool) -> FixedPoint {
        let first = sweep(from: start, by: displacement, isBlocked: isBlocked)
        var remaining = RagdollVector(
            x: Int64(start.x) + displacement.x - Int64(first.position.x),
            y: Int64(start.y) + displacement.y - Int64(first.position.y))
        switch first.stop {
        case .none:
            return first.position
        case .x:
            remaining.x = 0
        case .y:
            remaining.y = 0
        case .corner(let xIsFree, let yIsFree):
            if xIsFree {
                remaining.y = 0
            } else if yIsFree {
                remaining.x = 0
            } else {
                return first.position
            }
        }
        return sweep(from: first.position, by: remaining, isBlocked: isBlocked).position
    }

    /// Raises a position in a free cell until it is `radius` above the first
    /// blocked cell below it, or until a ceiling stops it.
    static func clearGround(at position: FixedPoint, radius: Int32,
                            isBlocked: (CellPosition) -> Bool) -> FixedPoint {
        guard let groundY = groundCell(below: position, within: radius, isBlocked: isBlocked) else { return position }
        let wantedY = (Int64(groundY) + 1) * 256 + Int64(radius)
        return sweep(from: position, by: RagdollVector(x: 0, y: wantedY - Int64(position.y)),
                     isBlocked: isBlocked).position
    }

    /// Whether the ground below a position is no lower in either column beside it:
    /// both have a blocked cell at the height of the ground cell, be it floor or
    /// wall. False without ground within `radius`.
    static func isGroundLevel(below position: FixedPoint, within radius: Int32,
                              isBlocked: (CellPosition) -> Bool) -> Bool {
        guard let groundY = groundCell(below: position, within: radius, isBlocked: isBlocked) else { return false }
        let cellX = cell(position.x)
        return blocked(x: cellX - 1, y: groundY, isBlocked: isBlocked)
            && blocked(x: cellX + 1, y: groundY, isBlocked: isBlocked)
    }

    /// The y of the first blocked cell below a position, looking no lower than the
    /// cell `radius` below it.
    private static func groundCell(below position: FixedPoint, within radius: Int32,
                                   isBlocked: (CellPosition) -> Bool) -> Int? {
        let cellX = cell(position.x)
        let lowest = cell(position.y - radius)
        var cellY = cell(position.y) - 1
        while cellY >= lowest {
            if blocked(x: cellX, y: cellY, isBlocked: isBlocked) { return cellY }
            cellY -= 1
        }
        return nil
    }

    /// Whether the straight line between two points touches no blocked cell,
    /// both end cells included.
    static func isClear(from start: FixedPoint, to end: FixedPoint,
                        isBlocked: (CellPosition) -> Bool) -> Bool {
        guard !blocked(at: start, isBlocked: isBlocked) else { return false }
        return sweep(from: start, by: RagdollVector(from: start, to: end), isBlocked: isBlocked).stop == .none
    }

    /// Finds the free cell nearest to a joint in a blocked cell, at most 4 cells
    /// away, and sweeps the joint to the nearest point of it. Equally near cells
    /// are tried from the highest down, then from left to right. Nil when every
    /// cell in reach is blocked.
    static func pushOut(from position: FixedPoint, isBlocked: (CellPosition) -> Bool) -> FixedPoint? {
        let cellX = cell(position.x)
        let cellY = cell(position.y)
        var distanceSquared = 1
        while distanceSquared <= 16 {
            var offsetY = 4
            while offsetY >= -4 {
                let offsetXSquared = distanceSquared - offsetY * offsetY
                if offsetXSquared >= 0 {
                    let offsetX = Int(IntegerMath.isqrt(UInt64(offsetXSquared)))
                    if offsetX * offsetX == offsetXSquared {
                        if !blocked(x: cellX - offsetX, y: cellY + offsetY, isBlocked: isBlocked) {
                            return leave(position, toCellX: cellX - offsetX, cellY: cellY + offsetY,
                                         isBlocked: isBlocked)
                        }
                        if offsetX != 0, !blocked(x: cellX + offsetX, y: cellY + offsetY, isBlocked: isBlocked) {
                            return leave(position, toCellX: cellX + offsetX, cellY: cellY + offsetY,
                                         isBlocked: isBlocked)
                        }
                    }
                }
                offsetY -= 1
            }
            distanceSquared += 1
        }
        return nil
    }

    /// Every cell on the way is nearer than the chosen one and so blocked: the
    /// sweep ends in the chosen cell.
    private static func leave(_ position: FixedPoint, toCellX cellX: Int, cellY: Int,
                              isBlocked: (CellPosition) -> Bool) -> FixedPoint {
        let displacement = RagdollVector(
            x: clamp(Int64(position.x), intoCell: cellX) - Int64(position.x),
            y: clamp(Int64(position.y), intoCell: cellY) - Int64(position.y))
        return sweep(from: position, by: displacement, leavingBlockedCells: true, isBlocked: isBlocked).position
    }

    static func clamp(_ value: Int64, intoCell cell: Int) -> Int64 {
        let low = Int64(cell) * 256
        return min(max(value, low), low + 255)
    }
}
