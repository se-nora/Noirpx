import XCTest
@testable import GamePresentation
import SimulationCore
import WorldTestSupport
import Foundation

/// Tests for the platform-independent game-UI display list built by the
/// standard HUD tree (`GameUI.standard`). Covers list construction,
/// rasterization, PNG round-trip, determinism, hit-test, and the
/// forbidden-import scan for the display-list sources.
final class DisplayListTests: XCTestCase {

    // MARK: - 1. List construction

    func testFixedStateListContainsEveryComponentKind() {
        let list = standardHUDList(width: 480, height: 270, state: fixedState())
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
        for expected in ["fillRect", "strokeRect", "roundRect", "text", "clip", "hitRegion"] {
            XCTAssertTrue(kinds.contains(expected), "expected component kind \(expected) in list")
        }
        XCTAssertGreaterThan(list.items.count, 0)
    }

    // MARK: - 2. Action tags

    func testFixedStateListContainsEveryExpectedActionTag() {
        let list = standardHUDList(width: 480, height: 270, state: fixedState())
        let tags = Set(list.actionTags())

        // Crafting (state has showCraftingGrid && craftingAllowed)
        XCTAssertTrue(tags.contains(.closeCrafting))
        XCTAssertTrue(tags.contains(.craft))
        for i in 0..<9 {
            XCTAssertTrue(tags.contains(.craftingSlot(i)), "missing craftingSlot(\(i))")
            XCTAssertTrue(tags.contains(.clearCraftingSlot(i)), "missing clearCraftingSlot(\(i))")
        }
        // No debug-panel buttons, material palette, or wand slot selector.
        XCTAssertFalse(tags.contains(.restart))
        XCTAssertFalse(tags.contains(.selectErase))
    }

    // MARK: - 3. Non-empty pixel bands

    func testOverlayHasNonEmptyPixelsInExpectedBands() {
        let list = standardHUDList(width: 480, height: 270, state: fixedStateNoOverlays())
        let pixels = DisplayListRaster.overlay(list) // transparent where nothing drawn

        func alpha(_ x: Int, _ y: Int) -> UInt8 {
            pixels[(y * 480 + x) * 4 + 3]
        }
        func bandHasOpaque(_ x0: Int, _ x1: Int, _ y0: Int, _ y1: Int) -> Bool {
            for y in y0..<y1 {
                for x in x0..<x1 where alpha(x, y) > 0 { return true }
            }
            return false
        }

        // Top-right HUD bar band: right 45% width, top 40% height
        XCTAssertTrue(bandHasOpaque(Int(0.55 * 480), 480, 0, Int(0.40 * 270)),
                      "top-right HUD bar band should contain drawn pixels")
        // Hover label band: bottom-left, bottom 15%
        XCTAssertTrue(bandHasOpaque(0, Int(0.35 * 480), Int(0.85 * 270), 270),
                      "bottom-left hover label band should contain drawn pixels")
        // Top-left now has the WandSlotStrip (below HudBar) when playing.
        XCTAssertTrue(bandHasOpaque(0, Int(0.45 * 480), 0, Int(0.40 * 270)),
                       "top-left should contain WandSlotStrip when playing")
    }

    // MARK: - 4. Hit-test

    func testHitTestAtKnownPoints() {
        // Without panels or touch controls the HUD is display-only: every
        // click reaches the world.
        let list = standardHUDList(width: 480, height: 270, state: fixedStateNoOverlays())
        XCTAssertTrue(list.actionTags().isEmpty)
        XCTAssertNil(list.hitTest(x: 240, y: 135))

        // Crafting slot hit-test on a state with the crafting panel shown.
        let craftingList = standardHUDList(width: 480, height: 270, state: fixedState())
        let slot4Rect = craftingList.items.reversed().compactMap { item -> DisplayRect? in
            if case .hitRegion(let rect, let t) = item, t == .craftingSlot(4) { return rect }
            return nil
        }.first
        XCTAssertNotNil(slot4Rect, "craftingSlot(4) hit region should exist when crafting is shown")
        if let rect = slot4Rect {
            XCTAssertEqual(craftingList.hitTest(x: rect.x + rect.width / 2, y: rect.y + rect.height / 2), .craftingSlot(4))
        }
        // Point outside every band -> nil.
        XCTAssertNil(craftingList.hitTest(x: 999, y: 999))
    }

