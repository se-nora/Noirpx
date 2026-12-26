/// Builds the wand edit panel display list from a `DisplayListState`.
/// Pure, deterministic, Int-only layout for sanctuary wand spell arrangement.
/// Mirrors `CraftingLayout.swift` pattern.
import Foundation
import SimulationCore

public enum WandEditLayout {
    /// Wand edit panel: wand stats + slot grid with drag sources/drop targets
    /// plus commit/discard buttons. Only rendered when `state.wandEditMode` is true.
    public static func wandEditPanel(width: Int, height: Int, state: DisplayListState) -> DisplayList {
        var list = DisplayList(width: width, height: height)
        guard state.wandEditMode, width > 0, height > 0 else { return list }
        let fs = fontSize(forHeight: height)
        let lh = lineHeight(forFontSize: fs)
        let op = outerPadding(forHeight: height)
        let ip = innerPadding(forHeight: height)

        // Panel dimensions
        let maxWidth = width - 2 * op
        let panelW = min(340, maxWidth)
        let slotSize = max(44, fs * 5)
        let gridH = state.wand.capacity * slotSize + (max(state.wand.capacity - 1, 0)) * 4
        // Title, stats line, slot grid, buttons.
        let panelH = ip + lh + 4 + lh + 4 + gridH + 4 + lh + 8 + ip
        let panelX = (width - panelW) / 2
        let panelY = (height - panelH) / 2
        let panelRect = DisplayRect(x: panelX, y: panelY, width: panelW, height: panelH)
        list.append(.roundRect(rect: panelRect, color: .rgba(0, 0, 0, 220), cornerRadius: 8))
        list.append(.strokeRect(rect: panelRect, color: .rgba(160, 160, 160, 255), lineWidth: 1))
        // Content never draws outside the panel (the stats line is wider than
        // a portrait canvas).
        list.append(.clip(rect: panelRect))

        // Content area
        let contentX = panelX + ip
        var y = panelY + ip

        // Title
        let titleRect = DisplayRect(x: contentX, y: y, width: panelW - 2 * ip, height: lh)
        list.append(.text(rect: titleRect, runs: [DisplayTextRun(text: "Wand Edit", color: .rgba(255, 255, 255, 255), bold: true)], baselineFromTop: 6))
        y += lh + 4

        // Wand stats line
        let perkValues = WandPerkValues(activePerks: state.activePerks)
        let statsText = "CAP:\(state.wand.capacity) CD:\(state.wand.castDelayTicks) RC:\(perkValues.rechargeTicks(state.wand.rechargeTimeTicks)) MANA:\(state.wand.manaMax)/\(state.wand.manaRegenPerTick)/tick SPREAD:\(state.wand.spreadDegrees)deg"
        let statsRect = DisplayRect(x: contentX, y: y, width: min(BitmapFont.textWidth(statsText), panelW - 2 * ip), height: lh)
        list.append(.text(rect: statsRect, runs: [DisplayTextRun(text: statsText, color: .rgba(160, 160, 160, 255))], baselineFromTop: 6))
        y += lh + 4

        // Slot grid (vertical list)
        let slotX = contentX
        for i in 0..<state.wand.capacity {
            let slotY = y + i * (slotSize + 4)
            let slotRect = DisplayRect(x: slotX, y: slotY, width: slotSize, height: slotSize)

            // Slot background
            list.append(.roundRect(rect: slotRect, color: .rgba(40, 40, 40, 255), cornerRadius: 4))
            list.append(.strokeRect(rect: slotRect, color: .rgba(120, 120, 120, 255), lineWidth: 1))
            if state.wandEditSourceSlot == i {
                // Picked move source: outlined until it is dropped on another slot.
                list.append(.strokeRect(rect: slotRect, color: .rgba(255, 215, 0, 255), lineWidth: 2))
            }

            // Slot content (spell swatch or empty)
            let spell: Spell? = i < state.wandEditBuffer.count ? state.wandEditBuffer[i] : nil
            if let spell {
                let matRect = DisplayRect(x: slotX + 2, y: slotY + 2, width: slotSize - 4, height: slotSize - 4)
                let matColor = DisplayColor.material(spell.blueprint.primaryMaterial)
                list.append(.fillRect(rect: matRect, color: matColor))
                // Conditional one-pixel outline for low-contrast swatches against slot background (40,40,40)
                let panelColor = DisplayColor.rgba(40, 40, 40, 255)
                if let outline = DisplayColor.materialSwatchOutline(fill: matColor, against: panelColor) {
                    list.append(.strokeRect(rect: matRect, color: outline, lineWidth: 1))
                }
                // Spell name text below
                let nameRect = DisplayRect(x: contentX + slotSize + 8, y: slotY + 2, width: panelW - slotSize - 16 - ip, height: lh)
                list.append(.text(rect: nameRect, runs: [DisplayTextRun(text: spell.blueprint.name, color: .rgba(255, 255, 255, 255))], baselineFromTop: 6))
            } else {
                let emptyRect = DisplayRect(x: slotX + slotSize / 4, y: slotY + slotSize / 4, width: slotSize / 2, height: slotSize / 2)
                list.append(.roundRect(rect: emptyRect, color: .rgba(100, 100, 100, 80), cornerRadius: 2))
            }

            // Drag source hit region
            list.append(.hitRegion(rect: slotRect, actionTag: .wandSlot(i)))
            // Drop target hit region
            let dropRect = DisplayRect(x: slotX, y: slotY, width: slotSize, height: slotSize)
            list.append(.hitRegion(rect: dropRect, actionTag: .wandDropTarget(i)))
            // Remove button (top-right corner of slot)
            let clearSize = min(12, slotSize / 3)
            let clearRect = DisplayRect(x: slotX + slotSize - clearSize, y: slotY, width: clearSize, height: clearSize)
            list.append(.hitRegion(rect: clearRect, actionTag: .removeWandSpell(i)))
        }
        y += gridH + 4

        // Commit / Discard buttons
        let buttonHeight = lh + 8
        let buttonGap: Int = 8
        let buttons: [(String, DisplayActionTag)] = [
            ("Commit", .commitWandEdit),
            ("Discard", .discardWandEdit),
        ]
        var bx = contentX
        for (title, tag) in buttons {
            let bw = max(60, BitmapFont.textWidth(title) + 16)
            let brect = DisplayRect(x: bx, y: y, width: bw, height: buttonHeight)
            list.append(.roundRect(rect: brect, color: .rgba(60, 120, 60, 255), cornerRadius: 4))
            list.append(.strokeRect(rect: brect, color: .rgba(160, 200, 160, 255), lineWidth: 1))
            let tRect = DisplayRect(x: bx + 8, y: y, width: bw - 16, height: lh)
            list.append(.text(rect: tRect, runs: [DisplayTextRun(text: title, color: .rgba(255, 255, 255, 255))], baselineFromTop: BitmapFont.centeredBaseline(inHeight: buttonHeight)))
            list.append(.hitRegion(rect: brect, actionTag: tag))
            bx += bw + buttonGap
        }
        list.append(.clip(rect: nil))

        return list
    }

    // MARK: - Layout constants

    private static func fontSize(forHeight height: Int) -> Int {
        min(12, max(8, height * 8 / 100))
    }
    private static func lineHeight(forFontSize size: Int) -> Int {
        size * 14 / 12
    }
    private static func outerPadding(forHeight height: Int) -> Int {
        min(16, max(3, height * 5 / 100))
    }
    private static func innerPadding(forHeight height: Int) -> Int {
        min(10, max(2, height * 35 / 1000))
    }
}
