import Foundation
import SimulationCore

// In-game HUD components of the standard tree (`GameUI.standard`). Each one is
// a pure value producer over `DisplayListState`, draws in display-list pixels
// (the HUD canvas at scale 1), and depends on no other component: the panels
// (inventory, material picker, debug panel, world map) each draw under their
// own open flag, and the hover label, touch controls, wand edit panel and host
// error banner under their own state. Once the run has ended (`state.runEnded`) the in-game
// components are hidden: the death summary dims the screen, and their hit
// regions must not catch clicks through it. The crafting panel is the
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

/// The mana cost a spell takes from the run's pool (`perkValues` applied) as
/// the HUD prints it after the spell's name; nil for a free spell.
private func manaCostRun(_ spell: Spell, perkValues: WandPerkValues) -> DisplayTextRun? {
    let cost = perkValues.manaCost(spell.blueprint.manaCost)
    guard cost > 0 else { return nil }
    return DisplayTextRun(text: " \(cost)mp", color: HUDPanelStyle.next)
}

// MARK: - World map

/// Full-canvas explored world map while the map is open: the cave's
/// `WorldMapOverlay`, or a streamed run's `StreamedWorldMapOverlay`.
/// The backdrop registers a canvas-wide `.toggleWorldMap` region, so a click
/// or tap anywhere on the map closes it instead of painting the world; the
/// streamed map's view toggle sits above that region. The streamed map fits
/// `streamedMapFit`.
public struct WorldMapComponent: UIComponent {
    public let id: String = "worldMap"
    public var frame: ComponentFrame = ComponentFrame()

    public init() {}

    public mutating func renderScaled(into list: inout DisplayList, state: DisplayListState, provider: ScaledFrameProvider) {
        frame = ComponentFrame()
        guard !state.runEnded, state.worldMapOpen else { return }
        let screen = DisplayRect(x: 0, y: 0, width: list.width, height: list.height)
        var items: [DisplayItem]
        if let map = state.worldMap {
            items = WorldMapOverlay.makeItems(map: map, screenRect: screen, playerWorldPos: state.position)
        } else if let map = state.streamedWorldMap {
            items = StreamedWorldMapOverlay.makeItems(
                map: map, screenRect: screen, character: state.position, view: state.streamedWorldMapView,
                toggleSide: TouchControlsComponent.buttonSide(state: state, provider: provider),
                fitRect: Self.streamedMapFit(state: state, provider: provider,
                                             width: list.width, height: list.height))
        } else {
            return
        }
        items.insert(.hitRegion(rect: screen, actionTag: .toggleWorldMap), at: 1)
        frame = append(items, to: &list)
    }

    /// Where the streamed map and its controls go on a `width` x `height`
    /// canvas: inside the left, right and bottom safe-area edges, and with
    /// touch controls between the top-left button rows and the bottom row,
    /// since those buttons (MAP among them) draw over the map.
    static func streamedMapFit(state: DisplayListState, provider: ScaledFrameProvider,
                               width: Int, height: Int) -> DisplayRect {
        let safe = state.safeAreaInsets
        let left = provider.scaled(safe.left)
        let right = provider.scaled(safe.right)
        var top = 0
        var bottom = height - provider.scaled(safe.bottom)
        if state.touchControls {
            top = TouchControlsComponent.topLeftBottom(state: state, provider: provider)
                + provider.scaled(TouchControlsComponent.gap)
            bottom -= TouchControlsComponent.bottomReserve(state: state, provider: provider)
        }
        return DisplayRect(x: left, y: top, width: width - left - right, height: bottom - top)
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
        guard state.showCraftingGrid, state.craftingAllowed else { return }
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
        guard !state.runEnded, state.wandEditMode else { return }
        frame = append(WandEditLayout.wandEditPanel(width: list.width, height: list.height, state: state).items,
                       to: &list)
    }
}

// MARK: - Hover label

/// Name and temperature of the material under the cursor / touch
/// (`MaterialProbe.label`) in a pill at the bottom left, inside the safe area
/// and above the touch controls. Display-only, and no other component reserves
/// room for it.
public struct HoverLabelComponent: UIComponent {
    public let id: String = "hoverLabel"
    public var frame: ComponentFrame = ComponentFrame()

    /// Text padding inside the pill, in logical pixels.
    private let horizontalPadding = 6
    private static let verticalPadding = 4

    public init() {}

    /// Height of the pill in display-list pixels.
    static func pillHeight(provider: ScaledFrameProvider) -> Int {
        BitmapFont.glyphHeight + 2 * provider.scaled(verticalPadding)
    }

