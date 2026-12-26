/// Nearest-neighbor upscale of RGBA pixels from (fromWidth × fromHeight) to
/// (toWidth × toHeight). Each output pixel takes the cell under its centre, as
/// MetalRenderer's nearest sampling does, so the cell grid and HUD scale
/// cleanly to production resolution.
public func upscaleNearest(_ pixels: [UInt8], fromWidth: Int, fromHeight: Int,
                           toWidth: Int, toHeight: Int) -> [UInt8] {
    precondition(pixels.count == fromWidth * fromHeight * 4)
    var out = [UInt8](repeating: 0, count: toWidth * toHeight * 4)
    // floor((x + 0.5) * from / to), in integers.
    let sourceColumns = (0..<toWidth).map { (2 * $0 + 1) * fromWidth / (2 * toWidth) }
    for y in 0..<toHeight {
        let srcRow = (2 * y + 1) * fromHeight / (2 * toHeight) * fromWidth
        let dstRow = y * toWidth
        for x in 0..<toWidth {
            let srcIdx = (srcRow + sourceColumns[x]) * 4
            let dstIdx = (dstRow + x) * 4
            out[dstIdx] = pixels[srcIdx]
            out[dstIdx + 1] = pixels[srcIdx + 1]
            out[dstIdx + 2] = pixels[srcIdx + 2]
            out[dstIdx + 3] = pixels[srcIdx + 3]
        }
    }
    return out
}
