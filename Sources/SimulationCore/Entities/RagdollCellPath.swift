/// The cells a straight Q8 segment passes through, in order (a supercover: at an
/// exact cell corner both neighbours count as touched).
struct RagdollCellPath {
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
