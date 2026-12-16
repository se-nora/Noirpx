import Foundation
import SimulationCore

/// Platform-neutral accessibility traits.
public enum AccessibilityTraits: Equatable, Sendable {
    case button
    case staticText
    /// A volume slider; carries the slider tag the element currently shows.
    case adjustable(DisplayActionTag)
}

/// One VoiceOver increment or decrement of an adjustable element.
public enum AccessibilityAdjustment: Equatable, Sendable {
    case increment
    case decrement
}

/// What a platform overlay does to bring its elements in line with new specs.
public enum AccessibilityReconciliation: Equatable, Sendable {
    /// The specs are equal; nothing to touch.
    case unchanged
    /// Same elements in the same order; refresh their values in place so
    /// the focused element keeps VoiceOver focus.
    case updateInPlace
    /// The element structure changed; build the elements again.
    case rebuild
}

/// Specification for a single accessibility element, derived from hit regions.
public struct AccessibilityElementSpec: Equatable, Sendable {
    public let rect: DisplayRect
    public let label: String
    public let hint: String?
    public let traits: AccessibilityTraits
    public let value: String?

    public init(rect: DisplayRect, label: String, hint: String?, traits: AccessibilityTraits, value: String?) {
        self.rect = rect
        self.label = label
        self.hint = hint
        self.traits = traits
        self.value = value
    }
}

extension AccessibilityElementSpec {
    /// This slider moved one step; nil unless it is an adjustable slider.
    /// `tag` is the action to dispatch. At 0 or 100 the step stays put and
    /// still returns the tag, because dispatching it again changes nothing.
    public func adjusted(_ adjustment: AccessibilityAdjustment) -> (spec: AccessibilityElementSpec, tag: DisplayActionTag)? {
        guard case .adjustable(let current) = traits, let progress = current.sliderProgress else { return nil }
        let step = HUDAccessibility.sliderStepPercent
        let target = max(0, min(100, progress + (adjustment == .increment ? step : -step)))
        guard let tag = current.sliderTag(progress: target) else { return nil }
        let spec = AccessibilityElementSpec(
            rect: rect,
            label: label,
            hint: hint,
            traits: .adjustable(tag),
            value: HUDAccessibility.sliderValue(progress: target)
        )
        return (spec, tag)
    }

    /// Whether `other` describes the same platform element: same frame, label
    /// and kind. A slider's progress, and every spec's hint and value, may
    /// differ; those refresh in place.
    public func isSameElement(as other: AccessibilityElementSpec) -> Bool {
        guard rect == other.rect, label == other.label else { return false }
        switch (traits, other.traits) {
        case (.button, .button), (.staticText, .staticText):
            return true
        case let (.adjustable(a), .adjustable(b)):
            return a.sliderTag(progress: 0) == b.sliderTag(progress: 0)
        case (.button, _), (.staticText, _), (.adjustable, _):
            return false
        }
    }
}

/// Pure accessibility mappings for the HUD. Platform-independent; no UIKit/SwiftUI imports.
public enum HUDAccessibility {

    /// Single source of truth for effective reduce motion: system OR user preference.
    public static func effectiveReduceMotion(system: Bool, preference: Bool) -> Bool {
        system || preference
    }

    /// Percentage points one VoiceOver increment or decrement moves a slider.
    public static let sliderStepPercent = 10

    /// The value text of a volume slider at `progress`.
    public static func sliderValue(progress: Int) -> String {
        "\(progress)%"
    }

    /// How to bring platform elements built from `old` (nil when none exist
    /// yet) in line with `new`.
    public static func reconcile(old: [AccessibilityElementSpec]?, new: [AccessibilityElementSpec]) -> AccessibilityReconciliation {
        guard let old else { return .rebuild }
        if old == new { return .unchanged }
        if old.count == new.count, zip(old, new).allSatisfy({ $0.isSameElement(as: $1) }) {
            return .updateInPlace
        }
        return .rebuild
    }

    // MARK: - Label / Hint / Value Mapping (exhaustive on DisplayActionTag — NO default)

