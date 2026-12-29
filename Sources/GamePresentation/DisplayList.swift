import Foundation
import SimulationCore

/// RGBA color with 8-bit components; rasterized as bytes in [r, g, b, a] order.
public struct DisplayColor: Equatable, Sendable {
    public let r: UInt8
    public let g: UInt8
    public let b: UInt8
    public let a: UInt8

    public init(r: UInt8, g: UInt8, b: UInt8, a: UInt8 = 255) {
        self.r = r
        self.g = g
        self.b = b
        self.a = a
    }

    /// Returns RGBA bytes [r, g, b, a].
    public var rgbaBytes: [UInt8] { [r, g, b, a] }

    /// Creates a color from RGBA components.
    public static func rgba(_ r: UInt8, _ g: UInt8, _ b: UInt8, _ a: UInt8 = 255) -> DisplayColor {
        DisplayColor(r: r, g: g, b: b, a: a)
    }

    /// Creates a color from RGBA Int components (clamped to 0..255).
    public static func rgba(_ r: Int, _ g: Int, _ b: Int, _ a: Int = 255) -> DisplayColor {
        DisplayColor(r: UInt8(clamping: r), g: UInt8(clamping: g), b: UInt8(clamping: b), a: UInt8(clamping: a))
    }

    /// Returns the flat world color for a material, converted from FixturePixels.materialColor.
    /// - .empty stays transparent black (0,0,0,0) even though FixturePixels.materialColor(.empty) is opaque white.
    /// - All other materials get alpha 255 and the RGB from FixturePixels.materialColor decoded via FixturePixels.decodeMaterialColor.
    public static func material(_ m: Material) -> DisplayColor {
        if m == .empty {
            return DisplayColor(r: 0, g: 0, b: 0, a: 0)
        }
        let packed = FixturePixels.materialColor(m)
        let rgb = FixturePixels.decodeMaterialColor(packed)
        return DisplayColor(
            r: UInt8((rgb.x * 255).rounded()),
            g: UInt8((rgb.y * 255).rounded()),
            b: UInt8((rgb.z * 255).rounded()),
            a: 255
        )
    }

    // MARK: - Contrast and outline helpers (internal)

    /// WCAG relative-luminance contrast threshold for material swatches.
    internal static let materialSwatchMinimumContrast: Double = 3.0

    /// Computes the WCAG 2.1 contrast ratio between two opaque DisplayColors.
    /// Compares RGB only: pass the opaque colour that reaches the screen (for a
    /// translucent panel, its colour composited over the backdrop it covers).
    internal static func contrastRatio(_ c1: DisplayColor, _ c2: DisplayColor) -> Double {
        func linearize(_ c: UInt8) -> Double {
            let v = Double(c) / 255.0
            return v <= 0.04045 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4)
        }
        func luminance(_ c: DisplayColor) -> Double {
            0.2126 * linearize(c.r) + 0.7152 * linearize(c.g) + 0.0722 * linearize(c.b)
        }
        let l1 = luminance(c1)
        let l2 = luminance(c2)
        let lighter = max(l1, l2)
        let darker = min(l1, l2)
        return (lighter + 0.05) / (darker + 0.05)
    }

    /// Returns the outline color (white or black) for a material swatch against a panel,
    /// or nil if no outline is needed (contrast >= 3:1) or for .empty.
    /// Chooses the outline color with the higher contrast against the panel.
    internal static func materialSwatchOutline(fill: DisplayColor, against panel: DisplayColor) -> DisplayColor? {
        if fill.a == 0 { return nil } // .empty
        let ratio = contrastRatio(fill, panel)
        if ratio >= materialSwatchMinimumContrast { return nil }
        let whiteContrast = contrastRatio(.white, panel)
        let blackContrast = contrastRatio(.black, panel)
        return whiteContrast >= blackContrast ? .white : .black
    }

    public static let white = DisplayColor(r: 255, g: 255, b: 255)
    public static let black = DisplayColor(r: 0, g: 0, b: 0)
    public static let orange = DisplayColor(r: 255, g: 153, b: 0)
    public static let green = DisplayColor(r: 0, g: 255, b: 0)
    public static let blue = DisplayColor(r: 0, g: 128, b: 255)
    public static let gray = DisplayColor(r: 128, g: 128, b: 128)
    public static let barBg = DisplayColor(r: 77, g: 77, b: 77)
    public static let barFg = DisplayColor(r: 0, g: 128, b: 255)
}

