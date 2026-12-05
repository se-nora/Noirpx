/// Safe-area insets of the HUD canvas, in HUD canvas pixels (see `HUDCanvas`).
///
/// The world draws edge to edge, under the macOS title bar and the iOS notch,
/// status bar, and home indicator. HUD components that must stay readable and
/// tappable lay themselves out inside these insets. The host derives them from
/// its view's safe area with `canvasInsets(...)`; headless states use `.zero`.
public struct HUDInsets: Equatable, Sendable {
    public let top: Int
    public let left: Int
    public let bottom: Int
    public let right: Int

    public static let zero = HUDInsets(top: 0, left: 0, bottom: 0, right: 0)

    /// Negative values clamp to 0: an inset only ever shrinks the usable area.
    public init(top: Int = 0, left: Int = 0, bottom: Int = 0, right: Int = 0) {
        self.top = max(0, top)
        self.left = max(0, left)
        self.bottom = max(0, bottom)
        self.right = max(0, right)
    }

    /// Converts view safe-area insets to canvas pixels.
    ///
    /// - Parameters:
    ///   - top/left/bottom/right: the view's safe-area insets in drawable pixels.
    ///   - drawableWidth/drawableHeight: the drawable size the insets refer to.
    ///   - destinationX/Y/Width/Height: where the canvas is drawn, in drawable
    ///     pixels (it may be letterboxed inside the drawable).
    ///   - canvasWidth/canvasHeight: the canvas size in HUD pixels.
    /// - Returns: for each edge, the part of the inset that overlaps the
    ///   destination rect, divided by (destination size / canvas size) and
    ///   rounded up, so content laid out inside the result never reaches the
    ///   unsafe area. Returns `.zero` for an empty or non-finite geometry.
    public static func canvasInsets(
        top: Double, left: Double, bottom: Double, right: Double,
        drawableWidth: Double, drawableHeight: Double,
        destinationX: Double, destinationY: Double,
        destinationWidth: Double, destinationHeight: Double,
        canvasWidth: Int, canvasHeight: Int
    ) -> HUDInsets {
        let values = [top, left, bottom, right, drawableWidth, drawableHeight,
                      destinationX, destinationY, destinationWidth, destinationHeight]
        guard values.allSatisfy(\.isFinite),
              destinationWidth > 0, destinationHeight > 0,
              canvasWidth > 0, canvasHeight > 0 else { return .zero }

        func overlap(_ value: Double, span: Double) -> Double {
            min(max(0, value), span)
        }
        let topOverlap = overlap(top - destinationY, span: destinationHeight)
        let leftOverlap = overlap(left - destinationX, span: destinationWidth)
        let bottomOverlap = overlap(destinationY + destinationHeight - (drawableHeight - bottom),
                                    span: destinationHeight)
        let rightOverlap = overlap(destinationX + destinationWidth - (drawableWidth - right),
                                   span: destinationWidth)

        let pixelsPerCanvasX = destinationWidth / Double(canvasWidth)
        let pixelsPerCanvasY = destinationHeight / Double(canvasHeight)
        // Round up, ignoring floating-point noise just above a whole pixel
        // (e.g. 28.0000001 stays 28).
        func canvasPixels(_ drawablePixels: Double, per scale: Double) -> Int {
            Int((drawablePixels / scale - 1e-6).rounded(.up))
        }
        return HUDInsets(
            top: canvasPixels(topOverlap, per: pixelsPerCanvasY),
            left: canvasPixels(leftOverlap, per: pixelsPerCanvasX),
            bottom: canvasPixels(bottomOverlap, per: pixelsPerCanvasY),
            right: canvasPixels(rightOverlap, per: pixelsPerCanvasX)
        )
    }
}