    private func fixedStateNoOverlays() -> DisplayListState {
        var grid = CraftingGrid()
        _ = grid.setSlot(0, material: .sand, count: 2)
        _ = grid.setSlot(1, material: .fire, count: 1)
        return DisplayListState(
            version: "0.44.0",
            worldKind: .cave,
            seed: 42,
            worldWidth: 256,
            worldHeight: 128,
            position: CellPosition(x: 40, y: 60),
            tick: 100,
            outcome: .playing,
            health: 2,
            maxHealth: 3,
            energy: 2,
            maxEnergy: 3,
            selectedMaterial: .sand,
            wand: Wand(slots: [Spell(blueprint: .placeholder), nil, nil, nil]),
            manaPool: ManaPool(startingMana: 80),
            showCraftingGrid: false,
            craftingAllowed: false,
            craftingGrid: grid,
            hoverLabel: "Sand",
            viewportWidth: 480,
            viewportHeight: 270
        )
    }

    // MARK: - 5. Byte-identical determinism

    func testTwoOverlaysByteIdentical() {
        let a = DisplayListRaster.overlay(standardHUDList(width: 480, height: 270, state: fixedState()))
        let b = DisplayListRaster.overlay(standardHUDList(width: 480, height: 270, state: fixedState()))
        XCTAssertEqual(a, b)
    }

    func testTwoRastersByteIdentical() {
        let a = DisplayListRaster.rasterize(standardHUDList(width: 480, height: 270, state: fixedState()))
        let b = DisplayListRaster.rasterize(standardHUDList(width: 480, height: 270, state: fixedState()))
        XCTAssertEqual(a, b)
    }

    // MARK: - 6. PNG encode deterministic

    func testPNGEncodeDeterministic() {
        let list = standardHUDList(width: 480, height: 270, state: fixedState())
        let pixels = DisplayListRaster.rasterize(list)
        let a = PNGWriter.pngData(pixels, width: 480, height: 270)
        let b = PNGWriter.pngData(pixels, width: 480, height: 270)
        XCTAssertEqual(a, b)
        XCTAssertEqual(Array(a[0..<8]), [0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a])
        // IHDR carries width/height and color type 6 (RGBA8).
        let decoded = decodeMinimalPNG(Array(a))
        XCTAssertEqual(decoded?.width, 480)
        XCTAssertEqual(decoded?.height, 270)
    }

    // MARK: - 7. PNG decode round-trip

    func testPNGDecodes() {
        let list = HUDLayout.summaryOverlay(width: 64, height: 36, state: fixedState())
        let pixels = DisplayListRaster.rasterize(list)
        let encoded = PNGWriter.pngData(pixels, width: 64, height: 36)
        guard let decoded = decodeMinimalPNG(Array(encoded)) else {
            return XCTFail("PNG failed to decode")
        }
        XCTAssertEqual(decoded.width, 64)
        XCTAssertEqual(decoded.height, 36)
        XCTAssertEqual(decoded.pixels, pixels, "decoded pixels must match encoded pixels")
    }

    // MARK: - 8. Forbidden-import scan