/// Pixel rectangle (top-left origin). Defined in RenderFrame.swift for renderer-facing types.
/// This type is available module-wide in GamePresentation.

/// Text run with color, bold flag, and integer pixel scale.
public struct DisplayTextRun: Equatable, Sendable {
    public let text: String
    public let color: DisplayColor
    public let bold: Bool
    /// Integer glyph magnification: each font pixel is drawn as a
    /// `scale` × `scale` block and the advance is `glyphWidth * scale`.
    public let scale: Int

    public init(text: String, color: DisplayColor = .white, bold: Bool = false, scale: Int = 1) {
        // Normalize non-ASCII to the documented fallback so every string
        // renders through the original bitmap font with no system fonts.
        self.text = BitmapFont.normalize(text)
        self.color = color
        self.bold = bold
        self.scale = max(1, scale)
    }
}

/// Action tag for hit-testing and JSON provenance.
public enum DisplayActionTag: Equatable, Sendable, Hashable {
    case restart
    case newRun
    case toggleCrafting
    case closeCrafting
    case craft
    case selectMaterial(Material)
    case selectErase
    case selectExplosion
    case craftingSlot(Int)
    case clearCraftingSlot(Int)

    // Sanctuary shop actions
    case buySanctuaryOffer(Int)       // index into the visit's offer list
    case takeSanctuaryPerk(PerkType)
    case rerollSanctuaryShop
    case exitSanctuary

    // Wand edit actions (sanctuary wand arrangement)
    case wandSlot(Int)            // drag source for wand slot index
    case wandDropTarget(Int)      // drop target for wand slot index
    case removeWandSpell(Int)     // remove spell from slot index
    case commitWandEdit           // commit the edit buffer to the wand
    case discardWandEdit          // discard uncommitted edits
    case enterWandEdit            // enter wand edit mode from sanctuary UI

    // Wand assembly panel actions (sanctuary)
    case openWandAssembly
    case cycleWandAssemblyPart(WandPartType) // chooses the next carried part of this type
    case confirmWandAssembly
    case cancelWandAssembly

    // Pause overlay actions
    case pauseResume
    case pauseSettings
    case pauseSaveQuit
    case pauseRestart
    case pauseNewRun
    case pauseQuitMenu

    // Settings screen actions
    case settingsTab(SettingsTab)
    case settingsToggleMute
    case setTextScale(Float)
    case setReducedMotion(Bool)
    case setHighContrast(Bool)
    case setColorblindMode(String)
    /// The Settings Close button.
    case settingsClose
    /// The dimmed area around the Settings panel: closes Settings like the button.
    case settingsScrim

    // Slider drag actions (track geometry + computed progress 0...100)
    case adjustMasterVolume(trackX: Int, trackY: Int, trackW: Int, trackH: Int, thumbSize: Int, progress: Int)
    case adjustSfxVolume(trackX: Int, trackY: Int, trackW: Int, trackH: Int, thumbSize: Int, progress: Int)
    case adjustMusicVolume(trackX: Int, trackY: Int, trackW: Int, trackH: Int, thumbSize: Int, progress: Int)

    // Title screen actions
    case titleNewRun
    case titleDailyRun
    case titleStreamedRun
    case titleContinue
    case titleSettings
    case titleQuit
    case titleSeedEntry

