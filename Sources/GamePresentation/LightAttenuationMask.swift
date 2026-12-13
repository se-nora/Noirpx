#if canImport(Metal)
import Accelerate
import Metal
#endif

/// Per-texel light mask shared by the CPU light map, the app upload, and the
/// Metal parity harness. x = depth attenuation `1 / penetrationDepth` (0 =
/// clear), y/z/w = absorption per cell for R/G/B (`MaterialOptics.absorption`).
/// Row-major, row 0 = top viewport row, `width` texels per row, no padding.
/// The CPU light map reads `Texel` at 32-bit precision; the GPU texture holds
/// the same values rounded to half precision.
public enum LightAttenuationMask {
    public typealias Texel = SIMD4<Float>
}

#if canImport(Metal)
extension LightAttenuationMask {
    /// r = `Texel.x`, g/b/a = `Texel.y`/`z`/`w`, in half precision: the
    /// format of every rgba16Float lighting mask, bound at
    /// `LightingShaderSource.attenuationTextureIndex` and `glintTextureIndex`.
    public static let pixelFormat: MTLPixelFormat = .rgba16Float
    /// Bytes of one GPU texel: four half-precision channels.
    public static let bytesPerTexel = 4 * MemoryLayout<UInt16>.stride

    /// Bytes of one GPU texture row of `width` texels, no padding.
    public static func bytesPerRow(width: Int) -> Int {
        width * bytesPerTexel
    }

    /// Shader-read rgba16Float lighting mask texture (attenuation or glint)
    /// filled from `texels`; nil when `width` or
    /// `height` is not positive, `texels` holds fewer than `width * height`
    /// values, the device cannot create a texture, or the half-precision
    /// conversion fails.
    public static func makeTexture(device: MTLDevice, texels: [Texel], width: Int, height: Int) -> MTLTexture? {
        guard width > 0, height > 0, texels.count >= width * height else { return nil }
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: pixelFormat,
            width: width,
            height: height,
            mipmapped: false
        )
        descriptor.usage = [.shaderRead]
        guard let texture = device.makeTexture(descriptor: descriptor),
              fill(texture, texels: texels, width: width, height: height) else { return nil }
        return texture
    }

    /// Overwrites the rgba16Float lighting mask `texture` with `texels` in
    /// half precision; false when
    /// `width` or `height` is not positive, `texels` holds fewer than
    /// `width * height` values, the texture is not `width` x `height` in
    /// `pixelFormat`, or the half-precision conversion fails.
    public static func fill(_ texture: MTLTexture, texels: [Texel], width: Int, height: Int) -> Bool {
        guard width > 0, height > 0, texels.count >= width * height,
              texture.width == width, texture.height == height,
              texture.pixelFormat == pixelFormat else { return false }
        let rowBytes = bytesPerRow(width: width)
        let channelsPerRow = width * Texel.scalarCount
        // Half-precision bit patterns; `Float16` is unavailable on x86_64 macOS.
        var halves = [UInt16](repeating: 0, count: channelsPerRow * height)
        let status = texels.withUnsafeBytes { source in
            halves.withUnsafeMutableBytes { destination in
                var floats = vImage_Buffer(
                    data: UnsafeMutableRawPointer(mutating: source.baseAddress!),
                    height: vImagePixelCount(height),
                    width: vImagePixelCount(channelsPerRow),
                    rowBytes: width * MemoryLayout<Texel>.stride
                )
                var rounded = vImage_Buffer(
                    data: destination.baseAddress!,
                    height: vImagePixelCount(height),
                    width: vImagePixelCount(channelsPerRow),
                    rowBytes: rowBytes
                )
                return vImageConvert_PlanarFtoPlanar16F(&floats, &rounded, vImage_Flags(kvImageNoFlags))
            }
        }
        guard status == kvImageNoError else { return false }
        halves.withUnsafeBytes { bytes in
            texture.replace(
                region: MTLRegionMake2D(0, 0, width, height),
                mipmapLevel: 0,
                withBytes: bytes.baseAddress!,
                bytesPerRow: rowBytes
            )
        }
        return true
    }
}
#endif
