import Foundation

/// Presentation-only snapshot for rendering. Excluded from digest.
public struct RigidBodySnapshot: Equatable, Sendable {
    public let id: UInt64
    public let width: UInt8
    public let height: UInt8
    public let position: FixedPoint
    public let velocity: FixedPoint
    public let angle: FixedPoint
    public let angularVelocity: FixedPoint

    public init(from entity: RigidBodyEntity) {
        self.id = entity.id
        self.width = entity.width
        self.height = entity.height
        self.position = entity.position
        self.velocity = entity.velocity
        self.angle = entity.angle
        self.angularVelocity = entity.angularVelocity
    }

    /// AABB in world cell coordinates for frustum culling.
    public var aabb: CellRect {
        let minX = Int(position.x >> 8)
        let minY = Int(position.y >> 8)
        let maxX = minX + Int(width) - 1
        let maxY = minY + Int(height) - 1
        return CellRect(minX: minX, minY: minY, maxX: maxX, maxY: maxY)
    }

    /// Center of mass in Q8 world coordinates.
    public var centerOfMass: FixedPoint {
        let halfW = FixedPoint(x: Int32(width) << 7, y: 0)
        let halfH = FixedPoint(x: 0, y: Int32(height) << 7)
        return position &+ halfW &+ halfH
    }
}