    public static func label(for tag: DisplayActionTag) -> String {
        switch tag {
        case .restart: return "Restart"
        case .newRun: return "New Run"
        case .toggleCrafting: return "Toggle Crafting"
        case .closeCrafting: return "Close Crafting"
        case .craft: return "Craft"
        case .selectMaterial(let m): return "\(materialName(m)) material"
        case .selectErase: return "Erase"
        case .selectExplosion: return "Explosion"
        case .craftingSlot(let i): return "Crafting slot \(i + 1)"
        case .clearCraftingSlot(let i): return "Clear crafting slot \(i + 1)"
        case .buySanctuarySpell(let i): return "Buy sanctuary spell \(i + 1)"
        case .buySanctuaryWand: return "Buy sanctuary wand"
        case .exitSanctuary: return "Continue"
        case .wandSlot(let i): return "Wand slot \(i + 1)"
        case .wandDropTarget(let i): return "Wand drop target \(i + 1)"
        case .removeWandSpell(let i): return "Remove wand spell \(i + 1)"
        case .commitWandEdit: return "Commit wand edit"
        case .discardWandEdit: return "Discard wand edit"
        case .enterWandEdit: return "Enter wand edit"
        case .openWandAssembly: return "Assemble wand…"
        case .cycleWandAssemblyPart(let type): return "Next \(type.label.lowercased()) part"
        case .confirmWandAssembly: return "Assemble wand"
        case .cancelWandAssembly: return "Cancel wand assembly"
        case .pauseResume: return "Resume"
        case .pauseSettings: return "Settings"
        case .pauseSaveQuit: return "Save and Quit"
        case .pauseRestart: return "Restart"
        case .pauseNewRun: return "New Run"
        case .pauseQuitMenu: return "Quit to Menu"
        case .settingsTab(let tab): return "\(tab.label) settings"
        case .settingsToggleMute: return "Toggle mute"
        case .setTextScale(let v): return "Text scale \(Int(v * 100)) percent"
        case .adjustMasterVolume: return "Master volume"
        case .adjustSfxVolume: return "Sound effects volume"
        case .adjustMusicVolume: return "Music volume"
        case .setReducedMotion(_): return "Reduced motion"
        case .setHighContrast(_): return "High contrast"
        case .setColorblindMode(let m): return "Colorblind mode: \(colorblindModeName(m))"
        case .settingsClose: return "Close Settings"
        case .titleNewRun: return "Start Run"
        case .titleDailyRun: return "Daily Run"
        case .titleStreamedRun: return "Streamed Run"
        case .titleContinue: return "Continue"
        case .titleSettings: return "Settings"
        case .titleQuit: return "Quit"
        case .titleSeedEntry: return "Seed entry"
        case .slotPickerSelect(let n): return "Slot \(n)"
        case .slotPickerClose: return "Close"
        case .slotOverwriteConfirm: return "Overwrite"
        case .slotOverwriteCancel: return "Cancel"
        case .slotDeleteRequest(let n): return "Delete Slot \(n)"
        case .slotDeleteConfirm: return "Delete"
        case .slotDeleteCancel: return "Cancel"
        case .titleSeedDigit(let d): return "Seed digit \(d)"
        case .titleSeedBackspace: return "Backspace"
        case .titleSeedClear: return "Clear seed"
        case .titleSeedRandom: return "Random seed"
        case .titleSeedStart: return "Start"
        case .titleModifierToggle(let m): return "Toggle modifier: \(modifierName(m))"
        case .titleSandbox: return "Sandbox"
        case .sandboxScenario(let i): return "Scenario \(i + 1)"
        case .sandboxPage(let p): return "Scenario page \(p + 1)"
        case .sandboxBack: return "Back"
        case .sandboxRestart: return "Restart scenario"
        case .sandboxToTitle: return "Return to Title"
        case .deathToTitle: return "Return to Title"
        case .toggleWorldMap: return "World Map"
        case .toggleWorldMapView: return "Map View"
        case .toggleInventory: return "Inventory"
        case .toggleMaterialPicker: return "Material Picker"
        case .toggleDebugPanel: return "Debug Panel"
        case .hudPanel: return "Panel"
        case .cycleMaterial: return "Cycle Material"
        case .pauseGame: return "Pause"
        case .touchControl(let control): return controlName(control)
        }
    }

    /// The label in the context of `state`: a scenario list entry is named by
    /// its scenario title ("Play <title>") when the list carries that index;
    /// every other tag uses `label(for:)`.
    public static func label(for tag: DisplayActionTag, state: DisplayListState) -> String {
        if case .sandboxScenario(let index) = tag,
           let titles = state.sandboxList?.titles, titles.indices.contains(index) {
            return "Play \(titles[index])"
        }
        return label(for: tag)
    }

