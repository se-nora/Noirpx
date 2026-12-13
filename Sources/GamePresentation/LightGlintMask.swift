/// Per-texel surface mask of the glint term, built by `LightingPass.lightMasks`
/// in the same pass as the attenuation mask. A surface texel is a reflective
/// cell (non-zero `MaterialOptics.reflectionTint`) that shares an edge with a
/// clear cell; it holds `(rawNormalX, rawNormalY, Float(material.rawValue), 1)`.
/// Every other texel is `.zero`, so `w > 0.5` marks a surface.
///
/// The raw normal is the sum, over the 8 clear neighbours, of `weight * (dx, dy)`
/// in texel space (y points down), with weight 2 for an edge neighbour and 1
/// for a diagonal one: each component is an integer in -4...4, and a flat
/// surface with air above gives (0, -4). Integers and raw values are exact in
/// half precision, so the GPU texel (uploaded with `LightAttenuationMask.fill`)
/// equals the CPU texel bit for bit. Row-major, row 0 = top viewport row,
/// `width` texels per row, no padding.
public enum LightGlintMask {
    public typealias Texel = SIMD4<Float>

    /// A mask with no surface texel: the light map adds no glint.
    public static func empty(width: Int, height: Int) -> [Texel] {
        [Texel](repeating: .zero, count: max(0, width * height))
    }
}
