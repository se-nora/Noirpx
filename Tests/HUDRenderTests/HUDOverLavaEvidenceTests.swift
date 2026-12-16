import Foundation
@testable import GamePresentation
import XCTest
@testable import HUDRender

/// Opt-in evidence for HUD compositing over a bright world: the raster cost
/// of the screens with the largest translucent fills, and the pause overlay
/// and world map composited over a lava-coloured frame. Neither test asserts
/// a timing or a picture.
final class HUDOverLavaEvidenceTests: XCTestCase {
    /// A uniform frame in the colour of molten lava.
    private static let lava: [UInt8] = [255, 68, 51, 255]

    /// The HUD state of the catalog entry `name`.
    private func state(_ name: String) throws -> DisplayListState {
        let entry = try XCTUnwrap(try UICatalog.entries().first { $0.name == name },
                                  "UICatalog has no \(name) entry")
        guard case .hud(let state) = entry.content else {
            throw UICatalog.CatalogError("UICatalog entry \(name) is not a HUD frame")
        }
        return state
    }

    /// NOIRPX_BENCHMARK=1. Median milliseconds of `DisplayListRaster.overlay`
    /// over 50 runs after 5 warmups, per catalog entry, on the catalog canvas.
    func testHUDRasterTiming() throws {
        guard ProcessInfo.processInfo.environment["NOIRPX_BENCHMARK"] == "1" else {
            throw XCTSkip("Set NOIRPX_BENCHMARK=1 to time the HUD raster.")
        }
        let canvas = try UICatalog.canvas().canvas
        for name in ["pause", "world-map", "streamed-map"] {
            var ui = GameUI.standard(canvas: canvas)
            let list = ui.displayList(state: try state(name))
            var checksum = 0
            for _ in 0..<5 { checksum &+= Int(DisplayListRaster.overlay(list)[3]) }
            var samples: [Double] = []
            for _ in 0..<50 {
                let start = DispatchTime.now().uptimeNanoseconds
                let pixels = DisplayListRaster.overlay(list)
                samples.append(Double(DispatchTime.now().uptimeNanoseconds - start) / 1_000_000)
                checksum &+= Int(pixels[3])
            }
            samples.sort()
            let median = (samples[24] + samples[25]) / 2
            print("HUD_RASTER_TIMING entry=\(name) canvas=\(canvas.width)x\(canvas.height)"
                  + " items=\(list.items.count) median_ms=\(String(format: "%.3f", median))"
                  + " min_ms=\(String(format: "%.3f", samples[0])) checksum=\(checksum)")
        }
    }

    /// NOIRPX_HUD_OVER_LAVA_PICTURES=<absolute directory>. Writes
    /// `pause-over-lava.png` and `map-over-lava.png`: the catalog's pause and
    /// world-map states composited by `HeadlessHUD` over a uniform lava frame.
    func testWritePauseAndMapOverLava() throws {
        guard let path = ProcessInfo.processInfo.environment["NOIRPX_HUD_OVER_LAVA_PICTURES"] else {
            throw XCTSkip("Set NOIRPX_HUD_OVER_LAVA_PICTURES=<absolute directory> to write the pictures.")
        }
        let directory = URL(fileURLWithPath: path, isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let canvas = try UICatalog.canvas().canvas
        for (name, file) in [("pause", "pause-over-lava.png"), ("world-map", "map-over-lava.png")] {
            var pixels = [UInt8]()
            pixels.reserveCapacity(canvas.width * canvas.height * 4)
            for _ in 0..<(canvas.width * canvas.height) { pixels.append(contentsOf: Self.lava) }
            HeadlessHUD.composite(state: try state(name), canvas: canvas, onto: &pixels,
                                  width: canvas.width, height: canvas.height)
            try PNGWriter.pngData(pixels, width: canvas.width, height: canvas.height)
                .write(to: directory.appendingPathComponent(file))
        }
    }
}