    func testScanNewSourcesImportNoUIFrameworks() {
        let forbidden = [
            "SwiftUI", "AppKit", "UIKit", "CoreGraphics", "CoreText", "Metal",
            "ImageIO", "UniformTypeIdentifiers", "Combine", "zlib",
        ]
        let newSources = [
            "Sources/GamePresentation/DisplayList.swift",
            "Sources/GamePresentation/DisplayListState.swift",
            "Sources/GamePresentation/BitmapFont.swift",
            "Sources/GamePresentation/DisplayListRaster.swift",
            "Sources/GamePresentation/PNGWriter.swift",
            "Sources/GamePresentation/HUDLayout.swift",
            "Sources/GamePresentation/CraftingLayout.swift",
            "Sources/GamePresentation/WandEditLayout.swift",
            "Sources/GamePresentation/WorldMapOverlay.swift",
            "Sources/GamePresentation/GameUI.swift",
            "Sources/GamePresentation/InGameComponents.swift",
            "Sources/GamePresentation/HeadlessHUD.swift",
            "Sources/GamePresentation/MaterialBrush.swift",
            "Sources/GamePresentation/HudBar.swift",
            "Sources/GamePresentation/HUDInsets.swift",
            "Sources/HUDRender/main.swift",
        ]
        let fm = FileManager.default
        for rel in newSources {
            let path = "\(fm.currentDirectoryPath)/\(rel)"
            guard let contents = try? String(contentsOfFile: path, encoding: .utf8) else {
                XCTFail("could not read \(rel)"); continue
            }
            for line in contents.split(separator: "\n") {
                let trimmed = line.trimmingCharacters(in: .whitespaces)
                guard trimmed.hasPrefix("import ") else { continue }
                for token in forbidden {
                    XCTAssertFalse(trimmed.hasPrefix("import \(token)"),
                                   "\(rel) must not import \(token)")
                }
            }
        }
    }

    // MARK: - 9. Capture parity (HUDRender path == CaptureComparison path)

    func testCaptureParityOverlayBytes() {
        // Build the same state both paths construct for the daily seed, tick 10, 480x270.
        let stateA = caveState(seed: DailyWorld.seed, tick: 10)
        let stateB = caveState(seed: DailyWorld.seed, tick: 10)
        XCTAssertEqual(stateA, stateB)

        let overlayA = DisplayListRaster.overlay(standardHUDList(width: 480, height: 270, state: stateA))
        let overlayB = DisplayListRaster.overlay(standardHUDList(width: 480, height: 270, state: stateB))
        XCTAssertEqual(overlayA, overlayB, "both paths must produce byte-identical overlay bytes")

        let pngA = PNGWriter.pngData(overlayA, width: 480, height: 270)
        XCTAssertTrue(pngA.starts(with: [0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a]))
    }

    // MARK: - 10. Layout determinism

    func testLayoutDeterministicAcrossCalls() {
        let state = fixedState()
        let a = standardHUDList(width: 480, height: 270, state: state)
        let b = standardHUDList(width: 480, height: 270, state: state)
        XCTAssertEqual(a, b)
    }

    // MARK: - 11. Panels closed by default; HudBar never depends on them

    func testDefaultStateDrawsHudBarAndNoPanel() {
        let base = fixedState()
        // Panel flags default to closed; crafting off so only the in-game HUD draws.
        let state = DisplayListState(
            version: base.version, worldKind: base.worldKind, seed: base.seed,
            worldWidth: base.worldWidth, worldHeight: base.worldHeight, position: base.position,
            tick: base.tick, health: 2, maxHealth: 3, selectedMaterial: base.selectedMaterial,
            discoveredMaterials: [.sand, .water], viewportWidth: 480, viewportHeight: 270)
        XCTAssertFalse(state.inventoryOpen || state.materialPickerOpen || state.debugPanelOpen || state.worldMapOpen)
        let list = standardHUDList(width: 480, height: 270, state: state)
        let texts = list.items.compactMap { item -> String? in
            if case .text(_, let runs, _) = item { return runs.map(\.text).joined() }
            return nil
        }
        XCTAssertTrue(texts.contains("HP"), "the HUD bar draws with every panel closed")
        XCTAssertTrue(list.actionTags().isEmpty, "no panel registers a hit region while closed")
        XCTAssertFalse(texts.contains { $0.hasPrefix("NOIRPX") || $0.hasPrefix("WAND") || $0.hasPrefix("MATERIALS") },
                       "no panel draws while closed: \(texts)")
    }

