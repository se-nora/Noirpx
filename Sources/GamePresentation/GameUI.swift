import Foundation
import SimulationCore

/// Root component for the custom in-game UI component tree.
///
/// GameUI owns the component tree, scale factor (derived from output height),
/// and the interactive hit-rect registry. It builds the display list for a
/// given `DisplayListState` and provides hit-test dispatch.
public struct GameUI: Sendable {
    /// Scale factor applied to logical frames to produce display-list pixels.
    /// Derived as `outputHeight / 450.0` where 450 is the design reference height.
    public let scale: Float

    /// Outer padding in logical pixels (before scale).
    public let outerPadding: Int

    /// Font size in logical pixels (before scale).
    public let fontSize: Int

    /// Line height in logical pixels (before scale).
    public let lineHeight: Int

    /// The component tree children.
    public private(set) var children: [any UIComponent] = []

    /// Hit-rect registry populated during the last render.
    public private(set) var hitRegistry: HitRectRegistry = HitRectRegistry()

    public init(
        outputHeight: Int,
        designHeight: Int = 450,
        outerPadding: Int = 8,
        fontSize: Int = 12,
        lineHeight: Int = 14
    ) {
        self.scale = Float(outputHeight) / Float(designHeight)
        self.outerPadding = outerPadding
        self.fontSize = fontSize
        self.lineHeight = lineHeight
    }

    /// Add a child component to the tree.
    @discardableResult
    public mutating func addChild(_ component: some UIComponent) -> GameUI {
        children.append(component)
        return self
    }

    /// Build the display list for the given state.
    ///
    /// Returns the DisplayList and populates hitRegistry for hit-test dispatch.
    /// Components render in tree order; later components are drawn on top.
    public mutating func displayList(state: DisplayListState) -> DisplayList {
        let width = Int(Float(state.worldWidth) * scale)
        let height = Int(Float(state.worldHeight) * scale)
        var list = DisplayList(width: width, height: height)
        hitRegistry = HitRectRegistry()

        // Create a scaled frame provider for children
        let provider = ScaledFrameProvider(
            scale: scale,
            outerPadding: outerPadding,
            fontSize: fontSize,
            lineHeight: lineHeight
        )

        // Render each child in order, writing back mutated frames
        for i in children.indices {
            var child = children[i]
            child.renderScaled(into: &list, state: state, provider: provider)
            children[i] = child
        }

        // Register all hit regions from the display list into the registry
        for item in list.items {
            if let tag = item.actionTag, let rect = item.frame {
                hitRegistry.register(rect: rect, tag: tag)
            }
        }

        return list
    }

    /// Hit-test against the interactive regions registered during the last render.
    ///
    /// Returns the action tag of the topmost region containing (x, y) in
    /// display-list logical pixel coordinates, or nil if none.
    public func hitTest(x: Int, y: Int) -> DisplayActionTag? {
        hitRegistry.hitTest(x: x, y: y)
    }
}

/// Provides scaled frames to child components during render.
public struct ScaledFrameProvider: Sendable {
    public let scale: Float
    public let outerPadding: Int
    public let fontSize: Int
    public let lineHeight: Int

    /// Convert a logical size to display-list pixels.
    public func scaled(_ logical: Int) -> Int {
        Int(Float(logical) * scale)
    }

    /// Convert a logical point to display-list pixels.
    public func scaled(_ point: ComponentPoint) -> ComponentPoint {
        ComponentPoint(x: scaled(point.x), y: scaled(point.y))
    }

    /// Convert a logical frame to display-list pixels.
    public func scaled(_ frame: ComponentFrame) -> ComponentFrame {
        ComponentFrame(origin: scaled(frame.origin), size: ComponentSize(width: scaled(frame.size.width), height: scaled(frame.size.height)))
    }
}

/// Protocol extension to allow components to render with a frame provider.
extension UIComponent {
    /// Default implementation: render without scaling awareness.
    /// Components that need scaled frames should override this.
    public mutating func renderScaled(into list: inout DisplayList, state: DisplayListState, provider: ScaledFrameProvider) {
        render(into: &list, state: state)
    }

    /// Default implementation: render at scale 1.
    /// Components that need scaled frames should override `renderScaled`.
    public mutating func render(into list: inout DisplayList, state: DisplayListState) {
        renderScaled(into: &list, state: state, provider: ScaledFrameProvider(scale: 1, outerPadding: 8, fontSize: 12, lineHeight: 14))
    }
}
