#if canImport(Metal)
import Metal
import XCTest
import GamePresentation

/// `fill` refills a reused mask texture; it must reject a texture of another
/// size and write the same half-precision bytes `makeTexture` does.
final class LightAttenuationMaskFillTests: XCTestCase {
    private let width = 5
    private let height = 3

    private func texels() -> [LightAttenuationMask.Texel] {
        (0..<(width * height)).map { index in
            let value = Float(index)
            return LightAttenuationMask.Texel(1 / (value + 1), value * 0.1, 0.333 * value, 2.5 - value * 0.07)
        }
    }

    private func blankTexture(_ device: MTLDevice, width: Int, height: Int,
                              pixelFormat: MTLPixelFormat = LightAttenuationMask.pixelFormat) throws -> MTLTexture {
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: pixelFormat,
            width: width,
            height: height,
            mipmapped: false
        )
        descriptor.usage = [.shaderRead]
        return try XCTUnwrap(device.makeTexture(descriptor: descriptor))
    }

    private func bytes(of texture: MTLTexture) -> [UInt8] {
        let rowBytes = LightAttenuationMask.bytesPerRow(width: texture.width)
        var bytes = [UInt8](repeating: 0, count: rowBytes * texture.height)
        bytes.withUnsafeMutableBytes { destination in
            texture.getBytes(
                destination.baseAddress!,
                bytesPerRow: rowBytes,
                from: MTLRegionMake2D(0, 0, texture.width, texture.height),
                mipmapLevel: 0
            )
        }
        return bytes
    }

    func testFillRejectsWrongHeightPixelFormatAndTooFewTexels() throws {
        let device = try XCTUnwrap(MTLCreateSystemDefaultDevice(), "No Metal device")
        let texels = texels()

        let wrongHeight = try blankTexture(device, width: width, height: height + 1)
        XCTAssertFalse(LightAttenuationMask.fill(wrongHeight, texels: texels, width: width, height: height))

        let wrongFormat = try blankTexture(device, width: width, height: height, pixelFormat: .rgba8Unorm)
        XCTAssertFalse(LightAttenuationMask.fill(wrongFormat, texels: texels, width: width, height: height))

        let texture = try blankTexture(device, width: width, height: height)
        XCTAssertFalse(LightAttenuationMask.fill(texture, texels: Array(texels.dropLast()),
                                                 width: width, height: height))
    }

    func testFillRejectsWrongSizeAndMatchesMakeTexture() throws {
        let device = try XCTUnwrap(MTLCreateSystemDefaultDevice(), "No Metal device")
        let texels = texels()

        let wrongSize = try blankTexture(device, width: width + 1, height: height)
        XCTAssertFalse(LightAttenuationMask.fill(wrongSize, texels: texels, width: width, height: height))

        let made = try XCTUnwrap(LightAttenuationMask.makeTexture(
            device: device,
            texels: texels,
            width: width,
            height: height
        ))
        let filled = try blankTexture(device, width: width, height: height)
        XCTAssertTrue(LightAttenuationMask.fill(filled, texels: texels, width: width, height: height))
        let filledBytes = bytes(of: filled)
        XCTAssertTrue(filledBytes.contains { $0 != 0 })
        XCTAssertEqual(filledBytes, bytes(of: made))
    }
}
#endif