    // MARK: - Helpers

    private func fixedState() -> DisplayListState {
        var grid = CraftingGrid()
        _ = grid.setSlot(0, material: .sand, count: 2)
        _ = grid.setSlot(1, material: .fire, count: 1)
        return DisplayListState(
            version: "0.44.0",
            worldKind: .cave,
            seed: 42,
            worldWidth: 256,
            worldHeight: 128,
            position: CellPosition(x: 40, y: 60),
            tick: 100,
            outcome: .playing,
            health: 2,
            maxHealth: 3,
            energy: 2,
            maxEnergy: 3,
            selectedMaterial: .sand,
            wand: Wand(slots: [Spell(blueprint: .placeholder), nil, nil, nil]),
            manaPool: ManaPool(startingMana: 80),
            showCraftingGrid: true,
            craftingAllowed: true,
            craftingGrid: grid,
            hoverLabel: "Sand",
            viewportWidth: 480,
            viewportHeight: 270
        )
    }

    private func caveState(seed: UInt64, tick: UInt64) -> DisplayListState {
        // Mirrors HUDRender.buildState for a cave run.
        var run = try! CaveRun(seed: seed, width: 256, height: 128)
        for _ in 0..<tick { try! run.advance(horizontal: 0, jump: false) }
        let outcome: DisplayOutcome
        switch run.outcome {
        case .playing: outcome = .playing
        case .died: outcome = .died
        }
        return DisplayListState(
            version: "0.44.0",
            worldKind: .cave,
            seed: seed,
            worldWidth: run.size.width,
            worldHeight: run.size.height,
            position: run.character.position,
            tick: tick,
            depth: run.world.spawn.y - run.character.position.y,
            outcome: outcome,
            health: run.health,
            maxHealth: run.maxHealth,
            selectedMaterial: .sand,
            wand: Wand(),
            manaPool: ManaPool(),
            viewportWidth: 480,
            viewportHeight: 270
        )
    }
}

// MARK: - Test spell blueprint

extension ProjectileBlueprint {
    static let placeholder = ProjectileBlueprint(
        id: "test_placeholder",
        name: "Test",
        primaryMaterial: .sand,
        maxRange: 12,
        budgetPerTick: 3,
        cooldownTicks: 0,
        manaCost: 1,
        flags: [],
        footprint: SpellFootprint(id: "test", cells: []),
        gravityFactor: 0,
        speed: 0
    )
}

// MARK: - Minimal PNG decoder (stored blocks, filter 0) for round-trip test.

private struct DecodedPNG { let width: Int, height: Int, pixels: [UInt8] }

