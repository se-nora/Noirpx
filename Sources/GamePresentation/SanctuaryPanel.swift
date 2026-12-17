import Foundation
import SimulationCore

/// A key that acts on the sanctuary panel.
public enum SanctuaryPanelKey: Equatable, Sendable {
    case continueRun, editWand, assembleWand, buy(row: Int)

    /// Buy keys, one per offer row from the top.
    private static let rowKeys: [Character] = ["g", "h", "j", "k", "l", "u"]
    /// Offer rows that have a buy key.
    static let keyedRows = rowKeys.indices

    public init?(character: Character) {
        switch character {
        case "\r": self = .continueRun
        case "e": self = .editWand
        case "p": self = .assembleWand
        default:
            guard let row = Self.rowKeys.firstIndex(of: character) else { return nil }
            self = .buy(row: row)
        }
    }

    /// The key as the panel prints it.
    public var label: String {
        switch self {
        case .continueRun: return "Return"
        case .editWand: return "E"
        case .assembleWand: return "P"
        case .buy(let row): return Self.rowKeys[row].uppercased()
        }
    }
}

/// One offer as the sanctuary panel lists it.
public struct SanctuaryPanelRow: Equatable, Sendable {
    public let title: String
    public let price: Int
    public let affordable: Bool
    public let tag: DisplayActionTag
    /// nil past the last keyed row; the row is still clickable.
    public let key: SanctuaryPanelKey?
}

/// The sanctuary's shop and way out: the run's gold, one row per offer, and the
/// Assemble Wand, Edit Wand and Continue buttons (wrapping onto more rows on a
/// narrow screen). Its bottom edge sits above the touch button row and the
/// hover-label pill, and it keeps clear of the player (`playerScreenRect`): on
/// a landscape canvas beside the room, right-aligned below the HUD bar cluster;
/// otherwise below the room, centred in the safe width, with a column narrower
/// than `readableTitleGlyphs` of title allowed only as a last resort on two
/// columns (two columns sit one inner padding apart there). A screen where none
/// of these fits keeps the panel centred at the bottom, where it can cover the
/// room. Shown only while the player is playing in a sanctuary with no menu,
/// panel, or map open over the game, and it gives way to the wand assembly
/// panel.
public struct SanctuaryPanelComponent: UIComponent {
    public let id: String = "sanctuaryPanel"
    public var frame: ComponentFrame = ComponentFrame()

    public init() {}

    /// Cells kept clear around the sanctuary room on every side.
    static let playerScreenMarginCells = 3
    /// Title glyphs a column keeps at least, unless no placement offers that.
    static let readableTitleGlyphs = 8
    /// Title glyphs a column keeps at least on the last placement that clears the player.
    static let minimumTitleGlyphs = 2

    /// Where the sanctuary room is on a `width` x `height` screen, with a
    /// margin of `playerScreenMarginCells`. The sanctuary world is the room
    /// alone, so the viewport centres on it and the player stays inside. The
    /// rect is the room at camera zoom 1.0 plus the margin; the brief 1.0 to
    /// 1.2 camera zoom animation can bring the room's outer wall (not the
    /// player) to the rect's edge.
    static func playerScreenRect(width: Int, height: Int) -> DisplayRect {
        let cellPixels = Double(max(width, height)) / Double(FixtureViewport.longEdgeCells)
        let halfWidth = Int((Double(SanctuaryWorldGenerator.roomWidth / 2 + playerScreenMarginCells)
                             * cellPixels).rounded(.up))
        let halfHeight = Int((Double(SanctuaryWorldGenerator.roomHeight / 2 + playerScreenMarginCells)
                              * cellPixels).rounded(.up))
        return DisplayRect(x: width / 2 - halfWidth, y: height / 2 - halfHeight,
                           width: 2 * halfWidth, height: 2 * halfHeight)
    }

    public static func isShown(for state: DisplayListState) -> Bool {
        state.wandAssembly == nil && isSanctuaryUncovered(state)
    }

