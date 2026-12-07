import Foundation
import GamePersistence

/// What picking a slot in the slot picker does. Sibling features add cases
/// (for example saving into a slot); the picker's tags and layout are shared.
public enum SlotPickerMode: Equatable, Sendable {
    case load
}

/// The decision `SlotPickerFlow.action` makes for one tapped display action.
public enum SlotPickerAction: Equatable, Sendable {
    /// Open the picker in the given mode.
    case open(SlotPickerMode)
    /// Load the run in this 1-based slot.
    case load(slot: Int)
    /// Close the picker.
    case close
    /// Nothing to do.
    case ignore
}

/// Pure decision rules for the slot picker, kept apart from the host so they
/// are testable without a window.
public enum SlotPickerFlow {
    /// The action for `tag` given the open picker (nil when closed), the current
    /// slot statuses, and whether a run load is already in flight.
    public static func action(
        for tag: DisplayActionTag,
        picker: SlotPickerMode?,
        statuses: [SaveSlotStatus],
        loadPending: Bool
    ) -> SlotPickerAction {
        switch tag {
        case .titleContinue:
            guard !loadPending, picker == nil else { return .ignore }
            return .open(.load)
        case .slotPickerSelect(let slot):
            guard picker == .load, !loadPending,
                  slot >= 1, slot <= statuses.count,
                  case .occupied = statuses[slot - 1] else { return .ignore }
            return .load(slot: slot)
        case .slotPickerClose:
            return picker == nil ? .ignore : .close
        default:
            return .ignore
        }
    }
}

/// Look and text formats of the slot picker.
enum SlotPickerStyle {
    static let cardBackground = DisplayColor.rgba(40, 40, 52, 255)
    static let cardBorder = DisplayColor.rgba(160, 160, 160, 255)
    /// Empty and corrupted cards are not selectable, so they sit back.
    static let inactiveBackground = DisplayColor.rgba(24, 24, 30, 255)
    static let inactiveBorder = DisplayColor.rgba(80, 80, 80, 255)
    static let text = DisplayColor.rgba(255, 255, 255, 255)
    static let detail = DisplayColor.rgba(200, 200, 200, 255)
    static let dim = DisplayColor.rgba(120, 120, 120, 255)
    static let corruptedBadge = DisplayColor.rgba(200, 40, 40, 255)
    static let buttonBackground = DisplayColor.rgba(60, 60, 60, 255)

    /// "yyyy-MM-dd HH:mm" from Gregorian calendar components in `timeZone`
    /// (no locale-dependent formatter).
    static func dateText(_ date: Date, timeZone: TimeZone = .current) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let parts = calendar.dateComponents([.year, .month, .day, .hour, .minute], from: date)
        return String(
            format: "%04d-%02d-%02d %02d:%02d",
            parts.year ?? 0, parts.month ?? 0, parts.day ?? 0, parts.hour ?? 0, parts.minute ?? 0
        )
    }
}

extension HUDLayout {
    /// Padding between a card's edge and its text.
    private static let slotCardPadding = 4
    /// Gap between cards.
    private static let slotCardGap = 4
    /// Gap between the last card and the Close button.
    private static let slotCloseGap = 6
    /// Narrowest card that still lets all three sit side by side.
    private static let slotCardMinColumnWidth = 170

