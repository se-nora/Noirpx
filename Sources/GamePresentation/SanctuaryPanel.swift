import Foundation
import SimulationCore

/// A key that acts on the sanctuary panel.
public enum SanctuaryPanelKey: Equatable, Sendable {
    case continueRun, editWand, buy(row: Int)

    /// Buy keys, one per offer row from the top.
    private static let rowKeys: [Character] = ["g", "h", "j", "k", "l", "u"]
    /// Offer rows that have a buy key.
    static let keyedRows = rowKeys.indices

    public init?(character: Character) {
        switch character {
        case "\r": self = .continueRun
        case "e": self = .editWand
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
/// Edit Wand and Continue buttons, centred at the bottom of the safe area above
/// the touch button row and the hover-label pill. Shown only while the player
/// is playing in a sanctuary with no menu, panel, or map open over the game.
public struct SanctuaryPanelComponent: UIComponent {
    public let id: String = "sanctuaryPanel"
    public var frame: ComponentFrame = ComponentFrame()

    public init() {}

    public static func isShown(for state: DisplayListState) -> Bool {
        state.inSanctuary && !state.runEnded && state.sandboxPlayback == nil
            && !state.titleScreen && !state.pauseOpen && !state.settingsOpen
            && state.slotPicker == nil && state.slotConfirmation == nil
            && !state.worldMapOpen && !state.inventoryOpen && !state.materialPickerOpen
            && !state.debugPanelOpen && !state.wandEditMode
            && !(state.showCraftingGrid && state.craftingAllowed)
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
        let buttons: [(label: String, tag: DisplayActionTag, width: Int)] = [
            (hinted("Edit Wand", .editWand), DisplayActionTag.enterWandEdit),
            (hinted("Continue", .continueRun), DisplayActionTag.exitSanctuary),
        ].map { label, tag in (label, tag, max(rowHeight, BitmapFont.textWidth(label) + 2 * padding)) }
        let buttonsWidth = buttons.map(\.width).reduce(0, +) + inner * (buttons.count - 1)

        let offerWidth = offers.map {
            BitmapFont.textWidth($0.title) + columnGap + BitmapFont.textWidth($0.price)
        }.max() ?? BitmapFont.textWidth(soldOut)
        let bottom = list.height - provider.scaled(safe.bottom) - padding
            - TouchControlsComponent.bottomReserve(state: state, provider: provider)
            - HoverLabelComponent.pillHeight(provider: provider) - padding
        func panelHeight(offerLines: Int) -> Int {
            let offersHeight = offers.isEmpty ? lineHeight : offerLines * rowHeight
            return inner + lineHeight + offersHeight + inner + rowHeight + inner
        }
        // Offers that would push one column past the top of the safe area (a
        // phone in landscape) take two, read down the left one first.
        let columns = bottom - panelHeight(offerLines: offers.count) < provider.scaled(safe.top) ? 2 : 1
        let offerLines = (offers.count + columns - 1) / columns
        let widest = max(BitmapFont.textWidth(header), columns * offerWidth + (columns - 1) * columnGap,
                         buttonsWidth)
        let width = min(widest + 2 * inner, safeWidth - 2 * padding)
        let contentWidth = width - 2 * inner
        let columnWidth = (contentWidth - (columns - 1) * columnGap) / columns
        let height = panelHeight(offerLines: offerLines)
        let panel = DisplayRect(x: safeLeft + (safeWidth - width) / 2, y: bottom - height,
                                width: width, height: height)
        let contentX = panel.x + inner

        var items: [DisplayItem] = [
            .roundRect(rect: panel, color: HUDPanelStyle.background, cornerRadius: HUDPanelStyle.cornerRadius),
            .strokeRect(rect: panel, color: HUDPanelStyle.border, lineWidth: 1),
            // The panel swallows clicks; the rows and buttons come after it and win the hit test.
            .hitRegion(rect: panel, actionTag: .hudPanel),
        ]
        func text(_ string: String, x: Int, y: Int, height: Int, color: DisplayColor, bold: Bool = false) {
            items.append(.text(rect: DisplayRect(x: x, y: y, width: BitmapFont.textWidth(string), height: height),
                               runs: [DisplayTextRun(text: string, color: color, bold: bold)],
                               baselineFromTop: BitmapFont.centeredBaseline(inHeight: height)))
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
            let rowX = contentX + index / offerLines * (columnWidth + columnGap)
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
        var x = contentX + (contentWidth - buttonsWidth) / 2
        for button in buttons {
            let rect = DisplayRect(x: x, y: y, width: button.width, height: rowHeight)
            items.append(.strokeRect(rect: rect, color: HUDPanelStyle.border, lineWidth: 1))
            text(button.label, x: x + (button.width - BitmapFont.textWidth(button.label)) / 2, y: y,
                 height: rowHeight, color: HUDPanelStyle.text, bold: true)
            items.append(.hitRegion(rect: rect, actionTag: button.tag))
            x += button.width + inner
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
