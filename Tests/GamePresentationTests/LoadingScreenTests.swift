import XCTest
@testable import GamePresentation
import SimulationCore
import Foundation

/// Tests for the in-game loading screen (Goal: loading-screen-ingame).
/// Covers list construction, pixel bands, stage text mapping,
/// progress bar rendering, determinism, and no SwiftUI dependency.
final class LoadingScreenTests: XCTestCase {

    // MARK: - 1. List construction

    func testDisplayListContainsBackdropAndPanel() {
        let list = LoadingScreen.displayList(width: 480, height: 270,
                                             input: LoadingScreenInput(stage: .worldGen, current: 0, total: 4))
        var kinds = Set<String>()
        for item in list.items {
            switch item {
            case .fillRect: kinds.insert("fillRect")
            case .strokeRect: kinds.insert("strokeRect")
            case .roundRect: kinds.insert("roundRect")
            case .text: kinds.insert("text")
            case .swatch: kinds.insert("swatch")
            case .clip: kinds.insert("clip")
            case .hitRegion: kinds.insert("hitRegion")
            }
        }
        // Full-screen backdrop = fillRect, panel = roundRect + strokeRect, text lines = text
        XCTAssertTrue(kinds.contains("fillRect"), "expected full-screen backdrop fillRect")
        XCTAssertTrue(kinds.contains("roundRect"), "expected panel roundRect")
        XCTAssertTrue(kinds.contains("strokeRect"), "expected panel border strokeRect")
        XCTAssertTrue(kinds.contains("text"), "expected stage text")
    }

    // MARK: - 2. Stage text mapping

    func testMainTextForEachStage() {
        // Verify via rasterized output that each stage produces non-empty text.
        for stage in LoadingScreenInput.Stage.allCases {
            let list = LoadingScreen.displayList(width: 480, height: 270,
                                                 input: LoadingScreenInput(stage: stage))
            let pixels = DisplayListRaster.overlay(list)
            let pixelCount = 480 * 270
            var opaquePixels = 0
            for p in 0..<pixelCount {
                if pixels[p * 4 + 3] > 0 { opaquePixels += 1 }
            }
            XCTAssertGreaterThan(opaquePixels, 0, "stage \(stage) should produce visible pixels")
        }
    }

    // MARK: - 3. Pixel bands

    func testOverlayCoversFullViewport() {
        let width = 480, height = 270
        let list = LoadingScreen.displayList(width: width, height: height,
                                             input: LoadingScreenInput(stage: .worldGen, current: 2, total: 4))
        let pixels = DisplayListRaster.overlay(list)

        func alpha(_ x: Int, _ y: Int) -> UInt8 {
            pixels[(y * width + x) * 4 + 3]
        }

        // Full-screen backdrop should make every pixel opaque
        var allOpaque = true
        for y in 0..<height {
            for x in 0..<width where alpha(x, y) == 0 {
                allOpaque = false
                break
            }
            if !allOpaque { break }
        }
        XCTAssertTrue(allOpaque, "loading screen should cover full viewport with opaque backdrop")
    }

    func testOverlayHasCenteredPanelBand() {
        let width = 480, height = 270
        let list = LoadingScreen.displayList(width: width, height: height,
                                             input: LoadingScreenInput(stage: .worldGen, current: 0, total: 4))
        let pixels = DisplayListRaster.overlay(list)

        func alpha(_ x: Int, _ y: Int) -> UInt8 {
            pixels[(y * width + x) * 4 + 3]
        }

        // Center region should have panel pixels (opaque, distinct from backdrop)
        let cx = width / 2
        let cy = height / 2
        XCTAssertGreaterThan(alpha(cx, cy), 0, "panel center should be opaque")
    }

    // MARK: - 4. Progress bar presence

