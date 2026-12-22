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

    struct GroundClearance {
        let position: FixedPoint
        /// Whether ground was found within the radius.
        let raised: Bool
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
        var path = CellPath(from: start, by: displacement)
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
                            isBlocked: (CellPosition) -> Bool) -> GroundClearance {
        let cellX = cell(position.x)
        let lowest = cell(position.y - radius)
        var cellY = cell(position.y) - 1
        while cellY >= lowest {
            if blocked(x: cellX, y: cellY, isBlocked: isBlocked) {
                let wantedY = (Int64(cellY) + 1) * 256 + Int64(radius)
                let raise = sweep(from: position, by: RagdollVector(x: 0, y: wantedY - Int64(position.y)),
                                  isBlocked: isBlocked)
                return GroundClearance(position: raise.position, raised: true)
            }
            cellY -= 1
        }
        return GroundClearance(position: position, raised: false)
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
                    let offsetX = Int(isqrt(UInt64(offsetXSquared)))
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

/// The cells a straight Q8 segment passes through, in order (a supercover: at an
/// exact cell corner both neighbours count as touched).
private struct CellPath {
    enum Crossing {
        case none, x, y, corner
    }

    private let startX: Int64
    private let startY: Int64
    private let displacement: RagdollVector
    private let lengthX: Int64
    private let lengthY: Int64
    private let stepX: Int
    private let stepY: Int
    private(set) var cellX: Int
    private(set) var cellY: Int
    private var crossingsLeftX: Int
    private var crossingsLeftY: Int
    /// Q8 distance along each axis from the start to the next cell boundary.
    private var boundaryX: Int64
    private var boundaryY: Int64

    init(from start: FixedPoint, by displacement: RagdollVector) {
        startX = Int64(start.x)
        startY = Int64(start.y)
        self.displacement = displacement
        lengthX = abs(displacement.x)
        lengthY = abs(displacement.y)
        stepX = displacement.x < 0 ? -1 : 1
        stepY = displacement.y < 0 ? -1 : 1
        cellX = RagdollCollision.cell(start.x)
        cellY = RagdollCollision.cell(start.y)
        crossingsLeftX = abs(Int((startX + displacement.x) >> 8) - cellX)
        crossingsLeftY = abs(Int((startY + displacement.y) >> 8) - cellY)
        let insideX = startX - Int64(cellX) * 256
        let insideY = startY - Int64(cellY) * 256
        // Cells are half-open: a negative direction may start on its boundary.
        boundaryX = stepX > 0 ? 256 - insideX : insideX
        boundaryY = stepY > 0 ? 256 - insideY : insideY
    }

    var end: FixedPoint {
        FixedPoint(x: Int32(startX + displacement.x), y: Int32(startY + displacement.y))
    }

    var nextCrossing: Crossing {
        if crossingsLeftX == 0 { return crossingsLeftY == 0 ? .none : .y }
        if crossingsLeftY == 0 { return .x }
        let timeX = boundaryX * lengthY
        let timeY = boundaryY * lengthX
        if timeX == timeY { return .corner }
        return timeX < timeY ? .x : .y
    }

    mutating func cross(_ crossing: Crossing) {
        if crossing == .x || crossing == .corner {
            cellX += stepX
            crossingsLeftX -= 1
            boundaryX += 256
        }
        if crossing == .y || crossing == .corner {
            cellY += stepY
            crossingsLeftY -= 1
            boundaryY += 256
        }
    }

    /// Whether a blocked cell stops the segment at `crossing`.
    func stop(at crossing: Crossing, isBlocked: (CellPosition) -> Bool) -> RagdollCollision.Stop {
        switch crossing {
        case .none:
            return .none
        case .x:
            return RagdollCollision.blocked(x: cellX + stepX, y: cellY, isBlocked: isBlocked) ? .x : .none
        case .y:
            return RagdollCollision.blocked(x: cellX, y: cellY + stepY, isBlocked: isBlocked) ? .y : .none
        case .corner:
            let xIsFree = !RagdollCollision.blocked(x: cellX + stepX, y: cellY, isBlocked: isBlocked)
            let yIsFree = !RagdollCollision.blocked(x: cellX, y: cellY + stepY, isBlocked: isBlocked)
            if xIsFree, yIsFree,
               !RagdollCollision.blocked(x: cellX + stepX, y: cellY + stepY, isBlocked: isBlocked) {
                return .none
            }
            return .corner(xIsFree: xIsFree, yIsFree: yIsFree)
        }
    }

    /// The last point of the segment inside the current cell: against the
    /// boundary on a blocked axis, on the segment on the other.
    func stopPoint(_ stop: RagdollCollision.Stop) -> FixedPoint {
        let faceX = Int64(cellX) * 256 + (stepX > 0 ? 255 : 0)
        let faceY = Int64(cellY) * 256 + (stepY > 0 ? 255 : 0)
        switch stop {
        case .none:
            return end
        case .x:
            let y = startY + displacement.y * abs(faceX - startX) / lengthX
            return FixedPoint(x: Int32(faceX), y: Int32(RagdollCollision.clamp(y, intoCell: cellY)))
        case .y:
            let x = startX + displacement.x * abs(faceY - startY) / lengthY
            return FixedPoint(x: Int32(RagdollCollision.clamp(x, intoCell: cellX)), y: Int32(faceY))
        case .corner:
            return FixedPoint(x: Int32(faceX), y: Int32(faceY))
        }
    }
}
