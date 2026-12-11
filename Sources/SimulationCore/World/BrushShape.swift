/// Shape of the paint brush: a disk of the cells with
/// `dx*dx + dy*dy < radius*radius`, swept along a line.
public enum BrushShape {
    /// Largest brush radius the paint tool offers.
    public static let maxRadius = 128

    /// Half-width of the disk at row offset `dy` from its center; nil when the
    /// row holds no cell of it (`abs(dy) >= radius`).
    public static func halfWidth(radius: Int, dy: Int) -> Int? {
        guard radius > 0, dy > -radius, dy < radius else { return nil }
        // Exact for every radius up to `maxRadius`: the operand is a small integer.
        return Int(Double(radius * radius - 1 - dy * dy).squareRoot())
    }

    /// The union of the disks centered on the Bresenham line from `start` to
    /// `end`, as one x range per row in ascending y, clipped to
    /// `Simulation.coordinateBounds`. `radius` is clamped to `1...maxRadius`.
    ///
    /// Without `includeStart` the disk on `start` is left out, as when a stroke
    /// continues from an already painted cell; the result is then empty when
    /// `start == end`.
    public static func strokeRows(from start: CellPosition, to end: CellPosition, radius: Int,
                                  includeStart: Bool = true) -> [BrushRow] {
        guard includeStart || start != end else { return [] }
        let radius = min(max(radius, 1), maxRadius)
        let reach = radius - 1
        let halfWidths = (0...reach).compactMap { halfWidth(radius: radius, dy: $0) }

        // A union of disks along an 8-connected, y-monotone line is one
        // interval in every row, so its two ends describe a row completely.
        let minY = min(start.y, end.y) - reach
        let rowCount = abs(end.y - start.y) + 2 * reach + 1
        var lower = [Int](repeating: Int.max, count: rowCount)
        var upper = [Int](repeating: Int.min, count: rowCount)

        func addDisk(centerX: Int, centerY: Int) {
            for dy in -reach...reach {
                let width = halfWidths[abs(dy)]
                let row = centerY + dy - minY
                lower[row] = min(lower[row], centerX - width)
                upper[row] = max(upper[row], centerX + width)
            }
        }

        var x = start.x
        var y = start.y
        let dx = abs(end.x - x)
        let dy = -abs(end.y - y)
        let stepX = x < end.x ? 1 : -1
        let stepY = y < end.y ? 1 : -1
        var error = dx + dy
        if includeStart {
            addDisk(centerX: x, centerY: y)
        }
        while x != end.x || y != end.y {
            let twiceError = 2 * error
            if twiceError >= dy {
                error += dy
                x += stepX
            }
            if twiceError <= dx {
                error += dx
                y += stepY
            }
            addDisk(centerX: x, centerY: y)
        }

        let bounds = Simulation.coordinateBounds
        var rows: [BrushRow] = []
        rows.reserveCapacity(rowCount)
        for row in 0..<rowCount {
            let y = minY + row
            let first = max(lower[row], bounds.lowerBound)
            let last = min(upper[row], bounds.upperBound)
            // An untouched row has `lower > upper`.
            guard bounds.contains(y), first <= last else { continue }
            rows.append(BrushRow(y: y, x: first...last))
        }
        return rows
    }
}
