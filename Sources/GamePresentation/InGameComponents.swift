import Foundation
import SimulationCore

// In-game HUD components of the standard tree (`GameUI.standard`). Each one is
// a pure value producer over `DisplayListState`, draws in display-list pixels
// (the HUD canvas at scale 1), and is hidden while `state.hudVisible` is false
// (the touch controls keep only their HUD button, so a touch device can show
// the HUD again). Once the run has ended (`state.runEnded`) the interactive
// in-game components are hidden too: the death summary dims the screen, and
// their hit regions must not catch clicks through it. The crafting panel is the
// exception: crafting is allowed only after the run, so `GameUI.standard` draws
// it above the death summary.
// Interactive items register hit regions; the host dispatches their tags to
// `GameModel.handleActionTag`, so a click or tap on them never reaches the world.

/// Bounding frame of the drawn items (fills, strokes, text, hit regions) in
/// `items`, or `.zero` when nothing was drawn.
private func boundingFrame(of items: ArraySlice<DisplayItem>) -> ComponentFrame {
    var minX = Int.max, minY = Int.max, maxX = Int.min, maxY = Int.min
    for item in items {
        if case .clip = item { continue }
        guard let rect = item.frame else { continue }
        minX = min(minX, rect.x)
        minY = min(minY, rect.y)
        maxX = max(maxX, rect.x + rect.width)
        maxY = max(maxY, rect.y + rect.height)
    }
    guard minX <= maxX, minY <= maxY else { return ComponentFrame() }
    return ComponentFrame(origin: ComponentPoint(x: minX, y: minY),
                          size: ComponentSize(width: maxX - minX, height: maxY - minY))
}

/// Appends `items` to `list` and returns their bounding frame.
private func append(_ items: [DisplayItem], to list: inout DisplayList) -> ComponentFrame {
    let start = list.items.count
    list.append(contentsOf: items)
    return boundingFrame(of: list.items[start...])
}

// MARK: - World map

/// Full-canvas explored world map (`WorldMapOverlay`) while the map is open.
/// The backdrop registers a canvas-wide `.toggleWorldMap` region, so a click
/// or tap anywhere on the map closes it instead of painting the world.
public struct WorldMapComponent: UIComponent {
    public let id: String = "worldMap"
    public var frame: ComponentFrame = ComponentFrame()

    public init() {}

    public mutating func renderScaled(into list: inout DisplayList, state: DisplayListState, provider: ScaledFrameProvider) {
        frame = ComponentFrame()
        guard state.hudVisible, !state.runEnded, state.worldMapOpen, let map = state.worldMap else { return }
        let screen = DisplayRect(x: 0, y: 0, width: list.width, height: list.height)
        var items = WorldMapOverlay.makeItems(map: map, screenRect: screen, playerWorldPos: state.position)
        items.insert(.hitRegion(rect: screen, actionTag: .toggleWorldMap), at: 1)
        frame = append(items, to: &list)
    }
}

// MARK: - Crafting panel

/// Spell crafting panel (`CraftingLayout`) while crafting is open and allowed.
public struct CraftingPanelComponent: UIComponent {
    public let id: String = "craftingPanel"
    public var frame: ComponentFrame = ComponentFrame()

    public init() {}

    public mutating func renderScaled(into list: inout DisplayList, state: DisplayListState, provider: ScaledFrameProvider) {
        frame = ComponentFrame()
        guard state.hudVisible, state.showCraftingGrid, state.craftingAllowed else { return }
        frame = append(CraftingLayout.craftingPanel(width: list.width, height: list.height, state: state).items,
                       to: &list)
    }
}

// MARK: - Wand edit panel

/// Sanctuary wand edit panel (`WandEditLayout`) while wand edit mode is on.
public struct WandEditPanelComponent: UIComponent {
    public let id: String = "wandEditPanel"
    public var frame: ComponentFrame = ComponentFrame()

    public init() {}

    public mutating func renderScaled(into list: inout DisplayList, state: DisplayListState, provider: ScaledFrameProvider) {
        frame = ComponentFrame()
        guard state.hudVisible, !state.runEnded, state.wandEditMode else { return }
        frame = append(WandEditLayout.wandEditPanel(width: list.width, height: list.height, state: state).items,
                       to: &list)
    }
}

// MARK: - Hover label

/// Name of the material under the cursor / touch in a pill at the bottom
/// center, inside the safe area and above the touch controls. Display-only.
public struct HoverLabelComponent: UIComponent {
    public let id: String = "hoverLabel"
    public var frame: ComponentFrame = ComponentFrame()

    /// Text padding inside the pill, in logical pixels.
    private let horizontalPadding = 6
    private let verticalPadding = 4

    public init() {}