    public static func hint(for tag: DisplayActionTag) -> String? {
        switch tag {
        case .restart: return "Restarts the current run"
        case .newRun: return "Starts a new run"
        case .toggleCrafting: return "Opens or closes the crafting grid"
        case .closeCrafting: return "Closes the crafting grid"
        case .craft: return "Crafts the selected recipe"
        case .selectMaterial(let m): return "Selects \(materialName(m)) as the brush material"
        case .selectErase: return "Selects erase mode"
        case .selectExplosion: return "Selects the explosion brush"
        case .craftingSlot(let i): return "Selects crafting slot \(i + 1)"
        case .clearCraftingSlot(let i): return "Clears crafting slot \(i + 1)"
        case .buySanctuarySpell(let i): return "Purchases sanctuary spell \(i + 1)"
        case .buySanctuaryWand: return "Purchases the sanctuary wand"
        case .exitSanctuary: return "Exits the sanctuary"
        case .wandSlot(let i): return "Drags wand slot \(i + 1)"
        case .wandDropTarget(let i): return "Drops spell into wand slot \(i + 1)"
        case .removeWandSpell(let i): return "Removes spell from wand slot \(i + 1)"
        case .commitWandEdit: return "Saves wand changes"
        case .discardWandEdit: return "Discards wand changes"
        case .enterWandEdit: return "Opens wand edit mode"
        case .openWandAssembly: return "Opens the wand assembly panel"
        case .cycleWandAssemblyPart(let type): return "Chooses the next carried \(type.label.lowercased()) part"
        case .confirmWandAssembly: return "Replaces your wand with one made from the chosen parts"
        case .cancelWandAssembly: return "Closes the panel and changes nothing"
        case .pauseResume: return "Resumes the game"
        case .pauseSettings: return "Opens settings"
        case .pauseSaveQuit: return "Opens the slot list to save and quit"
        case .pauseRestart: return "Restarts the run"
        case .pauseNewRun: return "Starts a new run"
        case .pauseQuitMenu: return "Quits to main menu"
        case .settingsTab(let tab): return "Opens \(tab.label.lowercased()) settings"
        case .adjustMasterVolume: return "Adjusts master volume"
        case .adjustSfxVolume: return "Adjusts sound effects volume"
        case .adjustMusicVolume: return "Adjusts music volume"
        case .settingsToggleMute: return "Toggles mute"
        case .setTextScale(_): return "Adjusts text scale"
        case .setReducedMotion(_): return "Toggles reduced motion"
        case .setHighContrast(_): return "Toggles high contrast"
        case .setColorblindMode(_): return "Changes colorblind mode"
        case .settingsClose: return "Closes settings"
        case .titleNewRun: return "Starts a new run"
        case .titleDailyRun: return "Starts today's daily challenge run"
        case .titleStreamedRun: return "Starts a run in the large streamed world"
        case .titleContinue: return "Opens the saved run list"
        case .titleSettings: return "Opens settings"
        case .titleQuit: return "Quits the game"
        case .titleSeedEntry: return "Enters a custom seed"
        case .slotPickerSelect(let n): return "Selects slot \(n)"
        case .slotPickerClose: return "Closes the slot list"
        case .slotOverwriteConfirm: return "Replaces the saved run in this slot, then quits to title"
        case .slotOverwriteCancel: return "Keeps the saved run and returns to the slot list"
        case .slotDeleteRequest(let n): return "Asks before deleting the damaged save in slot \(n)"
        case .slotDeleteConfirm: return "Deletes the damaged save in this slot"
        case .slotDeleteCancel: return "Keeps the slot as it is and returns to the slot list"
        case .titleSeedDigit(_): return "Appends a digit to the seed"
        case .titleSeedBackspace: return "Removes the last digit"
        case .titleSeedClear: return "Clears the seed entry"
        case .titleSeedRandom: return "Generates a random seed"
        case .titleSeedStart: return "Starts the run with the entered seed"
        case .titleModifierToggle(_): return "Toggles the run modifier"
        case .titleSandbox: return "Lists the showcase scenarios"
        case .sandboxScenario(_): return "Plays this scenario from the start"
        case .sandboxPage(let p): return "Shows page \(p + 1) of the scenario list"
        case .sandboxBack: return "Returns to the title screen"
        case .sandboxRestart: return "Plays the scenario again from the start"
        case .sandboxToTitle: return "Leaves the scenario for the title screen"
        case .deathToTitle: return "Returns to the title screen"
        case .toggleWorldMap: return "Shows or hides the explored world map"
        case .toggleWorldMapView: return "Switches the map between the area around you and the whole world"
        case .toggleInventory: return "Opens or closes the inventory"
        case .toggleMaterialPicker: return "Opens or closes the material picker"
        case .toggleDebugPanel: return "Opens or closes the debug panel"
        case .hudPanel: return nil
        case .cycleMaterial: return "Selects the next brush material"
        case .pauseGame: return "Pauses the game"
        case .touchControl(let control):
            switch control {
            case .left, .right: return "Moves while held"
            case .jump: return "Jumps; hold to levitate"
            }
        }
    }

