import Foundation
import XCTest
@testable import GamePresentation
import SimulationCore

/// The witch's pictures to look at, and the time one of them takes. Both are
/// opt-in: a skipped run is no evidence.
final class WitchRasterizerEvidenceTests: XCTestCase {
    private typealias Fixtures = WitchRasterizerFixtures

    private struct Tile {
        let figure: WitchWalk.Figure
        var isHatWorn = true
        var isWandHeld = true
    }

    private struct Background {
        let name: String
        let wall: [UInt8]
        let floor: [UInt8]
    }

    private static let enlargement = 4
    private static let tileWidth = (1 + enlargement) * WitchRasterizer.width
    private static let tileHeight = enlargement * WitchRasterizer.height
    private static let sheetWidth = 4 * tileWidth
    private static let sheetHeight = 6 * tileHeight

    /// NOIRPX_WITCH_RASTER_SHEET=<absolute dir> writes `lit.png`, over a stone
    /// colour, and `dark.png`, over a dark cave colour. The poses come from
    /// `WitchMotion` and `RagdollBody`. Every tile holds the picture at 1x beside
    /// 4x, with the floor under a witch who stands or lies on it. Two poses to a
    /// row, each facing right and then left: idle, four run phases, rising,
    /// falling, levitating, lying, then idle without the hat and without the
    /// wand. The last place is blank.
    func testWriteSheets() throws {
        guard let path = ProcessInfo.processInfo.environment["NOIRPX_WITCH_RASTER_SHEET"] else {
            throw XCTSkip("Set NOIRPX_WITCH_RASTER_SHEET=<absolute dir> to write the witch sheets.")
        }
        guard path.hasPrefix("/") else {
            return XCTFail("NOIRPX_WITCH_RASTER_SHEET must be an absolute path, not \(path)")
        }
        try FileManager.default.createDirectory(atPath: path, withIntermediateDirectories: true)
        let tiles = try Self.tiles()
        for background in [
            Background(name: "lit", wall: [112, 121, 139], floor: [80, 87, 101]),
            Background(name: "dark", wall: [30, 27, 34], floor: [52, 47, 58]),
        ] {
            try PNGWriter.write(Self.sheet(tiles, over: background), width: Self.sheetWidth,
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

    private static func tiles() throws -> [Tile] {
        let sides = try Fixtures.facings.map { facing -> [Tile] in
            let idle = try WitchWalk.standing(facing).figure("idle")
            let cycle = try WitchWalk.runCycle(facing)
            var figures = [idle]
            figures += stride(from: 0, to: cycle.count, by: cycle.count / 4).map { cycle[$0].figure }
            for state in [WitchMotion.State.rising, .falling, .levitating] {
                figures.append(try WitchWalk.airborne(state, facing: facing))
            }
            figures.append(try WitchWalk.lying(facing))
            return figures.map { Tile(figure: $0) }
                + [Tile(figure: idle, isHatWorn: false), Tile(figure: idle, isWandHeld: false)]
        }
        return zip(sides[0], sides[1]).flatMap { [$0, $1] }
    }

    private static func sheet(_ tiles: [Tile], over background: Background) -> [UInt8] {
        var sheet: [UInt8] = []
        sheet.reserveCapacity(sheetWidth * sheetHeight * 4)
        for _ in 0..<(sheetWidth * sheetHeight) { sheet += background.wall + [255] }
        for (index, tile) in tiles.enumerated() {
            let figure = tile.figure
            let picture = Fixtures.draw(figure.joints, facing: figure.facing, isHatWorn: tile.isHatWorn,
                                        isWandHeld: tile.isWandHeld)
            let left = index % 4 * tileWidth
            let top = index / 4 * tileHeight
            let floorRow = figure.isOnFloor ? picture.firstRow(below: figure.position.y) : WitchRasterizer.height
            for (left, scale) in [(left, 1), (left + WitchRasterizer.width, enlargement)] {
                fill(background.floor, in: &sheet, columns: left..<(left + WitchRasterizer.width * scale),
                     rows: (top + floorRow * scale)..<(top + WitchRasterizer.height * scale))
                paste(picture, into: &sheet, left: left, top: top, scale: scale)
            }
        }
        return sheet
    }

    private static func fill(_ color: [UInt8], in sheet: inout [UInt8], columns: Range<Int>, rows: Range<Int>) {
        for y in rows {
            for x in columns {
                let start = 4 * (y * sheetWidth + x)
                for channel in 0..<3 { sheet[start + channel] = color[channel] }
            }
        }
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
