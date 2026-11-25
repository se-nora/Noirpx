/// Axis-aligned rectangle in grid coordinates.
public struct Rect: Equatable, Sendable {
    let minX: Int
    let maxX: Int
    let minY: Int
    let maxY: Int

    var width: Int { maxX - minX + 1 }
    var height: Int { maxY - minY + 1 }
    var area: Int { width * height }

    func contains(_ x: Int, _ y: Int) -> Bool {
        x >= minX && x <= maxX && y >= minY && y <= maxY
    }

    func intersects(_ other: Rect) -> Bool {
        !(maxX < other.minX || minX > other.maxX || maxY < other.minY || minY > other.maxY)
    }

    func expanded(by: Int) -> Rect {
        Rect(minX: minX - by, maxX: maxX + by, minY: minY - by, maxY: maxY + by)
    }
}
