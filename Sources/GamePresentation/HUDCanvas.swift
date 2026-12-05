/// The pixel canvas the HUD and menu screens are rasterized into.
///
/// The HUD is pixel art drawn with `BitmapFont`, so it needs whole-number
/// magnification to stay crisp, and a canvas tall enough for the menu layouts
/// to fit. Both are independent of the simulation's cell grid
/// (`FixtureViewport`): the canvas is the destination area divided by an
/// integer `pixelScale`, chosen so the canvas is at least `designHeight`
/// pixels tall whenever the destination allows it.
///
/// The renderer draws the canvas into `placement` (destination pixels,
/// centered), and `MetalRenderer.hitTest` maps input through the same placement.
public struct HUDCanvas: Equatable, Sendable {
    /// Reference canvas height that the HUD layouts are designed for.
    public static let designHeight = 450

    /// Canvas size in HUD pixels.
    public let width: Int
    public let height: Int
    /// Destination pixels per HUD pixel (≥ 1).
    public let pixelScale: Int
    /// Where the canvas lands in destination pixels: `width * pixelScale` by
    /// `height * pixelScale`, centered in the destination area.
    public let placement: DisplayRect

    /// Builds the canvas for a destination area of `destinationWidth` ×
    /// `destinationHeight` pixels. Returns nil for an empty area.
    public init?(destinationWidth: Int, destinationHeight: Int,
                 designHeight: Int = Self.designHeight) {
        guard destinationWidth > 0, destinationHeight > 0, designHeight > 0 else { return nil }
        let pixelScale = max(1, destinationHeight / designHeight)
        let width = destinationWidth / pixelScale
        let height = destinationHeight / pixelScale
        guard width > 0, height > 0 else { return nil }
        self.width = width
        self.height = height
        self.pixelScale = pixelScale
        self.placement = DisplayRect(
            x: (destinationWidth - width * pixelScale) / 2,
            y: (destinationHeight - height * pixelScale) / 2,
            width: width * pixelScale,
            height: height * pixelScale
        )
    }
}