    // Slot picker actions (mode-neutral; the picker mode decides what a pick does)
    case slotPickerSelect(Int)        // 1-based slot number
    case slotPickerClose
    case slotOverwriteConfirm
    case slotOverwriteCancel
    case slotDeleteRequest(Int)       // 1-based slot number of a corrupted slot
    case slotDeleteConfirm
    case slotDeleteCancel

    // Title seed entry keypad actions
    case titleSeedDigit(Int)
    case titleSeedBackspace
    case titleSeedClear
    case titleSeedRandom
    case titleSeedStart
    case titleModifierToggle(RunModifiers)

    // Sandbox actions (title-screen scenario list and scenario playback)
    case titleSandbox                 // opens the sandbox scenario list from the title screen
    case sandboxScenario(Int)         // plays the catalog entry at this index
    case sandboxPage(Int)             // shows this page of the scenario list
    case sandboxBack                  // leaves the scenario list for the title screen
    case sandboxRestart               // replays the current scenario from tick 0
    case sandboxToTitle               // leaves scenario playback for the title screen

    // Death summary actions
    case deathToTitle

    // In-game panels and controls (world map, inventory, material picker,
    // debug panel, touch controls)
    case toggleWorldMap               // opens / closes the explored world map
    case toggleWorldMapView           // streamed map: around the character / whole world
    case toggleInventory              // opens / closes the inventory (closes the map first)
    case toggleMaterialPicker         // opens / closes the material picker
    case toggleDebugPanel             // opens / closes the debug panel
    case hudPanel                     // a panel background: swallows the click (no action), so it never reaches the world
    case cycleMaterial                // selects the next discovered brush material
    case pauseGame                    // opens the pause overlay
    /// Held movement control: pressed while the touch that began on it is
    /// down, released when that touch ends (see `InputMetalView` on iOS).
    /// A one-shot activation (accessibility, mouse click) steps once.
    case touchControl(GameplayControl)

