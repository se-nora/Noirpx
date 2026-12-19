import Foundation
import SimulationCore

/// One perk of the sanctuary's free choice as the HUD lists it.
public struct SanctuaryPerkRow: Equatable, Sendable {
    public let perk: PerkType
    public let name: String
    public let effect: String
    /// The perk the player took.
    public let isTaken: Bool
    /// What a click on the row does; nil once a perk is taken.
    public let tag: DisplayActionTag?
    /// nil once a perk is taken.
    public let key: SanctuaryPanelKey?
}

/// Where the sanctuary perk choice is drawn on a screen.
enum SanctuaryPerkPlacement: Equatable, Sendable {
    /// Its own panel under the wand slot strip.
    case belowStrip(DisplayRect)
    /// Its own panel in the place of the wand slot strip, which is not drawn.
    case stripPlace(DisplayRect)
    /// In the shop, which shows the perk rows in place of its offers.
    case inShop

    /// The rect of the choice's own panel; nil for the shop's page.
    var rect: DisplayRect? {
        switch self {
        case .belowStrip(let rect), .stripPlace(let rect): return rect
        case .inShop: return nil
        }
    }
}

/// The sanctuary's free perk choice: a panel at the top left of the safe area,
/// under the wand slot strip, with one two-line row per offered perk (the name
/// and `Free`, then what it does). A click or a take key takes the perk and
/// closes the choice; the panel then reads `Perk taken` with the taken row
/// marked. It stands apart from the shop, which never moves for it. Where it
/// does not fit under the strip it takes the strip's place; where it fits
/// neither without covering the player, the shop, the HUD bar or the touch
/// buttons, it draws nothing and the shop shows the choice itself (see
/// `placement(state:provider:width:height:)`). Shown only where the shop is,
/// for a visit that offers perks.
public struct SanctuaryPerkPanelComponent: UIComponent {
    public let id: String = "sanctuaryPerkPanel"
    public var frame: ComponentFrame = ComponentFrame()

    public init() {}

    /// Glyphs the panel's width holds in a row's effect line.
    static let widthGlyphs = 30

    /// The choice's rows in panel order. While the choice is open each row has
    /// a tag and a key; after a take none has, and the taken row is marked.
    public static func perkRows(choice: SanctuaryPerkChoice) -> [SanctuaryPerkRow] {
        choice.offers.enumerated().map { index, perk in
            SanctuaryPerkRow(
                perk: perk, name: PerkText.name(perk), effect: PerkText.effect(perk),
                isTaken: choice.taken == perk,
                tag: choice.isOpen ? .takeSanctuaryPerk(perk) : nil,
                key: choice.isOpen && SanctuaryPanelKey.keyedPerkRows.contains(index)
                    ? .takePerk(row: index) : nil)
        }
    }

    /// Where the choice of `state` is drawn on a `width` x `height` screen, nil
    /// when the shop is hidden or the visit offers no perks. The first
    /// candidate that is accepted wins:
    /// 1. Below the wand slot strip, one outer padding under it.
    /// 2. In the strip's place, where the strip then draws nothing.
    /// 3. In the shop.
    ///
    /// A candidate is accepted when it ends above the shop's bottom edge, stays
    /// inside the safe width, and clears both the player's screen rect and the
    /// shop. The shop is the one without a perk page, so the placement does not
    /// depend on how tall the page makes it.
    static func placement(state: DisplayListState, provider: ScaledFrameProvider,
                          width: Int, height: Int) -> SanctuaryPerkPlacement? {
        guard case .inSanctuary(let visit) = state.sanctuaryState, !visit.perkChoice.offers.isEmpty,
              let shop = SanctuaryPanelComponent.layout(state: state, provider: provider,
                                                        width: width, height: height) else { return nil }
        let padding = provider.scaled(provider.outerPadding)
        let panelWidth = 4 * shop.inner + widthGlyphs * BitmapFont.glyphWidth
        let panelHeight = 2 * shop.inner + shop.lineHeight + visit.perkChoice.offers.count * shop.rowHeight
        let x = provider.scaled(state.safeAreaInsets.left) + padding
        let room = SanctuaryPanelComponent.playerScreenRect(width: width, height: height)
        let bottom = SanctuaryPanelComponent.bottomEdge(height: height, state: state, provider: provider)
        let right = width - provider.scaled(state.safeAreaInsets.right) - padding
        func accepts(_ rect: DisplayRect) -> Bool {
            rect.y + rect.height <= bottom && rect.x + rect.width <= right
                && !overlaps(rect, room) && !overlaps(rect, shop.panel)
        }
        let belowStrip = DisplayRect(
            x: x, y: WandSlotStrip.bottomEdge(state: state, provider: provider) + padding,
            width: panelWidth, height: panelHeight)
        if accepts(belowStrip) { return .belowStrip(belowStrip) }
        let stripPlace = DisplayRect(
            x: x, y: WandSlotStrip.topEdge(state: state, provider: provider),
            width: panelWidth, height: panelHeight)
        if accepts(stripPlace) { return .stripPlace(stripPlace) }
        return .inShop
    }

