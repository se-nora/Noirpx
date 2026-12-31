import CoreGraphics
import CoreText
import Foundation
import GamePresentation
import ImageIO
import UniformTypeIdentifiers
@testable import SimulationCore

/// RGBA pixels, rows from the top.
struct SpikeImage: Equatable {
    let width: Int
    let height: Int
    var pixels: [UInt8]

    /// A scene's view: the grid, with the pieces in flight in front of it. A
    /// piece keeps the texture it had where it came free.
    init(snapshot: SimulationSnapshot, pieces: [SpikeFallingPiece]) {
        guard let viewport = FixtureViewport(drawableWidth: Double(SpikeScene.viewportColumns * 10),
                                             drawableHeight: Double(SpikeScene.viewportRows * 10),
                                             center: SpikeScene.viewportCenter,
                                             longEdgeCells: SpikeScene.viewportColumns),
              viewport.columns == SpikeScene.viewportColumns, viewport.rows == SpikeScene.viewportRows
        else { preconditionFailure("The scene view is a valid viewport") }
        width = viewport.columns
        height = viewport.rows
        pixels = FixturePixels.rgba(snapshot: snapshot, viewport: viewport)
        for piece in pieces {
            for cell in piece.cells {
                let position = piece.current(cell.position)
                let column = position.x - viewport.center.x + width / 2
                let row = height / 2 - 1 - position.y + viewport.center.y
                guard (0..<width).contains(column), (0..<height).contains(row) else { continue }
                // As the grid does, only pitch and oil show their burning.
                let showsBurning = cell.material == .pitch || cell.material == .oil
                let color = FixturePixels.cellColor(material: cell.material,
                                                    isBurning: showsBurning && cell.thermal.isBurning,
                                                    worldX: cell.position.x, worldY: cell.position.y,
                                                    tick: snapshot.tick)
                FixturePixels.storeRGBA(color, into: &pixels, pixel: row * width + column)
            }
        }
    }

    private init(width: Int, height: Int, pixels: [UInt8]) {
        self.width = width
        self.height = height
        self.pixels = pixels
    }

    func scaled(by factor: Int) -> SpikeImage {
        SpikeImage(width: width * factor, height: height * factor,
                   pixels: upscaleNearest(pixels, fromWidth: width, fromHeight: height,
                                          toWidth: width * factor, toHeight: height * factor))
    }

    /// Every channel's distance from `other`, times `gain`; opaque.
    func difference(from other: SpikeImage, gain: Int) -> SpikeImage {
        precondition(width == other.width && height == other.height, "Both images show the same view")
        var result = self
        for index in pixels.indices {
            let distance = abs(Int(pixels[index]) - Int(other.pixels[index]))
            result.pixels[index] = index % 4 == 3 ? 255 : UInt8(min(255, distance * gain))
        }
        return result
    }

    func writePNG(to url: URL) throws {
        try SpikeCanvas.writePNG(makeCGImage(), to: url)
    }

    func makeCGImage() throws -> CGImage {
        guard let colorSpace = CGColorSpace(name: CGColorSpace.sRGB),
              let provider = CGDataProvider(data: Data(pixels) as CFData),
              let image = CGImage(width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32,
                                  bytesPerRow: width * 4, space: colorSpace,
                                  bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipLast.rawValue),
                                  provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent)
        else { throw SpikePictureError.cannotDraw }
        return image
    }
}

enum SpikePictureError: Error {
    case cannotDraw
    case cannotWrite(path: String)
}

/// A sheet of labelled pictures. Positions count from the top left.
struct SpikeCanvas {
    private let height: Int
    private let context: CGContext

    init(width: Int, height: Int) throws {
        guard let colorSpace = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
                                      bytesPerRow: width * 4, space: colorSpace,
                                      bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)
        else { throw SpikePictureError.cannotDraw }
        self.height = height
        self.context = context
        context.interpolationQuality = .none
        context.setFillColor(CGColor(srgbRed: 0.09, green: 0.1, blue: 0.13, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
    }

    func draw(_ image: SpikeImage, x: Int, y: Int) throws {
        context.draw(try image.makeCGImage(),
                     in: CGRect(x: x, y: height - y - image.height, width: image.width, height: image.height))
    }

    /// `baseline` is the row the letters stand on.
    func text(_ string: String, x: Int, baseline: Int, size: CGFloat) {
        let attributes: [NSAttributedString.Key: Any] = [
            NSAttributedString.Key(kCTFontAttributeName as String): CTFontCreateWithName("Monaco" as CFString, size, nil),
            NSAttributedString.Key(kCTForegroundColorAttributeName as String): CGColor(gray: 0.95, alpha: 1),
        ]
        context.textPosition = CGPoint(x: x, y: height - baseline)
        CTLineDraw(CTLineCreateWithAttributedString(NSAttributedString(string: string, attributes: attributes)), context)
    }

    func writePNG(to url: URL) throws {
        guard let image = context.makeImage() else { throw SpikePictureError.cannotDraw }
        try Self.writePNG(image, to: url)
    }

    static func writePNG(_ image: CGImage, to url: URL) throws {
        guard let destination = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil)
        else { throw SpikePictureError.cannotWrite(path: url.path) }
        CGImageDestinationAddImage(destination, image, nil)
        guard CGImageDestinationFinalize(destination) else { throw SpikePictureError.cannotWrite(path: url.path) }
    }
}