    /// The hint for `tag` in `state`: slot picks in the save-mode picker save
    /// instead of select; every other tag uses `hint(for:)`.
    public static func hint(for tag: DisplayActionTag, state: DisplayListState) -> String? {
        if case .slotPickerSelect(let n) = tag, state.slotPicker == .save {
            return "Saves the run to slot \(n)"
        }
        return hint(for: tag)
    }

    public static func value(for tag: DisplayActionTag, state: DisplayListState) -> String? {
        switch tag {
        case .selectMaterial(let m):
            return !state.explosionBrushSelected && state.selectedMaterial == m ? "Selected" : nil
        case .selectErase:
            return !state.explosionBrushSelected && state.selectedMaterial == .empty ? "Selected" : nil
        case .selectExplosion:
            return state.explosionBrushSelected ? "Selected" : nil
        case .setReducedMotion(let on):
            return on ? "On" : "Off"
        case .setHighContrast(let on):
            return on ? "On" : "Off"
        case .setColorblindMode(let m):
            return state.colorblindMode == m ? "Selected" : nil
        case .setTextScale(let v):
            return "\(Int(v * 100))%"
        case .adjustMasterVolume(_, _, _, _, _, let progress):
            return sliderValue(progress: progress)
        case .adjustSfxVolume(_, _, _, _, _, let progress):
            return sliderValue(progress: progress)
        case .adjustMusicVolume(_, _, _, _, _, let progress):
            return sliderValue(progress: progress)
        case .settingsToggleMute:
            return state.isMuted ? "On" : "Off"
        case .wandSlot(let i):
            return i == state.wand.activeSlotIndex ? "Active" : nil
        case .cycleWandAssemblyPart(let type):
            guard let selector = state.wandAssembly?.selectors.first(where: { $0.type == type }) else { return nil }
            guard let part = selector.part else { return "None carried" }
            return "Tier \(part.tier + 1), \(selector.position) of \(selector.count)"
        case .slotPickerSelect(let n):
            guard n >= 1, n <= state.saveSlotStatuses.count else { return nil }
            switch state.saveSlotStatuses[n - 1] {
            case .occupied(let metadata):
                let saved = "saved \(SlotPickerStyle.dateText(metadata.saveDate))"
                let summary: String
                switch metadata.runKind {
                case .cave:
                    summary = "Seed \(metadata.seed), level \(metadata.level), \(saved)"
                case .streamed:
                    let time = HUDLayout.formatPlayTime(metadata.playTimeTicks)
                    summary = "Seed \(metadata.seed), streamed run, depth \(metadata.depthY), time \(time), \(saved)"
                }
                return ([summary] + SlotPickerStyle.previewParts(metadata)).joined(separator: ", ")
            case .empty:
                return state.slotPicker == .save ? "Empty" : nil
            case .corrupted:
                return state.slotPicker == .save ? "Corrupted" : nil
            }
        case .restart, .newRun,
             .toggleCrafting, .closeCrafting, .craft,
             .craftingSlot(_), .clearCraftingSlot(_),
             .wandDropTarget(_), .removeWandSpell(_),
             .commitWandEdit, .discardWandEdit, .enterWandEdit,
             .openWandAssembly, .confirmWandAssembly, .cancelWandAssembly,
             .pauseResume, .pauseSettings, .pauseSaveQuit,
             .pauseRestart, .pauseNewRun, .pauseQuitMenu,
             .settingsTab(_),
             .settingsClose,
             .titleNewRun, .titleDailyRun, .titleStreamedRun, .titleContinue, .titleSettings,
             .titleQuit, .titleSeedEntry, .titleSeedDigit(_),
             .titleSeedBackspace, .titleSeedClear,
             .titleSeedRandom, .titleSeedStart,
             .titleModifierToggle(_),
             .titleSandbox, .sandboxScenario(_), .sandboxPage(_),
             .sandboxBack, .sandboxRestart, .sandboxToTitle,
             .deathToTitle,
             .buySanctuarySpell(_), .buySanctuaryWand,
             .exitSanctuary,
             .slotPickerClose, .slotOverwriteConfirm, .slotOverwriteCancel,
             .slotDeleteRequest(_), .slotDeleteConfirm, .slotDeleteCancel,
             .cycleMaterial, .pauseGame, .touchControl(_):
            return nil
        case .toggleWorldMap:
            return state.worldMapOpen ? "Open" : "Closed"
        case .toggleWorldMapView:
            return state.streamedWorldMapView == .local ? "Local" : "Whole world"
        case .toggleInventory:
            return state.inventoryOpen ? "Open" : "Closed"
        case .toggleMaterialPicker:
            return state.materialPickerOpen ? "Open" : "Closed"
        case .toggleDebugPanel:
            return state.debugPanelOpen ? "Open" : "Closed"
        case .hudPanel:
            return nil
        }
    }

