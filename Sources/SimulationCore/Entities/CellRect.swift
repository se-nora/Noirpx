import Foundation

/// Axis-aligned bounding box in cell coordinates (inclusive bounds).
public struct CellRect: Equatable, Sendable {
    public let minX: Int
    public let minY: Int
    public let maxX: Int
    public let maxY: Int

    public init(minX: Int, minY: Int, maxX: Int, maxY: Int) {
        self.minX = minX
        self.minY = minY
        self.maxX = maxX
        self.maxY = maxY
    }

    public func contains(_ cell: CellPosition) -> Bool {
        cell.x >= minX && cell.x <= maxX && cell.y >= minY && cell.y <= maxY
    }

    /// Whether the two rects share a cell.
    public func intersects(_ other: CellRect) -> Bool {
        penetrationX(with: other) > 0 && penetrationY(with: other) > 0
    }

    /// Returns the penetration depth on X axis with another rect (0 if no overlap).
    public func penetrationX(with other: CellRect) -> Int {
        let overlapX = min(maxX, other.maxX) - max(minX, other.minX) + 1
        return overlapX > 0 ? overlapX : 0
    }

    /// Returns the penetration depth on Y axis with another rect (0 if no overlap).
    public func penetrationY(with other: CellRect) -> Int {
        let overlapY = min(maxY, other.maxY) - max(minY, other.minY) + 1
        return overlapY > 0 ? overlapY : 0
    }
}