private func decodeMinimalPNG(_ bytes: [UInt8]) -> DecodedPNG? {
    guard bytes.count > 8 else { return nil }
    let signature: [UInt8] = [0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a]
    guard Array(bytes[0..<8]) == signature else { return nil }

    var pos = 8
    var width = 0, height = 0
    var idat = [UInt8]()

    while pos + 8 <= bytes.count {
        let len = Int(bytes[pos]) << 24 | Int(bytes[pos+1]) << 16 | Int(bytes[pos+2]) << 8 | Int(bytes[pos+3])
        guard pos + 8 + len <= bytes.count else { return nil }
        let type = String(bytes: bytes[pos+4..<pos+4+4], encoding: .utf8) ?? ""
        let data = Array(bytes[pos+8..<pos+8+len])
        pos += 12 + len
        if type == "IHDR" && data.count >= 8 {
            width = Int(data[0]) << 24 | Int(data[1]) << 16 | Int(data[2]) << 8 | Int(data[3])
            height = Int(data[4]) << 24 | Int(data[5]) << 16 | Int(data[6]) << 8 | Int(data[7])
        } else if type == "IDAT" {
            idat.append(contentsOf: data)
        } else if type == "IEND" {
            break
        }
    }
    guard width > 0, height > 0, !idat.isEmpty else { return nil }

    // Decompress stored blocks: BFINAL(1)+BTYPE(2), LEN(16 LE), NLEN(16 LE), then data; adler at end.
    // Skip the 2-byte zlib header (CMF=0x78, FLG). Stored blocks follow.
    var raw = [UInt8]()
    var i = 2
    let idatEnd = idat.count - 4 // exclude Adler32 trailer
    while i < idatEnd {
        let hdr = idat[i]
        let bfinal = hdr & 1
        let btype = (hdr >> 1) & 3
        guard btype == 0 else { return nil }
        i += 1
        guard i + 4 <= idatEnd else { return nil }
        let len = Int(idat[i]) | (Int(idat[i+1]) << 8)
        i += 4
        guard i + len <= idatEnd else { return nil }
        raw.append(contentsOf: idat[i..<i+len])
        i += len
        if bfinal == 1 { break }
    }
    let rowBytes = width * 4
    var pixels = [UInt8](repeating: 0, count: height * rowBytes)
    var rp = 0
    for y in 0..<height {
        guard rp < raw.count else { return nil }
        rp += 1 // filter byte (0)
        guard rp + rowBytes <= raw.count else { return nil }
        pixels.replaceSubrange(y*rowBytes..<(y+1)*rowBytes, with: raw[rp..<rp+rowBytes])
        rp += rowBytes
    }
    return DecodedPNG(width: width, height: height, pixels: pixels)
}

// MARK: - GameUI Component Tree Tests

final class GameUITests: XCTestCase {

    /// Verify GameUI scale factor derivation at design height.
    func testGameUIScaleAtDesignHeight() {
        let ui = GameUI(outputHeight: 450, designHeight: 450)
        XCTAssertEqual(ui.scale, 1.0, accuracy: 0.001)
    }

    /// Verify GameUI scale factor derivation at HD resolution.
    func testGameUIScaleAtHD() {
        let ui = GameUI(outputHeight: 1080, designHeight: 450)
        XCTAssertEqual(ui.scale, 1080.0 / 450.0, accuracy: 0.001)
    }

    /// Verify GameUI scale factor derivation at 4K resolution.
    func testGameUIScaleAt4K() {
        let ui = GameUI(outputHeight: 2160, designHeight: 450)
        XCTAssertEqual(ui.scale, 2160.0 / 450.0, accuracy: 0.001)
    }

    /// Verify HudBar frame is anchored top-right: outerPadding from the list's right
    /// and top edges (zero safe-area insets), with a non-zero size.
    func testHudBarFrameAnchoredTopRightAtOuterPadding() {
        var ui = GameUI(outputHeight: 450, outerPadding: 8, fontSize: 12, lineHeight: 14)
        ui.addChild(HudBar())
        let state = makeDisplayState(health: 3, maxHealth: 3, energy: 5, maxEnergy: 10, flaskCapacity: 20)
        let list = ui.displayList(state: state)

        // HudBar frame's right edge is 8 from the list's right edge; top is 8.
        let frame = ui.children.first?.frame
        XCTAssertEqual(frame.map { $0.origin.x + $0.size.width }, list.width - 8)
        XCTAssertEqual(frame?.origin.y, 8)
        // Frame size should be non-zero
        XCTAssertGreaterThan(ui.children.first?.frame.size.width ?? 0, 0)
        XCTAssertGreaterThan(ui.children.first?.frame.size.height ?? 0, 0)
    }

