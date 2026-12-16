/// Per-texel cell mask of the light map, built by `LightingPass.lightMasks` in
/// the same pass as the attenuation mask: the glint surface of reflective
/// cells and the self-light floor of emitting cells. `w` holds the flags
/// `surfaceFlag + selfLightFloorFlag` (values 0...3, read with `flags(_:)`).
///
/// A surface texel is a reflective cell (non-zero
/// `MaterialOptics.reflectionTint`) that shares an edge with a clear cell; it
/// holds `(rawNormalX, rawNormalY, Float(material.rawValue), flags)` with
/// `surfaceFlag` set. An emitting cell (`FixturePixels.emissiveLight` is
/// non-nil) sets `selfLightFloorFlag`: the light map raises each RGB channel
/// of its texel to at least `LightingPass.selfLightFloor`. A non-surface
/// emitter texel is `(0, 0, 0, 2)`; every other texel is `.zero`.
///
/// The raw normal is the sum, over the 8 clear neighbours, of `weight * (dx, dy)`
/// in texel space (y points down), with weight 2 for an edge neighbour and 1
/// for a diagonal one: each component is an integer in -4...4, and a flat
/// surface with air above gives (0, -4). Integers and raw values are exact in
/// half precision, so the GPU texel (uploaded with `LightAttenuationMask.fill`)
/// equals the CPU texel bit for bit. Row-major, row 0 = top viewport row,
/// `width` texels per row, no padding.
///
/// The name comes from the glint surface; the same texel also carries the
/// self-light floor flag, so the kernel reads one texture for both.
public enum LightGlintMask {
    public typealias Texel = SIMD4<Float>

    /// Flag of a glint surface texel.
    public static let surfaceFlag: UInt32 = 1

    /// Flag of an emitting cell's texel, raised to `LightingPass.selfLightFloor`.
    public static let selfLightFloorFlag: UInt32 = 2

    /// The flags in `texel.w`, decoded as the Metal kernel decodes them
    /// (`uint(surface.w + 0.5f)`).
    @inline(__always)
    public static func flags(_ texel: Texel) -> UInt32 {
        UInt32(texel.w + 0.5)
    }

    /// A mask with no flagged texel: the light map adds no glint and raises no
    /// texel to the self-light floor.
    public static func empty(width: Int, height: Int) -> [Texel] {
        [Texel](repeating: .zero, count: max(0, width * height))
    }
}