    public mutating func renderScaled(into list: inout DisplayList, state: DisplayListState, provider: ScaledFrameProvider) {
        frame = ComponentFrame()
        guard state.hudVisible, !state.runEnded, let label = state.hoverLabel, !label.isEmpty else { return }
        let padding = provider.scaled(provider.outerPadding)
        let safe = state.safeAreaInsets
        let safeLeft = provider.scaled(safe.left), safeRight = provider.scaled(safe.right)
        let safeBottom = provider.scaled(safe.bottom)
        let horizontal = provider.scaled(horizontalPadding)
        let pillHeight = BitmapFont.glyphHeight + 2 * provider.scaled(verticalPadding)

        let available = list.width - safeLeft - safeRight - 2 * padding
        let textWidth = min(BitmapFont.textWidth(BitmapFont.normalize(label)), max(0, available - 2 * horizontal))
        let pillWidth = textWidth + 2 * horizontal
        guard textWidth > 0, pillWidth <= available else { return }

        var bottom = list.height - safeBottom - padding
        if state.touchControls {
            bottom -= TouchControlsComponent.buttonSide(state: state, provider: provider) + padding
        }
        let pill = DisplayRect(x: safeLeft + padding + (available - pillWidth) / 2,
                               y: bottom - pillHeight, width: pillWidth, height: pillHeight)
        let textRect = DisplayRect(x: pill.x + horizontal, y: pill.y, width: textWidth, height: pillHeight)
        frame = append([
            .roundRect(rect: pill, color: .rgba(0, 0, 0, 180), cornerRadius: 4),
            .clip(rect: textRect),
            .text(rect: textRect, runs: [DisplayTextRun(text: label, color: .white)],
                  baselineFromTop: BitmapFont.centeredBaseline(inHeight: pillHeight)),
            .clip(rect: nil),
        ], to: &list)
    }
}

// MARK: - Touch controls

/// On-screen controls for touch devices, shown only when `state.touchControls`:
/// move left / right and jump (held while the touch that began on them is
/// down), cycle material, world map, pause, and the HUD toggle. Corner-anchored
/// inside the safe area: pause and map top-left with the HUD button under
/// pause (the `HudBar` holds top-right), left and right bottom-left, cycle material and jump
/// bottom-right. Each button is at least `state.minimumTouchTarget` canvas
/// pixels square (44 pt). While the HUD is hidden only the HUD button stays,
/// in the same place, since a touch device has no other way to show it again.
public struct TouchControlsComponent: UIComponent {
    public let id: String = "touchControls"
    public var frame: ComponentFrame = ComponentFrame()

    /// Design button side in logical pixels; raised to the 44 pt minimum.
    static let designSide = 32
    static let gap = 6

    /// One button: its tag and label.
    public struct Button: Equatable, Sendable {
        public let tag: DisplayActionTag
        public let label: String
    }

    /// The buttons in each corner, in left-to-right order.
    public static let topLeft: [Button] = [
        Button(tag: .pauseGame, label: "II"),
        Button(tag: .toggleWorldMap, label: "MAP"),
    ]
    /// Under the top-left row, so the top edge stays clear of the `HudBar`
    /// on narrow portrait canvases.
    public static let topLeftSecondRow: [Button] = [
        Button(tag: .toggleHUD, label: "HUD"),
    ]
    public static let bottomLeft: [Button] = [
        Button(tag: .touchControl(.left), label: "<"),
        Button(tag: .touchControl(.right), label: ">"),
    ]
    public static let bottomRight: [Button] = [
        Button(tag: .cycleMaterial, label: "MAT"),
        Button(tag: .touchControl(.jump), label: "^"),
    ]

    public init() {}

    /// Button side in display-list pixels for `state`.
    static func buttonSide(state: DisplayListState, provider: ScaledFrameProvider) -> Int {
        provider.scaled(max(designSide, state.minimumTouchTarget))
    }

    public mutating func renderScaled(into list: inout DisplayList, state: DisplayListState, provider: ScaledFrameProvider) {
        frame = ComponentFrame()
        guard state.touchControls, !state.runEnded else { return }
        let side = Self.buttonSide(state: state, provider: provider)
        let gap = provider.scaled(Self.gap)
        let padding = provider.scaled(provider.outerPadding)
        let safe = state.safeAreaInsets
        let left = provider.scaled(safe.left) + padding
        let right = list.width - provider.scaled(safe.right) - padding
        let top = provider.scaled(safe.top) + padding
        let bottom = list.height - provider.scaled(safe.bottom) - padding

        func rowWidth(_ count: Int) -> Int { count * side + max(0, count - 1) * gap }
        var items: [DisplayItem] = []
        func row(_ buttons: [Button], x: Int, y: Int) {
            for (index, button) in buttons.enumerated() where state.hudVisible || button.tag == .toggleHUD {
                let rect = DisplayRect(x: x + index * (side + gap), y: y, width: side, height: side)
                let textWidth = BitmapFont.textWidth(button.label)
                items.append(.roundRect(rect: rect, color: .rgba(0, 0, 0, 190), cornerRadius: 6))
                items.append(.strokeRect(rect: rect, color: .rgba(160, 160, 160, 255), lineWidth: 1))
                items.append(.text(rect: DisplayRect(x: rect.x + (side - textWidth) / 2, y: rect.y,
                                                     width: textWidth, height: side),
                                   runs: [DisplayTextRun(text: button.label, color: .white, bold: true)],
                                   baselineFromTop: BitmapFont.centeredBaseline(inHeight: side)))
                items.append(.hitRegion(rect: rect, actionTag: button.tag))
            }
        }
        row(Self.topLeft, x: left, y: top)
        row(Self.topLeftSecondRow, x: left, y: top + side + gap)
        row(Self.bottomLeft, x: left, y: bottom - side)
        row(Self.bottomRight, x: right - rowWidth(Self.bottomRight.count), y: bottom - side)
        frame = append(items, to: &list)
    }
}