    // MARK: - Element Specs from Hit Regions

    /// Builds accessibility element specs from hit regions.
    /// Pure function: sorted by (minY, minX); no internal caching. Panel
    /// backgrounds (`.hudPanel`) are not controls and get no element, and
    /// neither does the Settings scrim, which the Close button stands for.
    public static func elementSpecs(for regions: [HitRegion], state: DisplayListState) -> [AccessibilityElementSpec] {
        regions
            .filter { $0.tag != .hudPanel && !isSettingsScrim($0, among: regions) }
            .sorted { (a, b) in
                if a.rect.y != b.rect.y {
                    return a.rect.y < b.rect.y
                }
                return a.rect.x < b.rect.x
            }
            .map { region in
                let tag = region.tag
                let label = self.label(for: tag, state: state)
                let hint = self.hint(for: tag, state: state)
                let value = self.value(for: tag, state: state)
                return AccessibilityElementSpec(
                    rect: region.rect,
                    label: label,
                    hint: hint,
                    traits: tag.isSliderDrag ? .adjustable(tag) : .button,
                    value: value
                )
            }
    }

    /// Whether `region` is the Settings dismiss scrim: a `.settingsClose`
    /// region that wholly contains another one (the Close button's).
    private static func isSettingsScrim(_ region: HitRegion, among regions: [HitRegion]) -> Bool {
        let outer = region.rect
        return region.tag == .settingsClose && regions.contains { other in
            let inner = other.rect
            return other.tag == .settingsClose && inner != outer
                && inner.x >= outer.x && inner.y >= outer.y
                && inner.x + inner.width <= outer.x + outer.width
                && inner.y + inner.height <= outer.y + outer.height
        }
    }

    // MARK: - Private helpers for label formatting

    private static func controlName(_ control: GameplayControl) -> String {
        switch control {
        case .left: return "Move Left"
        case .right: return "Move Right"
        case .jump: return "Jump"
        }
    }

    private static func materialName(_ m: Material) -> String {
        switch m {
        case .solid: return "Solid"
        case .sand: return "Sand"
        case .water: return "Water"
        case .fire: return "Fire"
        case .steam: return "Steam"
        case .lava: return "Lava"
        case .acid: return "Acid"
        case .blood: return "Blood"
        case .gold: return "Gold"
        case .magicLiquid: return "Magic Liquid"
        case .slime: return "Slime"
        case .ice: return "Ice"
        case .gunpowder: return "Gunpowder"
        case .oil: return "Oil"
        case .pitch: return "Pitch"
        case .empty: return "Erase"
        case .crystal: return "Crystal"
        case .sanctuaryWall: return "Sanctuary Wall"
        case .corpse: return "Corpse"
        case .bone: return "Bone"
        case .ash: return "Ash"
        }
    }

    private static func colorblindModeName(_ m: String) -> String {
        switch m.lowercased() {
        case "none": return "Off"
        case "protanopia": return "Protanopia"
        case "deuteranopia": return "Deuteranopia"
        case "tritanopia": return "Tritanopia"
        case "achromatopsia": return "Achromatopsia"
        default: return m.capitalized
        }
    }

    private static func modifierName(_ m: RunModifiers) -> String {
        var parts: [String] = []
        if m.contains(.hardcore) { parts.append("Hardcore") }
        if m.contains(.noSanctuary) { parts.append("No Sanctuary") }
        if m.contains(.pacifist) { parts.append("Pacifist") }
        return parts.isEmpty ? "None" : parts.joined(separator: ", ")
    }
}