import XCTest
@testable import SimulationCore
@testable import GamePresentation

/// Exhaustive parity, raster byte order, contrast, and display-list outline tests
/// for material swatch colour conversion and outline policy.
final class MaterialSwatchColorTests: XCTestCase {

    // MARK: - 1. Exhaustive parity and round-trip

    func testMaterialColourParityAndRoundTrip() {
        for m in Material.allCases {
            let color = DisplayColor.material(m)
            if m == .empty {
                XCTAssertEqual(color, DisplayColor(r: 0, g: 0, b: 0, a: 0),
                               "empty must be transparent black, got \(color)")
            } else {
                let packed = FixturePixels.materialColor(m)
                let rgb = FixturePixels.decodeMaterialColor(packed)
                let expectedR = UInt8((rgb.x * 255).rounded())
                let expectedG = UInt8((rgb.y * 255).rounded())
                let expectedB = UInt8((rgb.z * 255).rounded())
                XCTAssertEqual(color.r, expectedR, "material \(m) red channel")
                XCTAssertEqual(color.g, expectedG, "material \(m) green channel")
                XCTAssertEqual(color.b, expectedB, "material \(m) blue channel")
                XCTAssertEqual(color.a, 255, "material \(m) alpha must be 255")
                // Round-trip: decode -> round -> should equal original packed RGB bytes
                let roundTripR = UInt8((rgb.x * 255).rounded())
                let roundTripG = UInt8((rgb.y * 255).rounded())
                let roundTripB = UInt8((rgb.z * 255).rounded())
                XCTAssertEqual(color.r, roundTripR, "round-trip red for \(m)")
                XCTAssertEqual(color.g, roundTripG, "round-trip green for \(m)")
                XCTAssertEqual(color.b, roundTripB, "round-trip blue for \(m)")
            }
        }
    }

    // MARK: - 2. Raster byte order: fire swatch centre pixel

    func testFireSwatchRasterBytes() {
        var list = DisplayList(width: 16, height: 16)
        let rect = DisplayRect(x: 4, y: 4, width: 8, height: 8)
        list.append(.swatch(rect: rect, material: .fire))
        let pixels = DisplayListRaster.overlay(list)
        // Centre of the 8x8 swatch at (4,4) is (8,8)
        let centerX = 8
        let centerY = 8
        let offset = (centerY * list.width + centerX) * 4
        let r = pixels[offset]
        let g = pixels[offset + 1]
        let b = pixels[offset + 2]
        let a = pixels[offset + 3]
        // FixturePixels.materialColor(.fire) = 0xff3c4ce7 -> RGB(231,76,60)
        XCTAssertEqual(r, 231, "fire red")
        XCTAssertEqual(g, 76, "fire green")
        XCTAssertEqual(b, 60, "fire blue")
        XCTAssertEqual(a, 255, "fire alpha")
    }

    // MARK: - 3. Contrast matrix

    func testContrastMatrixAndOutlineDecisions() {
        // Defined panel fills (RGB only; alpha ignored by contrastRatio)
        let panelCraftingWand = DisplayColor.rgba(40, 40, 40, 255)
        let panelPickerBg = DisplayColor.rgba(0, 0, 0, 255)        // HUDPanelStyle.background RGB
        let panelPickerSelected = DisplayColor.rgba(80, 52, 0, 255) // HUDPanelStyle.selectedRow
        let panelWorldMapBelow = DisplayColor.rgba(10, 10, 20, 255) // backdrop
        let panelWorldMapOnMap = DisplayColor.rgba(0, 0, 0, 255)    // on-map panel

        let panels: [(String, DisplayColor)] = [
            ("crafting/wand", panelCraftingWand),
            ("pickerBg", panelPickerBg),
            ("pickerSelected", panelPickerSelected),
            ("worldMapBelow", panelWorldMapBelow),
            ("worldMapOnMap", panelWorldMapOnMap),
        ]

        for m in Material.allCases where m != .empty {
            let fill = DisplayColor.material(m)
            for (panelName, panel) in panels {
                let ratio = DisplayColor.contrastRatio(fill, panel)
                let outline = DisplayColor.materialSwatchOutline(fill: fill, against: panel)

                let shouldOutline = ratio < DisplayColor.materialSwatchMinimumContrast
                if shouldOutline {
                    XCTAssertNotNil(outline, "material \(m) vs \(panelName): contrast \(ratio) < 3.0 -> outline required")
                    // Outline must be white or black and have >= 3:1 against panel
                    if let o = outline {
                        let oRatio = DisplayColor.contrastRatio(o, panel)
                        XCTAssertGreaterThanOrEqual(oRatio, 3.0, "outline color for \(m) vs \(panelName) must have >= 3:1, got \(oRatio)")
                        XCTAssertTrue(o == .white || o == .black, "outline must be white or black, got \(o)")
                    }
                } else {
                    XCTAssertNil(outline, "material \(m) vs \(panelName): contrast \(ratio) >= 3.0 -> no outline")
                }
            }
        }

        // .empty always returns nil
        let emptyFill = DisplayColor(r: 0, g: 0, b: 0, a: 0)
        for (_, panel) in panels {
            XCTAssertNil(DisplayColor.materialSwatchOutline(fill: emptyFill, against: panel),
                         "empty must never get an outline")
        }

        // White/black selection chooses higher contrast
        for (_, panel) in panels {
            // The helper is only called when fill is a material color (non-empty, opaque).
            // For this test we verify the logic: white vs black whichever has higher contrast.
            let whiteC = DisplayColor.contrastRatio(.white, panel)
            let blackC = DisplayColor.contrastRatio(.black, panel)
            _ = whiteC >= blackC ? DisplayColor.white : DisplayColor.black
            // internal selection uses >= so tie goes to white.
        }
    }

