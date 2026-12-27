import Foundation
import SimulationCore

/// The part chosen for one wand slot, as the assembly panel lists it.
public struct WandAssemblySelector: Equatable, Sendable {
    public let type: WandPartType
    /// nil when no part of this type is carried.
    public let part: WandPart?
    /// 1-based place of `part` among the carried parts of its type; 0 when none.
    public let position: Int
    /// Carried parts of this type.
    public let count: Int
}

/// What Assemble would do with the chosen parts.
public enum WandAssemblyPreview: Equatable, Sendable {
    case ready(WandAssemblyPlan)
    /// No part of these types is carried.
    case missing([WandPartType])
    case refused(WandAssemblyRefusal)
}

/// The content of the wand assembly panel.
public struct WandAssemblyDisplay: Equatable, Sendable {
    /// Core, grip and emitter, in that order.
    public let selectors: [WandAssemblySelector]
    public let currentWand: Wand
    public let preview: WandAssemblyPreview
    /// `selection` repaired against the carried parts: the ids Assemble sends.
    public let selection: [WandPartType: String]

    public init(carried: [WandPart], selection: [WandPartType: String], currentWand: Wand,
                baseSeed: UInt64, fasterManaRegen: Bool) {
        let resolved = WandAssembly.resolved(selection, carried: carried)
        let selectors = WandPartType.allCases.map { type in
            let parts = carried.filter { $0.partType == type }
            let index = parts.firstIndex { $0.partId == resolved[type] }
            return WandAssemblySelector(type: type, part: index.map { parts[$0] },
                                        position: index.map { $0 + 1 } ?? 0, count: parts.count)
        }
        self.selectors = selectors
        self.currentWand = currentWand
        self.selection = resolved
        guard let coreId = resolved[.core], let gripId = resolved[.grip], let emitterId = resolved[.emitter] else {
            preview = .missing(selectors.filter { $0.part == nil }.map(\.type))
            return
        }
        switch WandAssembly.plan(carried: carried, coreId: coreId, gripId: gripId, emitterId: emitterId,
                                 currentWand: currentWand, baseSeed: baseSeed, fasterManaRegen: fasterManaRegen) {
        case .success(let plan): preview = .ready(plan)
        case .failure(let refusal): preview = .refused(refusal)
        }
    }
}

extension WandPartType {
    /// The type as the panel names it; lowercased, its name in action tags.
    var label: String {
        switch self {
        case .core: return "Core"
        case .grip: return "Grip"
        case .emitter: return "Emitter"
        }
    }

    init?(label: String) {
        guard let type = Self.allCases.first(where: { $0.label.lowercased() == label }) else { return nil }
        self = type
    }
}

/// Assembles a new active wand from carried parts: a selector per part type,
/// the current wand's stats beside the new one's, and Assemble and Cancel.
/// It takes the sanctuary panel's place at the bottom of the safe area, in two
/// columns (selectors and buttons, then stats) when both fit the screen's width.
public struct WandAssemblyPanelComponent: UIComponent {
    public let id: String = "wandAssemblyPanel"
    public var frame: ComponentFrame = ComponentFrame()

    public init() {}

    private static let title = "Assemble Wand"
    private static let readyMessage = "Replaces your wand; uses up these 3 parts"

    public static func isShown(for state: DisplayListState) -> Bool {
        state.wandAssembly != nil && SanctuaryPanelComponent.isSanctuaryUncovered(state)
    }

