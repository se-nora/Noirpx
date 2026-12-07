import Foundation
import GamePersistence

extension HUDLayout {
    /// Padding between the dialog panel's edge and its content.
    private static let confirmPadding = 8
    /// Gap between the dialog's title, body, and button row.
    private static let confirmGap = 6
    /// Gap between the two dialog buttons.
    private static let confirmButtonGap = 8
    /// Background of the button that goes ahead with a destructive question.
    private static let confirmDestructiveBackground = DisplayColor.rgba(140, 40, 40, 255)

    /// Whether two rects share area (touching edges do not count).
    private static func strictlyOverlaps(_ a: DisplayRect, _ b: DisplayRect) -> Bool {
        a.x < b.x + b.width && b.x < a.x + a.width
            && a.y < b.y + b.height && b.y < a.y + a.height
    }

    /// What a confirmation kind asks: the title, the confirm button, and its tag.
    private static func confirmTexts(
        for confirmation: SlotConfirmation
    ) -> (title: String, confirmLabel: String, confirmTag: DisplayActionTag, cancelTag: DisplayActionTag) {
        switch confirmation.kind {
        case .overwrite:
            return ("Overwrite Slot \(confirmation.slot)?", "Overwrite", .slotOverwriteConfirm, .slotOverwriteCancel)
        case .delete:
            return ("Delete Slot \(confirmation.slot)?", "Delete", .slotDeleteConfirm, .slotDeleteCancel)
        }
    }