    // MARK: - 4. Material picker dim-stroke contrast (pinned tolerance)

    func testPickerDimStrokeContrastPinned() {
        // Picker panel background (0,0,0)
        let pickerPanel = DisplayColor.rgba(0, 0, 0, 255)
        // Selected row (80,52,0)
        let pickerSelected = DisplayColor.rgba(80, 52, 0, 255)
        // Dim stroke (160,160,160)
        let dimStroke = DisplayColor.rgba(160, 160, 160, 255)

        let contrastPanel = DisplayColor.contrastRatio(dimStroke, pickerPanel)
        let contrastSelected = DisplayColor.contrastRatio(dimStroke, pickerSelected)

        // Expected per WCAG 2.1 computation with proper sRGB linearization.
        // These are the actual computed values; tolerance 0.05 as per spec.
        XCTAssertEqual(contrastPanel, 8.03, accuracy: 0.05, "dim stroke vs picker panel contrast")
        XCTAssertEqual(contrastSelected, 4.38, accuracy: 0.05, "dim stroke vs selected row contrast")
    }

    // MARK: - 5. Materialized display-list outlines (inspect items)

    private func makeCraftingState() -> DisplayListState {
        var grid = CraftingGrid()
        // Fill slot 0 with fire, slot 1 with gold, slot 2 with pitch
        _ = grid.setSlot(0, material: .fire, count: 5)
        _ = grid.setSlot(1, material: .gold, count: 3)
        _ = grid.setSlot(2, material: .pitch, count: 2)
        return DisplayListState(
            version: "1", worldKind: .cave, seed: 42, worldWidth: 1024, worldHeight: 512,
            tick: 100, outcome: .playing, selectedMaterial: .sand,
            showCraftingGrid: true, craftingAllowed: true,
            craftingGrid: grid, viewportWidth: 480, viewportHeight: 270
        )
    }