    public var jsonString: String {
        switch self {
        case .restart: return "restart"
        case .newRun: return "newRun"
        case .toggleCrafting: return "toggleCrafting"
        case .closeCrafting: return "closeCrafting"
        case .craft: return "craft"
        case .selectMaterial(let m): return "selectMaterial:\(m.rawValue)"
        case .selectErase: return "selectErase"
        case .selectExplosion: return "selectExplosion"
        case .craftingSlot(let i): return "craftingSlot:\(i)"
        case .clearCraftingSlot(let i): return "clearCraftingSlot:\(i)"
        case .buySanctuaryOffer(let i): return "buySanctuaryOffer:\(i)"
        case .takeSanctuaryPerk(let perk): return "takeSanctuaryPerk:\(perk.description)"
        case .rerollSanctuaryShop: return "rerollSanctuaryShop"
        case .exitSanctuary: return "exitSanctuary"
        case .wandSlot(let i): return "wandSlot:\(i)"
        case .wandDropTarget(let i): return "wandDropTarget:\(i)"
        case .removeWandSpell(let i): return "removeWandSpell:\(i)"
        case .commitWandEdit: return "commitWandEdit"
        case .discardWandEdit: return "discardWandEdit"
        case .enterWandEdit: return "enterWandEdit"
        case .openWandAssembly: return "openWandAssembly"
        case .cycleWandAssemblyPart(let type): return "cycleWandAssemblyPart:\(type.label.lowercased())"
        case .confirmWandAssembly: return "confirmWandAssembly"
        case .cancelWandAssembly: return "cancelWandAssembly"
        case .pauseResume: return "pauseResume"
        case .pauseSettings: return "pauseSettings"
        case .pauseSaveQuit: return "pauseSaveQuit"
        case .pauseRestart: return "pauseRestart"
        case .pauseNewRun: return "pauseNewRun"
        case .pauseQuitMenu: return "pauseQuitMenu"
        case .settingsTab(let t): return "settingsTab:\(t.label.lowercased())"
        case .settingsToggleMute: return "settingsToggleMute"
        case .setTextScale(let v): return "setTextScale:\(Int(v * 100))"
        case .setReducedMotion(let b): return "setReducedMotion:\(b ? 1 : 0)"
        case .setHighContrast(let b): return "setHighContrast:\(b ? 1 : 0)"
        case .setColorblindMode(let m): return "setColorblindMode:\(m)"
        case .settingsClose: return "settingsClose"
        case .settingsScrim: return "settingsScrim"
        case .adjustMasterVolume(let trackX, let trackY, let trackW, let trackH, let thumbSize, let progress):
            return "adjustMasterVolume:\(trackX),\(trackY),\(trackW),\(trackH),\(thumbSize),\(progress)"
        case .adjustSfxVolume(let trackX, let trackY, let trackW, let trackH, let thumbSize, let progress):
            return "adjustSfxVolume:\(trackX),\(trackY),\(trackW),\(trackH),\(thumbSize),\(progress)"
        case .adjustMusicVolume(let trackX, let trackY, let trackW, let trackH, let thumbSize, let progress):
            return "adjustMusicVolume:\(trackX),\(trackY),\(trackW),\(trackH),\(thumbSize),\(progress)"
        case .titleNewRun: return "titleNewRun"
        case .titleDailyRun: return "titleDailyRun"
        case .titleStreamedRun: return "titleStreamedRun"
        case .titleContinue: return "titleContinue"
        case .titleSettings: return "titleSettings"
        case .titleQuit: return "titleQuit"
        case .titleSeedEntry: return "titleSeedEntry"
        case .slotPickerSelect(let n): return "slotPickerSelect:\(n)"
        case .slotPickerClose: return "slotPickerClose"
        case .slotOverwriteConfirm: return "slotOverwriteConfirm"
        case .slotOverwriteCancel: return "slotOverwriteCancel"
        case .slotDeleteRequest(let n): return "slotDeleteRequest:\(n)"
        case .slotDeleteConfirm: return "slotDeleteConfirm"
        case .slotDeleteCancel: return "slotDeleteCancel"
        case .titleSeedDigit(let i): return "titleSeedDigit:\(i)"
        case .titleSeedBackspace: return "titleSeedBackspace"
        case .titleSeedClear: return "titleSeedClear"
        case .titleSeedRandom: return "titleSeedRandom"
        case .titleSeedStart: return "titleSeedStart"
        case .titleModifierToggle(let m): return "titleModifierToggle:\(m.rawValue)"
        case .titleSandbox: return "titleSandbox"
        case .sandboxScenario(let i): return "sandboxScenario:\(i)"
        case .sandboxPage(let p): return "sandboxPage:\(p)"
        case .sandboxBack: return "sandboxBack"
        case .sandboxRestart: return "sandboxRestart"
        case .sandboxToTitle: return "sandboxToTitle"
        case .deathToTitle: return "deathToTitle"
        case .toggleWorldMap: return "toggleWorldMap"
        case .toggleWorldMapView: return "toggleWorldMapView"
        case .toggleInventory: return "toggleInventory"
        case .toggleMaterialPicker: return "toggleMaterialPicker"
        case .toggleDebugPanel: return "toggleDebugPanel"
        case .hudPanel: return "hudPanel"
        case .cycleMaterial: return "cycleMaterial"
        case .pauseGame: return "pauseGame"
        case .touchControl(let control): return "touchControl:\(control.rawValue)"
        }
    }

    /// Computes slider progress (0...100) from listX within track bounds.
    /// Used by hit-test sites to recompute progress from click/drag position.
    /// Thumb center snaps to cursor: delta = listX - trackX - thumbSize/2
    /// Progress = round(delta * 100 / (trackW - thumbSize)), clamped to 0...100.
    public static func computeSliderProgress(listX: Int, trackX: Int, trackW: Int, thumbSize: Int) -> Int {
        if trackW <= thumbSize { return 0 }
        let delta = listX - trackX - thumbSize / 2
        let denom = trackW - thumbSize
        let progress = (delta * 100 + denom / 2) / denom  // rounding division
        return max(0, min(100, progress))
    }

