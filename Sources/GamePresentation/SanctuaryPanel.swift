import Foundation
import SimulationCore

/// A key that acts on the sanctuary panel.
public enum SanctuaryPanelKey: Equatable, Sendable {
    case continueRun, editWand, assembleWand, buy(row: Int), takePerk(row: Int)

    /// Buy keys, one per offer row from the top.
    private static let rowKeys: [Character] = ["g", "h", "j", "k", "l", "u"]
    /// Offer rows that have a buy key.
    static let keyedRows = rowKeys.indices
    /// Take keys, one per perk row from the top.
    private static let perkRowKeys: [Character] = ["y", "i", "o"]
    /// Perk rows that have a take key.
    static let keyedPerkRows = perkRowKeys.indices

    public init?(character: Character) {
        switch character {
        case "\r": self = .continueRun
        case "e": self = .editWand
        case "p": self = .assembleWand
        default:
            if let row = Self.rowKeys.firstIndex(of: character) {
                self = .buy(row: row)
            } else if let row = Self.perkRowKeys.firstIndex(of: character) {
                self = .takePerk(row: row)
            } else {
                return nil
            }
        }
    }

    /// The key as the panel prints it.
    public var label: String {
        switch self {
        case .continueRun: return "Return"
        case .editWand: return "E"
        case .assembleWand: return "P"
        case .buy(let row): return Self.rowKeys[row].uppercased()
        case .takePerk(let row): return Self.perkRowKeys[row].uppercased()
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

/// The sanctuary's shop and way out: the run's gold, one row per offer, the
/// Assemble Wand, Edit Wand and Continue buttons (wrapping onto more rows on a
/// narrow screen), and a Reroll button. Reroll sits beside the gold in the
/// header row where the panel with that taller row still clears the player,
/// otherwise among the other buttons; where that costs the clearance, the offer
/// rows, and then the row Reroll adds, are only as tall as the 44 pt touch
/// target if that wins it back. Its bottom edge sits above the touch
/// button row and the hover-label pill, and it keeps clear of the player
/// (`playerScreenRect`): on a landscape canvas beside the room, right-aligned
/// below the HUD bar cluster; otherwise below the room, centred in the safe
/// width, with a column narrower than `readableTitleGlyphs` of title allowed
/// only as a last resort on two columns (two columns sit one inner padding
/// apart there). A screen where none of these fits keeps the panel centred at
/// the bottom, where it can cover the room, in the fewest columns that stay
/// under the safe area's top. If that panel overlaps the wand slot strip or the
/// top-left touch buttons, it takes more columns while titles stay readable and
/// distinct, or 44 pt offer rows, where that clears them. Shown only while the
/// player is playing in a sanctuary with no menu, panel, or map open over the
/// game, and it gives way to the wand assembly panel. The free perk choice has
/// its own panel (`SanctuaryPerkPanelComponent`); where that panel has no room, the shop
/// shows the perk rows in place of its offers until a perk is taken.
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

    /// The offers in panel order, which is the inventory's: grouped by kind. A
    /// row's tag carries the offer's index in that list, which is what a
    /// purchase takes; the first `keyedRows` rows also have a buy key.
    public static func rows(inventory: SanctuaryShopInventory, gold: Int) -> [SanctuaryPanelRow] {
        inventory.offers.enumerated().map { index, offer in
            SanctuaryPanelRow(title: title(for: offer), price: offer.price, affordable: offer.price <= gold,
                              tag: .buySanctuaryOffer(index),
                              key: SanctuaryPanelKey.keyedRows.contains(index) ? .buy(row: index) : nil)
        }
    }

    /// What a row names: the spell, `Wand (N slots)`, `Flask: <cells> <liquid>`
    /// or `Perk: <name>`.
    private static func title(for offer: SanctuaryShopOffer) -> String {
        switch offer.item {
        case .spell(let spell): return spell.blueprint.name
        case .wand(let wand): return "Wand (\(wand.capacity) slots)"
        case .flaskFill(let fill): return "Flask: \(fill.cells) \(fill.material.materialName)"
        case .perk(let perk): return "Perk: \(PerkText.name(perk))"
        }
    }

    /// What `key` does on the panel of `state`: nil when the panel is hidden,
    /// or the key's row is missing or unaffordable. A perk key takes the row's
    /// perk while the choice is open. While the shop shows the perk page, the
    /// buy keys do nothing, because the offers are not drawn.
    public static func actionTag(for key: SanctuaryPanelKey, state: DisplayListState) -> DisplayActionTag? {
        guard isShown(for: state),
              case .inSanctuary(let visit) = state.sanctuaryState else { return nil }
        let inventory = visit.shopInventory
        switch key {
        case .continueRun: return .exitSanctuary
        case .editWand: return .enterWandEdit
        case .assembleWand: return .openWandAssembly
        case .buy(let row):
            if SanctuaryPerkPanelComponent.shopShowsPerkPage(state: state) { return nil }
            let offers = rows(inventory: inventory, gold: state.runGold)
            guard offers.indices.contains(row), offers[row].affordable else { return nil }
            return offers[row].tag
        case .takePerk(let row):
            let perkRows = SanctuaryPerkPanelComponent.perkRows(choice: visit.perkChoice)
            guard perkRows.indices.contains(row) else { return nil }
            return perkRows[row].tag
        }
    }

    /// The reroll button's text, with its price.
    public static let rerollLabel = "Reroll \(SanctuaryVisit.rerollPrice) gold"

    /// Whether the shop's reroll can be paid for and used: the visit has not
    /// rerolled yet and `gold` covers the price. Whether the offers are on
    /// screen (the perk page hides them) is the panel's render-time call.
    public static func rerollAvailable(_ visit: SanctuaryVisit, gold: Int) -> Bool {
        !visit.isRerollUsed && gold >= SanctuaryVisit.rerollPrice
    }

    /// One button of the shop: Assemble Wand, Edit Wand or Continue in the
    /// button rows, Reroll in the header row or in the button rows.
    /// A button that `needsOfferPage` is inert while the perk page replaces
    /// the offers; one that is not `enabled` is drawn dim and has no hit region.
    struct ShopButton {
        let label: String
        let tag: DisplayActionTag
        var width: Int
        let enabled: Bool
        let needsOfferPage: Bool
    }

    /// Where the shop draws Reroll.
    enum RerollPlace {
        case header
        case buttonRows
    }

    /// One row of buttons, `gap` between neighbours.
    struct ButtonRow {
        let buttons: [ShopButton]
        let gap: Int
        let height: Int
        var width: Int { buttons.map(\.width).reduce(0, +) + gap * (buttons.count - 1) }
    }

    /// One offer of the shop with the text it prints.
    struct ShopOffer {
        let row: SanctuaryPanelRow
        let title: String
        let price: String
    }

    /// Where the shop goes on a screen and what it holds, without any perk page.
    struct Layout {
        let panel: DisplayRect
        let header: String
        let offers: [ShopOffer]
        let offerLines: Int
        let contentWidth: Int
        let columnWidth: Int
        let columnSeparation: Int
        let buttonRows: [ButtonRow]
        /// The reroll button: right-aligned in the header row, or also an
        /// element of `buttonRows`, as `rerollPlace` says.
        let reroll: ShopButton
        let rerollPlace: RerollPlace
        let inner: Int
        let lineHeight: Int
        /// The header row is as tall as a touch button when it holds the
        /// reroll, one text line otherwise.
        let headerHeight: Int
        /// The height of a perk row, and of every button row but one that holds
        /// the reroll alone, which can be lower.
        let rowHeight: Int
        /// The height of an offer row: `rowHeight`, or the 44 pt touch target
        /// where the taller panel would cover the player, the wand slot strip
        /// or the top-left touch buttons.
        let offerRowHeight: Int
        let columnGap: Int

        /// The height of the area under the header that the offer rows (or
        /// `Sold out`) take.
        var offersHeight: Int { offers.isEmpty ? lineHeight : offerLines * offerRowHeight }
    }

    /// The shop of `state` on a `width` x `height` screen, nil when the panel
    /// is hidden. The perk choice does not change it; `renderScaled` applies
    /// the perk page of a `SanctuaryPerkPlacement.inShop` screen on top.
    static func layout(state: DisplayListState, provider: ScaledFrameProvider,
                       width screenWidth: Int, height screenHeight: Int) -> Layout? {
        guard let inHeader = shopLayout(state: state, provider: provider, width: screenWidth,
                                        height: screenHeight, rerollPlace: .header) else { return nil }
        if inHeader.clearsPlayer { return inHeader.layout }
        return shopLayout(state: state, provider: provider, width: screenWidth, height: screenHeight,
                          rerollPlace: .buttonRows)?.layout
    }

    /// The shop with the reroll at `rerollPlace`, and whether a placement that
    /// clears the player took it (nil `chosen`: the fallback).
    static func shopLayout(state: DisplayListState, provider: ScaledFrameProvider,
                           width screenWidth: Int, height screenHeight: Int,
                           rerollPlace: RerollPlace) -> (layout: Layout, clearsPlayer: Bool)? {
        guard isShown(for: state),
              case .inSanctuary(let visit) = state.sanctuaryState else { return nil }
        let inventory = visit.shopInventory
        let padding = provider.scaled(provider.outerPadding)
        let inner = provider.scaled(HUDPanelStyle.innerPadding)
        let lineHeight = provider.scaled(HUDPanelStyle.lineHeight)
        let rowHeight = TouchControlsComponent.buttonSide(state: state, provider: provider)
        let safe = state.safeAreaInsets
        let safeLeft = provider.scaled(safe.left), safeRight = provider.scaled(safe.right)
        let safeWidth = screenWidth - safeLeft - safeRight

        // Touch devices have no keys to name.
        func hinted(_ text: String, _ key: SanctuaryPanelKey?) -> String {
            guard !state.touchControls, let key else { return text }
            return "[\(key.label)] \(text)"
        }
        let header = "Gold \(state.runGold)"
        let soldOut = "Sold out"
        let columnGap = 2 * inner
        let offers = Self.rows(inventory: inventory, gold: state.runGold).map { row in
            ShopOffer(row: row, title: hinted(row.title, row.key), price: "\(row.price) gold")
        }
        typealias Button = ShopButton
        func button(_ label: String, _ tag: DisplayActionTag, enabled: Bool = true, needsOfferPage: Bool = false) -> Button {
            Button(label: label, tag: tag, width: max(rowHeight, BitmapFont.textWidth(label) + 2 * padding),
                   enabled: enabled, needsOfferPage: needsOfferPage)
        }
        let buttons: [Button] = [
            button(hinted("Assemble Wand", .assembleWand), .openWandAssembly),
            button(hinted("Edit Wand", .editWand), .enterWandEdit),
            button(hinted("Continue", .continueRun), .exitSanctuary),
        ]
        // The reroll has no key, so its label is plain on every device. Outside
        // the header row, that row is the gold line alone.
        let reroll = button(Self.rerollLabel, .rerollSanctuaryShop,
                            enabled: Self.rerollAvailable(visit, gold: state.runGold), needsOfferPage: true)
        let inHeader = rerollPlace == .header
        let headerHeight = inHeader ? max(lineHeight, rowHeight) : lineHeight
        let headerWidth = BitmapFont.textWidth(header) + (inHeader ? inner + reroll.width : 0)

        // The buttons side by side with half the gap and as much side padding
        // as fits `available`, at least 2; nil when not even that fits.
        func compactRow(_ buttons: [Button], available: Int) -> ButtonRow? {
            for sidePadding in stride(from: provider.outerPadding, through: 2, by: -1) {
                let narrowed = buttons.map { original -> Button in
                    var narrow = original
                    narrow.width = max(rowHeight,
                                       BitmapFont.textWidth(original.label) + 2 * provider.scaled(sidePadding))
                    return narrow
                }
                let compact = ButtonRow(buttons: narrowed, gap: inner / 2, height: rowHeight)
                if compact.width <= available { return compact }
            }
            return nil
        }
        // The reroll joins the first button row with room for it; else all four
        // buttons share one compact row; else it joins the first row that has
        // room once compact; else it takes a row of its own, `ownRowHeight` high.
        func addingReroll(to rows: [ButtonRow], available: Int, ownRowHeight: Int) -> [ButtonRow] {
            for (index, row) in rows.enumerated() {
                let joined = ButtonRow(buttons: row.buttons + [reroll], gap: inner, height: rowHeight)
                if joined.width <= available {
                    var result = rows
                    result[index] = joined
                    return result
                }
            }
            if let compact = compactRow(buttons + [reroll], available: available) { return [compact] }
            for (index, row) in rows.enumerated() {
                if let joined = compactRow(row.buttons + [reroll], available: available) {
                    var result = rows
                    result[index] = joined
                    return result
                }
            }
            return rows + [ButtonRow(buttons: [reroll], gap: inner, height: ownRowHeight)]
        }
        let offerWidth = offers.map {
            BitmapFont.textWidth($0.title) + columnGap + BitmapFont.textWidth($0.price)
        }.max() ?? BitmapFont.textWidth(soldOut)
        let maxPriceWidth = offers.map { BitmapFont.textWidth($0.price) }.max() ?? 0
        let bottom = Self.bottomEdge(height: screenHeight, state: state, provider: provider)

        // One arrangement of the panel within `maxWidth` pixels; a nil
        // `rerollRowHeight` leaves the reroll out of the button rows.
        struct Arrangement {
            let columns: Int
            let offerLines: Int
            let width: Int
            let contentWidth: Int
            let columnWidth: Int
            let columnSeparation: Int
            let height: Int
            let buttonRows: [ButtonRow]
            let offerRowHeight: Int
        }
        func arrange(maxWidth: Int, columns: Int, columnSeparation: Int = columnGap,
                     offerRowHeight: Int = rowHeight, rerollRowHeight: Int? = rowHeight) -> Arrangement {
            // Buttons fill a row while it fits the width, then start the next.
            let available = maxWidth - 2 * inner
            var buttonRows: [ButtonRow] = []
            for button in buttons {
                if let last = buttonRows.last {
                    let longer = ButtonRow(buttons: last.buttons + [button], gap: inner, height: rowHeight)
                    if longer.width <= available {
                        buttonRows[buttonRows.count - 1] = longer
                        continue
                    }
                }
                buttonRows.append(ButtonRow(buttons: [button], gap: inner, height: rowHeight))
            }
            if rerollPlace == .buttonRows, let rerollRowHeight {
                buttonRows = addingReroll(to: buttonRows, available: available, ownRowHeight: rerollRowHeight)
            }
            let buttonsWidth = buttonRows.map(\.width).max() ?? 0
            let offerLines = (offers.count + columns - 1) / columns
            let widest = max(headerWidth, columns * offerWidth + (columns - 1) * columnSeparation, buttonsWidth)
            let width = min(widest + 2 * inner, maxWidth)
            let contentWidth = width - 2 * inner
            let offersHeight = offers.isEmpty ? lineHeight : offerLines * offerRowHeight
            return Arrangement(
                columns: columns, offerLines: offerLines, width: width, contentWidth: contentWidth,
                columnWidth: (contentWidth - (columns - 1) * columnSeparation) / columns,
                columnSeparation: columnSeparation,
                height: inner + headerHeight + offersHeight
                    + buttonRows.map { inner + $0.height }.reduce(0, +) + inner,
                buttonRows: buttonRows, offerRowHeight: offerRowHeight)
        }
        func minimumColumnWidth(titleGlyphs: Int) -> Int {
            max(rowHeight, min(offerWidth, maxPriceWidth + columnGap + titleGlyphs * BitmapFont.glyphWidth))
        }

        // Whether a column cuts no two different titles to the same text.
        func keepsTitlesApart(_ arrangement: Arrangement) -> Bool {
            let shown = Set(offers.map {
                Self.shownTitle($0, columnWidth: arrangement.columnWidth, columnGap: columnGap)
            })
            return shown.count == Set(offers.map { BitmapFont.normalize($0.title) }).count
        }

        // The first placement that clears the player takes the panel. Where only
        // the reroll among the buttons costs that clearance, the placements are
        // tried again with offer rows as low as the 44 pt touch target, then
        // with a row that holds the reroll alone that low too.
        let room = Self.playerScreenRect(width: screenWidth, height: screenHeight)
        let rightEdge = safeLeft + safeWidth - padding
        var placements: [(maxWidth: Int, columnCounts: [Int], clearTop: Int, titleGlyphs: Int, rightAligned: Bool)] = []
        if screenWidth > screenHeight {
            let clusterBottom = provider.scaled(safe.top) + padding
                + HudBar.clusterHeight(state: state, provider: provider)
            placements.append((rightEdge - (room.x + room.width), [1, 2], clusterBottom + padding,
                               Self.readableTitleGlyphs, true))
        }
        placements.append((safeWidth - 2 * padding, [1, 2], room.y + room.height, Self.readableTitleGlyphs, false))
        placements.append((safeWidth - 2 * padding, [2], room.y + room.height, Self.minimumTitleGlyphs, false))
        func clearing(offerRowHeight: Int,
                      rerollRowHeight: Int?) -> (arrangement: Arrangement, rightAligned: Bool)? {
            for placement in placements {
                for columns in placement.columnCounts {
                    let candidate = arrange(maxWidth: placement.maxWidth, columns: columns, columnSeparation: inner,
                                            offerRowHeight: offerRowHeight, rerollRowHeight: rerollRowHeight)
                    if bottom - candidate.height >= placement.clearTop,
                       max(inHeader ? headerWidth : 0, candidate.buttonRows.map(\.width).max() ?? 0)
                           <= candidate.contentWidth,
                       candidate.columnWidth >= minimumColumnWidth(titleGlyphs: placement.titleGlyphs),
                       offerRowHeight == rowHeight || keepsTitlesApart(candidate) {
                        return (candidate, placement.rightAligned)
                    }
                }
            }
            return nil
        }
        let touchRowHeight = min(rowHeight, provider.scaled(max(HUDPanelStyle.lineHeight, state.minimumTouchTarget)))
        var chosen = clearing(offerRowHeight: rowHeight, rerollRowHeight: rowHeight)
        if chosen == nil, rerollPlace == .buttonRows, touchRowHeight < rowHeight,
           clearing(offerRowHeight: rowHeight, rerollRowHeight: nil) != nil {
            chosen = clearing(offerRowHeight: touchRowHeight, rerollRowHeight: rowHeight)
                ?? clearing(offerRowHeight: touchRowHeight, rerollRowHeight: touchRowHeight)
        }
        let arrangement: Arrangement
        let rightAligned: Bool
        if let chosen {
            (arrangement, rightAligned) = chosen
        } else {
            // The offers take the fewest columns, read down the left one first,
            // that keep the panel under the top of the safe area. When that
            // panel covers the wand slot strip or the top-left touch buttons,
            // they take the fewest that clear both with readable titles that
            // stay apart, or else offer rows as low as the touch target, if that
            // clears them. When no count stays under the safe top, one line of
            // columns has its top there: it may then cover the strip and the
            // touch rows, but every offer stays drawn and tappable.
            let fallbackWidth = safeWidth - 2 * padding
            let safeTop = provider.scaled(safe.top)
            let controls = [WandSlotStrip.reservedFrame(state: state, provider: provider, width: screenWidth),
                            TouchControlsComponent.topLeftArea(state: state, provider: provider)].compactMap { $0 }
            func clearsControls(_ candidate: Arrangement) -> Bool {
                let rect = DisplayRect(x: safeLeft + (safeWidth - candidate.width) / 2, y: bottom - candidate.height,
                                       width: candidate.width, height: candidate.height)
                return rect.y >= safeTop && !controls.contains { Self.overlaps(rect, $0) }
            }
            func readable(_ candidate: Arrangement) -> Bool {
                candidate.columnWidth >= minimumColumnWidth(titleGlyphs: Self.readableTitleGlyphs)
                    && keepsTitlesApart(candidate)
            }
            let columnCounts = 1...max(1, offers.count)
            let fitting = columnCounts.map { arrange(maxWidth: fallbackWidth, columns: $0) }
                .filter { bottom - $0.height >= safeTop }
            var fallback = fitting.first ?? arrange(maxWidth: fallbackWidth, columns: columnCounts.upperBound)
            if rerollPlace == .buttonRows, !clearsControls(fallback) {
                let short = (fallback.columns...columnCounts.upperBound).map {
                    arrange(maxWidth: fallbackWidth, columns: $0, offerRowHeight: touchRowHeight)
                }
                fallback = fitting.first { clearsControls($0) && readable($0) }
                    ?? short.first { clearsControls($0) && ($0.columns == fallback.columns || readable($0)) }
                    ?? fallback
            }
            arrangement = fallback
            rightAligned = false
        }
        let panel = DisplayRect(x: rightAligned ? rightEdge - arrangement.width
                                    : safeLeft + (safeWidth - arrangement.width) / 2,
                                y: max(bottom - arrangement.height, provider.scaled(safe.top)),
                                width: arrangement.width, height: arrangement.height)
        let shop = Layout(panel: panel, header: header, offers: offers, offerLines: arrangement.offerLines,
                          contentWidth: arrangement.contentWidth, columnWidth: arrangement.columnWidth,
                          columnSeparation: arrangement.columnSeparation, buttonRows: arrangement.buttonRows,
                          reroll: reroll, rerollPlace: rerollPlace, inner: inner, lineHeight: lineHeight,
                          headerHeight: headerHeight, rowHeight: rowHeight,
                          offerRowHeight: arrangement.offerRowHeight, columnGap: columnGap)
        return (shop, chosen != nil)
    }

    public mutating func renderScaled(into list: inout DisplayList, state: DisplayListState, provider: ScaledFrameProvider) {
        frame = ComponentFrame()
        guard let layout = Self.layout(state: state, provider: provider, width: list.width, height: list.height),
              case .inSanctuary(let visit) = state.sanctuaryState else { return }
        let choice = visit.perkChoice
        let inner = layout.inner
        let lineHeight = layout.lineHeight
        let rowHeight = layout.rowHeight
        let offerRowHeight = layout.offerRowHeight
        let offerLines = layout.offerLines
        let contentWidth = layout.contentWidth
        let columnWidth = layout.columnWidth
        let columnSeparation = layout.columnSeparation

        // Where the perk panel has no room, the shop shows the perk rows in
        // place of the offers until a perk is taken, then names it in the
        // header. The page grows the shop upward when it has fewer offer
        // lines than perks, but never below the top of the safe area.
        let onPerkPage = SanctuaryPerkPanelComponent.placement(
            state: state, provider: provider, width: list.width, height: list.height) == .inShop
        let perkRows = onPerkPage && choice.isOpen ? SanctuaryPerkPanelComponent.perkRows(choice: choice) : []
        var panel = layout.panel
        if perkRows.count * rowHeight > layout.offersHeight {
            let top = provider.scaled(state.safeAreaInsets.top) + provider.scaled(provider.outerPadding)
            let height = panel.height + perkRows.count * rowHeight - layout.offersHeight
            panel = DisplayRect(x: panel.x, y: max(panel.y + panel.height - height, top),
                                width: panel.width, height: height)
        }
        let offersHeight = max(layout.offersHeight, perkRows.count * rowHeight)
        let contentX = panel.x + inner

        var items = HUDPanelStyle.backing(panel)
        func text(_ string: String, x: Int, y: Int, height: Int, color: DisplayColor, bold: Bool = false) {
            items.append(HUDPanelStyle.textItem(string, x: x, y: y, height: height, color: color, bold: bold))
        }
        func draw(_ button: ShopButton, in rect: DisplayRect) {
            // The offers the reroll would replace are not on screen while the perk page shows.
            let active = button.enabled && !(button.needsOfferPage && !perkRows.isEmpty)
            items.append(.strokeRect(rect: rect, color: HUDPanelStyle.border, lineWidth: 1))
            text(button.label, x: rect.x + (rect.width - BitmapFont.textWidth(button.label)) / 2, y: rect.y,
                 height: rect.height, color: active ? HUDPanelStyle.text : HUDPanelStyle.dim, bold: true)
            if active {
                items.append(.hitRegion(rect: rect, actionTag: button.tag))
            }
        }

        var y = panel.y + inner
        var header = layout.header
        let reroll = layout.reroll
        if onPerkPage, let taken = choice.taken {
            header = Self.truncated("\(header), took \(PerkText.name(taken))",
                                    maxWidth: contentWidth - (layout.rerollPlace == .header ? inner + reroll.width : 0))
        }
        text(header, x: contentX, y: y, height: layout.headerHeight, color: HUDPanelStyle.text, bold: true)
        if layout.rerollPlace == .header {
            draw(reroll, in: DisplayRect(x: contentX + contentWidth - reroll.width, y: y,
                                         width: reroll.width, height: layout.headerHeight))
        }
        y += layout.headerHeight
        if !perkRows.isEmpty {
            for (index, row) in perkRows.enumerated() {
                let rect = DisplayRect(x: contentX, y: y + index * rowHeight, width: contentWidth, height: rowHeight)
                items.append(contentsOf: SanctuaryPerkPanelComponent.rowItems(
                    row, rect: rect, touchControls: state.touchControls, lineHeight: lineHeight,
                    columnGap: layout.columnGap))
            }
        } else if layout.offers.isEmpty {
            text("Sold out", x: contentX, y: y, height: lineHeight, color: HUDPanelStyle.dim)
        }
        for (index, offer) in layout.offers.enumerated() where perkRows.isEmpty {
            let color = offer.row.affordable ? HUDPanelStyle.text : HUDPanelStyle.dim
            let priceWidth = BitmapFont.textWidth(offer.price)
            let rowX = contentX + index / offerLines * (columnWidth + columnSeparation)
            let rowY = y + index % offerLines * offerRowHeight
            text(Self.shownTitle(offer, columnWidth: columnWidth, columnGap: layout.columnGap),
                 x: rowX, y: rowY, height: offerRowHeight, color: color)
            text(offer.price, x: rowX + columnWidth - priceWidth, y: rowY, height: offerRowHeight, color: color)
            if offer.row.affordable {
                items.append(.hitRegion(rect: DisplayRect(x: rowX, y: rowY, width: columnWidth, height: offerRowHeight),
                                        actionTag: offer.row.tag))
            }
        }

        y += offersHeight + inner
        for row in layout.buttonRows {
            var x = contentX + (contentWidth - row.width) / 2
            for button in row.buttons {
                draw(button, in: DisplayRect(x: x, y: y, width: button.width, height: row.height))
                x += button.width + row.gap
            }
            y += row.height + inner
        }

        list.append(contentsOf: items)
        frame = ComponentFrame(origin: ComponentPoint(x: panel.x, y: panel.y),
                               size: ComponentSize(width: panel.width, height: panel.height))
    }

    /// The title of `offer` as a column of `columnWidth` pixels draws it, cut
    /// `columnGap` short of its price.
    private static func shownTitle(_ offer: ShopOffer, columnWidth: Int, columnGap: Int) -> String {
        truncated(offer.title, maxWidth: columnWidth - columnGap - BitmapFont.textWidth(offer.price))
    }

    private static func overlaps(_ a: DisplayRect, _ b: DisplayRect) -> Bool {
        a.x < b.x + b.width && b.x < a.x + a.width && a.y < b.y + b.height && b.y < a.y + a.height
    }

    /// `text` in the bitmap font, cut to `maxWidth` pixels and ended with ".."
    /// when it was cut.
    static func truncated(_ text: String, maxWidth: Int) -> String {
        let normalized = BitmapFont.normalize(text)
        if BitmapFont.textWidth(normalized) <= maxWidth { return normalized }
        return String(normalized.prefix(max(0, maxWidth / BitmapFont.glyphWidth - 2))) + ".."
    }
}
