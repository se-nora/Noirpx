import Foundation
import SimulationCore

/// Renderer-facing loot pickup. Minimal subset of simulation `PickupEntity`,
/// drawn as a small opaque glyph after creatures.
public struct RenderPickup: Equatable, Sendable {
    /// What the pickup looks like.
    public enum Kind: Equatable, Sendable {
        case gold
        /// A flask, tinted by the liquid inside.
        case flask(Material)
        /// A wand part; every part looks the same.
        case wandPart
    }

    /// Stable ID (from PickupEntity.id).
    public let id: UInt64
    public let kind: Kind
    /// World position (lower-left cell of the glyph).
    public let position: CellPosition

    /// Gold glyph color (ABGR little-endian UInt32, like `FixturePixels.materialColor`).
    public static let goldColor: UInt32 = 0xff3fe6ff
    /// Flask neck color (ABGR little-endian UInt32).
    public static let flaskGlassColor: UInt32 = 0xffeeeedd
    /// Wand part glyph color, violet (ABGR little-endian UInt32).
    public static let wandPartColor: UInt32 = 0xffe65aaa

    public init(_ pickup: PickupEntity) {
        self.id = pickup.id
        self.position = pickup.position
        switch pickup.drop {
        case .gold:
            self.kind = .gold
        case .flask(let fill):
            self.kind = .flask(fill.material)
        case .wandPart:
            self.kind = .wandPart
        }
    }

    /// Maps simulation pickups to render pickups in ascending id order, the
    /// draw order every pixel path uses.
    public static func make(_ pickups: [PickupEntity]) -> [RenderPickup] {
        pickups.sorted { $0.id < $1.id }.map(RenderPickup.init)
    }

    /// Glyph cells relative to `position` (dy grows upward), in draw order.
    /// Gold: a 2x2 block. Flask: a 2x2 body in the fill's material color with
    /// a glass neck on top of the left column. Wand part: a violet 2x2 block.
    public var glyph: [(dx: Int, dy: Int, color: UInt32)] {
        switch kind {
        case .gold:
            return Self.block(color: Self.goldColor)
        case .flask(let fill):
            return Self.block(color: FixturePixels.materialColor(fill))
                + [(dx: 0, dy: 2, color: Self.flaskGlassColor)]
        case .wandPart:
            return Self.block(color: Self.wandPartColor)
        }
    }

    private static func block(color: UInt32) -> [(dx: Int, dy: Int, color: UInt32)] {
        [(dx: 0, dy: 0, color: color), (dx: 1, dy: 0, color: color),
         (dx: 0, dy: 1, color: color), (dx: 1, dy: 1, color: color)]
    }
}
