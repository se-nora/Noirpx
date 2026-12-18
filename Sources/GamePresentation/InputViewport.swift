import Foundation
import SimulationCore

/// Pure helper for mapping view-space input coordinates to simulation cells
/// using a render-sourced `FixtureViewport`.
public enum InputViewport {
    /// Maps a view-space point to a cell using the provided render viewport.
    ///
    /// - Parameters:
    ///   - viewport: The `FixtureViewport` constructed from the render camera
    ///     (integer-rounded position, no world bounds).
    ///   - worldBounds: Optional world bounds for additional clamping. When
    ///     provided, the returned cell lies inside `worldBounds`, so a point in
    ///     the safe-area band the camera shows past a world edge returns `nil`,
    ///     as does a point in the letterbox margin.
    ///   - viewX: View-space X coordinate (view bounds origin).
    ///   - viewY: View-space Y coordinate (view bounds origin).
    ///   - viewWidth: View bounds width.
    ///   - viewHeight: View bounds height.
    ///   - drawableWidth: Drawable width in pixels.
    ///   - drawableHeight: Drawable height in pixels.
    /// - Returns: The mapped `CellPosition`, or `nil` if the point falls
    ///   outside the viewport, letterboxing margins, or optional world bounds.
    public static func cell(
        viewport: FixtureViewport,
        worldBounds: FixtureViewport.CellRange? = nil,
        viewX: Double, viewY: Double,
        viewWidth: Double, viewHeight: Double,
        drawableWidth: Double, drawableHeight: Double
    ) -> CellPosition? {
        guard viewWidth > 0, viewHeight > 0 else { return nil }
        let drawableX = viewX / viewWidth * drawableWidth
        let drawableY = viewY / viewHeight * drawableHeight
        guard let cell = viewport.cell(atX: drawableX, y: drawableY) else { return nil }
        if let bounds = worldBounds, !bounds.contains(cell) { return nil }
        return cell
    }
}