    /// Returns true for the three slider drag cases (adjustMaster/Sfx/MusicVolume).
    /// Used by platform input views to bypass drag guards for slider interactions.
    public var isSliderDrag: Bool {
        switch self {
        case .adjustMasterVolume, .adjustSfxVolume, .adjustMusicVolume:
            return true
        default:
            return false
        }
    }

    /// A slider's current progress (0...100); nil for other tags.
    public var sliderProgress: Int? {
        switch self {
        case let .adjustMasterVolume(_, _, _, _, _, progress),
             let .adjustSfxVolume(_, _, _, _, _, progress),
             let .adjustMusicVolume(_, _, _, _, _, progress):
            return progress
        default:
            return nil
        }
    }

    /// The same slider case and geometry with the progress `next` returns for
    /// its track and current progress; nil for other tags. The only place that
    /// rebuilds a slider case.
    private func replacingSliderProgress(_ next: (_ trackX: Int, _ trackW: Int, _ thumbSize: Int, _ current: Int) -> Int) -> DisplayActionTag? {
        switch self {
        case let .adjustMasterVolume(trackX, trackY, trackW, trackH, thumbSize, current):
            return .adjustMasterVolume(trackX: trackX, trackY: trackY, trackW: trackW, trackH: trackH, thumbSize: thumbSize, progress: next(trackX, trackW, thumbSize, current))
        case let .adjustSfxVolume(trackX, trackY, trackW, trackH, thumbSize, current):
            return .adjustSfxVolume(trackX: trackX, trackY: trackY, trackW: trackW, trackH: trackH, thumbSize: thumbSize, progress: next(trackX, trackW, thumbSize, current))
        case let .adjustMusicVolume(trackX, trackY, trackW, trackH, thumbSize, current):
            return .adjustMusicVolume(trackX: trackX, trackY: trackY, trackW: trackW, trackH: trackH, thumbSize: thumbSize, progress: next(trackX, trackW, thumbSize, current))
        default:
            return nil
        }
    }

    /// The same slider with its progress recomputed for `listX`; nil for other tags.
    /// A track no wider than its thumb has no travel, so the progress stays.
    public func sliderTag(atListX listX: Int) -> DisplayActionTag? {
        replacingSliderProgress { trackX, trackW, thumbSize, current in
            guard trackW > thumbSize else { return current }
            return Self.computeSliderProgress(listX: listX, trackX: trackX, trackW: trackW, thumbSize: thumbSize)
        }
    }

    /// The same slider set to `progress`, clamped to 0...100; nil for other tags.
    public func sliderTag(progress: Int) -> DisplayActionTag? {
        let clamped = max(0, min(100, progress))
        return replacingSliderProgress { _, _, _, _ in clamped }
    }

    /// A slider tag from its six comma-separated numbers; nil if malformed.
    private static func parseSlider(_ make: (Int, Int, Int, Int, Int, Int) -> DisplayActionTag,
                                    numbers suffix: String) -> DisplayActionTag? {
        let parts = suffix.split(separator: ",")
        let numbers = parts.compactMap { Int($0) }
        guard parts.count == 6, numbers.count == 6 else { return nil }
        return make(numbers[0], numbers[1], numbers[2], numbers[3], numbers[4], numbers[5])
    }

