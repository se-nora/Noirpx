import Foundation
import SimulationCore

/// Pure-Swift rasterizer for DisplayList. Integer math only, deterministic.
///
/// Every primitive composites with straight (non-premultiplied) source-over
/// and blends each pixel it covers exactly once: a translucent round rect or
/// stroke has one uniform colour, never darker seams where pieces overlap.
public enum DisplayListRaster {
    /// Rasterizes a display list onto a transparent canvas (alpha 0 where
    /// nothing draws). Translucent items keep their straight alpha, so the
    /// result is blended over the world by HUD alpha (`mix(base, hud.rgb,
    /// hud.a)` in the Metal shader, `HeadlessHUD.composite` on the CPU).
    /// Returns RGBA bytes, top-down row-major, width*height*4 bytes.
    public static func overlay(_ list: DisplayList) -> [UInt8] {
        var pixels = [UInt8](repeating: 0, count: list.width * list.height * 4)
        composite(onto: &pixels, list)
        return pixels
    }

    /// Composites a display list onto `pixels`, an RGBA buffer of the list's
    /// size with any alpha, in place, by straight-alpha source-over:
    /// `outA = a + dstA * (255 - a) / 255`, each colour channel the two
    /// colours weighted by their alphas and divided by `outA`. Over an opaque
    /// destination that is `(src * a + dst * (255 - a) + 127) / 255` and the
    /// pixel stays opaque. Source alpha 0 leaves the destination unchanged.
    /// Items draw in list order, clipped to the canvas and every pushed clip.
    public static func composite(onto pixels: inout [UInt8], _ list: DisplayList) {
        precondition(pixels.count == list.width * list.height * 4,
                     "buffer is not \(list.width)x\(list.height) RGBA")
        let canvas = DisplayRect(x: 0, y: 0, width: list.width, height: list.height)
        pixels.withUnsafeMutableBufferPointer { buffer in
            guard let base = buffer.baseAddress else { return }
            var target = Target(pixels: base, width: list.width, clip: canvas)
            var clipStack: [DisplayRect] = []
            for item in list.items {
                switch item {
                case .clip(let rect):
                    if let rect { clipStack.append(rect) } else { _ = clipStack.popLast() }
                    target.clip = clipStack.reduce(canvas, intersection)
                case .fillRect(let rect, let color):
                    target.fill(rect, color)
                case .strokeRect(let rect, let color, let lineWidth):
                    target.stroke(rect, color, lineWidth: lineWidth)
                case .roundRect(let rect, let color, let cornerRadius):
                    target.roundRect(rect, color, cornerRadius: cornerRadius)
                case .text(let rect, let runs, let baselineFromTop):
                    target.text(rect, runs, baselineFromTop: baselineFromTop)
                case .swatch(let rect, let material):
                    target.fill(rect, DisplayColor.material(material))
                case .hitRegion:
                    // Hit regions are not rasterized
                    break
                }
            }
        }
    }

    /// Rasterizes a display list over a solid background colour. With an
    /// opaque background (the default, black) every pixel comes out opaque:
    /// for paths that present the raster as the whole picture (the loading
    /// screen, the HUD-only menu frames), where translucent fills must blend
    /// over a defined colour.
    public static func rasterize(_ list: DisplayList, background: DisplayColor = .rgba(0, 0, 0, 255)) -> [UInt8] {
        let pixelCount = list.width * list.height
        var pixels = [UInt8](repeating: 0, count: pixelCount * 4)
        // Fill background
        for i in 0..<pixelCount {
            let offset = i * 4
            pixels[offset] = background.r
            pixels[offset + 1] = background.g
            pixels[offset + 2] = background.b
            pixels[offset + 3] = background.a
        }
        composite(onto: &pixels, list)
        return pixels
    }

    // MARK: - Private drawing primitives

    /// Straight-alpha source-over of `c` onto the RGBA pixel at `p`.
    @inline(__always)
    private static func blend(_ p: UnsafeMutablePointer<UInt8>, _ c: DisplayColor) {
        let a = Int(c.a)
        if a == 0 { return }
        if a == 255 {
            p[0] = c.r; p[1] = c.g; p[2] = c.b; p[3] = 255
            return
        }
        let d = Int(p[3])
        if d == 0 {
            p[0] = c.r; p[1] = c.g; p[2] = c.b; p[3] = c.a
            return
        }
        if d == 255 {
            let inverse = 255 - a
            p[0] = UInt8((Int(c.r) * a + Int(p[0]) * inverse + 127) / 255)
            p[1] = UInt8((Int(c.g) * a + Int(p[1]) * inverse + 127) / 255)
            p[2] = UInt8((Int(c.b) * a + Int(p[2]) * inverse + 127) / 255)
            return
        }
        // Both alphas are partial, so the denominator is at least 255.
        let weightedDestination = d * (255 - a)
        let denominator = a * 255 + weightedDestination
        let weightedSource = a * 255
        p[0] = UInt8((Int(c.r) * weightedSource + Int(p[0]) * weightedDestination + denominator / 2) / denominator)
        p[1] = UInt8((Int(c.g) * weightedSource + Int(p[1]) * weightedDestination + denominator / 2) / denominator)
        p[2] = UInt8((Int(c.b) * weightedSource + Int(p[2]) * weightedDestination + denominator / 2) / denominator)
        p[3] = UInt8(a + (weightedDestination + 127) / 255)
    }

