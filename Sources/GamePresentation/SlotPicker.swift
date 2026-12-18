import Foundation
import GamePersistence
import SimulationCore

/// What picking a slot in the slot picker does. Sibling features add cases;
/// the picker's tags and layout are shared.
public enum SlotPickerMode: Equatable, Sendable {
    /// Pick an occupied slot to load its run (title screen).
    case load
    /// Pick any slot to save the current run into it (pause menu).
    case save
}

/// A question asked about one save slot before acting on it. Sibling goals add kinds.
public struct SlotConfirmation: Equatable, Sendable {
    public enum Kind: Equatable, Sendable {
        /// Replace the run already stored in the slot.
        case overwrite
        /// Delete the damaged save in the slot.
        case delete
    }

    public let kind: Kind
    /// 1-based slot number.
    public let slot: Int

    public init(kind: Kind, slot: Int) {
        self.kind = kind
        self.slot = slot
    }
}

/// The decision `SlotPickerFlow.action` makes for one tapped display action.
public enum SlotPickerAction: Equatable, Sendable {
    /// Open the picker in the given mode.
    case open(SlotPickerMode)
    /// Load the run in this 1-based slot.
    case load(slot: Int)
    /// Save the current run into this 1-based slot, then quit to the title.
    case save(slot: Int)
    /// Delete the damaged save in this 1-based slot; the picker stays open.
    case delete(slot: Int)
    /// Show this question over the picker.
    case confirm(SlotConfirmation)
    /// Close the question and keep the picker open.
    case cancelConfirmation
    /// Close the picker.
    case close
    /// Nothing to do.
    case ignore
}

/// Pure decision rules for the slot picker, kept apart from the host so they
/// are testable without a window.
public enum SlotPickerFlow {
    /// Whether the current run may be saved: anywhere but a hardcore run.
    public static func saveAllowed(runModifiers: RunModifiers) -> Bool {
        !runModifiers.contains(.hardcore)
    }