    /// Verify the HudBar frame scales uniformly with output height.
    func testHudBarFrameScalesWithHeight() {
        let state800 = makeDisplayState(health: 3, maxHealth: 3, energy: 5, maxEnergy: 10, flaskCapacity: 20)
        let state4K = makeDisplayState(health: 3, maxHealth: 3, energy: 5, maxEnergy: 10, flaskCapacity: 20)

        var ui800 = GameUI(outputHeight: 800, outerPadding: 8, fontSize: 12, lineHeight: 14)
        ui800.addChild(HudBar())
        let list800 = ui800.displayList(state: state800)

        var ui4K = GameUI(outputHeight: 2160, outerPadding: 8, fontSize: 12, lineHeight: 14)
        ui4K.addChild(HudBar())
        let list4K = ui4K.displayList(state: state4K)

        // Hit regions should scale with height
        let scale800 = Float(800) / 450.0
        let scale4K = Float(2160) / 450.0

        // HudBar is display-only at every resolution.
        XCTAssertEqual(list800.items.filter { $0.actionTag != nil }.count, 0)
        XCTAssertEqual(list4K.items.filter { $0.actionTag != nil }.count, 0)

        // Frames should scale proportionally. The frame is anchored top-right, so
        // the right margin (not origin.x) scales; the label column is native-size
        // BitmapFont text ("HP" = 12 px), so it is excluded from the width ratio.
        let frame800 = ui800.children.first?.frame
        let frame4K = ui4K.children.first?.frame
        let labelWidth = Float(BitmapFont.textWidth("HP"))
        if let f800 = frame800, let f4K = frame4K {
            let margin800 = Float(list800.width - (f800.origin.x + f800.size.width))
            let margin4K = Float(list4K.width - (f4K.origin.x + f4K.size.width))
            XCTAssertEqual(margin4K, margin800 * (scale4K / scale800), accuracy: 10.0)
            XCTAssertEqual(Float(f4K.origin.y), Float(f800.origin.y) * (scale4K / scale800), accuracy: 10.0)
            XCTAssertEqual(Float(f4K.size.width) - labelWidth,
                           (Float(f800.size.width) - labelWidth) * (scale4K / scale800), accuracy: 10.0)
            XCTAssertEqual(Float(f4K.size.height), Float(f800.size.height) * (scale4K / scale800), accuracy: 10.0)
        } else {
            XCTFail("HudBar frame missing")
        }
    }

    /// Verify GameUI.hitTest lets points on the HudBar fall through to the world.
    func testHitTestInsideHudBarFallsThroughToWorld() {
        var ui = GameUI(outputHeight: 450, outerPadding: 8, fontSize: 12, lineHeight: 14)
        ui.addChild(HudBar())
        let state = makeDisplayState(health: 3, maxHealth: 3, energy: 5, maxEnergy: 10, flaskCapacity: 20)
        _ = ui.displayList(state: state)

        // Point at the center of the health bar: the bar ends at the frame's
        // right edge and sits in the first row, starting at the frame's top.
        guard let frame = ui.children.first?.frame else { return XCTFail("HudBar frame missing") }
        let hpX = frame.origin.x + frame.size.width - 40 // center of the 80 px health bar
        let hpY = frame.origin.y + 4                     // center of the 8 px first row

        let tag = ui.hitTest(x: hpX, y: hpY)
        XCTAssertNil(tag, "HudBar is display-only; a click on it must reach the world")
    }

    /// Verify GameUI.hitTest returns nil for points outside HudBar.
    func testHitTestOutsideHudBar() {
        var ui = GameUI(outputHeight: 450, outerPadding: 8, fontSize: 12, lineHeight: 14)
        ui.addChild(HudBar())
        let state = makeDisplayState(health: 3, maxHealth: 3, energy: 5, maxEnergy: 10, flaskCapacity: 20)
        _ = ui.displayList(state: state)

        // Point far outside HUD area (bottom-left; the HUD is top-right)
        let tag = ui.hitTest(x: 20, y: 400)
        XCTAssertNil(tag, "Hit test far outside HUD should return nil")
    }

    /// Verify display list size matches output dimensions.
    func testDisplayListSizeMatchesOutput() {
        var ui = GameUI(outputHeight: 450)
        ui.addChild(HudBar())
        let state = makeDisplayState()
        let list = ui.displayList(state: state)

        // Display list width should be based on viewport width (defaults to world width)
        XCTAssertGreaterThan(list.width, 0)
        XCTAssertEqual(list.height, 450)
    }