    /// Builds the slot picker: three cards (slot 1 to 3; empty, occupied, or
    /// corrupted) and a Close button, below the title header. Cards sit side by
    /// side when each can be at least 170 px wide, else they stack full width.
    /// Only occupied cards and Close have hit regions. Returns an empty
    /// `DisplayList` unless the title screen shows an open picker.
    /// Pure: takes state in, returns a DisplayList out; never mutates state.
    public static func slotPicker(width: Int, height: Int, state: DisplayListState) -> DisplayList {
        var list = DisplayList(width: width, height: height)
        guard state.titleScreen, state.slotPicker != nil, width > 0, height > 0 else { return list }

        let fs = fontSize(forHeight: height)
        let lh = lineHeight(forFontSize: fs)
        let op = outerPadding(forHeight: height)
        let pad = slotCardPadding
        let gap = slotCardGap
        let slotCount = SaveStore.slotCount

        let cardHeight = 4 * lh + 2 * pad
        let closeHeight = lh + 8
        let closeWidth = max(80, BitmapFont.textWidth("Close") + 24)
        let columnWidth = (width - 2 * op - 2 * gap) / slotCount
        let sideBySide = columnWidth >= slotCardMinColumnWidth
        let cardWidth = sideBySide ? columnWidth : width - 2 * op
        let cardsHeight = sideBySide ? cardHeight : slotCount * cardHeight + (slotCount - 1) * gap
        let needed = cardsHeight + slotCloseGap + closeHeight

        let contentTop = titleHeader(width: width, height: height).contentTop
        let top = max(op, min(contentTop, height - op - needed))
        let rowWidth = sideBySide ? slotCount * cardWidth + (slotCount - 1) * gap : cardWidth
        let left = max(0, (width - rowWidth) / 2)

        func addText(_ text: String, x: Int, y: Int, maxWidth: Int, color: DisplayColor) {
            let fitted = fittedLine(text, maxWidth: maxWidth)
            guard !fitted.isEmpty else { return }
            list.append(.text(
                rect: DisplayRect(x: x, y: y, width: BitmapFont.textWidth(fitted), height: lh),
                runs: [DisplayTextRun(text: fitted, color: color)],
                baselineFromTop: 6
            ))
        }

        for index in 0..<slotCount {
            let status = index < state.saveSlotStatuses.count ? state.saveSlotStatuses[index] : .empty
            let cardX = sideBySide ? left + index * (cardWidth + gap) : left
            let cardY = sideBySide ? top : top + index * (cardHeight + gap)
            let card = DisplayRect(x: cardX, y: cardY, width: cardWidth, height: cardHeight)
            let occupied = status.metadata != nil
            list.append(.roundRect(
                rect: card,
                color: occupied ? SlotPickerStyle.cardBackground : SlotPickerStyle.inactiveBackground,
                cornerRadius: 6
            ))
            list.append(.strokeRect(
                rect: card,
                color: occupied ? SlotPickerStyle.cardBorder : SlotPickerStyle.inactiveBorder,
                lineWidth: 1
            ))

            let innerX = cardX + pad
            let innerWidth = cardWidth - 2 * pad
            let rowY = { (row: Int) in cardY + pad + row * lh }

            // Row 1: "Slot N" left; the save date, or the corrupted badge, right.
            let slotLabel = "Slot \(index + 1)"
            addText(slotLabel, x: innerX, y: rowY(0), maxWidth: innerWidth, color: SlotPickerStyle.text)
            let slotLabelWidth = BitmapFont.textWidth(slotLabel)
            let rightWidth = innerWidth - slotLabelWidth - 6
            switch status {
            case .occupied(let metadata):
                let date = fittedLine(SlotPickerStyle.dateText(metadata.saveDate), maxWidth: rightWidth)
                if !date.isEmpty {
                    addText(date, x: innerX + innerWidth - BitmapFont.textWidth(date), y: rowY(0),
                            maxWidth: rightWidth, color: SlotPickerStyle.detail)
                }
            case .corrupted:
                let badgeText = "Corrupted"
                let badgeWidth = BitmapFont.textWidth(badgeText) + 8
                if badgeWidth <= rightWidth {
                    let badgeX = innerX + innerWidth - badgeWidth
                    list.append(.fillRect(
                        rect: DisplayRect(x: badgeX, y: rowY(0), width: badgeWidth, height: lh),
                        color: SlotPickerStyle.corruptedBadge
                    ))
                    addText(badgeText, x: badgeX + 4, y: rowY(0), maxWidth: badgeWidth - 8, color: SlotPickerStyle.text)
                }
            case .empty:
                break
            }

            // Rows 2-4: run summary (occupied), "Empty" (empty), blank (corrupted).
            switch status {
            case .occupied(let metadata):
                addText("Seed \(metadata.seed)", x: innerX, y: rowY(1), maxWidth: innerWidth, color: SlotPickerStyle.text)
                addText("Level \(metadata.level)  \(metadata.biomeName)  Depth \(metadata.depthY)",
                        x: innerX, y: rowY(2), maxWidth: innerWidth, color: SlotPickerStyle.detail)
                addText("Gold \(metadata.runGold)  Time \(formatPlayTime(metadata.playTimeTicks))",
                        x: innerX, y: rowY(3), maxWidth: innerWidth, color: SlotPickerStyle.detail)
                list.append(.hitRegion(rect: card, actionTag: .slotPickerSelect(index + 1)))
            case .empty:
                addText("Empty", x: innerX, y: rowY(1), maxWidth: innerWidth, color: SlotPickerStyle.dim)
            case .corrupted:
                break
            }
        }

        let closeRect = DisplayRect(
            x: max(0, (width - closeWidth) / 2),
            y: top + cardsHeight + slotCloseGap,
            width: closeWidth,
            height: closeHeight
        )
        list.append(.roundRect(rect: closeRect, color: SlotPickerStyle.buttonBackground, cornerRadius: 6))
        list.append(.strokeRect(rect: closeRect, color: SlotPickerStyle.cardBorder, lineWidth: 1))
        let closeLabelWidth = BitmapFont.textWidth("Close")
        list.append(.text(
            rect: DisplayRect(
                x: closeRect.x + max(0, (closeRect.width - closeLabelWidth) / 2),
                y: closeRect.y,
                width: min(closeLabelWidth, closeRect.width),
                height: closeRect.height
            ),
            runs: [DisplayTextRun(text: "Close", color: SlotPickerStyle.text)],
            baselineFromTop: BitmapFont.centeredBaseline(inHeight: closeRect.height)
        ))
        list.append(.hitRegion(rect: closeRect, actionTag: .slotPickerClose))

        return list
    }
}

/// Renders the slot picker over the title screen using viewport dimensions.
public struct SlotPickerComponent: UIComponent {
    public let id: String = "slotPicker"
    public var frame: ComponentFrame = ComponentFrame(origin: .zero, size: .zero)

    public init() {}

    public mutating func renderScaled(into list: inout DisplayList, state: DisplayListState, provider: ScaledFrameProvider) {
        guard state.titleScreen && state.slotPicker != nil else { return }
        let width = provider.scaled(state.viewportWidth)
        let height = provider.scaled(state.viewportHeight)
        frame = ComponentFrame(
            origin: ComponentPoint(x: 0, y: 0),
            size: ComponentSize(width: width, height: height)
        )
        list.append(contentsOf: HUDLayout.slotPicker(width: width, height: height, state: state).items)
    }
}
