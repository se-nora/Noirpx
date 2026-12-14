import Foundation
import SimulationCore

/// Size and position of a component in display-list logical pixels.
public struct ComponentFrame: Equatable, Sendable {
    public let origin: ComponentPoint
    public let size: ComponentSize

    public init(origin: ComponentPoint = .zero, size: ComponentSize = .zero) {
        self.origin = origin
        self.size = size
    }

    public var minX: Int { origin.x }
    public var minY: Int { origin.y }
    public var maxX: Int { origin.x + size.width }
    public var maxY: Int { origin.y + size.height }

    /// Returns true if (x, y) is inside this frame (inclusive of top/left, exclusive of bottom/right).
    public func contains(x: Int, y: Int) -> Bool {
        x >= origin.x && x < origin.x + size.width && y >= origin.y && y < origin.y + size.height
    }

    public var rect: DisplayRect {
        DisplayRect(x: origin.x, y: origin.y, width: size.width, height: size.height)
    }
}

public struct ComponentPoint: Equatable, Sendable {
    public let x: Int
    public let y: Int
    public static let zero = ComponentPoint(x: 0, y: 0)
    public init(x: Int, y: Int) {
        self.x = x
        self.y = y
    }
}

public struct ComponentSize: Equatable, Sendable {
    public let width: Int
    public let height: Int
    public static let zero = ComponentSize(width: 0, height: 0)
    public init(width: Int, height: Int) {
        self.width = width
        self.height = height
    }
}

/// A component in the custom in-game UI component tree.
///
/// Components are pure value producers: given a `DisplayListState` they emit
/// `DisplayItem`s (including hit-regions) into a `DisplayList`. Components do
/// not mutate simulation state; they only consume it. They may mutate their
/// own `frame` during rendering to cache scaled layout.
public protocol UIComponent: Sendable {
    /// Stable identifier used for hit-region ordering and debugging.
    var id: String { get }
    /// Component frame in logical pixels (before scale).
    var frame: ComponentFrame { get set }
    /// Emit display-list items for the given state into the provided list.
    /// Default implementation delegates to `renderScaled` with scale=1.
    mutating func render(into list: inout DisplayList, state: DisplayListState)
    /// Emit display-list items with scaled frames for GPU-friendly rendering.
    /// Components that need scaled frames should override this.
    mutating func renderScaled(into list: inout DisplayList, state: DisplayListState, provider: ScaledFrameProvider)
}

/// Registry of hit rectangles for top-down hit-test dispatch.
///
/// Components register their hit regions during `render(into:state:)`.
/// The registry walks regions top-down (last-registered wins on overlap).
public struct HitRectRegistry: Sendable {
    private var regions: [(rect: DisplayRect, tag: DisplayActionTag)] = []

    public init() {}

    /// Register a hit region. Later registrations take precedence on overlap.
    public mutating func register(rect: DisplayRect, tag: DisplayActionTag) {
        regions.append((rect: rect, tag: tag))
    }

    /// Hit-test against all registered regions. Returns the tag of the
    /// topmost region containing the point, or nil if none.
    /// For slider drag tags, recomputes progress from the hit position within the track.
    public func hitTest(x: Int, y: Int) -> DisplayActionTag? {
        for (rect, tag) in regions.reversed() {
            if rect.contains(x: x, y: y) {
                return tag.sliderTag(atListX: x) ?? tag
            }
        }
        return nil
    }

    public var count: Int { regions.count }

    /// All registered hit regions in registration order (read-only).
    public var allRegions: [HitRegion] {
        regions.map { HitRegion(rect: $0.rect, tag: $0.tag) }
    }
}

/// An interactive hit region emitted by a component.
public struct HitRegion: Equatable, Sendable {
    public let rect: DisplayRect
    public let tag: DisplayActionTag
    public init(rect: DisplayRect, tag: DisplayActionTag) {
        self.rect = rect
        self.tag = tag
    }
}

/// DisplayRect is defined in RenderFrame.swift but re-exported here for
/// component authors. It is the same type used by DisplayItem.
public typealias DisplayRectHitRegion = HitRegion