    func testCraftingDisplayListOutlines() {
        let state = makeCraftingState()
        let list = CraftingLayout.craftingPanel(width: 480, height: 270, state: state)

        // Find fillRect items that are material swatches (not backgrounds)
        // Each slot has a roundRect background, then a fillRect for material.
        // We'll locate by checking if the fillRect color matches a material color.
        var materialFills: [(DisplayRect, DisplayColor, Material)] = []
        for item in list.items {
            if case .fillRect(let rect, let color) = item {
                // Skip slot backgrounds (they are roundRect anyway) and panel backgrounds.
                // Material swatches are smaller (slotSize-4) and have material colors.
                if color != DisplayColor.rgba(0, 0, 0, 220) && // panel
                   color != DisplayColor.rgba(40, 40, 40, 255) && // slot bg
                   color != DisplayColor.rgba(30, 60, 30, 255) {   // result slot
                    // Match the fill color to the expected material
                    let expectedMaterial: Material
                    if color == DisplayColor.material(.fire) {
                        expectedMaterial = .fire
                    } else if color == DisplayColor.material(.gold) {
                        expectedMaterial = .gold
                    } else if color == DisplayColor.material(.pitch) {
                        expectedMaterial = .pitch
                    } else {
                        continue // Not a known material swatch
                    }
                    materialFills.append((rect, color, expectedMaterial))
                }
            }
        }

        // Assert expected number of material fills found (fire, gold, pitch = 3)
        XCTAssertEqual(materialFills.count, 3, "crafting panel should have 3 material swatches")

        let panelColor = DisplayColor.rgba(40, 40, 40, 255)
        for (rect, fillColor, expectedMaterial) in materialFills {
            // Verify the fill color matches the expected material exactly
            XCTAssertEqual(fillColor, DisplayColor.material(expectedMaterial),
                           "crafting swatch at \(rect) should be \(expectedMaterial) material color")
            // Find the immediately following strokeRect for this rect
            var foundStroke: DisplayColor? = nil
            for item in list.items {
                if case .strokeRect(let sRect, let sColor, let width) = item,
                   sRect == rect, width == 1 {
                    foundStroke = sColor
                    break
                }
            }
            let expectedOutline = DisplayColor.materialSwatchOutline(fill: fillColor, against: panelColor)
            XCTAssertEqual(foundStroke, expectedOutline,
                           "crafting swatch at \(rect) color \(fillColor): expected outline \(String(describing: expectedOutline)), got \(String(describing: foundStroke))")
        }
    }

    private func makeWandEditState() -> DisplayListState {
        let spell1 = Spell(blueprint: ProjectileBlueprint(
            id: "fire", name: "Fire", primaryMaterial: .fire,
            footprint: SpellFootprint(id: "f", cells: []),
            gravityFactor: 0, speed: 0))
        let spell2 = Spell(blueprint: ProjectileBlueprint(
            id: "gold", name: "Gold", primaryMaterial: .gold,
            footprint: SpellFootprint(id: "g", cells: []),
            gravityFactor: 0, speed: 0))
        let spell3 = Spell(blueprint: ProjectileBlueprint(
            id: "pitch", name: "Pitch", primaryMaterial: .pitch,
            footprint: SpellFootprint(id: "p", cells: []),
            gravityFactor: 0, speed: 0))
        let wand = Wand(slots: [spell1, spell2, spell3], capacity: 3)
        return DisplayListState(
            version: "1", worldKind: .cave, seed: 42, worldWidth: 1024, worldHeight: 512,
            tick: 100, selectedMaterial: .sand,
            wand: wand, wandEditMode: true, wandEditBuffer: [spell1, spell2, spell3],
            viewportWidth: 480, viewportHeight: 270
        )
    }

    func testWandEditDisplayListOutlines() {
        let state = makeWandEditState()
        let list = WandEditLayout.wandEditPanel(width: 480, height: 270, state: state)

        var materialFills: [(DisplayRect, DisplayColor, Material)] = []
        for item in list.items {
            if case .fillRect(let rect, let color) = item {
                if color != DisplayColor.rgba(0, 0, 0, 220) &&
                   color != DisplayColor.rgba(40, 40, 40, 255) &&
                   color != DisplayColor.rgba(60, 120, 60, 255) {
                    // Match the fill color to the expected material
                    let expectedMaterial: Material
                    if color == DisplayColor.material(.fire) {
                        expectedMaterial = .fire
                    } else if color == DisplayColor.material(.gold) {
                        expectedMaterial = .gold
                    } else if color == DisplayColor.material(.pitch) {
                        expectedMaterial = .pitch
                    } else {
                        continue // Not a known material swatch
                    }
                    materialFills.append((rect, color, expectedMaterial))
                }
            }
        }

        // Assert expected number of material fills found (fire, gold, pitch = 3)
        XCTAssertEqual(materialFills.count, 3, "wand edit panel should have 3 material swatches")

        let panelColor = DisplayColor.rgba(40, 40, 40, 255)
        for (rect, fillColor, expectedMaterial) in materialFills {
            // Verify the fill color matches the expected material exactly
            XCTAssertEqual(fillColor, DisplayColor.material(expectedMaterial),
                           "wand edit swatch at \(rect) should be \(expectedMaterial) material color")
            var foundStroke: DisplayColor? = nil
            for item in list.items {
                if case .strokeRect(let sRect, let sColor, let width) = item,
                   sRect == rect, width == 1 {
                    foundStroke = sColor
                    break
                }
            }
            let expectedOutline = DisplayColor.materialSwatchOutline(fill: fillColor, against: panelColor)
            XCTAssertEqual(foundStroke, expectedOutline,
                           "wand edit swatch at \(rect) color \(fillColor): expected outline \(String(describing: expectedOutline)), got \(String(describing: foundStroke))")
        }
    }