    private static func intersection(_ a: DisplayRect, _ b: DisplayRect) -> DisplayRect {
        let x0 = max(a.x, b.x)
        let y0 = max(a.y, b.y)
        let x1 = min(a.x + a.width, b.x + b.width)
        let y1 = min(a.y + a.height, b.y + b.height)
        return DisplayRect(x: x0, y: y0, width: max(0, x1 - x0), height: max(0, y1 - y0))
    }

    /// The buffer being drawn, valid only inside `composite(onto:)`: its
    /// bytes, row width in pixels, and the effective clip (the canvas
    /// intersected with every pushed clip rect).
    private struct Target {
        let pixels: UnsafeMutablePointer<UInt8>
        let width: Int
        var clip: DisplayRect

        /// Blends `color` once into the pixels `x0..<x1` of row `y` that lie
        /// inside the clip.
        func blendSpan(y: Int, x0: Int, x1: Int, _ color: DisplayColor) {
            guard color.a > 0, y >= clip.y, y < clip.y + clip.height else { return }
            let start = max(x0, clip.x)
            let end = min(x1, clip.x + clip.width)
            guard start < end else { return }
            var p = pixels + (y * width + start) * 4
            if color.a == 255 {
                for _ in start..<end {
                    p[0] = color.r; p[1] = color.g; p[2] = color.b; p[3] = 255
                    p += 4
                }
            } else {
                for _ in start..<end {
                    DisplayListRaster.blend(p, color)
                    p += 4
                }
            }
        }

        /// The rows of `rect` (offsets from `rect.y`) that lie inside the clip.
        func visibleRows(of rect: DisplayRect) -> Range<Int>? {
            let first = max(0, clip.y - rect.y)
            let end = min(rect.height, clip.y + clip.height - rect.y)
            return first < end ? first..<end : nil
        }

        func fill(_ rect: DisplayRect, _ color: DisplayColor) {
            guard color.a > 0, let rows = visibleRows(of: rect) else { return }
            for row in rows {
                blendSpan(y: rect.y + row, x0: rect.x, x1: rect.x + rect.width, color)
            }
        }

        /// The outline `lineWidth` pixels thick inside `rect`; bands wider
        /// than the rect cover it whole.
        func stroke(_ rect: DisplayRect, _ color: DisplayColor, lineWidth: Int) {
            guard rect.width > 0, rect.height > 0, lineWidth > 0, color.a > 0,
                  let rows = visibleRows(of: rect) else { return }
            let top = min(lineWidth, rect.height)
            let bottomStart = max(top, rect.height - lineWidth)
            let leftEnd = min(lineWidth, rect.width)
            let rightStart = max(leftEnd, rect.width - lineWidth)
            for row in rows {
                let y = rect.y + row
                if row < top || row >= bottomStart {
                    blendSpan(y: y, x0: rect.x, x1: rect.x + rect.width, color)
                } else {
                    blendSpan(y: y, x0: rect.x, x1: rect.x + leftEnd, color)
                    blendSpan(y: y, x0: rect.x + rightStart, x1: rect.x + rect.width, color)
                }
            }
        }

        /// `rect` with quarter-circle corners of `cornerRadius`, clamped to
        /// half the rect's width and height so nothing draws outside it.
        /// Corner pixel (cx, cy), counted from the corner, is covered when
        /// `(r - cx)² + (r - cy)² <= r²`.
        func roundRect(_ rect: DisplayRect, _ color: DisplayColor, cornerRadius: Int) {
            let radius = max(0, min(cornerRadius, rect.width / 2, rect.height / 2))
            guard radius > 0 else { return fill(rect, color) }
            guard color.a > 0, let rows = visibleRows(of: rect) else { return }
            // Per corner row, the first covered column from the rect's edge.
            let insets = (0..<radius).map { cy in
                let dy = radius - cy
                return (0..<radius).first { cx in
                    let dx = radius - cx
                    return dx * dx + dy * dy <= radius * radius
                } ?? radius
            }
            for row in rows {
                let cornerRow = row < radius ? row : (row >= rect.height - radius ? rect.height - 1 - row : nil)
                let inset = cornerRow.map { insets[$0] } ?? 0
                blendSpan(y: rect.y + row, x0: rect.x + inset, x1: rect.x + rect.width - inset, color)
            }
        }

        func text(_ rect: DisplayRect, _ runs: [DisplayTextRun], baselineFromTop: Int) {
            var cursorX = rect.x
            let baselineY = rect.y + baselineFromTop
            for run in runs {
                for scalar in run.text.unicodeScalars {
                    let ch = Character(scalar)
                    let glyph = BitmapFont.glyph(ch)
                    let gw = BitmapFont.glyphWidth
                    let s = run.scale
                    // The glyph's 7 rows (each `s` pixels tall) end one row above the baseline.
                    let glyphTop = baselineY - (BitmapFont.glyphHeight - 1) * s
                    for gy in 0..<glyph.count {
                        let row = glyph[gy]
                        for gx in 0..<5 { // 5 pixel columns, bits 7..3
                            guard row & (0x80 >> gx) != 0 else { continue }
                            let x = cursorX + gx * s
                            for sy in 0..<s {
                                blendSpan(y: glyphTop + gy * s + sy, x0: x, x1: x + s, run.color)
                            }
                        }
                    }
                    cursorX += gw * s
                }
            }
        }
    }
}