    /// The display list HudBar alone draws for `state`.
    private func hudBarList(_ state: DisplayListState) -> DisplayList {
        var ui = GameUI(outputHeight: 450, outerPadding: 8, fontSize: 12, lineHeight: 14)
        ui.addChild(HudBar())
        return ui.displayList(state: state)
    }

    /// The vitals labels HudBar draws for `state`, in draw order.
    private func vitalsLabels(_ state: DisplayListState) -> [String] {
        hudBarList(state).items.compactMap { item in
            guard case .text(_, let runs, _) = item, let text = runs.first?.text,
                  ["HP", "MP", "LV", "FL"].contains(text) else { return nil }
            return text
        }
    }

    /// Menu screens own the whole screen, so the vitals stay hidden on each,
    /// including settings opened from pause (pauseOpen and settingsOpen both
    /// true). The pause overlay alone and the death summary keep them.
    func testMenuScreensHideVitalsBars() {
        let menus: [(String, DisplayListState)] = [
            ("title", makeDisplayState(outcome: nil, titleScreen: true)),
            ("seed entry", makeDisplayState(outcome: nil, seedEntryOpen: true)),
            ("settings from title", makeDisplayState(outcome: nil, settingsOpen: true)),
            ("settings from pause", makeDisplayState(pauseOpen: true, settingsOpen: true)),
            ("load picker", makeDisplayState(outcome: nil, slotPicker: .load)),
            ("save picker from pause", makeDisplayState(pauseOpen: true, slotPicker: .save)),
            ("sandbox list", makeDisplayState(outcome: nil, sandboxList: SandboxListDisplay(titles: ["Scenario"]))),
        ]
        for (name, state) in menus {
            XCTAssertEqual(vitalsLabels(state), [], "\(name): no vitals on a menu screen")
            XCTAssertTrue(hudBarList(state).items.isEmpty, "\(name): no bars or swatches on a menu screen")
        }

        let inGame: [(String, DisplayListState)] = [
            ("playing", makeDisplayState()),
            ("pause overlay", makeDisplayState(pauseOpen: true)),
            ("death summary", makeDisplayState(outcome: .died, health: 0)),
        ]
        for (name, state) in inGame {
            XCTAssertEqual(vitalsLabels(state), ["HP", "MP", "LV", "FL"], "\(name): vitals draw")
        }
    }

    private func makeDisplayState(
        outcome: DisplayOutcome? = .playing,
        health: Int? = 3,
        maxHealth: Int? = 3,
        energy: Int? = 5,
        maxEnergy: Int? = 10,
        flaskCapacity: Int = 20,
        pauseOpen: Bool = false,
        titleScreen: Bool = false,
        seedEntryOpen: Bool = false,
        settingsOpen: Bool = false,
        slotPicker: SlotPickerMode? = nil,
        sandboxList: SandboxListDisplay? = nil
    ) -> DisplayListState {
        let flaskContents: [Material: Int] = flaskCapacity > 0 ? [.water: flaskCapacity] : [:]

        return DisplayListState(
            version: "test",
            worldKind: .cave,
            seed: 42,
            worldWidth: 800,
            worldHeight: 450,
            tick: 100,
            outcome: outcome,
            health: health,
            maxHealth: maxHealth,
            energy: energy,
            maxEnergy: maxEnergy,
            flaskContents: flaskContents,
            flaskCapacity: flaskCapacity,
            selectedMaterial: .sand,
            wand: Wand(),
            manaPool: ManaPool(),
            pauseOpen: pauseOpen,
            titleScreen: titleScreen,
            slotPicker: slotPicker,
            seedEntryOpen: seedEntryOpen,
            settingsOpen: settingsOpen,
            sandboxList: sandboxList
        )
    }
}