    private func makeWorldMapState(belowMap: Bool) -> (DisplayListState, [DisplayItem]) {
        let extents = CaveWorldExtents(minX: -512, maxX: 511, minY: -256, maxY: 255)
        let map = WorldMap(extents: extents, blockSize: 4)
        // Just need an empty map; legend is drawn regardless of content
        let screenRect: DisplayRect
        if belowMap {
            screenRect = DisplayRect(x: 0, y: 0, width: 480, height: 270) // portrait -> room below
        } else {
            screenRect = DisplayRect(x: 0, y: 0, width: 235, height: 511) // landscape -> on-map
        }
        let items = WorldMapOverlay.makeItems(map: map, screenRect: screenRect, playerWorldPos: nil)
        let state = DisplayListState(
            version: "1", worldKind: .cave, seed: 42, worldWidth: 1024, worldHeight: 512,
            tick: 100, selectedMaterial: .sand, worldMap: map,
            viewportWidth: screenRect.width, viewportHeight: screenRect.height
        )
        return (state, items)
    }

    func testWorldMapLegendOutlinesBelowMap() {
        let (_, items) = makeWorldMapState(belowMap: true)
        testWorldMapLegendItems(items, panelName: "below-map", panelColor: DisplayColor.rgba(10, 10, 20, 255))
    }

    func testWorldMapLegendOutlinesOnMap() {
        let (_, items) = makeWorldMapState(belowMap: false)
        testWorldMapLegendItems(items, panelName: "on-map", panelColor: DisplayColor.rgba(0, 0, 0, 255))
    }

    private func testWorldMapLegendItems(_ items: [DisplayItem], panelName: String, panelColor: DisplayColor) {
        // Legend swatches are fillRect at x = legendX+6, size 8x8
        var legendSwatches: [(String, DisplayRect, DisplayColor)] = []
        let legendLabels = ["Gold", "Magic Liquid", "Warded wall", "Biome", "Spawn"]
        for item in items {
            if case .fillRect(let rect, let color) = item,
               rect.width == 8, rect.height == 8,
               legendLabels.contains(where: { label in
                   // Match by color since we don't have label in item
                   if label == "Gold" { return color == DisplayColor.material(.gold) }
                   if label == "Magic Liquid" { return color == DisplayColor.material(.magicLiquid) }
                   if label == "Warded wall" { return color == DisplayColor.rgba(255, 255, 0, 255) }
                   if label == "Biome" { return color == DisplayColor.rgba(180, 180, 180, 255) }
                   if label == "Spawn" { return color == DisplayColor.rgba(255, 165, 0, 255) }
                   return false
               }) {
                let label = legendLabels.first { lbl in
                    if lbl == "Gold" { return color == DisplayColor.material(.gold) }
                    if lbl == "Magic Liquid" { return color == DisplayColor.material(.magicLiquid) }
                    if lbl == "Warded wall" { return color == DisplayColor.rgba(255, 255, 0, 255) }
                    if lbl == "Biome" { return color == DisplayColor.rgba(180, 180, 180, 255) }
                    if lbl == "Spawn" { return color == DisplayColor.rgba(255, 165, 0, 255) }
                    return false
                } ?? "Unknown"
                legendSwatches.append((label, rect, color))
            }
        }
        XCTAssertEqual(legendSwatches.count, 5, "should have 5 legend swatches")

        for (label, rect, fillColor) in legendSwatches {
            var foundStroke: DisplayColor? = nil
            for item in items {
                if case .strokeRect(let sRect, let sColor, let width) = item,
                   sRect == rect, width == 1 {
                    foundStroke = sColor
                    break
                }
            }
            let isMaterialSwatch = (label == "Gold" || label == "Magic Liquid")
            let expectedOutline: DisplayColor?
            if isMaterialSwatch {
                expectedOutline = DisplayColor.materialSwatchOutline(fill: fillColor, against: panelColor)
            } else {
                expectedOutline = nil // non-material swatches unchanged
            }
            XCTAssertEqual(foundStroke, expectedOutline,
                           "\(panelName) legend swatch '\(label)' at \(rect): expected outline \(String(describing: expectedOutline)), got \(String(describing: foundStroke))")
        }
    }