    /// Builds the slot confirmation dialog: a dim scrim with a full-screen
    /// `.hudPanel` region that swallows taps, then a centred panel with the
    /// question's title, what is stored in the slot, and Cancel (left) and the
    /// confirm button (right). A delete question swaps the two buttons when the
    /// right-hand one would sit over the card's own Delete button. Tags:
    /// `.hudPanel`, then cancel, then confirm.
    /// Returns an empty `DisplayList` unless `state.slotConfirmation` is open
    /// over a visible slot picker.
    /// Pure: takes state in, returns a DisplayList out; never mutates state.
    public static func slotConfirmDialog(width: Int, height: Int, state: DisplayListState) -> DisplayList {
        var list = DisplayList(width: width, height: height)
        guard let confirmation = state.slotConfirmation, slotPickerVisible(state),
              width > 0, height > 0 else { return list }

        let fs = fontSize(forHeight: height)
        let lh = lineHeight(forFontSize: fs)
        let op = outerPadding(forHeight: height)
        let pad = confirmPadding
        let gap = confirmGap
        let texts = confirmTexts(for: confirmation)

        let index = confirmation.slot - 1
        let status = index >= 0 && index < state.saveSlotStatuses.count ? state.saveSlotStatuses[index] : .empty
        let bodyLineCount: Int
        switch status {
        case .occupied(let metadata): bodyLineCount = 1 + SlotPickerStyle.summaryLines(metadata).count
        case .corrupted, .empty: bodyLineCount = 1
        }

        let panelW = max(0, min(360, width - 2 * op))
        var buttonH = max(state.minimumTouchTarget, lh + 8)
        func panelHeight(_ buttonHeight: Int) -> Int {
            2 * pad + lh + gap + bodyLineCount * lh + gap + buttonHeight
        }
        if panelHeight(buttonH) > height - 2 * op { buttonH = lh + 8 }
        let panelH = panelHeight(buttonH)
        let panelX = max(0, (width - panelW) / 2)
        let panelY = max(0, (height - panelH) / 2)
        let panelRect = DisplayRect(x: panelX, y: panelY, width: panelW, height: panelH)

        func addText(_ text: String, x: Int, y: Int, maxWidth: Int, color: DisplayColor, bold: Bool = false) {
            let fitted = fittedLine(text, maxWidth: maxWidth)
            guard !fitted.isEmpty else { return }
            list.append(.text(
                rect: DisplayRect(x: x, y: y, width: BitmapFont.textWidth(fitted), height: lh),
                runs: [DisplayTextRun(text: fitted, color: color, bold: bold)],
                baselineFromTop: 6
            ))
        }

        list.append(.fillRect(
            rect: DisplayRect(x: 0, y: 0, width: width, height: height),
            color: .rgba(0, 0, 0, 160)
        ))
        list.append(.hitRegion(rect: DisplayRect(x: 0, y: 0, width: width, height: height), actionTag: .hudPanel))
        list.append(.roundRect(rect: panelRect, color: .rgba(0, 0, 0, 220), cornerRadius: 8))
        list.append(.strokeRect(rect: panelRect, color: SlotPickerStyle.cardBorder, lineWidth: 1))

        let innerX = panelX + pad
        let innerWidth = max(0, panelW - 2 * pad)
        var y = panelY + pad

        addText(texts.title, x: innerX, y: y, maxWidth: innerWidth, color: SlotPickerStyle.text, bold: true)
        y += lh + gap

        switch status {
        case .occupied(let metadata):
            addText("Saved \(SlotPickerStyle.dateText(metadata.saveDate))", x: innerX, y: y,
                    maxWidth: innerWidth, color: SlotPickerStyle.detail)
            for (offset, line) in SlotPickerStyle.summaryLines(metadata).enumerated() {
                addText(line, x: innerX, y: y + (offset + 1) * lh, maxWidth: innerWidth, color: SlotPickerStyle.detail)
            }
        case .corrupted:
            let badgeText = fittedLine("Corrupted", maxWidth: max(0, innerWidth - 8))
            if !badgeText.isEmpty {
                let badgeWidth = BitmapFont.textWidth(badgeText) + 8
                list.append(.fillRect(
                    rect: DisplayRect(x: innerX, y: y, width: badgeWidth, height: lh),
                    color: SlotPickerStyle.corruptedBadge
                ))
                addText(badgeText, x: innerX + 4, y: y, maxWidth: badgeWidth - 8, color: SlotPickerStyle.text)
            }
        case .empty:
            addText("Empty", x: innerX, y: y, maxWidth: innerWidth, color: SlotPickerStyle.detail)
        }
        y = panelY + panelH - pad - buttonH

        let buttonW = max(0, (innerWidth - confirmButtonGap) / 2)
        var cancelRect = DisplayRect(x: innerX, y: y, width: buttonW, height: buttonH)
        var confirmRect = DisplayRect(x: innerX + buttonW + confirmButtonGap, y: y, width: buttonW, height: buttonH)
        if confirmation.kind == .delete,
           let cards = slotPickerFrame(width: width, height: height, state: state)?.cards,
           cards.indices.contains(index) {
            // Keep the dialog's confirm button off the card's Delete button
            // underneath it: a tap meant for one must not land on the other.
            let cardDelete = slotDeleteButtonRect(
                card: cards[index], height: height, minimumTouchTarget: state.minimumTouchTarget
            )
            if strictlyOverlaps(confirmRect, cardDelete) {
                swap(&cancelRect, &confirmRect)
            }
        }

        func addButton(_ rect: DisplayRect, label: String, background: DisplayColor, tag: DisplayActionTag) {
            list.append(.roundRect(rect: rect, color: background, cornerRadius: 6))
            list.append(.strokeRect(rect: rect, color: SlotPickerStyle.cardBorder, lineWidth: 1))
            let fitted = fittedLine(label, maxWidth: max(0, rect.width - 8))
            if !fitted.isEmpty {
                let labelWidth = BitmapFont.textWidth(fitted)
                list.append(.text(
                    rect: DisplayRect(
                        x: rect.x + max(0, (rect.width - labelWidth) / 2),
                        y: rect.y,
                        width: min(labelWidth, rect.width),
                        height: rect.height
                    ),
                    runs: [DisplayTextRun(text: fitted, color: SlotPickerStyle.text)],
                    baselineFromTop: BitmapFont.centeredBaseline(inHeight: rect.height)
                ))
            }
            list.append(.hitRegion(rect: rect, actionTag: tag))
        }
        addButton(cancelRect, label: "Cancel", background: SlotPickerStyle.buttonBackground, tag: texts.cancelTag)
        addButton(confirmRect, label: texts.confirmLabel, background: confirmDestructiveBackground, tag: texts.confirmTag)

        return list
    }
}

/// Renders the slot confirmation dialog over the save-mode slot picker using viewport dimensions.
public struct SlotConfirmDialogComponent: UIComponent {
    public let id: String = "slotConfirmDialog"
    public var frame: ComponentFrame = ComponentFrame(origin: .zero, size: .zero)

    public init() {}

    public mutating func renderScaled(into list: inout DisplayList, state: DisplayListState, provider: ScaledFrameProvider) {
        guard state.slotConfirmation != nil, HUDLayout.slotPickerVisible(state) else { return }
        let width = provider.scaled(state.viewportWidth)
        let height = provider.scaled(state.viewportHeight)
        frame = ComponentFrame(
            origin: ComponentPoint(x: 0, y: 0),
            size: ComponentSize(width: width, height: height)
        )
        list.append(contentsOf: HUDLayout.slotConfirmDialog(width: width, height: height, state: state).items)
    }
}