    public mutating func renderScaled(into list: inout DisplayList, state: DisplayListState, provider: ScaledFrameProvider) {
        frame = ComponentFrame()
        guard Self.isShown(for: state), let assembly = state.wandAssembly else { return }
        let padding = provider.scaled(provider.outerPadding)
        let inner = provider.scaled(HUDPanelStyle.innerPadding)
        let lineHeight = provider.scaled(HUDPanelStyle.lineHeight)
        let rowHeight = TouchControlsComponent.buttonSide(state: state, provider: provider)
        let safe = state.safeAreaInsets
        let safeLeft = provider.scaled(safe.left), safeRight = provider.scaled(safe.right)
        let safeWidth = list.width - safeLeft - safeRight
        let columnGap = 2 * inner

        let isReady: Bool
        if case .ready = assembly.preview { isReady = true } else { isReady = false }
        let buttons: [(label: String, tag: DisplayActionTag, enabled: Bool, width: Int)] = [
            ("Assemble", DisplayActionTag.confirmWandAssembly, isReady),
            ("Cancel", DisplayActionTag.cancelWandAssembly, true),
        ].map { label, tag, enabled in
            (label, tag, enabled, max(rowHeight, BitmapFont.textWidth(label) + 2 * padding))
        }
        let buttonsWidth = buttons.map(\.width).reduce(0, +) + inner * (buttons.count - 1)

        let table = Self.statRows(current: assembly.currentWand, preview: assembly.preview,
                                  perkValues: WandPerkValues(activePerks: state.activePerks))
        let statWidth = table.map { BitmapFont.textWidth($0.name) }.max() ?? 0
        let valueWidth = (table.flatMap { [$0.now, $0.new] } + ["255"]).map(BitmapFont.textWidth).max() ?? 0
        let message = Self.message(for: assembly.preview)

        // Values up to 255 wide are reserved and selectors are measured at their
        // last position, so cycling a part does not move a selector out from
        // under the pointer.
        let selectorWidth = assembly.selectors.map {
            BitmapFont.textWidth(Self.label(for: $0, position: $0.count))
        }.max() ?? 0
        let leftWidth = max(BitmapFont.textWidth(Self.title), selectorWidth + 2 * inner, buttonsWidth)
        let rightWidth = max(statWidth + 2 * (columnGap + valueWidth), BitmapFont.textWidth(Self.readyMessage))
        let pairWidth = leftWidth + columnGap + rightWidth + 2 * inner
        let twoColumns = pairWidth <= safeWidth - 2 * padding
        let selectorsHeight = lineHeight + assembly.selectors.count * rowHeight
        let detailsHeight = table.count * lineHeight + inner + lineHeight
        let width = twoColumns ? pairWidth : min(max(leftWidth, rightWidth) + 2 * inner, safeWidth - 2 * padding)
        let height = twoColumns
            ? inner + max(selectorsHeight + inner + rowHeight, detailsHeight) + inner
            : inner + selectorsHeight + inner + detailsHeight + inner + rowHeight + inner
        let bottom = SanctuaryPanelComponent.bottomEdge(height: list.height, state: state, provider: provider)
        let panel = DisplayRect(x: safeLeft + (safeWidth - width) / 2, y: bottom - height,
                                width: width, height: height)
        let contentX = panel.x + inner
        let columnWidth = twoColumns ? leftWidth : width - 2 * inner

        var items = HUDPanelStyle.backing(panel)
        func text(_ string: String, x: Int, y: Int, height: Int, color: DisplayColor, bold: Bool = false) {
            items.append(HUDPanelStyle.textItem(string, x: x, y: y, height: height, color: color, bold: bold))
        }

        var y = panel.y + inner
        text(Self.title, x: contentX, y: y, height: lineHeight, color: HUDPanelStyle.text, bold: true)
        y += lineHeight
        for selector in assembly.selectors {
            let rect = DisplayRect(x: contentX, y: y, width: columnWidth, height: rowHeight)
            items.append(.strokeRect(rect: rect, color: HUDPanelStyle.border, lineWidth: 1))
            text(Self.label(for: selector, position: selector.position), x: contentX + inner, y: y,
                 height: rowHeight, color: selector.part == nil ? HUDPanelStyle.dim : HUDPanelStyle.text)
            if selector.part != nil {
                items.append(.hitRegion(rect: rect, actionTag: .cycleWandAssemblyPart(selector.type)))
            }
            y += rowHeight
        }

        let detailsX = twoColumns ? contentX + leftWidth + columnGap : contentX
        var detailsY = twoColumns ? panel.y + inner : y + inner
        let nowRight = detailsX + statWidth + columnGap + valueWidth
        let newRight = nowRight + columnGap + valueWidth
        for (index, row) in table.enumerated() {
            let color = index == 0 ? HUDPanelStyle.dim : HUDPanelStyle.text
            text(row.name, x: detailsX, y: detailsY, height: lineHeight, color: color)
            text(row.now, x: nowRight - BitmapFont.textWidth(row.now), y: detailsY, height: lineHeight, color: color)
            text(row.new, x: newRight - BitmapFont.textWidth(row.new), y: detailsY, height: lineHeight, color: color)
            detailsY += lineHeight
        }
        detailsY += inner
        text(message, x: detailsX, y: detailsY, height: lineHeight,
             color: isReady ? HUDPanelStyle.text : HUDPanelStyle.error)
        detailsY += lineHeight

        let buttonsY = twoColumns ? y + inner : detailsY + inner
        var x = contentX + (columnWidth - buttonsWidth) / 2
        for button in buttons {
            let rect = DisplayRect(x: x, y: buttonsY, width: button.width, height: rowHeight)
            items.append(.strokeRect(rect: rect, color: HUDPanelStyle.border, lineWidth: 1))
            text(button.label, x: x + (button.width - BitmapFont.textWidth(button.label)) / 2, y: buttonsY,
                 height: rowHeight, color: button.enabled ? HUDPanelStyle.text : HUDPanelStyle.dim, bold: true)
            if button.enabled { items.append(.hitRegion(rect: rect, actionTag: button.tag)) }
            x += button.width + inner
        }

        list.append(contentsOf: items)
        frame = ComponentFrame(origin: ComponentPoint(x: panel.x, y: panel.y),
                               size: ComponentSize(width: panel.width, height: panel.height))
    }

    /// A selector row's text, at `position` among the carried parts of its type.
    private static func label(for selector: WandAssemblySelector, position: Int) -> String {
        guard let part = selector.part else { return "\(selector.type.label)  none carried" }
        return "\(selector.type.label)  Tier \(part.tier + 1)  (\(position)/\(selector.count))"
    }

    /// The stat table, its header first; the New column is "-" unless ready.
    /// Recharge is the effective value (`WandPerkValues.rechargeTicks`).
    private static func statRows(current: Wand, preview: WandAssemblyPreview, perkValues: WandPerkValues)
        -> [(name: String, now: String, new: String)] {
        let stats: [(name: String, value: (Wand) -> Int)] = [
            ("Capacity", { $0.capacity }),
            ("Cast delay", { $0.castDelayTicks }),
            ("Recharge", { perkValues.rechargeTicks($0.rechargeTimeTicks) }),
            ("Mana max", { Int($0.manaMax) }),
            ("Mana regen", { Int($0.manaRegenPerTick) }),
            ("Spread", { $0.spreadDegrees }),
        ]
        var next: Wand?
        if case .ready(let plan) = preview { next = plan.wand }
        return [("Stat", "Now", "New")] + stats.map { stat in
            (stat.name, "\(stat.value(current))", next.map { "\(stat.value($0))" } ?? "-")
        }
    }

    private static func message(for preview: WandAssemblyPreview) -> String {
        switch preview {
        case .ready: return readyMessage
        case .missing(let types): return "Missing: " + types.map { $0.label.lowercased() }.joined(separator: ", ")
        case .refused(.spellOverflow(let spells, let capacity)):
            return "Too many spells: remove \(spells - capacity) in Edit Wand"
        case .refused: return "These parts cannot be assembled"
        }
    }
}