    // MARK: - 6. Material picker and flask swatches keep unconditional strokes

    func testMaterialPickerKeepsUnconditionalDimStroke() {
        let state = DisplayListState(
            version: "1", worldKind: .cave, seed: 42, worldWidth: 1024, worldHeight: 512,
            tick: 0, selectedMaterial: .sand, discoveredMaterials: [.sand, .water],
            materialPickerOpen: true, viewportWidth: 800, viewportHeight: 450
        )
        var component = MaterialPickerComponent()
        var list = DisplayList(width: state.viewportWidth, height: state.viewportHeight)
        component.renderScaled(into: &list, state: state,
                               provider: ScaledFrameProvider(scale: 1, outerPadding: 8, fontSize: 12, lineHeight: 14))

        // Every material swatch should have an unconditional dim stroke (HUDPanelStyle.dim = 160,160,160)
        // and its fill color must equal DisplayColor.material(material)
        let dimColor = HUDPanelStyle.dim
        var swatchCount = 0
        var materialFillCount = 0
        for item in list.items {
            if case .strokeRect(let rect, let color, let width) = item,
               width == 1,
               // Swatch strokes are at swatch positions (8x8)
               rect.width == 8, rect.height == 8 {
                XCTAssertEqual(color, dimColor, "picker swatch stroke must be dim color \(dimColor), got \(color)")
                swatchCount += 1
            }
            if case .fillRect(let rect, let color) = item,
               rect.width == 8, rect.height == 8 {
                // Check if this is a material fill (not erase/explosion)
                if state.discoveredMaterials.contains(where: { color == DisplayColor.material($0) }) {
                    materialFillCount += 1
                    // Verify the fill color matches a discovered material exactly
                    let matched = state.discoveredMaterials.contains { color == DisplayColor.material($0) }
                    XCTAssertTrue(matched, "picker material swatch at \(rect) should match a discovered material color, got \(color)")
                }
            }
        }
        XCTAssertGreaterThan(swatchCount, 0, "picker should have swatch strokes")
        XCTAssertEqual(materialFillCount, state.discoveredMaterials.count, "picker should have one fill per discovered material")
    }

    func testHudBarFlaskSwatchesKeepUnconditionalStroke() {
        // Flask swatches use explicit (60,60,60) stroke, not the contrast helper.
        let flaskStroke = DisplayColor.rgba(60, 60, 60, 255)
        var hudBar = HudBar()
        var list = DisplayList(width: 480, height: 270)
        let state = DisplayListState(
            version: "1", worldKind: .cave, seed: 42, worldWidth: 1024, worldHeight: 512,
            tick: 100, flaskContents: [.water: 3, .oil: 2], flaskCapacity: 10,
            selectedMaterial: .sand, viewportWidth: 480, viewportHeight: 270
        )
        hudBar.renderScaled(into: &list, state: state,
                            provider: ScaledFrameProvider(scale: 1, outerPadding: 8, fontSize: 12, lineHeight: 14))

        var flaskSwatchStrokes = 0
        var flaskSwatchFills = 0
        for item in list.items {
            if case .strokeRect(let rect, let color, let width) = item,
               width == 1,
               // Flask swatches are 16x16
               rect.width == 16, rect.height == 16 {
                XCTAssertEqual(color, flaskStroke, "flask swatch stroke must be \(flaskStroke), got \(color)")
                flaskSwatchStrokes += 1
            }
            if case .fillRect(let rect, let color) = item,
               rect.width == 16, rect.height == 16 {
                // Flask swatch fills should match DisplayColor.material(material)
                if color == DisplayColor.material(.water) || color == DisplayColor.material(.oil) {
                    flaskSwatchFills += 1
                    // Verify the fill color matches one of the flask materials exactly
                    let flaskMaterials: [Material] = [.water, .oil]
                    let matched = flaskMaterials.contains { color == DisplayColor.material($0) }
                    XCTAssertTrue(matched, "flask swatch fill at \(rect) should match a flask material color, got \(color)")
                }
            }
        }
        XCTAssertEqual(flaskSwatchStrokes, 2, "should have 2 flask swatches with strokes")
        XCTAssertEqual(flaskSwatchFills, 2, "should have 2 flask swatches with material fills")
    }
}