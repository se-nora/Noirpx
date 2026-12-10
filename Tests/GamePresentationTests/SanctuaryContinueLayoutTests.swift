import XCTest
@testable import GamePresentation
import SimulationCore

/// Pins the sanctuary Continue button: it is offered only while the player is
/// playing in a sanctuary with nothing open over the game, and it keeps clear
/// of the rest of the HUD.
final class SanctuaryContinueLayoutTests: XCTestCase {

    private struct Screen {
        let name: String
        let canvas: HUDCanvas
        /// 44 points in canvas pixels, as the app publishes it.
        let minimumTouchTarget: Int
    }

    /// The macOS default window (as `UICatalog.canvas()` builds it: the 1:1
    /// canvas of the window's HUD canvas) and iPhone SE portrait, both at 2x.
    private func screens() throws -> [Screen] {
        let window = try XCTUnwrap(HUDCanvas(destinationWidth: 2686, destinationHeight: 1534))
        let mac = try XCTUnwrap(HUDCanvas(destinationWidth: window.width, destinationHeight: window.height))
        let phone = try XCTUnwrap(HUDCanvas(destinationWidth: 750, destinationHeight: 1334))
        func touchTarget(_ pixelScale: Int) -> Int { Int((88.0 / Double(pixelScale)).rounded(.up)) }
        return [
            Screen(name: "macOS", canvas: mac, minimumTouchTarget: touchTarget(window.pixelScale)),
            Screen(name: "iPhone SE portrait", canvas: phone, minimumTouchTarget: touchTarget(phone.pixelScale)),
        ]
    }

    private let sanctuary = SanctuaryState.inSanctuary(
        level: 1,
        shopInventory: SanctuaryShopInventory(spellOffers: [], wandOffer: nil, generationSeed: 42),
        enteredAtTick: 10)

    private let longHoverLabel = String(repeating: "Molten obsidian slag ", count: 8)

    private func state(_ screen: Screen,
                       sanctuaryState: SanctuaryState? = nil,
                       outcome: DisplayOutcome = .playing,
                       titleScreen: Bool = false,
                       pauseOpen: Bool = false,
                       settingsOpen: Bool = false,
                       slotPicker: SlotPickerMode? = nil,
                       slotConfirmation: SlotConfirmation? = nil,
                       worldMapOpen: Bool = false,
                       inventoryOpen: Bool = false,
                       materialPickerOpen: Bool = false,
                       debugPanelOpen: Bool = false,
                       wandEditMode: Bool = false,
                       showCraftingGrid: Bool = false,
                       craftingAllowed: Bool = false,
                       sandboxPlayback: SandboxPlaybackDisplay? = nil,
                       touchControls: Bool = false,
                       safeAreaInsets: HUDInsets = .zero,
                       hoverLabel: String? = nil) -> DisplayListState {
        let wand = Wand(slots: [Spell(blueprint: .placeholder), nil, nil, nil], activeSlotIndex: 0)
        return DisplayListState(
            version: "0.0.0",
            worldKind: .cave,
            seed: 42,
            worldWidth: 1024,
            worldHeight: 512,
            tick: 10,
            outcome: outcome,
            health: 2,
            maxHealth: 3,
            flaskContents: [.water: 3],
            flaskCapacity: 10,
            selectedMaterial: .sand,
            wand: wand,
            nextWandSlot: 0,
            showCraftingGrid: showCraftingGrid,
            craftingAllowed: craftingAllowed,
            worldMapOpen: worldMapOpen,
            inventoryOpen: inventoryOpen,
            materialPickerOpen: materialPickerOpen,
            debugPanelOpen: debugPanelOpen,
            hoverLabel: hoverLabel,
            touchControls: touchControls,
            minimumTouchTarget: screen.minimumTouchTarget,
            sanctuaryState: sanctuaryState ?? sanctuary,
            wandEditMode: wandEditMode,
            wandEditBuffer: wandEditMode ? wand.slots : [],
            pauseOpen: pauseOpen,
            titleScreen: titleScreen,
            slotPicker: slotPicker,
            slotConfirmation: slotConfirmation,
            settingsOpen: settingsOpen,
            viewportWidth: screen.canvas.width,
            viewportHeight: screen.canvas.height,
            safeAreaInsets: safeAreaInsets,
            sandboxPlayback: sandboxPlayback)
    }

    private func continueRects(in list: DisplayList) -> [DisplayRect] {
        list.items.compactMap {
            if case .hitRegion(let rect, .exitSanctuary) = $0 { return rect }
            return nil
        }
    }

    /// The Continue button of the plain in-sanctuary screen, through the whole tree.
    private func continueRect(_ screen: Screen, ui: inout GameUI,
                              file: StaticString = #filePath, line: UInt = #line) throws -> DisplayRect {
        let rects = continueRects(in: ui.displayList(state: state(screen)))
        XCTAssertEqual(rects.count, 1, screen.name, file: file, line: line)
        return try XCTUnwrap(rects.first, screen.name, file: file, line: line)
    }

    /// No Continue item in `hidden`, and a click where the button would be
    /// does not leave the sanctuary.
    private func assertHidden(_ message: String,
                              file: StaticString = #filePath, line: UInt = #line,
                              _ hidden: (Screen) -> DisplayListState) throws {
        for screen in try screens() {
            var ui = GameUI.standard(canvas: screen.canvas)
            let rect = try continueRect(screen, ui: &ui, file: file, line: line)
            let list = ui.displayList(state: hidden(screen))
            XCTAssertEqual(continueRects(in: list), [], "\(screen.name): \(message)", file: file, line: line)
            XCTAssertNotEqual(ui.hitTest(x: rect.x + rect.width / 2, y: rect.y + rect.height / 2), .exitSanctuary,
                              "\(screen.name): \(message)", file: file, line: line)
        }
    }

