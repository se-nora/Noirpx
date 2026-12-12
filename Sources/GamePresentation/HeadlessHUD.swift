import Foundation

/// Draws the standard HUD into a frame the way `MetalRenderer` draws it on
/// screen, for headless renderers (`CaptureComparison`, `HUDRender`):
/// build the `GameUI.standard` display list for the HUD canvas, rasterize it
/// at canvas resolution (`DisplayListRaster.overlay`), scale it by the
/// canvas `pixelScale` with nearest-neighbour sampling into the canvas
/// `placement`, and blend it over the frame by HUD alpha, as the Metal
/// fragment shader does (`mix(base, hud.rgb, hud.a)`).
public enum HeadlessHUD {
    /// Composites the standard HUD for `state` onto `pixels`, an RGBA frame of
    /// `width` × `height` (the destination `canvas` was built for). `state`
    /// must carry the canvas as its viewport (`viewportWidth/Height`).
    /// Returns the canvas display list (canvas pixels) that was drawn.
    @discardableResult
    public static func composite(state: DisplayListState, canvas: HUDCanvas,
                                 onto pixels: inout [UInt8], width: Int, height: Int) -> DisplayList {
        composite(state: state, canvas: canvas, ui: GameUI.standard(canvas: canvas),
                  onto: &pixels, width: width, height: height)
    }

    /// Composites `ui`'s display list for `state` the same way: for a
    /// renderer that draws only part of the standard tree (a capture showing
    /// just `HudBar`). `ui` must be built at scale 1 on `canvas`, as
    /// `GameUI.standard` is.
    @discardableResult
    public static func composite(state: DisplayListState, canvas: HUDCanvas, ui: GameUI,
                                 onto pixels: inout [UInt8], width: Int, height: Int) -> DisplayList {
        precondition(state.viewportWidth == canvas.width && state.viewportHeight == canvas.height,
                     "HUD state viewport \(state.viewportWidth)x\(state.viewportHeight) is not the canvas \(canvas.width)x\(canvas.height)")
        precondition(pixels.count == width * height * 4, "frame is not \(width)x\(height) RGBA")
        precondition(canvas.placement.x >= 0 && canvas.placement.y >= 0
                     && canvas.placement.x + canvas.placement.width <= width
                     && canvas.placement.y + canvas.placement.height <= height,
                     "canvas placement \(canvas.placement) is outside the \(width)x\(height) frame")
        var ui = ui
        let list = ui.displayList(state: state)
        let overlay = DisplayListRaster.overlay(list)
        let scale = canvas.pixelScale
        for y in 0..<canvas.placement.height {
            let sourceRow = (y / scale) * list.width
            let destinationRow = (canvas.placement.y + y) * width + canvas.placement.x
            for x in 0..<canvas.placement.width {
                let source = (sourceRow + x / scale) * 4
                let alpha = Int(overlay[source + 3])
                guard alpha > 0 else { continue }
                let destination = (destinationRow + x) * 4
                for channel in 0..<3 {
                    let hud = Int(overlay[source + channel])
                    let base = Int(pixels[destination + channel])
                    pixels[destination + channel] = UInt8((hud * alpha + base * (255 - alpha) + 127) / 255)
                }
            }
        }
        return list
    }
}