    public static func from(json: String) -> DisplayActionTag? {
        if let colon = json.firstIndex(of: ":") {
            let prefix = String(json[..<colon])
            let suffix = String(json[json.index(after: colon)...])
            switch prefix {
            case "selectMaterial": return .selectMaterial(Material(rawValue: UInt8(exactly: Int(suffix)!)!)!)
            case "craftingSlot": return .craftingSlot(Int(suffix)!)
            case "clearCraftingSlot": return .clearCraftingSlot(Int(suffix)!)
            case "buySanctuaryOffer": return Int(suffix).map { .buySanctuaryOffer($0) }
            case "takeSanctuaryPerk":
                return PerkType.allCases.first { $0.description == suffix }.map { .takeSanctuaryPerk($0) }
            case "wandSlot": return .wandSlot(Int(suffix)!)
            case "wandDropTarget": return .wandDropTarget(Int(suffix)!)
            case "removeWandSpell": return .removeWandSpell(Int(suffix)!)
            case "cycleWandAssemblyPart":
                return WandPartType(label: suffix).map { .cycleWandAssemblyPart($0) }
            case "settingsTab":
                return SettingsTab(label: suffix).map { .settingsTab($0) }
            case "setTextScale": return .setTextScale(Float(Int(suffix)!) / 100.0)
            case "setReducedMotion":
                let b = Int(suffix)! != 0
                return .setReducedMotion(b)
            case "setHighContrast":
                let b = Int(suffix)! != 0
                return .setHighContrast(b)
            case "setColorblindMode":
                return .setColorblindMode(suffix)
            case "adjustMasterVolume":
                return parseSlider(DisplayActionTag.adjustMasterVolume, numbers: suffix)
            case "adjustSfxVolume":
                return parseSlider(DisplayActionTag.adjustSfxVolume, numbers: suffix)
            case "adjustMusicVolume":
                return parseSlider(DisplayActionTag.adjustMusicVolume, numbers: suffix)
            case "titleModifierToggle":
                return .titleModifierToggle(RunModifiers(rawValue: UInt16(suffix)!))
            case "deathToTitle":
                return .deathToTitle
            case "slotPickerSelect":
                return Int(suffix).map { .slotPickerSelect($0) }
            case "slotDeleteRequest":
                return Int(suffix).map { .slotDeleteRequest($0) }
            case "sandboxScenario": return Int(suffix).map { .sandboxScenario($0) }
            case "sandboxPage": return Int(suffix).map { .sandboxPage($0) }
            case "touchControl":
                return GameplayControl(rawValue: suffix).map { .touchControl($0) }
            default: break
            }
        }
        switch json {
        case "restart": return .restart
        case "newRun": return .newRun
        case "toggleCrafting": return .toggleCrafting
        case "closeCrafting": return .closeCrafting
        case "craft": return .craft
        case "selectErase": return .selectErase
        case "selectExplosion": return .selectExplosion
        case "rerollSanctuaryShop": return .rerollSanctuaryShop
        case "exitSanctuary": return .exitSanctuary
        case "commitWandEdit": return .commitWandEdit
        case "discardWandEdit": return .discardWandEdit
        case "enterWandEdit": return .enterWandEdit
        case "openWandAssembly": return .openWandAssembly
        case "confirmWandAssembly": return .confirmWandAssembly
        case "cancelWandAssembly": return .cancelWandAssembly
        case "pauseResume": return .pauseResume
        case "pauseSettings": return .pauseSettings
        case "pauseSaveQuit": return .pauseSaveQuit
        case "pauseRestart": return .pauseRestart
        case "pauseNewRun": return .pauseNewRun
        case "pauseQuitMenu": return .pauseQuitMenu
        case "settingsToggleMute": return .settingsToggleMute
        case "settingsClose": return .settingsClose
        case "settingsScrim": return .settingsScrim
        case "titleNewRun": return .titleNewRun
        case "titleDailyRun": return .titleDailyRun
        case "titleStreamedRun": return .titleStreamedRun
        case "titleContinue": return .titleContinue
        case "titleSettings": return .titleSettings
        case "titleQuit": return .titleQuit
        case "titleSeedEntry": return .titleSeedEntry
        case "slotPickerClose": return .slotPickerClose
        case "slotOverwriteConfirm": return .slotOverwriteConfirm
        case "slotOverwriteCancel": return .slotOverwriteCancel
        case "slotDeleteConfirm": return .slotDeleteConfirm
        case "slotDeleteCancel": return .slotDeleteCancel
        case "titleSeedBackspace": return .titleSeedBackspace
        case "titleSeedClear": return .titleSeedClear
        case "titleSeedRandom": return .titleSeedRandom
        case "titleSeedStart": return .titleSeedStart
        case "titleSandbox": return .titleSandbox
        case "sandboxBack": return .sandboxBack
        case "sandboxRestart": return .sandboxRestart
        case "sandboxToTitle": return .sandboxToTitle
        case "deathToTitle": return .deathToTitle
        case "toggleWorldMap": return .toggleWorldMap
        case "toggleWorldMapView": return .toggleWorldMapView
        case "toggleInventory": return .toggleInventory
        case "toggleMaterialPicker": return .toggleMaterialPicker
        case "toggleDebugPanel": return .toggleDebugPanel
        case "hudPanel": return .hudPanel
        case "cycleMaterial": return .cycleMaterial
        case "pauseGame": return .pauseGame
        default:
            if json.hasPrefix("titleSeedDigit:"),
               let i = Int(json.dropFirst("titleSeedDigit:".count)) {
                return .titleSeedDigit(i)
            }
            return nil
        }
    }
}