    func testContinueIsClickableWhilePlayingInTheSanctuary() throws {
        for screen in try screens() {
            var ui = GameUI.standard(canvas: screen.canvas)
            let rect = try continueRect(screen, ui: &ui)
            XCTAssertEqual(ui.hitTest(x: rect.x + rect.width / 2, y: rect.y + rect.height / 2), .exitSanctuary,
                           screen.name)
        }
    }

    func testContinueHiddenOutsideTheSanctuary() throws {
        try assertHidden("not in sanctuary") { state($0, sanctuaryState: .notInSanctuary) }
    }

    func testContinueHiddenOnTitleScreen() throws {
        try assertHidden("title screen") { state($0, titleScreen: true) }
    }

    func testContinueHiddenAfterDeath() throws {
        try assertHidden("died") { state($0, outcome: .died) }
    }

    func testContinueHiddenDuringSandboxPlayback() throws {
        try assertHidden("sandbox playback") {
            state($0, sandboxPlayback: SandboxPlaybackDisplay(title: "Scenario"))
        }
    }

    func testContinueHiddenWhilePauseMenusAreOpen() throws {
        try assertHidden("pause") { state($0, pauseOpen: true) }
        try assertHidden("save slot picker") { state($0, pauseOpen: true, slotPicker: .save) }
        try assertHidden("slot confirmation") {
            state($0, slotConfirmation: SlotConfirmation(kind: .overwrite, slot: 1))
        }
        try assertHidden("settings") { state($0, settingsOpen: true) }
    }

    func testContinueHiddenWhilePanelsCoverTheGame() throws {
        try assertHidden("world map") { state($0, worldMapOpen: true) }
        try assertHidden("inventory") { state($0, inventoryOpen: true) }
        try assertHidden("material picker") { state($0, materialPickerOpen: true) }
        try assertHidden("wand edit") { state($0, wandEditMode: true) }
    }

    func testContinueHiddenWhileDebugPanelOpen() throws {
        try assertHidden("debug panel") { state($0, debugPanelOpen: true) }
    }

    func testContinueHiddenWhileCraftingOpen() throws {
        try assertHidden("crafting") { state($0, showCraftingGrid: true, craftingAllowed: true) }
    }

    func testContinueStaysWhenCraftingIsNotAllowed() throws {
        for screen in try screens() {
            var ui = GameUI.standard(canvas: screen.canvas)
            let list = ui.displayList(state: state(screen, showCraftingGrid: true, craftingAllowed: false))
            XCTAssertEqual(continueRects(in: list).count, 1, screen.name)
        }
    }

    func testContinueFitsTheCanvasClearOfTheRestOfTheHud() throws {
        let insets = HUDInsets(top: 24, left: 10, bottom: 17, right: 6)
        let provider = ScaledFrameProvider(scale: 1, outerPadding: 8, fontSize: 12, lineHeight: 14)
        for screen in try screens() {
            var ui = GameUI.standard(canvas: screen.canvas)
            let crowded = state(screen, touchControls: true, safeAreaInsets: insets, hoverLabel: longHoverLabel)
            let list = ui.displayList(state: crowded)
            let rects = continueRects(in: list)
            XCTAssertEqual(rects.count, 1, screen.name)
            let button = try XCTUnwrap(rects.first, screen.name)

            XCTAssertGreaterThanOrEqual(button.x, insets.left, screen.name)
            XCTAssertGreaterThanOrEqual(button.y, insets.top, screen.name)
            XCTAssertLessThanOrEqual(button.x + button.width, screen.canvas.width - insets.right, screen.name)
            XCTAssertLessThanOrEqual(button.y + button.height, screen.canvas.height - insets.bottom, screen.name)
            XCTAssertGreaterThanOrEqual(button.width, screen.minimumTouchTarget, screen.name)
            XCTAssertGreaterThanOrEqual(button.height, screen.minimumTouchTarget, screen.name)

            var others: [(name: String, rect: DisplayRect)] = []
            for id in ["hudBar", "wandSlotStrip", "hoverLabel", "touchControls"] {
                var component = try XCTUnwrap(ui.children.first { $0.id == id }, id)
                var alone = DisplayList(width: list.width, height: list.height)
                component.renderScaled(into: &alone, state: crowded, provider: provider)
                if id == "touchControls" {
                    others += alone.items.compactMap {
                        if case .hitRegion(let rect, _) = $0 { return (id, rect) }
                        return nil
                    }
                } else {
                    others.append((id, component.frame.rect))
                }
            }
            XCTAssertEqual(others.count, 11, "\(screen.name): the bar, strip, pill, and eight touch buttons")
            for other in others {
                XCTAssertGreaterThan(other.rect.width * other.rect.height, 0, "\(screen.name): \(other.name)")
                XCTAssertFalse(overlaps(button, other.rect),
                               "\(screen.name): Continue \(button) overlaps \(other.name) \(other.rect)")
            }
        }
    }

    private func overlaps(_ a: DisplayRect, _ b: DisplayRect) -> Bool {
        a.x < b.x + b.width && b.x < a.x + a.width && a.y < b.y + b.height && b.y < a.y + a.height
    }
}
