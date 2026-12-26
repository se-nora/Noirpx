import Foundation
import XCTest
@testable import GamePresentation
import SimulationCore

/// The witch's pictures to look at, and the time one of them takes. Both are
/// opt-in: a skipped run is no evidence.
final class WitchRasterizerEvidenceTests: XCTestCase {
    private typealias Fixtures = WitchRasterizerFixtures

    private struct Tile {
        let pose: Fixtures.Pose
        var isHatWorn = true
        var isWandHeld = true
    }

    /// Two to a row, each facing right and then left. The eighth place is blank.
    private static let tiles = Fixtures.all.map { Tile(pose: $0) } + [
        Tile(pose: Fixtures.reference, isHatWorn: false),
        Tile(pose: Fixtures.reference, isWandHeld: false),
    ]
    private static let tileWidth = 320
    private static let tileHeight = 256
    private static let sheetWidth = 4 * tileWidth
    private static let sheetHeight = 4 * tileHeight
    private static let enlargement = 4

    /// NOIRPX_WITCH_RASTER_SHEET=<absolute dir> writes `lit.png`, over a stone
    /// colour, and `dark.png`, over a dark cave colour. Every tile holds the
    /// picture at 1x beside 4x.
    func testWriteSheets() throws {
        guard let path = ProcessInfo.processInfo.environment["NOIRPX_WITCH_RASTER_SHEET"] else {
            throw XCTSkip("Set NOIRPX_WITCH_RASTER_SHEET=<absolute dir> to write the witch sheets.")
        }
        guard path.hasPrefix("/") else {
            return XCTFail("NOIRPX_WITCH_RASTER_SHEET must be an absolute path, not \(path)")
        }
        try FileManager.default.createDirectory(atPath: path, withIntermediateDirectories: true)
        let backgrounds: [(name: String, color: [UInt8])] = [("lit", [112, 121, 139]), ("dark", [30, 27, 34])]
        for background in backgrounds {
            try PNGWriter.write(Self.sheet(over: background.color), width: Self.sheetWidth,
                                height: Self.sheetHeight, to: "\(path)/\(background.name).png")
        }
    }

    /// NOIRPX_BENCHMARK=1. The median time of one call on the reference pose.
    /// Asserts no time.
    func testRasterizeTiming() throws {
        guard ProcessInfo.processInfo.environment["NOIRPX_BENCHMARK"] == "1" else {
            throw XCTSkip("Set NOIRPX_BENCHMARK=1 to time the witch rasteriser.")
        }
        let warmUpCalls = 200, timedCalls = 2001
        let joints = Fixtures.worldJoints(Fixtures.reference)
        var rasterizer = WitchRasterizer()
        var pixels = [UInt8](repeating: 0, count: WitchRasterizer.byteCount)
        var checksum = 0
        var nanoseconds: [UInt64] = []
        for call in 0..<(warmUpCalls + timedCalls) {
            let start = DispatchTime.now().uptimeNanoseconds
            let origin = rasterizer.rasterize(joints: joints, facing: .right, isHatWorn: true,
                                              isWandHeld: true, into: &pixels)
            let elapsed = DispatchTime.now().uptimeNanoseconds - start
            checksum &+= origin.x &+ Int(pixels[4 * call + 3])
            if call >= warmUpCalls { nanoseconds.append(elapsed) }
        }
        nanoseconds.sort()
        let median = Double(nanoseconds[timedCalls / 2]) / 1_000
        let slow = Double(nanoseconds[timedCalls * 95 / 100]) / 1_000
        print("WITCH_RASTER_BENCH median_us=\(String(format: "%.1f", median))"
            + " p95_us=\(String(format: "%.1f", slow)) calls=\(timedCalls) checksum=\(checksum)")
    }

    private static func sheet(over background: [UInt8]) -> [UInt8] {
        var sheet: [UInt8] = []
        sheet.reserveCapacity(sheetWidth * sheetHeight * 4)
        for _ in 0..<(sheetWidth * sheetHeight) { sheet += background + [255] }
        for (index, tile) in tiles.enumerated() {
            for (turn, facing) in Fixtures.facings.enumerated() {
                let picture = Fixtures.draw(Fixtures.worldJoints(tile.pose, facing: facing), facing: facing,
                                            isHatWorn: tile.isHatWorn, isWandHeld: tile.isWandHeld)
                let left = (2 * (index % 2) + turn) * tileWidth
                let top = index / 2 * tileHeight
                paste(picture, into: &sheet, left: left, top: top, scale: 1)
                paste(picture, into: &sheet, left: left + WitchRasterizer.width, top: top, scale: enlargement)
            }
        }
        return sheet
    }

    /// Every pixel that is not empty is drawn opaque, as alpha is only a mark.
    private static func paste(_ picture: Fixtures.Picture, into sheet: inout [UInt8],
                              left: Int, top: Int, scale: Int) {
        for y in 0..<(WitchRasterizer.height * scale) {
            for x in 0..<(WitchRasterizer.width * scale) {
                let rgba = picture.rgba(column: x / scale, row: y / scale)
                guard rgba[3] != 0 else { continue }
                let start = 4 * ((top + y) * sheetWidth + left + x)
                for channel in 0..<3 { sheet[start + channel] = rgba[channel] }
            }
        }
    }
}