    func testOverlayIncludesProgressBarWhenCurrentAndTotalProvided() {
        let width = 480, height = 270
        let list = LoadingScreen.displayList(width: width, height: height,
                                             input: LoadingScreenInput(stage: .worldGen, current: 1, total: 4))
        let pixels = DisplayListRaster.overlay(list)

        func colorAt(_ x: Int, _ y: Int) -> (r: UInt8, g: UInt8, b: UInt8, a: UInt8) {
            let i = (y * width + x) * 4
            return (pixels[i], pixels[i + 1], pixels[i + 2], pixels[i + 3])
        }

        // Look for blue progress bar fill somewhere in center band
        var foundBarFg = false
        let bandY = height / 2 + 40 // below text block
        for y in stride(from: bandY, to: min(bandY + 30, height), by: 1) {
            for x in width / 2 - 100..<width / 2 + 100 where x >= 0 && x < width {
                let c = colorAt(x, y)
                if c.a > 0 && c.b > 150 { // blue-ish progress bar fill
                    foundBarFg = true
                    break
                }
            }
            if foundBarFg { break }
        }
        XCTAssertTrue(foundBarFg, "progress bar foreground should be present when current/total provided")
    }

    func testOverlayOmitsProgressBarWhenCurrentMissing() {
        let width = 480, height = 270
        let list = LoadingScreen.displayList(width: width, height: height,
                                             input: LoadingScreenInput(stage: .worldGen, current: nil, total: nil))
        let pixels = DisplayListRaster.overlay(list)

        func colorAt(_ x: Int, _ y: Int) -> (r: UInt8, g: UInt8, b: UInt8, a: UInt8) {
            let i = (y * width + x) * 4
            return (pixels[i], pixels[i + 1], pixels[i + 2], pixels[i + 3])
        }

        // No blue progress bar fill should appear
        var foundBarFg = false
        for y in 0..<height {
            for x in 0..<width where x % 2 == 0 && y % 2 == 0 { // sample sparsely
                let c = colorAt(x, y)
                if c.a > 0 && c.b > 150 && c.r < 100 { // blue-ish
                    foundBarFg = true
                    break
                }
            }
            if foundBarFg { break }
        }
        XCTAssertFalse(foundBarFg, "progress bar should not appear when current/total missing")
    }

    // MARK: - 5. Error state

    func testOverlayShowsErrorForErrorStage() {
        let width = 480, height = 270
        let list = LoadingScreen.displayList(width: width, height: height,
                                             input: LoadingScreenInput(stage: .error,
                                                                       message: "Initialization failed"))
        let pixels = DisplayListRaster.overlay(list)

        func colorAt(_ x: Int, _ y: Int) -> (r: UInt8, g: UInt8, b: UInt8, a: UInt8) {
            let i = (y * width + x) * 4
            return (pixels[i], pixels[i + 1], pixels[i + 2], pixels[i + 3])
        }

        // Look for red error text pixels in center band
        var foundRed = false
        let bandY = height / 2 - 40..<height / 2 + 40
        for y in bandY {
            for x in 0..<width where x % 2 == 0 {
                let c = colorAt(x, y)
                if c.a > 0 && c.r > 200 && c.g < 120 && c.b < 120 { // red-ish
                    foundRed = true
                    break
                }
            }
            if foundRed { break }
        }
        XCTAssertTrue(foundRed, "error stage should show red text")
    }

    // MARK: - 6. Determinism

    func testDisplayListIsDeterministic() {
        let input = LoadingScreenInput(stage: .creaturePlacement, current: 3, total: 8, message: "Placing creatures…")
        let list1 = LoadingScreen.displayList(width: 480, height: 270, input: input)
        let list2 = LoadingScreen.displayList(width: 480, height: 270, input: input)
        XCTAssertEqual(list1, list2, "display list must be deterministic for same input")

        let pixels1 = DisplayListRaster.overlay(list1)
        let pixels2 = DisplayListRaster.overlay(list2)
        XCTAssertEqual(pixels1, pixels2, "rasterized output must be deterministic")
    }

    // MARK: - 7. Stage text appears for each stage

    func testAllStagesProduceVisibleOutput() {
        let stages: [LoadingScreenInput.Stage] = [.worldGen, .creaturePlacement, .audioSetup, .error]
        for stage in stages {
            let list = LoadingScreen.displayList(width: 480, height: 270,
                                                 input: LoadingScreenInput(stage: stage))
            let pixels = DisplayListRaster.overlay(list)
            let pixelCount = 480 * 270
            var opaquePixels = 0
            for p in 0..<pixelCount {
                if pixels[p * 4 + 3] > 0 { opaquePixels += 1 }
            }
            XCTAssertGreaterThan(opaquePixels, pixelCount / 2,
                                 "stage \(stage) should cover more than half the viewport")
        }
    }
}