/// A single display-list item. Value type, Sendable.
public enum DisplayItem: Equatable, Sendable {
    case fillRect(rect: DisplayRect, color: DisplayColor)
    case strokeRect(rect: DisplayRect, color: DisplayColor, lineWidth: Int)
    case roundRect(rect: DisplayRect, color: DisplayColor, cornerRadius: Int)
    case text(rect: DisplayRect, runs: [DisplayTextRun], baselineFromTop: Int)
    case swatch(rect: DisplayRect, material: Material)
    case clip(rect: DisplayRect?)
    case hitRegion(rect: DisplayRect, actionTag: DisplayActionTag)

    public var frame: DisplayRect? {
        switch self {
        case .fillRect(let r, _), .strokeRect(let r, _, _), .roundRect(let r, _, _):
            return r
        case .text(let r, _, _): return r
        case .swatch(let r, _): return r
        case .clip(let r): return r
        case .hitRegion(let r, _): return r
        }
    }

    public var actionTag: DisplayActionTag? {
        if case .hitRegion(_, let tag) = self { return tag }
        return nil
    }
}

/// Platform-independent display list. Built once per frame/state, then rasterized.
public struct DisplayList: Equatable, Sendable {
    public let width: Int
    public let height: Int
    public private(set) var items: [DisplayItem]

    public init(width: Int, height: Int) {
        self.width = width
        self.height = height
        self.items = []
    }

    public mutating func append(_ item: DisplayItem) {
        items.append(item)
    }

    public mutating func append(contentsOf items: [DisplayItem]) {
        self.items.append(contentsOf: items)
    }

    /// Hit-test against all hitRegions. Returns the tag of the topmost (last-appended) region containing the point.
    /// For slider drag tags, recomputes progress from the hit position within the track.
    public func hitTest(x: Int, y: Int) -> DisplayActionTag? {
        for item in items.reversed() {
            if case .hitRegion(let rect, let tag) = item, rect.contains(x: x, y: y) {
                return tag.sliderTag(atListX: x) ?? tag
            }
        }
        return nil
    }

    /// All action tags in the list (for --json).
    public func actionTags() -> [DisplayActionTag] {
        items.compactMap { $0.actionTag }
    }
}
extension DisplayActionTag {
    /// The tag a host dispatches when a press (mouse down / touch began) that
    /// hit `pressed` is released over `released`. HUD presses act on press;
    /// the release only completes a drag from one wand edit slot onto another
    /// (dropping on the slot the drag started from does nothing).
    public static func releaseAction(pressed: DisplayActionTag, released: DisplayActionTag?) -> DisplayActionTag? {
        guard let released, released != pressed, case .wandDropTarget = released else { return nil }
        switch pressed {
        case .wandSlot, .wandDropTarget: return released
        default: return nil
        }
    }
}