    /// The action for `tag` given the open picker (nil when closed), the open
    /// confirmation (nil when none), the current slot statuses, whether a run
    /// load or save is already in flight, and whether the run may be saved.
    public static func action(
        for tag: DisplayActionTag,
        picker: SlotPickerMode?,
        confirmation: SlotConfirmation? = nil,
        statuses: [SaveSlotStatus],
        loadPending: Bool,
        savePending: Bool = false,
        saveAllowed: Bool = false
    ) -> SlotPickerAction {
        switch tag {
        case .titleContinue:
            guard !loadPending, picker == nil, confirmation == nil else { return .ignore }
            return .open(.load)
        case .pauseSaveQuit:
            guard picker == nil, confirmation == nil, saveAllowed, !savePending else { return .ignore }
            return .open(.save)
        case .slotPickerSelect(let slot):
            switch picker {
            case .load:
                guard !loadPending, confirmation == nil,
                      slot >= 1, slot <= statuses.count,
                      case .occupied = statuses[slot - 1] else { return .ignore }
                return .load(slot: slot)
            case .save:
                guard confirmation == nil, !savePending,
                      slot >= 1, slot <= statuses.count else { return .ignore }
                switch statuses[slot - 1] {
                case .empty:
                    return .save(slot: slot)
                case .occupied, .corrupted:
                    return .confirm(SlotConfirmation(kind: .overwrite, slot: slot))
                }
            case nil:
                return .ignore
            }
        case .slotOverwriteConfirm:
            guard picker == .save, let confirmation, confirmation.kind == .overwrite,
                  !savePending else { return .ignore }
            return .save(slot: confirmation.slot)
        case .slotOverwriteCancel:
            return confirmation == nil ? .ignore : .cancelConfirmation
        case .slotDeleteRequest(let slot):
            guard picker != nil, confirmation == nil, !loadPending, !savePending,
                  slot >= 1, slot <= statuses.count,
                  case .corrupted = statuses[slot - 1] else { return .ignore }
            return .confirm(SlotConfirmation(kind: .delete, slot: slot))
        case .slotDeleteConfirm:
            guard picker != nil, let confirmation, confirmation.kind == .delete,
                  !loadPending, !savePending else { return .ignore }
            return .delete(slot: confirmation.slot)
        case .slotDeleteCancel:
            return confirmation == nil ? .ignore : .cancelConfirmation
        case .slotPickerClose:
            if confirmation != nil { return .cancelConfirmation }
            if picker == .save && savePending { return .ignore }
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
    /// Empty and corrupted cards are not selectable when loading, so they sit back.
    static let inactiveBackground = DisplayColor.rgba(24, 24, 30, 255)
    static let inactiveBorder = DisplayColor.rgba(80, 80, 80, 255)
    static let text = DisplayColor.rgba(255, 255, 255, 255)
    static let detail = DisplayColor.rgba(200, 200, 200, 255)
    static let dim = DisplayColor.rgba(120, 120, 120, 255)
    static let corruptedBadge = DisplayColor.rgba(200, 40, 40, 255)

    /// The "Corrupted" badge for a line of text placed at `textY` with the
    /// usual baseline of 6, so it stays level with its neighbours: the fill
    /// leaves 2 px above and below the glyphs, which start at `textY - 1`.
    static func corruptedBadgeItems(_ label: String, x: Int, textY: Int) -> [DisplayItem] {
        let labelWidth = BitmapFont.textWidth(label)
        let fill = DisplayRect(x: x, y: textY - 3, width: labelWidth + 8, height: BitmapFont.glyphHeight + 4)
        return [
            .fillRect(rect: fill, color: corruptedBadge),
            .text(
                rect: DisplayRect(x: x + 4, y: fill.y, width: labelWidth, height: fill.height),
                runs: [DisplayTextRun(text: label, color: text)],
                baselineFromTop: 9
            ),
        ]
    }
    static let buttonBackground = DisplayColor.rgba(60, 60, 60, 255)
    /// A corrupted card's Delete button.
    static let deleteButton = DisplayColor.rgba(140, 40, 40, 255)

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

    /// The run-summary lines of an occupied slot: seed, then for a Cave Run
    /// level with biome and depth (a run saved in the sanctuary names the
    /// level it leads to instead) and gold with play time, for a streamed run
    /// its kind with depth and biome with play time; then `previewLine` when
    /// the sidecar has one.
    static func summaryLines(_ metadata: SaveSlotMetadata, maxWidth: Int) -> [String] {
        let time = HUDLayout.formatPlayTime(metadata.playTimeTicks)
        let lines: [String]
        switch metadata.runKind {
        case .cave:
            lines = [
                "Seed \(metadata.seed)",
                metadata.sanctuaryNextLevel.map { "Sanctuary  Next level \($0)" }
                    ?? "Level \(metadata.level)  \(metadata.biomeName)  Depth \(metadata.depthY)",
                "Gold \(metadata.runGold)  Time \(time)",
            ]
        case .streamed:
            lines = [
                "Seed \(metadata.seed)",
                "Streamed run  Depth \(metadata.depthY)",
                "\(metadata.biomeName)  Time \(time)",
            ]
        }
        return lines + [previewLine(metadata, maxWidth: maxWidth)].compactMap { $0 }
    }

    /// Health ("HP 73/100") and active wand, each only when the sidecar has it,
    /// normalized to the bitmap font.
    static func previewParts(_ metadata: SaveSlotMetadata) -> [String] {
        [healthText(metadata), wandText(metadata)].compactMap { $0 }
    }

    /// `previewParts` on one line of at most `maxWidth` pixels. Only the spell
    /// name is shortened: the HP figures and the " +N" stay whole, and when
    /// even a shortened name does not fit, the wand is left out. `nil` when the
    /// sidecar has no preview, empty when nothing fits.
    static func previewLine(_ metadata: SaveSlotMetadata, maxWidth: Int) -> String? {
        let health = healthText(metadata)
        let wand = wandText(metadata)
        guard health != nil || wand != nil else { return nil }
        let maxChars = maxWidth / BitmapFont.glyphWidth
        let healthOnly = health.flatMap { $0.count <= maxChars ? $0 : nil } ?? ""
        guard let wand else { return healthOnly }
        let lead = health.map { $0 + "  " } ?? ""
        if lead.count + wand.count <= maxChars { return lead + wand }

        var name = wand[...]
        var suffix = ""
        if let plus = wand.range(of: " +", options: .backwards) {
            let digits = wand[plus.upperBound...]
            if !digits.isEmpty && digits.allSatisfy({ $0.isASCII && $0.isNumber }) {
                name = wand[..<plus.lowerBound]
                suffix = String(wand[plus.lowerBound...])
            }
        }
        let budget = maxChars - lead.count - suffix.count
        guard budget >= 4 else { return healthOnly }
        var cut = name.prefix(budget - 3)
        while cut.last == " " { cut.removeLast() }
        return lead + cut + "..." + suffix
    }

    private static func healthText(_ metadata: SaveSlotMetadata) -> String? {
        guard let health = metadata.health, let maxHealth = metadata.maxHealth else { return nil }
        return BitmapFont.normalize("HP \(health)/\(maxHealth)")
    }

    private static func wandText(_ metadata: SaveSlotMetadata) -> String? {
        guard let summary = metadata.wandSummary, !summary.isEmpty else { return nil }
        return BitmapFont.normalize(summary)
    }
}

/// Where the slot picker's cards and Close button sit on one canvas.
struct SlotPickerFrame: Equatable {
    /// Top of the save-mode header (0 in load mode, which has none).
    let blockTop: Int
    /// Top of the first card row.
    let top: Int
    /// The three card rects, slot 1 to 3.
    let cards: [DisplayRect]
    let close: DisplayRect
    /// Height of one card text row (tightened on short save-mode canvases).
    let rowHeight: Int
}

extension HUDLayout {
    /// Padding between a card's edge and its text.
    private static let slotCardPadding = 4
    /// Gap between cards.
    private static let slotCardGap = 4
    /// Gap between the last card and the Close button, and below the save-mode header.
    private static let slotCloseGap = 6
    /// Narrowest card that still lets all three sit side by side.
    private static let slotCardMinColumnWidth = 170
    /// Text rows on a card.
    private static let slotCardRows = 5
    /// Tallest row pitch of a card.
    private static let slotCardRowPitch = 12
    /// Tightest gap between stacked cards on a short save-mode canvas.
    private static let slotCardMinGap = 2
    /// Tightest card row pitch on a short save-mode canvas.
    private static let slotCardMinRowHeight = 9

    /// Height of one card text row for a canvas line height of `lh`.
    static func slotCardRowHeight(lineHeight lh: Int) -> Int {
        min(lh, slotCardRowPitch)
    }

    /// Whether the slot picker shows in `state`: the load picker over the title
    /// screen, the save picker over the pause overlay (not over the title or
    /// the settings screen).
    static func slotPickerVisible(_ state: DisplayListState) -> Bool {
        switch state.slotPicker {
        case .load: return state.titleScreen
        case .save: return state.pauseOpen && !state.titleScreen && !state.settingsOpen
        case nil: return false
        }
    }

    /// Where the picker's cards and Close button sit on a `width` x `height`
    /// canvas in `state`: the geometry `slotPicker` draws and the confirmation
    /// dialog reads. `nil` unless `slotPickerVisible(state)` and both sizes are
    /// positive.
    static func slotPickerFrame(width: Int, height: Int, state: DisplayListState) -> SlotPickerFrame? {
        guard slotPickerVisible(state), width > 0, height > 0 else { return nil }

        let isSave = state.slotPicker == .save
        let fs = fontSize(forHeight: height)
        let lh = lineHeight(forFontSize: fs)
        let op = outerPadding(forHeight: height)
        let pad = slotCardPadding
        let baseGap = slotCardGap
        let slotCount = SaveStore.slotCount

        let columnWidth = (width - 2 * op - 2 * baseGap) / slotCount
        let sideBySide = columnWidth >= slotCardMinColumnWidth
        let headerHeight = isSave ? lh + slotCloseGap : 0
        let closeHeight = lh + 8

        // Save mode centres header + cards + Close inside the canvas margins.
        // On a canvas too short for that, tighten the gap between stacked
        // cards, then the card row pitch; the header gap never shrinks.
        var gap = baseGap
        var rowHeight = slotCardRowHeight(lineHeight: lh)
        func blockHeight() -> Int {
            let card = slotCardRows * rowHeight + 2 * pad
            let cards = sideBySide ? card : slotCount * card + (slotCount - 1) * gap
            return headerHeight + cards + slotCloseGap + closeHeight
        }
        if isSave {
            let available = height - 2 * op
            while blockHeight() > available, !sideBySide, gap > slotCardMinGap { gap -= 1 }
            while blockHeight() > available, rowHeight > slotCardMinRowHeight { rowHeight -= 1 }
        }

        let cardHeight = slotCardRows * rowHeight + 2 * pad
        let closeWidth = max(80, BitmapFont.textWidth("Close") + 24)
        let cardWidth = sideBySide ? columnWidth : width - 2 * op
        let cardsHeight = sideBySide ? cardHeight : slotCount * cardHeight + (slotCount - 1) * gap
        let needed = cardsHeight + slotCloseGap + closeHeight

        let top: Int
        let blockTop: Int
        if isSave {
            blockTop = max(op, (height - (headerHeight + needed)) / 2)
            top = blockTop + headerHeight
        } else {
            let contentTop = titleHeader(width: width, height: height).contentTop
            blockTop = 0
            top = max(op, min(contentTop, height - op - needed))
        }
        let rowWidth = sideBySide ? slotCount * cardWidth + (slotCount - 1) * gap : cardWidth
        let left = max(0, (width - rowWidth) / 2)

        let cards = (0..<slotCount).map { index in
            DisplayRect(
                x: sideBySide ? left + index * (cardWidth + gap) : left,
                y: sideBySide ? top : top + index * (cardHeight + gap),
                width: cardWidth,
                height: cardHeight
            )
        }
        let close = DisplayRect(
            x: max(0, (width - closeWidth) / 2),
            y: top + cardsHeight + slotCloseGap,
            width: closeWidth,
            height: closeHeight
        )
        return SlotPickerFrame(blockTop: blockTop, top: top, cards: cards, close: close, rowHeight: rowHeight)
    }

    /// The Delete button of a corrupted `card` on a canvas `height` px tall:
    /// bottom-right, in the card's blank rows below the badge. At least
    /// `minimumTouchTarget` tall and wide where the card has room; on tiny
    /// canvases it may be smaller.
    static func slotDeleteButtonRect(card: DisplayRect, height: Int, minimumTouchTarget: Int) -> DisplayRect {
        let lh = lineHeight(forFontSize: fontSize(forHeight: height))
        let pad = slotCardPadding
        let buttonHeight = min(max(minimumTouchTarget, lh + 8), card.height - pad - lh - 2)
        let buttonWidth = min(card.width - 2 * pad, max(minimumTouchTarget, BitmapFont.textWidth("Delete") + 16))
        return DisplayRect(
            x: card.x + card.width - pad - buttonWidth,
            y: card.y + card.height - 1 - buttonHeight,
            width: buttonWidth,
            height: buttonHeight
        )
    }

    /// Builds the slot picker: three cards (slot 1 to 3; empty, occupied, or
    /// corrupted) and a Close button. Cards sit side by side when each can be
    /// at least 170 px wide, else they stack full width. Corrupted cards also
    /// carry a Delete button.
    ///
    /// Load mode (title screen) sits below the title header; only occupied
    /// cards, corrupted cards' Delete buttons, and Close have hit regions. Save mode (pause menu) puts a
    /// "Choose a slot to save" header above the cards (replaced by `statusError`
    /// after a failed delete), centres the block over the pause overlay's dim scrim
    /// (the picker adds a full-screen `.hudPanel` region that swallows taps),
    /// and makes every card selectable. While `state.slotConfirmation` is open the
    /// picker draws but adds no hit regions of its own.
    /// Returns an empty `DisplayList` unless `slotPickerVisible(state)`.
    /// Pure: takes state in, returns a DisplayList out; never mutates state.
    public static func slotPicker(width: Int, height: Int, state: DisplayListState) -> DisplayList {
        var list = DisplayList(width: width, height: height)
        guard let frame = slotPickerFrame(width: width, height: height, state: state) else { return list }

        let isSave = state.slotPicker == .save
        let live = state.slotConfirmation == nil
        let fs = fontSize(forHeight: height)
        let lh = lineHeight(forFontSize: fs)
        let op = outerPadding(forHeight: height)
        let pad = slotCardPadding
        let slotCount = SaveStore.slotCount
        let rowHeight = frame.rowHeight

        func addText(_ text: String, x: Int, y: Int, height: Int, maxWidth: Int, color: DisplayColor) {
            let fitted = fittedLine(text, maxWidth: maxWidth)
            guard !fitted.isEmpty else { return }
            list.append(.text(
                rect: DisplayRect(x: x, y: y, width: BitmapFont.textWidth(fitted), height: height),
                runs: [DisplayTextRun(text: fitted, color: color)],
                baselineFromTop: 6
            ))
        }

        if isSave {
            // The pause overlay beneath supplies the one dim scrim.
            if live {
                list.append(.hitRegion(
                    rect: DisplayRect(x: 0, y: 0, width: width, height: height),
                    actionTag: .hudPanel
                ))
            }
            // A failed delete keeps the picker open: its message takes the
            // header line (same height, so the frame is unchanged). Opening the
            // picker clears any older error.
            let failure = state.statusError.flatMap { $0.isEmpty ? nil : $0 }
            let header = fittedLine(failure ?? "Choose a slot to save", maxWidth: width - 2 * op)
            addText(header, x: max(0, (width - BitmapFont.textWidth(header)) / 2), y: frame.blockTop,
                    height: lh, maxWidth: width - 2 * op,
                    color: failure == nil ? SlotPickerStyle.text : HUDPanelStyle.error)
        }

        for index in 0..<slotCount {
            let status = index < state.saveSlotStatuses.count ? state.saveSlotStatuses[index] : .empty
            let card = frame.cards[index]
            let cardX = card.x
            let cardY = card.y
            let cardWidth = card.width
            let active = isSave || status.metadata != nil
            list.append(.roundRect(
                rect: card,
                color: active ? SlotPickerStyle.cardBackground : SlotPickerStyle.inactiveBackground,
                cornerRadius: 6
            ))
            list.append(.strokeRect(
                rect: card,
                color: active ? SlotPickerStyle.cardBorder : SlotPickerStyle.inactiveBorder,
                lineWidth: 1
            ))

            let innerX = cardX + pad
            let innerWidth = cardWidth - 2 * pad
            let rowY = { (row: Int) in cardY + pad + row * rowHeight }

            // Row 1: "Slot N" left; the save date, or the corrupted badge, right.
            let slotLabel = "Slot \(index + 1)"
            addText(slotLabel, x: innerX, y: rowY(0), height: rowHeight, maxWidth: innerWidth,
                    color: SlotPickerStyle.text)
            let slotLabelWidth = BitmapFont.textWidth(slotLabel)
            let rightWidth = innerWidth - slotLabelWidth - 6
            switch status {
            case .occupied(let metadata):
                let date = fittedLine(SlotPickerStyle.dateText(metadata.saveDate), maxWidth: rightWidth)
                if !date.isEmpty {
                    addText(date, x: innerX + innerWidth - BitmapFont.textWidth(date), y: rowY(0),
                            height: rowHeight, maxWidth: rightWidth, color: SlotPickerStyle.detail)
                }
            case .corrupted:
                let badgeText = "Corrupted"
                let badgeWidth = BitmapFont.textWidth(badgeText) + 8
                if badgeWidth <= rightWidth {
                    let badgeX = innerX + innerWidth - badgeWidth
                    list.append(contentsOf: SlotPickerStyle.corruptedBadgeItems(
                        badgeText, x: badgeX, textY: rowY(0)
                    ))
                }
            case .empty:
                break
            }

            // Rows 2-5: run summary and preview (occupied), "Empty" (empty), blank (corrupted).
            switch status {
            case .occupied(let metadata):
                for (offset, line) in SlotPickerStyle.summaryLines(metadata, maxWidth: innerWidth).enumerated() {
                    addText(line, x: innerX, y: rowY(offset + 1), height: rowHeight, maxWidth: innerWidth,
                            color: offset == 0 ? SlotPickerStyle.text : SlotPickerStyle.detail)
                }
            case .empty:
                addText("Empty", x: innerX, y: rowY(1), height: rowHeight, maxWidth: innerWidth,
                        color: isSave ? SlotPickerStyle.detail : SlotPickerStyle.dim)
            case .corrupted:
                break
            }
            if live && (isSave || status.metadata != nil) {
                list.append(.hitRegion(rect: card, actionTag: .slotPickerSelect(index + 1)))
            }

            if case .corrupted = status {
                let deleteRect = slotDeleteButtonRect(
                    card: card, height: height, minimumTouchTarget: state.minimumTouchTarget
                )
                list.append(.fillRect(rect: deleteRect, color: SlotPickerStyle.deleteButton))
                list.append(.strokeRect(rect: deleteRect, color: SlotPickerStyle.cardBorder, lineWidth: 1))
                let deleteLabel = fittedLine("Delete", maxWidth: max(0, deleteRect.width - 8))
                if !deleteLabel.isEmpty {
                    let labelWidth = BitmapFont.textWidth(deleteLabel)
                    list.append(.text(
                        rect: DisplayRect(
                            x: deleteRect.x + max(0, (deleteRect.width - labelWidth) / 2),
                            y: deleteRect.y,
                            width: min(labelWidth, deleteRect.width),
                            height: deleteRect.height
                        ),
                        runs: [DisplayTextRun(text: deleteLabel, color: SlotPickerStyle.text)],
                        baselineFromTop: BitmapFont.centeredBaseline(inHeight: deleteRect.height)
                    ))
                }
                if live {
                    list.append(.hitRegion(rect: deleteRect, actionTag: .slotDeleteRequest(index + 1)))
                }
            }
        }

        let closeRect = frame.close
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
        if live {
            list.append(.hitRegion(rect: closeRect, actionTag: .slotPickerClose))
        }

        return list
    }
}

/// Renders the slot picker (over the title screen or the pause overlay) using viewport dimensions.
public struct SlotPickerComponent: UIComponent {
    public let id: String = "slotPicker"
    public var frame: ComponentFrame = ComponentFrame(origin: .zero, size: .zero)

    public init() {}

    public mutating func renderScaled(into list: inout DisplayList, state: DisplayListState, provider: ScaledFrameProvider) {
        guard HUDLayout.slotPickerVisible(state) else { return }
        let width = provider.scaled(state.viewportWidth)
        let height = provider.scaled(state.viewportHeight)
        frame = ComponentFrame(
            origin: ComponentPoint(x: 0, y: 0),
            size: ComponentSize(width: width, height: height)
        )
        list.append(contentsOf: HUDLayout.slotPicker(width: width, height: height, state: state).items)
    }
}