    /// Playing in a sanctuary with no menu, panel, or map open over the game:
    /// where the sanctuary's own panels may show.
    static func isSanctuaryUncovered(_ state: DisplayListState) -> Bool {
        state.inSanctuary && !state.runEnded && state.sandboxPlayback == nil
            && !state.titleScreen && !state.pauseOpen && !state.settingsOpen
            && state.slotPicker == nil && state.slotConfirmation == nil
            && !state.worldMapOpen && !state.inventoryOpen && !state.materialPickerOpen
            && !state.debugPanelOpen && !state.wandEditMode
            && !(state.showCraftingGrid && state.craftingAllowed)
    }

    /// The bottom edge of a sanctuary panel on a screen `height` pixels tall:
    /// above the safe area's inset, the touch button row and the hover pill.
    static func bottomEdge(height: Int, state: DisplayListState, provider: ScaledFrameProvider) -> Int {
        let padding = provider.scaled(provider.outerPadding)
        return height - provider.scaled(state.safeAreaInsets.bottom) - padding
            - TouchControlsComponent.bottomReserve(state: state, provider: provider)
            - HoverLabelComponent.pillHeight(provider: provider) - padding
    }

    /// The offers in panel order: the spells, then the wand. A row's tag keeps
    /// the offer's own index, which is what a purchase takes.
    public static func rows(inventory: SanctuaryShopInventory, gold: Int) -> [SanctuaryPanelRow] {
        var offers: [(title: String, price: Int, tag: DisplayActionTag)] =
            inventory.spellOffers.enumerated().map { index, offer in
                (offer.spell?.blueprint.name ?? offer.id, offer.price, .buySanctuarySpell(index))
            }
        if let offer = inventory.wandOffer {
            let title = offer.wand.map { "Wand (\($0.capacity) slots)" } ?? offer.id
            offers.append((title, offer.price, .buySanctuaryWand))
        }
        return offers.enumerated().map { row, offer in
            SanctuaryPanelRow(title: offer.title, price: offer.price, affordable: offer.price <= gold,
                              tag: offer.tag,
                              key: SanctuaryPanelKey.keyedRows.contains(row) ? .buy(row: row) : nil)
        }
    }

    /// What `key` does on the panel of `state`: nil when the panel is hidden,
    /// or the key's row is missing or unaffordable.
    public static func actionTag(for key: SanctuaryPanelKey, state: DisplayListState) -> DisplayActionTag? {
        guard isShown(for: state),
              case .inSanctuary(_, let inventory, _) = state.sanctuaryState else { return nil }
        switch key {
        case .continueRun: return .exitSanctuary
        case .editWand: return .enterWandEdit
        case .assembleWand: return .openWandAssembly
        case .buy(let row):
            let offers = rows(inventory: inventory, gold: state.runGold)
            guard offers.indices.contains(row), offers[row].affordable else { return nil }
            return offers[row].tag
        }
    }