    /// Whether the shop of `state` shows the open choice in place of its
    /// offers, on the screen the app draws (the standard provider on the HUD
    /// canvas). The buy keys then have no offer on screen to buy.
    static func shopShowsPerkPage(state: DisplayListState) -> Bool {
        guard case .inSanctuary(let visit) = state.sanctuaryState, visit.perkChoice.isOpen else { return false }
        let size = GameUI.listSize(state: state, scale: 1)
        return placement(state: state, provider: .standard, width: size.width, height: size.height) == .inShop
    }

    /// The items of one perk row in `rect`: the name with its key (except with
    /// touch controls) and `Free` or `Taken` on the right, then the effect in
    /// the dim colour; the taken row is marked, the others are dim once a perk
    /// is taken; an open row is a hit region.
    static func rowItems(_ row: SanctuaryPerkRow, rect: DisplayRect, touchControls: Bool,
                         lineHeight: Int, columnGap: Int) -> [DisplayItem] {
        let open = row.tag != nil
        let status = row.isTaken ? "Taken" : open ? "Free" : ""
        let nameColor = row.isTaken ? HUDPanelStyle.selected : open ? HUDPanelStyle.text : HUDPanelStyle.dim
        let hint = touchControls ? "" : row.key.map { "[\($0.label)] " } ?? ""
        let nameWidth = rect.width - columnGap - BitmapFont.textWidth(status)
        let firstLineY = rect.y + (rect.height - 2 * lineHeight) / 2
        var items: [DisplayItem] = []
        if row.isTaken {
            items.append(.fillRect(rect: rect, color: HUDPanelStyle.selectedRow))
        }
        items.append(HUDPanelStyle.textItem(
            SanctuaryPanelComponent.truncated(hint + row.name, maxWidth: nameWidth),
            x: rect.x, y: firstLineY, height: lineHeight, color: nameColor, bold: row.isTaken))
        if !status.isEmpty {
            items.append(HUDPanelStyle.textItem(
                status, x: rect.x + rect.width - BitmapFont.textWidth(status), y: firstLineY,
                height: lineHeight, color: nameColor, bold: row.isTaken))
        }
        items.append(HUDPanelStyle.textItem(
            SanctuaryPanelComponent.truncated(row.effect, maxWidth: rect.width),
            x: rect.x, y: firstLineY + lineHeight, height: lineHeight, color: HUDPanelStyle.dim))
        if let tag = row.tag {
            items.append(.hitRegion(rect: rect, actionTag: tag))
        }
        return items
    }

    public mutating func renderScaled(into list: inout DisplayList, state: DisplayListState, provider: ScaledFrameProvider) {
        frame = ComponentFrame()
        guard let rect = Self.placement(state: state, provider: provider, width: list.width,
                                        height: list.height)?.rect,
              case .inSanctuary(let visit) = state.sanctuaryState else { return }
        let choice = visit.perkChoice
        let inner = provider.scaled(HUDPanelStyle.innerPadding)
        let lineHeight = provider.scaled(HUDPanelStyle.lineHeight)
        let rowHeight = TouchControlsComponent.buttonSide(state: state, provider: provider)

        var items = HUDPanelStyle.backing(rect)
        items.append(HUDPanelStyle.textItem(
            choice.taken == nil ? "Free perk" : "Perk taken", x: rect.x + inner, y: rect.y + inner,
            height: lineHeight, color: HUDPanelStyle.text, bold: true))
        let firstRowY = rect.y + inner + lineHeight
        for (index, row) in Self.perkRows(choice: choice).enumerated() {
            let rowRect = DisplayRect(x: rect.x + inner, y: firstRowY + index * rowHeight,
                                      width: rect.width - 2 * inner, height: rowHeight)
            items.append(contentsOf: Self.rowItems(row, rect: rowRect, touchControls: state.touchControls,
                                                   lineHeight: lineHeight, columnGap: 2 * inner))
        }
        list.append(contentsOf: items)
        frame = ComponentFrame(origin: ComponentPoint(x: rect.x, y: rect.y),
                               size: ComponentSize(width: rect.width, height: rect.height))
    }

    private static func overlaps(_ a: DisplayRect, _ b: DisplayRect) -> Bool {
        a.x < b.x + b.width && b.x < a.x + a.width && a.y < b.y + b.height && b.y < a.y + a.height
    }
}