    public mutating func renderScaled(into list: inout DisplayList, state: DisplayListState, provider: ScaledFrameProvider) {
        frame = ComponentFrame()
        guard !state.runEnded, let label = state.hoverLabel, !label.isEmpty else { return }
        let padding = provider.scaled(provider.outerPadding)
        let safe = state.safeAreaInsets
        let safeLeft = provider.scaled(safe.left), safeRight = provider.scaled(safe.right)
        let safeBottom = provider.scaled(safe.bottom)
        let horizontal = provider.scaled(horizontalPadding)
        let pillHeight = Self.pillHeight(provider: provider)

        let available = list.width - safeLeft - safeRight - 2 * padding
        let textWidth = min(BitmapFont.textWidth(BitmapFont.normalize(label)), max(0, available - 2 * horizontal))
        let pillWidth = textWidth + 2 * horizontal
        guard textWidth > 0, pillWidth <= available else { return }

        let bottom = list.height - safeBottom - padding - TouchControlsComponent.bottomReserve(state: state, provider: provider)
        let pill = DisplayRect(x: safeLeft + padding,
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

// MARK: - Wand slot strip

/// The active wand's spell slots, shown as a horizontal strip below the `HudBar`
/// at the top-left of the safe area. One cell per slot in order (capacity from
/// `state.wand.capacity`); filled slots show the spell's name, empty slots show
/// a dash; the next-to-fire slot is marked with `>` (resolved the same way as
/// `InventoryPanelComponent.firingSlot(of:from:)`); the active slot has a
/// subtle highlight fill; and a cooldown bar appears at the bottom of cells
/// whose spell is on cooldown. Display-only, no hit regions. Scenario playback
/// draws no wand strip, and the strip gives way to the wand panels (inventory
/// and wand edit), which cover its place and list the same slots, and to the
/// sanctuary perk panel where that panel takes its place.
public struct WandSlotStrip: UIComponent, Sendable {
    public let id: String = "wandSlotStrip"
    public var frame: ComponentFrame = ComponentFrame()

    /// Cell side in logical pixels.
    private static let cellSize: Int = 18
    /// Horizontal gap between cells in logical pixels.
    private static let cellGap: Int = 2
    /// Horizontal padding inside the strip frame (left & right).
    private static let hPad: Int = 6
    /// Vertical padding inside the strip frame (top & bottom).
    private static let vPad: Int = 4
    /// Gap between the rightmost cell and the spell-name column.
    private static let labelGap: Int = 6
    /// Vertical gap between HudBar bottom and strip top in logical pixels.
    private static let barGap: Int = 8

    public init() {}

    /// Whether the strip draws on `state`: not during scenario playback, only
    /// while playing, with the inventory and wand edit closed, and for a wand
    /// with slots.
    static func isDrawn(state: DisplayListState) -> Bool {
        state.sandboxPlayback == nil && state.outcome == .playing
            && !state.inventoryOpen && !state.wandEditMode && state.wand.capacity > 0
    }

    /// The bottom of whatever the strip sits under: the `HudBar` cluster and,
    /// with touch controls, their top-left area (two rows), like
    /// `InventoryPanelComponent` clears.
    static func edge(state: DisplayListState, provider: ScaledFrameProvider) -> Int {
        let outerPadding = provider.scaled(provider.outerPadding)
        let hudBarOriginY = provider.scaled(state.safeAreaInsets.top) + outerPadding
        let hudBarBottom = hudBarOriginY + HudBar.clusterHeight(state: state, provider: provider)
        let touchControlsTop = state.touchControls
            ? TouchControlsComponent.topLeftBottom(state: state, provider: provider) + outerPadding
            : hudBarOriginY
        return max(hudBarBottom, touchControlsTop)
    }

    /// Where the strip's frame starts, whether it draws or not.
    static func topEdge(state: DisplayListState, provider: ScaledFrameProvider) -> Int {
        edge(state: state, provider: provider) + provider.scaled(barGap)
    }

    /// Where the strip's frame ends: its top plus its height while it draws,
    /// else the edge it would hang from.
    static func bottomEdge(state: DisplayListState, provider: ScaledFrameProvider) -> Int {
        guard isDrawn(state: state) else { return edge(state: state, provider: provider) }
        return topEdge(state: state, provider: provider) + provider.scaled(cellSize) + 2 * provider.scaled(vPad)
    }

    /// The frame the strip draws on a `width` pixels wide screen while the
    /// selected spell is at the start of its cooldown, the widest it gets
    /// without a change of wand or slot; nil when it does not draw. A panel
    /// that keeps clear of it stays put while the cooldown runs.
    static func reservedFrame(state: DisplayListState, provider: ScaledFrameProvider, width: Int) -> DisplayRect? {
        guard isDrawn(state: state) else { return nil }
        let runs = nameRuns(state: state) { max($0.cooldownRemaining, $0.blueprint.cooldownTicks) }
        return frameRect(nameRuns: runs, state: state, provider: provider, width: width)
    }

    /// The text of the name column: the selected slot only (one line of text,
    /// so one slot; `[` / `]` reads the others), with its `cooldown` in ticks.
    /// Empty for a wand with no spells.
    private static func nameRuns(state: DisplayListState, cooldown: (Spell) -> UInt16) -> [DisplayTextRun] {
        let wand = state.wand
        guard wand.slots.contains(where: { $0 != nil }) else { return [] }
        guard wand.slots.indices.contains(wand.activeSlotIndex), let spell = wand.slots[wand.activeSlotIndex] else {
            return [DisplayTextRun(text: "-", color: HUDPanelStyle.dim)]
        }
        var runs = [DisplayTextRun(text: spell.blueprint.name, color: HUDPanelStyle.text)]
        if let costRun = manaCostRun(spell, perkValues: WandPerkValues(activePerks: state.activePerks)) {
            runs.append(costRun)
        }
        let ticks = cooldown(spell)
        if ticks > 0 {
            runs.append(DisplayTextRun(text: " cd\(ticks)", color: HUDPanelStyle.selected))
        }
        return runs
    }

    /// Where the name column starts, right of the last cell.
    private static func nameColumnX(state: DisplayListState, provider: ScaledFrameProvider) -> Int {
        let capacity = state.wand.capacity
        return provider.scaled(state.safeAreaInsets.left) + provider.scaled(hPad)
            + capacity * provider.scaled(cellSize) + (capacity - 1) * provider.scaled(cellGap)
            + provider.scaled(labelGap)
    }

    /// The width of `nameRuns`, cut at the right edge of the safe area.
    private static func nameWidth(_ nameRuns: [DisplayTextRun], state: DisplayListState,
                                  provider: ScaledFrameProvider, width: Int) -> Int {
        let available = max(0, width - provider.scaled(state.safeAreaInsets.right)
            - nameColumnX(state: state, provider: provider))
        return min(BitmapFont.textWidth(nameRuns.map(\.text).joined()), available)
    }

    /// The strip's frame around its cells and `nameRuns`, at the safe area's left edge.
    private static func frameRect(nameRuns: [DisplayTextRun], state: DisplayListState,
                                  provider: ScaledFrameProvider, width: Int) -> DisplayRect {
        let left = provider.scaled(state.safeAreaInsets.left)
        let labelGap = provider.scaled(labelGap)
        let cellsEnd = nameColumnX(state: state, provider: provider) - labelGap
        let nameWidth = nameWidth(nameRuns, state: state, provider: provider, width: width)
        return DisplayRect(x: left, y: topEdge(state: state, provider: provider),
                           width: cellsEnd - left + (nameWidth > 0 ? labelGap + nameWidth : 0) + provider.scaled(hPad),
                           height: provider.scaled(cellSize) + 2 * provider.scaled(vPad))
    }

    public mutating func renderScaled(into list: inout DisplayList, state: DisplayListState, provider: ScaledFrameProvider) {
        frame = ComponentFrame()
        guard Self.isDrawn(state: state) else { return }
        // The sanctuary perk panel takes the strip's place on a screen with no
        // other room for it.
        if case .stripPlace = SanctuaryPerkPanelComponent.placement(
            state: state, provider: provider, width: list.width, height: list.height) { return }
        let wand = state.wand
        let capacity = wand.capacity

        let sCellSize = provider.scaled(Self.cellSize)
        let sCellGap = provider.scaled(Self.cellGap)
        let sHPad = provider.scaled(Self.hPad)
        let sVPad = provider.scaled(Self.vPad)
        let safeLeft = provider.scaled(state.safeAreaInsets.left)

        let nameRuns = Self.nameRuns(state: state) { $0.cooldownRemaining }
        let nameColumnX = Self.nameColumnX(state: state, provider: provider)
        let actualNameWidth = Self.nameWidth(nameRuns, state: state, provider: provider, width: list.width)
        let rect = Self.frameRect(nameRuns: nameRuns, state: state, provider: provider, width: list.width)
        let originY = rect.y
        frame = ComponentFrame(origin: ComponentPoint(x: rect.x, y: rect.y),
                               size: ComponentSize(width: rect.width, height: rect.height))

        let resolvedNextSlot = state.nextWandSlot.flatMap { InventoryPanelComponent.firingSlot(of: wand, from: $0) }
        let activeSlot = wand.activeSlotIndex
        let baseline = BitmapFont.centeredBaseline(inHeight: sCellSize)
        let sBarH = provider.scaled(2)

        var items: [DisplayItem] = []

        for index in 0..<capacity {
            let cellX = safeLeft + sHPad + index * (sCellSize + sCellGap)
            let cellY = originY + sVPad
            let cellRect = DisplayRect(x: cellX, y: cellY, width: sCellSize, height: sCellSize)

            let isActive = index == activeSlot
            let isNext = index == resolvedNextSlot
            let spell = wand.slots[index]

            // 1. Cell background
            items.append(.fillRect(rect: cellRect, color: DisplayColor.rgba(0, 0, 0, 180)))

            // 2. Active slot highlight fill (on top of background)
            if isActive {
                items.append(.fillRect(rect: cellRect, color: HUDPanelStyle.selectedRow))
            }

            // 3. Cell border
            let borderColor = isActive ? HUDPanelStyle.selected : HUDPanelStyle.border
            let borderWidth = isActive ? 2 : 1
            items.append(.strokeRect(rect: cellRect, color: borderColor, lineWidth: borderWidth))

            // 4. Spell color fill (inset) or empty slot dash
            if let spell = spell {
                let fillRect = DisplayRect(x: cellRect.x + 2, y: cellRect.y + 2,
                                           width: sCellSize - 4, height: sCellSize - 4)
                items.append(.fillRect(rect: fillRect, color: spellColor(for: spell)))
                items.append(.strokeRect(rect: fillRect, color: DisplayColor.rgba(60, 60, 60, 255), lineWidth: 1))
            } else {
                // Empty slot: dashed border inset
                let dashRect = DisplayRect(x: cellRect.x + 3, y: cellRect.y + 3,
                                           width: sCellSize - 6, height: sCellSize - 6)
                items.append(.strokeRect(rect: dashRect, color: DisplayColor.rgba(120, 120, 120, 180), lineWidth: 1))
            }

            // 5. Next-slot marker (">") at left of cell
            if isNext {
                let markerText = ">"
                let markerWidth = BitmapFont.textWidth(markerText)
                items.append(.text(
                    rect: DisplayRect(x: cellRect.x + 1, y: cellRect.y, width: markerWidth, height: sCellSize),
                    runs: [DisplayTextRun(text: markerText, color: HUDPanelStyle.next, bold: true)],
                    baselineFromTop: baseline
                ))
            }

            // 6. Cooldown bar at bottom of cell (if on cooldown)
            if let spell = spell, spell.cooldownRemaining > 0, spell.blueprint.cooldownTicks > 0 {
                let ratio = Double(spell.cooldownRemaining) / Double(spell.blueprint.cooldownTicks)
                let barWidth = Int(Double(sCellSize) * ratio)
                let barRect = DisplayRect(x: cellRect.x, y: cellRect.y + sCellSize - sBarH,
                                          width: barWidth, height: sBarH)
                items.append(.fillRect(rect: barRect, color: DisplayColor.rgba(255, 140, 0, 200)))
            }
        }

        // 7. Name column (to the right of all cells)
        if actualNameWidth > 0 {
            items.append(.text(
                rect: DisplayRect(x: nameColumnX, y: originY + sVPad, width: actualNameWidth, height: sCellSize),
                runs: nameRuns,
                baselineFromTop: baseline
            ))
        }

        _ = append(items, to: &list)
    }

    /// Returns a color representing the spell for the strip.
    private func spellColor(for spell: Spell) -> DisplayColor {
        // Use the projectile blueprint's primary material color if available,
        // otherwise fall back to a default spell color.
        // For simplicity, map common spell types to colors.
        let name = spell.blueprint.name.lowercased()
        if name.contains("spark") || name.contains("bolt") {
            return DisplayColor.rgba(255, 200, 50, 255) // yellow
        }
        if name.contains("fire") || name.contains("flame") || name.contains("burn") {
            return DisplayColor.rgba(255, 100, 50, 255) // orange
        }
        if name.contains("ice") || name.contains("freeze") || name.contains("frost") {
            return DisplayColor.rgba(100, 200, 255, 255) // cyan
        }
        if name.contains("acid") || name.contains("poison") || name.contains("toxic") {
            return DisplayColor.rgba(150, 255, 100, 255) // green
        }
        if name.contains("heal") || name.contains("cure") {
            return DisplayColor.rgba(255, 150, 255, 255) // pink
        }
        if name.contains("shield") || name.contains("barrier") || name.contains("ward") {
            return DisplayColor.rgba(200, 200, 255, 255) // light blue
        }
        // Default: purple/magenta for arcane/other
        return DisplayColor.rgba(200, 100, 255, 255)
    }
}

// MARK: - Touch controls

/// On-screen controls for touch devices, shown only when `state.touchControls`:
/// move left / right and jump (held while the touch that began on them is
/// down), cycle material, world map, pause, inventory, and material picker.
/// Corner-anchored inside the safe area: pause and map top-left with the
/// inventory and picker buttons under them (the `HudBar` holds top-right),
/// left and right bottom-left, cycle material and jump bottom-right. Each
/// button is at least `state.minimumTouchTarget` canvas pixels square (44 pt).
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
        Button(tag: .toggleInventory, label: "INV"),
        Button(tag: .toggleMaterialPicker, label: "PAL"),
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

    /// Bottom edge (display-list pixels) of the two top-left button rows, so a
    /// panel anchored top-left can start below them.
    static func topLeftBottom(state: DisplayListState, provider: ScaledFrameProvider) -> Int {
        let side = buttonSide(state: state, provider: provider)
        return provider.scaled(state.safeAreaInsets.top) + provider.scaled(provider.outerPadding)
            + 2 * side + provider.scaled(gap)
    }

    /// Right edge (display-list pixels) of the two top-left button rows.
    static func topLeftRight(state: DisplayListState, provider: ScaledFrameProvider) -> Int {
        let columns = max(topLeft.count, topLeftSecondRow.count)
        return provider.scaled(state.safeAreaInsets.left) + provider.scaled(provider.outerPadding)
            + columns * buttonSide(state: state, provider: provider) + (columns - 1) * provider.scaled(gap)
    }

    /// The rect around the two top-left button rows; nil without touch controls.
    static func topLeftArea(state: DisplayListState, provider: ScaledFrameProvider) -> DisplayRect? {
        guard state.touchControls else { return nil }
        let columns = max(topLeft.count, topLeftSecondRow.count)
        let padding = provider.scaled(provider.outerPadding)
        let top = provider.scaled(state.safeAreaInsets.top) + padding
        return DisplayRect(x: provider.scaled(state.safeAreaInsets.left) + padding, y: top,
                           width: columns * buttonSide(state: state, provider: provider)
                               + (columns - 1) * provider.scaled(gap),
                           height: topLeftBottom(state: state, provider: provider) - top)
    }

    /// Height (display-list pixels) the bottom button row takes above the
    /// bottom safe-area edge, including the padding above it; 0 without touch
    /// controls. Bottom-anchored components sit above it.
    static func bottomReserve(state: DisplayListState, provider: ScaledFrameProvider) -> Int {
        guard state.touchControls else { return 0 }
        return buttonSide(state: state, provider: provider) + provider.scaled(provider.outerPadding)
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
            for (index, button) in buttons.enumerated() {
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

// MARK: - Panels (inventory, material picker, debug panel)

/// Shared look of the text panels: a dark rounded box with a thin border,
/// one bitmap-font line per row.
enum HUDPanelStyle {
    static let background = DisplayColor.rgba(0, 0, 0, 190)
    static let border = DisplayColor.rgba(90, 90, 90, 255)
    static let cornerRadius = 6
    /// Logical pixels between the panel edge and its content.
    static let innerPadding = 6
    /// Logical height of one text row.
    static let lineHeight = 12
    static let text = DisplayColor.white
    static let dim = DisplayColor.rgba(160, 160, 160, 255)
    static let selected = DisplayColor.rgba(255, 165, 0, 255)
    /// Opaque: a solid highlight band, so the selected row reads the same over any backdrop.
    static let selectedRow = DisplayColor.rgba(80, 52, 0, 255)
    static let next = DisplayColor.rgba(0, 200, 255, 255)
    static let error = DisplayColor.rgba(255, 140, 0, 255)

    /// Background and border of a panel with clickable content. The panel
    /// swallows clicks; regions appended after these win the hit test.
    static func backing(_ rect: DisplayRect) -> [DisplayItem] {
        [
            .roundRect(rect: rect, color: background, cornerRadius: cornerRadius),
            .strokeRect(rect: rect, color: border, lineWidth: 1),
            .hitRegion(rect: rect, actionTag: .hudPanel),
        ]
    }

    /// One line of panel text, centred vertically in `height` from `y`.
    static func textItem(_ string: String, x: Int, y: Int, height: Int,
                         color: DisplayColor, bold: Bool = false) -> DisplayItem {
        .text(rect: DisplayRect(x: x, y: y, width: BitmapFont.textWidth(string), height: height),
              runs: [DisplayTextRun(text: string, color: color, bold: bold)],
              baselineFromTop: BitmapFont.centeredBaseline(inHeight: height))
    }
}

/// One row of a text panel.
enum HUDPanelLine: Equatable {
    /// Text runs, optionally on a highlighted row background.
    case text([DisplayTextRun], highlighted: Bool = false)

    static func plain(_ text: String, color: DisplayColor = HUDPanelStyle.text, bold: Bool = false) -> HUDPanelLine {
        .text([DisplayTextRun(text: text, color: color, bold: bold)])
    }

    /// Content width of the row in display-list pixels.
    func width(gap: Int) -> Int {
        switch self {
        case .text(let runs, _):
            return BitmapFont.textWidth(runs.map(\.text).joined())
        }
    }

    /// Lays `lines` out in a panel of at most `maxWidth` × `maxHeight` whose
    /// origin `place` picks from the panel size, and returns its items: the
    /// background, then the rows clipped to the panel. Rows that do not fit
    /// the height are dropped from the end. Returns nothing when not even one
    /// row fits.
    static func panel(_ lines: [HUDPanelLine], maxWidth: Int, maxHeight: Int,
                      provider: ScaledFrameProvider,
                      place: (_ width: Int, _ height: Int) -> ComponentPoint) -> [DisplayItem] {
        let inner = provider.scaled(HUDPanelStyle.innerPadding)
        let lineHeight = provider.scaled(HUDPanelStyle.lineHeight)
        let gap = provider.scaled(4)
        let fitting = max(0, (maxHeight - 2 * inner) / max(1, lineHeight))
        let shown = Array(lines.prefix(fitting))
        guard !shown.isEmpty, maxWidth > 2 * inner else { return [] }
        let contentWidth = min(shown.map { $0.width(gap: gap) }.max() ?? 0, maxWidth - 2 * inner)
        let width = contentWidth + 2 * inner
        let height = shown.count * lineHeight + 2 * inner
        let origin = place(width, height)
        let panel = DisplayRect(x: origin.x, y: origin.y, width: width, height: height)
        let content = DisplayRect(x: origin.x + inner, y: origin.y + inner, width: contentWidth,
                                  height: shown.count * lineHeight)
        var items: [DisplayItem] = [
            .roundRect(rect: panel, color: HUDPanelStyle.background, cornerRadius: HUDPanelStyle.cornerRadius),
            .strokeRect(rect: panel, color: HUDPanelStyle.border, lineWidth: 1),
            .clip(rect: content),
        ]
        let baseline = BitmapFont.centeredBaseline(inHeight: lineHeight)
        for (index, line) in shown.enumerated() {
            let y = content.y + index * lineHeight
            switch line {
            case .text(let runs, let highlighted):
                if highlighted {
                    items.append(.fillRect(rect: DisplayRect(x: content.x, y: y, width: contentWidth, height: lineHeight),
                                           color: HUDPanelStyle.selectedRow))
                }
                // Rows wider than the panel are clipped; their rect stays inside it.
                let textWidth = max(1, min(line.width(gap: gap), contentWidth))
                items.append(.text(rect: DisplayRect(x: content.x, y: y, width: textWidth, height: lineHeight),
                                   runs: runs, baselineFromTop: baseline))
            }
        }
        items.append(.clip(rect: nil))
        return items
    }
}

/// The inventory, top-left inside the safe area (below the top-left touch
/// buttons when they are shown): the active wand's stats, its slots in order
/// with each spell's name (empty slots dashed), the slot that fires next
/// (`>`), the selected slot (highlighted row), and the second held wand when there is one. Opened by `inventoryOpen`.
/// The recharge shown is the effective one (`WandPerkValues.rechargeTicks`).
/// Display-only: slot selection is `[` / `]`, so clicks over it reach the world.
public struct InventoryPanelComponent: UIComponent {
    public let id: String = "inventoryPanel"
    public var frame: ComponentFrame = ComponentFrame()

    public init() {}

    /// The panel rows for `state`.
    static func lines(state: DisplayListState) -> [HUDPanelLine] {
        var lines: [HUDPanelLine] = []
        let perkValues = WandPerkValues(activePerks: state.activePerks)
        lines.append(contentsOf: wandLines(title: "WAND 1", wand: state.wand, active: true,
                                           nextSlot: state.nextWandSlot.flatMap { firingSlot(of: state.wand, from: $0) },
                                           perkValues: perkValues))
        if let second = state.secondaryWand {
            lines.append(contentsOf: wandLines(title: "WAND 2", wand: second, active: false, nextSlot: nil,
                                               perkValues: perkValues))
        }
        lines.append(.plain("> fires next  [ ] select", color: HUDPanelStyle.dim))
        return lines
    }

    /// The slot that fires next: the first occupied slot at or after `start`
    /// (wrapping), as `WandController` picks it; nil for an empty wand.
    static func firingSlot(of wand: Wand, from start: Int) -> Int? {
        let capacity = wand.slots.count
        guard capacity > 0 else { return nil }
        for offset in 0..<capacity {
            let index = ((start + offset) % capacity + capacity) % capacity
            if wand.slots[index] != nil { return index }
        }
        return nil
    }

    private static func wandLines(title: String, wand: Wand, active: Bool, nextSlot: Int?,
                                  perkValues: WandPerkValues) -> [HUDPanelLine] {
        var lines: [HUDPanelLine] = [
            .text([DisplayTextRun(text: title, color: HUDPanelStyle.text, bold: true),
                   DisplayTextRun(text: "  Cap \(wand.capacity)  Delay \(wand.castDelayTicks)  Recharge \(perkValues.rechargeTicks(wand.rechargeTimeTicks))  Mana \(wand.manaMax)",
                                  color: HUDPanelStyle.dim)]),
        ]
        for (index, slot) in wand.slots.enumerated() {
            let selected = active && index == wand.activeSlotIndex
            var runs = [
                DisplayTextRun(text: index == nextSlot ? ">" : " ", color: HUDPanelStyle.next, bold: true),
                DisplayTextRun(text: "\(index + 1) ", color: HUDPanelStyle.dim),
            ]
            if let spell = slot {
                let color = selected ? HUDPanelStyle.selected : (active ? HUDPanelStyle.text : HUDPanelStyle.dim)
                runs.append(DisplayTextRun(text: spell.blueprint.name, color: color))
                if let costRun = manaCostRun(spell, perkValues: perkValues) {
                    runs.append(costRun)
                }
                if spell.cooldownRemaining > 0 {
                    runs.append(DisplayTextRun(text: " cd\(spell.cooldownRemaining)", color: HUDPanelStyle.selected))
                }
            } else {
                runs.append(DisplayTextRun(text: "-", color: selected ? HUDPanelStyle.selected : HUDPanelStyle.dim))
            }
            lines.append(.text(runs, highlighted: selected))
        }
        return lines
    }

    public mutating func renderScaled(into list: inout DisplayList, state: DisplayListState, provider: ScaledFrameProvider) {
        frame = ComponentFrame()
        guard state.inventoryOpen, !state.runEnded else { return }
        let padding = provider.scaled(provider.outerPadding)
        let safe = state.safeAreaInsets
        let left = provider.scaled(safe.left) + padding
        let top = state.touchControls
            ? TouchControlsComponent.topLeftBottom(state: state, provider: provider) + padding
            : provider.scaled(safe.top) + padding
        let bottom = list.height - provider.scaled(safe.bottom) - padding
            - TouchControlsComponent.bottomReserve(state: state, provider: provider)
        let right = list.width - provider.scaled(safe.right) - padding
        let items = HUDPanelLine.panel(Self.lines(state: state), maxWidth: right - left, maxHeight: bottom - top,
                                       provider: provider) { _, _ in ComponentPoint(x: left, y: top) }
        frame = append(items, to: &list)
    }
}

/// The material picker, bottom-center inside the safe area (above the bottom
/// touch buttons when shown): Erase, Explosion and every
/// discovered drawable material as a swatch with its `1`–`9` / `0` shortcut
/// and name, in `MaterialBrush.drawable` order, wrapping into rows of at
/// most `maxColumns` (so it clears the bottom-right debug panel); the
/// selected one is outlined, and the header names the brush and its radius.
/// Opened by `materialPickerOpen`. Every swatch cell is a `.selectErase` /
/// `.selectExplosion` / `.selectMaterial` hit region; the cells tile the
/// content area without gaps, so a click on a swatch never reaches the world.
public struct MaterialPickerComponent: UIComponent {
    public let id: String = "materialPicker"
    public var frame: ComponentFrame = ComponentFrame()

    /// Widest grid, in cells.
    static let maxColumns = 5

    public init() {}

    /// One swatch of the picker.
    private enum Entry: Equatable {
        case erase
        case explosion
        case material(Material)

        var title: String {
            switch self {
            case .erase: return MaterialBrush.eraseTitle
            case .explosion: return MaterialBrush.explosionTitle
            case .material(let material): return MaterialBrush.title(for: material)
            }
        }

        /// Cell label: shortcut key (blank when none) and name.
        var label: String {
            var key: Character = " "
            if case .material(let material) = self, let shortcut = MaterialBrush.shortcutCharacter(for: material) {
                key = shortcut
            }
            return "\(key) \(title)"
        }

        var swatchColor: DisplayColor {
            switch self {
            case .erase: return .rgba(255, 255, 255, 60)
            case .explosion: return .rgba(255, 90, 30, 255)
            case .material(let material): return .material(material)
            }
        }

        var actionTag: DisplayActionTag {
            switch self {
            case .erase: return .selectErase
            case .explosion: return .selectExplosion
            case .material(let material): return .selectMaterial(material)
            }
        }
    }

    /// The picker entries in display order: Erase, Explosion, then the
    /// discovered drawable materials.
    private static func entries(state: DisplayListState) -> [Entry] {
        [.erase, .explosion] + MaterialBrush.drawable
            .filter { state.discoveredMaterials.contains($0) }
            .map(Entry.material)
    }

    /// The entry the brush currently paints.
    private static func selectedEntry(state: DisplayListState) -> Entry {
        if state.explosionBrushSelected { return .explosion }
        return state.selectedMaterial == .empty ? .erase : .material(state.selectedMaterial)
    }

    public mutating func renderScaled(into list: inout DisplayList, state: DisplayListState, provider: ScaledFrameProvider) {
        frame = ComponentFrame()
        guard state.materialPickerOpen, !state.runEnded else { return }
        let padding = provider.scaled(provider.outerPadding)
        let inner = provider.scaled(HUDPanelStyle.innerPadding)
        let lineHeight = provider.scaled(HUDPanelStyle.lineHeight)
        let swatchSide = provider.scaled(8)
        let cellPadding = provider.scaled(3)
        let safe = state.safeAreaInsets
        let left = provider.scaled(safe.left) + padding
        let right = list.width - provider.scaled(safe.right) - padding
        let bottom = list.height - provider.scaled(safe.bottom) - padding
            - TouchControlsComponent.bottomReserve(state: state, provider: provider)
        let top = provider.scaled(safe.top) + padding

        let entries = Self.entries(state: state)
        let labelWidth = entries.map { BitmapFont.textWidth($0.label) }.max() ?? 0
        let cellWidth = cellPadding + swatchSide + cellPadding + labelWidth + cellPadding
        let cellHeight = lineHeight + provider.scaled(2)
        let header = "MATERIALS"
        let selectedEntry = Self.selectedEntry(state: state)
        let headerDetail = "  \(selectedEntry.title) r\(state.brushRadius)  -/= size"
        let headerWidth = BitmapFont.textWidth(header + headerDetail)
        let available = right - left - 2 * inner
        guard available >= cellWidth else { return }
        // At most `maxColumns` wide, so the picker stays clear of the
        // bottom-right debug panel on landscape canvases.
        let columns = max(1, min(entries.count, Self.maxColumns, available / cellWidth))
        let rows = (entries.count + columns - 1) / columns
        let contentWidth = min(available, max(columns * cellWidth, headerWidth))
        let width = contentWidth + 2 * inner
        let height = 2 * inner + lineHeight + rows * cellHeight
        guard height <= bottom - top else { return }
        let panel = DisplayRect(x: left + (right - left - width) / 2, y: bottom - height, width: width, height: height)
        let baseline = BitmapFont.centeredBaseline(inHeight: lineHeight)

        var items: [DisplayItem] = [
            .roundRect(rect: panel, color: HUDPanelStyle.background, cornerRadius: HUDPanelStyle.cornerRadius),
            .strokeRect(rect: panel, color: HUDPanelStyle.border, lineWidth: 1),
            .clip(rect: DisplayRect(x: panel.x + inner, y: panel.y + inner, width: contentWidth, height: height - 2 * inner)),
            .text(rect: DisplayRect(x: panel.x + inner, y: panel.y + inner, width: max(1, min(headerWidth, contentWidth)),
                                    height: lineHeight),
                  runs: [DisplayTextRun(text: header, color: HUDPanelStyle.text, bold: true),
                         DisplayTextRun(text: headerDetail, color: HUDPanelStyle.dim)],
                  baselineFromTop: baseline),
        ]
        // Grid centered under the header when the header is wider.
        let gridX = panel.x + inner + (contentWidth - columns * cellWidth) / 2
        let gridY = panel.y + inner + lineHeight
        var regions: [DisplayItem] = []
        for (index, entry) in entries.enumerated() {
            let cell = DisplayRect(x: gridX + (index % columns) * cellWidth, y: gridY + (index / columns) * cellHeight,
                                   width: cellWidth, height: cellHeight)
            let selected = entry == selectedEntry
            if selected {
                items.append(.fillRect(rect: cell, color: HUDPanelStyle.selectedRow))
                items.append(.strokeRect(rect: cell, color: HUDPanelStyle.selected, lineWidth: 1))
            }
            let swatch = DisplayRect(x: cell.x + cellPadding, y: cell.y + (cellHeight - swatchSide) / 2,
                                     width: swatchSide, height: swatchSide)
            items.append(.fillRect(rect: swatch, color: entry.swatchColor))
            items.append(.strokeRect(rect: swatch, color: HUDPanelStyle.dim, lineWidth: 1))
            let label = entry.label
            items.append(.text(rect: DisplayRect(x: swatch.x + swatchSide + cellPadding, y: cell.y,
                                                 width: BitmapFont.textWidth(label), height: cellHeight),
                               runs: [DisplayTextRun(text: label, color: selected ? HUDPanelStyle.selected : HUDPanelStyle.text)],
                               baselineFromTop: BitmapFont.centeredBaseline(inHeight: cellHeight)))
            regions.append(.hitRegion(rect: cell, actionTag: entry.actionTag))
        }
        items.append(.clip(rect: nil))
        // The whole panel swallows clicks (header, padding, empty grid slots);
        // the swatch cells come after it and win the hit test.
        items.append(.hitRegion(rect: panel, actionTag: .hudPanel))
        items.append(contentsOf: regions)
        frame = append(items, to: &list)
    }
}

/// The debug panel, bottom-right inside the safe area (above the bottom
/// touch buttons when shown): version, run kind, seed, world size, position,
/// tick, level and biome, depth, gold, and FPS and rendered chunks. Opened by
/// `debugPanelOpen`. Display-only: no hit regions.
public struct DebugPanelComponent: UIComponent {
    public let id: String = "debugPanel"
    public var frame: ComponentFrame = ComponentFrame()

    public init() {}

    /// Heading of the debug panel for each world kind.
    private static func runTitle(_ kind: DisplayWorldKind) -> String {
        switch kind {
        case .cave: return "CAVE RUN"
        case .streamed: return "STREAMED RUN"
        }
    }

    /// The panel rows for `state`.
    static func lines(state: DisplayListState) -> [HUDPanelLine] {
        var lines: [HUDPanelLine] = [
            .plain("NOIRPX v\(state.version)", bold: true),
            .plain(runTitle(state.worldKind), bold: true),
            .plain("Seed \(state.seed)"),
            .plain("Size \(state.worldWidth)x\(state.worldHeight)"),
        ]
        if let position = state.position {
            lines.append(.plain("Pos (\(position.x), \(position.y))"))
        }
        lines.append(.plain("Tick \(state.tick)"))
        if let level = state.level {
            lines.append(.plain(state.biomeName.map { "Level \(level) - \($0)" } ?? "Level \(level)"))
        }
        if let depth = state.depth {
            lines.append(.plain("Depth \(depth)"))
        }
        lines.append(.plain("Gold \(state.runGold)"))
        let fps = state.framesPerSecond.map(formatFPS) ?? "--"
        let chunks = state.renderedChunks.map(String.init) ?? "--"
        lines.append(.plain("FPS: \(fps)  Chunks: \(chunks)"))
        return lines
    }

    /// One decimal below 100 FPS, whole numbers above, "999+" from 1000.
    static func formatFPS(_ fps: Double) -> String {
        guard fps.isFinite, fps >= 0 else { return "--" }
        if fps >= 1000 { return "999+" }
        let tenths = Int(fps * 10)
        return fps >= 100 ? "\(tenths / 10)" : "\(tenths / 10).\(tenths % 10)"
    }

    public mutating func renderScaled(into list: inout DisplayList, state: DisplayListState, provider: ScaledFrameProvider) {
        frame = ComponentFrame()
        guard state.debugPanelOpen, !state.runEnded else { return }
        let padding = provider.scaled(provider.outerPadding)
        let safe = state.safeAreaInsets
        let left = provider.scaled(safe.left) + padding
        let right = list.width - provider.scaled(safe.right) - padding
        let top = provider.scaled(safe.top) + padding
        let bottom = list.height - provider.scaled(safe.bottom) - padding
            - TouchControlsComponent.bottomReserve(state: state, provider: provider)
        let items = HUDPanelLine.panel(Self.lines(state: state), maxWidth: right - left, maxHeight: bottom - top,
                                       provider: provider) { width, height in
            ComponentPoint(x: right - width, y: bottom - height)
        }
        frame = append(items, to: &list)
    }
}

// MARK: - Host error

/// The host error (`state.errorMessage`) as one orange line in a panel at the
/// top centre, inside the safe area: between the touch buttons (or the left
/// safe edge) and the `HudBar` cluster, the same distance from both screen
/// edges, or below the `WandSlotStrip` where that gap is too narrow, and below
/// the boss bar while it draws. A message wider than that is cut off. Drawn
/// while the in-game HUD is, until the run ends, and not during scenario
/// playback. Display-only: no hit regions.
public struct HostErrorBannerComponent: UIComponent {
    public let id: String = "hostErrorBanner"
    public var frame: ComponentFrame = ComponentFrame()

    /// Sizes in logical pixels.
    /// The narrowest top gap the banner still goes into.
    private static let minimumGapWidth = 224
    /// Vertical gap below the wand slot strip or the boss bar.
    private static let rowGap = 8

    public init() {}

    public mutating func renderScaled(into list: inout DisplayList, state: DisplayListState, provider: ScaledFrameProvider) {
        frame = ComponentFrame()
        guard let error = state.errorMessage, !error.isEmpty, HudBar.isInGameHudContext(state: state),
              !state.runEnded, state.sandboxPlayback == nil else { return }
        let padding = provider.scaled(provider.outerPadding)
        let safe = state.safeAreaInsets
        let safeLeft = provider.scaled(safe.left)
        let safeRight = provider.scaled(safe.right)
        let rowGap = provider.scaled(Self.rowGap)

        let buttonsRight = state.touchControls
            ? TouchControlsComponent.topLeftRight(state: state, provider: provider) : safeLeft
        let side = max(buttonsRight + padding,
                       safeRight + 2 * padding + HudBar.clusterWidth(state: state, provider: provider))
        var areaX = side
        var areaWidth = list.width - 2 * side
        var y = provider.scaled(safe.top) + padding
        if areaWidth < provider.scaled(Self.minimumGapWidth) {
            areaX = safeLeft
            areaWidth = list.width - safeLeft - safeRight
            y = WandSlotStrip.bottomEdge(state: state, provider: provider) + rowGap
        }
        if BossBarComponent.isDrawn(state: state) {
            let boss = BossBarComponent.placement(state: state, provider: provider, width: list.width)
            y = max(y, boss.y + boss.height + rowGap)
        }
        let maxHeight = list.height - provider.scaled(safe.bottom) - padding
            - TouchControlsComponent.bottomReserve(state: state, provider: provider) - y

        let text = HUDLayout.fittedLine(error, maxWidth: areaWidth - 2 * provider.scaled(HUDPanelStyle.innerPadding))
        guard !text.isEmpty else { return }
        let items = HUDPanelLine.panel([.plain(text, color: HUDPanelStyle.error)], maxWidth: areaWidth,
                                       maxHeight: maxHeight, provider: provider) { width, _ in
            ComponentPoint(x: areaX + (areaWidth - width) / 2, y: y)
        }
        frame = append(items, to: &list)
    }
}