    public mutating func renderScaled(into list: inout DisplayList, state: DisplayListState, provider: ScaledFrameProvider) {
        frame = ComponentFrame()
        guard Self.isShown(for: state),
              case .inSanctuary(_, let inventory, _) = state.sanctuaryState else { return }
        let padding = provider.scaled(provider.outerPadding)
        let inner = provider.scaled(HUDPanelStyle.innerPadding)
        let lineHeight = provider.scaled(HUDPanelStyle.lineHeight)
        let rowHeight = TouchControlsComponent.buttonSide(state: state, provider: provider)
        let safe = state.safeAreaInsets
        let safeLeft = provider.scaled(safe.left), safeRight = provider.scaled(safe.right)
        let safeWidth = list.width - safeLeft - safeRight

        // Touch devices have no keys to name.
        func hinted(_ text: String, _ key: SanctuaryPanelKey?) -> String {
            guard !state.touchControls, let key else { return text }
            return "[\(key.label)] \(text)"
        }
        let header = "Gold \(state.runGold)"
        let soldOut = "Sold out"
        let columnGap = 2 * inner
        let offers = Self.rows(inventory: inventory, gold: state.runGold).map { row in
            (row: row, title: hinted(row.title, row.key), price: "\(row.price) gold")
        }
        typealias Button = (label: String, tag: DisplayActionTag, width: Int)
        let buttons: [Button] = [
            (hinted("Assemble Wand", .assembleWand), DisplayActionTag.openWandAssembly),
            (hinted("Edit Wand", .editWand), DisplayActionTag.enterWandEdit),
            (hinted("Continue", .continueRun), DisplayActionTag.exitSanctuary),
        ].map { label, tag in (label, tag, max(rowHeight, BitmapFont.textWidth(label) + 2 * padding)) }
        func rowWidth(_ row: [Button]) -> Int {
            row.map(\.width).reduce(0, +) + inner * (row.count - 1)
        }
        let offerWidth = offers.map {
            BitmapFont.textWidth($0.title) + columnGap + BitmapFont.textWidth($0.price)
        }.max() ?? BitmapFont.textWidth(soldOut)
        let maxPriceWidth = offers.map { BitmapFont.textWidth($0.price) }.max() ?? 0
        let bottom = Self.bottomEdge(height: list.height, state: state, provider: provider)

        // One arrangement of the panel within `maxWidth` pixels.
        struct Arrangement {
            let offerLines: Int
            let width: Int
            let contentWidth: Int
            let columnWidth: Int
            let columnSeparation: Int
            let height: Int
            let buttonRows: [[Button]]
        }
        func arrange(maxWidth: Int, columns: Int, columnSeparation: Int = columnGap) -> Arrangement {
            // Buttons fill a row while it fits the width, then start the next.
            var buttonRows: [[Button]] = []
            for button in buttons {
                if let last = buttonRows.last, rowWidth(last + [button]) <= maxWidth - 2 * inner {
                    buttonRows[buttonRows.count - 1].append(button)
                } else {
                    buttonRows.append([button])
                }
            }
            let buttonsWidth = buttonRows.map(rowWidth).max() ?? 0
            let offerLines = (offers.count + columns - 1) / columns
            let widest = max(BitmapFont.textWidth(header), columns * offerWidth + (columns - 1) * columnSeparation,
                             buttonsWidth)
            let width = min(widest + 2 * inner, maxWidth)
            let contentWidth = width - 2 * inner
            let offersHeight = offers.isEmpty ? lineHeight : offerLines * rowHeight
            return Arrangement(
                offerLines: offerLines, width: width, contentWidth: contentWidth,
                columnWidth: (contentWidth - (columns - 1) * columnSeparation) / columns,
                columnSeparation: columnSeparation,
                height: inner + lineHeight + offersHeight + buttonRows.count * (inner + rowHeight) + inner,
                buttonRows: buttonRows)
        }
        func minimumColumnWidth(titleGlyphs: Int) -> Int {
            max(rowHeight, min(offerWidth, maxPriceWidth + columnGap + titleGlyphs * BitmapFont.glyphWidth))
        }

        // The first placement that clears the player takes the panel.
        let room = Self.playerScreenRect(width: list.width, height: list.height)
        let rightEdge = safeLeft + safeWidth - padding
        var placements: [(maxWidth: Int, columnCounts: [Int], clearTop: Int, titleGlyphs: Int, rightAligned: Bool)] = []
        if list.width > list.height {
            let clusterBottom = provider.scaled(safe.top) + padding
                + HudBar.clusterHeight(state: state, provider: provider)
            placements.append((rightEdge - (room.x + room.width), [1, 2], clusterBottom + padding,
                               Self.readableTitleGlyphs, true))
        }
        placements.append((safeWidth - 2 * padding, [1, 2], room.y + room.height, Self.readableTitleGlyphs, false))
        placements.append((safeWidth - 2 * padding, [2], room.y + room.height, Self.minimumTitleGlyphs, false))
        var chosen: (arrangement: Arrangement, rightAligned: Bool)?
        search: for placement in placements {
            for columns in placement.columnCounts {
                let candidate = arrange(maxWidth: placement.maxWidth, columns: columns, columnSeparation: inner)
                if bottom - candidate.height >= placement.clearTop,
                   candidate.buttonRows.map(rowWidth).max() ?? 0 <= candidate.contentWidth,
                   candidate.columnWidth >= minimumColumnWidth(titleGlyphs: placement.titleGlyphs) {
                    chosen = (candidate, placement.rightAligned)
                    break search
                }
            }
        }
        let arrangement: Arrangement
        let rightAligned: Bool
        if let chosen {
            (arrangement, rightAligned) = chosen
        } else {
            // Offers that would push one column past the top of the safe area (a
            // phone in landscape) take two, read down the left one first.
            let fallbackWidth = safeWidth - 2 * padding
            let oneColumn = arrange(maxWidth: fallbackWidth, columns: 1)
            arrangement = bottom - oneColumn.height < provider.scaled(safe.top)
                ? arrange(maxWidth: fallbackWidth, columns: 2) : oneColumn
            rightAligned = false
        }
        let offerLines = arrangement.offerLines
        let width = arrangement.width
        let contentWidth = arrangement.contentWidth
        let columnWidth = arrangement.columnWidth
        let columnSeparation = arrangement.columnSeparation
        let buttonRows = arrangement.buttonRows
        let panel = DisplayRect(x: rightAligned ? rightEdge - width : safeLeft + (safeWidth - width) / 2,
                                y: bottom - arrangement.height, width: width, height: arrangement.height)
        let contentX = panel.x + inner

        var items = HUDPanelStyle.backing(panel)
        func text(_ string: String, x: Int, y: Int, height: Int, color: DisplayColor, bold: Bool = false) {
            items.append(HUDPanelStyle.textItem(string, x: x, y: y, height: height, color: color, bold: bold))
        }

        var y = panel.y + inner
        text(header, x: contentX, y: y, height: lineHeight, color: HUDPanelStyle.text, bold: true)
        y += lineHeight
        if offers.isEmpty {
            text(soldOut, x: contentX, y: y, height: lineHeight, color: HUDPanelStyle.dim)
            y += lineHeight
        }
        for (index, offer) in offers.enumerated() {
            let color = offer.row.affordable ? HUDPanelStyle.text : HUDPanelStyle.dim
            let priceWidth = BitmapFont.textWidth(offer.price)
            let rowX = contentX + index / offerLines * (columnWidth + columnSeparation)
            let rowY = y + index % offerLines * rowHeight
            text(Self.truncated(offer.title, maxWidth: columnWidth - columnGap - priceWidth),
                 x: rowX, y: rowY, height: rowHeight, color: color)
            text(offer.price, x: rowX + columnWidth - priceWidth, y: rowY, height: rowHeight, color: color)
            if offer.row.affordable {
                items.append(.hitRegion(rect: DisplayRect(x: rowX, y: rowY, width: columnWidth, height: rowHeight),
                                        actionTag: offer.row.tag))
            }
        }

        y += offerLines * rowHeight + inner
        for row in buttonRows {
            var x = contentX + (contentWidth - rowWidth(row)) / 2
            for button in row {
                let rect = DisplayRect(x: x, y: y, width: button.width, height: rowHeight)
                items.append(.strokeRect(rect: rect, color: HUDPanelStyle.border, lineWidth: 1))
                text(button.label, x: x + (button.width - BitmapFont.textWidth(button.label)) / 2, y: y,
                     height: rowHeight, color: HUDPanelStyle.text, bold: true)
                items.append(.hitRegion(rect: rect, actionTag: button.tag))
                x += button.width + inner
            }
            y += rowHeight + inner
        }

        list.append(contentsOf: items)
        frame = ComponentFrame(origin: ComponentPoint(x: panel.x, y: panel.y),
                               size: ComponentSize(width: panel.width, height: panel.height))
    }

    /// `text` in the bitmap font, cut to `maxWidth` pixels and ended with ".."
    /// when it was cut.
    private static func truncated(_ text: String, maxWidth: Int) -> String {
        let normalized = BitmapFont.normalize(text)
        if BitmapFont.textWidth(normalized) <= maxWidth { return normalized }
        return String(normalized.prefix(max(0, maxWidth / BitmapFont.glyphWidth - 2))) + ".."
    }
}
