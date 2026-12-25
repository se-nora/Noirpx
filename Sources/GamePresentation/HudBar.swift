import Foundation
import SimulationCore

/// Noita-style floating HUD bar component: health, wand mana, levitation
/// energy, and flask.
///
/// Anchored top-right inside the canvas safe area (`DisplayListState.safeAreaInsets`):
/// the cluster's right edge sits `outerPadding` left of the right inset and its
/// top `outerPadding` below the top inset, so it clears the macOS title bar and
/// the iOS status bar/notch while the world still draws edge to edge.
/// Each row is a label ("HP", "MP", "LV", "FL") left of its bar, vertically centered on
/// it; flask material swatches sit right-aligned under the bars, and the
/// readout under those: `Exit <n>` (`state.cellsToExit`) in the cave; in a
/// streamed run the biome name, or `Sanctuary` inside one, over `Depth <n>`
/// (`state.depth`). The frame covers the labels and the readout. The player's
/// active statuses (`state.playerStatuses`) list right under the four bars as
/// `<Label> <seconds>` entries in their own colors, wrapped at the bar row's
/// width, pushing the swatches, readout and everything below the cluster down.
/// The bar is display-only and registers no hit regions, so
/// clicks and taps over it reach the world (paint, aim, cast). Sizes scale via
/// the ScaledFrameProvider; label text is drawn at native `BitmapFont` size.
/// Drawn whenever the in-game HUD is: no panel toggle hides it, but menu
/// screens (see `isInGameHudContext`) hide it. Scenario playback
/// (`state.sandboxPlayback`) has no player meters, so it draws nothing.
public struct HudBar: UIComponent, Sendable {
    public let id: String = "hudBar"

    /// Frame computed at render time from the provider.
    public var frame: ComponentFrame = ComponentFrame(origin: .zero, size: .zero)

    /// Bar dimensions in logical pixels (before scale).
    private static let barWidth: Int = 80
    private static let barHeight: Int = 6
    private static let barSpacing: Int = 4
    private static let flaskSize: Int = 16
    private static let flaskSpacing: Int = 6

    private static let labels = ["HP", "MP", "LV", "FL"]
    /// Gap above each readout line in logical pixels.
    private static let readoutGap = 4
    /// Status entries on one line are this many glyphs apart.
    private static let statusGapGlyphs = 2
    /// Longest displayed time left; a longer status shows this.
    private static let statusSecondsCap = 99

    public init() {}

    /// The lines under the cluster, top first: `Exit <n>` while the cave has
    /// an exit to reach; else in a streamed run the biome name (`Sanctuary`
    /// inside one) over `Depth <n>` over `Gold <n>`; else none.
    static func readoutLines(state: DisplayListState) -> [String] {
        if let cellsToExit = state.cellsToExit { return ["Exit \(cellsToExit)"] }
        guard state.worldKind == .streamed, let depth = state.depth else { return [] }
        let place = state.inStreamedSanctuary ? "Sanctuary" : state.biomeName
        return [place, depthLabel(depth), "Gold \(state.runGold)"].compactMap { $0 }
    }

    /// The streamed run's readout for `depth` cells below the world's top.
    static func depthLabel(_ depth: Int) -> String {
        "Depth \(depth)"
    }

    /// The name a status shows under.
    static func statusLabel(_ status: CreatureStatus) -> String {
        switch status {
        case .burning: return "Burning"
        case .wet: return "Wet"
        case .frozen: return "Frozen"
        case .poisoned: return "Poisoned"
        case .electrified: return "Electrified"
        case .stunned: return "Stunned"
        case .berserk: return "Berserk"
        }
    }

    /// The color a status entry is drawn in; one per status.
    static func statusColor(_ status: CreatureStatus) -> DisplayColor {
        switch status {
        case .burning: return DisplayColor.rgba(240, 120, 40)
        case .wet: return DisplayColor.rgba(80, 150, 240)
        case .frozen: return DisplayColor.rgba(170, 220, 255)
        case .poisoned: return DisplayColor.rgba(120, 200, 60)
        case .electrified: return DisplayColor.rgba(240, 230, 80)
        case .stunned: return DisplayColor.rgba(220, 220, 220)
        case .berserk: return DisplayColor.rgba(230, 50, 90)
        }
    }

    /// `<Label> <seconds>` with the seconds left rounded up and capped at 99;
    /// the label alone for a status that never expires (`remainingTicks <= 0`).
    static func statusText(_ effect: StatusEffect) -> String {
        let label = statusLabel(effect.status)
        guard effect.remainingTicks > 0 else { return label }
        return "\(label) \(min(statusSecondsCap, (effect.remainingTicks + 59) / 60))"
    }

    /// The statuses in `statuses`, in `CreatureStatus` order, packed greedily
    /// into lines no wider than `maxWidth`: entries sit `statusGapGlyphs` glyphs
    /// apart and an entry is never split, so a lone wider one has a line to itself.
    static func statusLines(_ statuses: StatusSlots, maxWidth: Int) -> [[CreatureStatus]] {
        let gap = statusGapGlyphs * BitmapFont.glyphWidth
        var lines: [[CreatureStatus]] = []
        var lineWidth = 0
        for status in CreatureStatus.allCases {
            guard let effect = statuses[status] else { continue }
            let width = BitmapFont.textWidth(statusText(effect))
            if lines.isEmpty || lineWidth + gap + width > maxWidth {
                lines.append([status])
                lineWidth = width
            } else {
                lines[lines.count - 1].append(status)
                lineWidth += gap + width
            }
        }
        return lines
    }

    /// Width of a bar row: the label, the gap and the bar. The statuses wrap at it.
    static func rowWidth(provider: ScaledFrameProvider) -> Int {
        let labelWidth = labels.map { BitmapFont.textWidth($0) }.max() ?? 0
        return labelWidth + provider.scaled(barSpacing) + provider.scaled(barWidth)
    }

    /// Width of the cluster in list pixels: the widest of a bar row, the flask
    /// swatch row and the readout lines.
    static func clusterWidth(state: DisplayListState, provider: ScaledFrameProvider) -> Int {
        let swatches = state.flaskContents.count
        let swatchRowWidth = swatches == 0
            ? 0 : swatches * provider.scaled(flaskSize) + (swatches - 1) * provider.scaled(flaskSpacing)
        let readoutWidth = readoutLines(state: state).map { BitmapFont.textWidth($0) }.max() ?? 0
        return max(rowWidth(provider: provider), swatchRowWidth, readoutWidth)
    }

    /// Height (display-list pixels) the status lines add to the cluster; 0
    /// with no status. The swatches and readout sit below them.
    static func statusBlockHeight(state: DisplayListState, provider: ScaledFrameProvider) -> Int {
        statusLines(state.playerStatuses, maxWidth: rowWidth(provider: provider)).count
            * (provider.scaled(readoutGap) + BitmapFont.glyphHeight)
    }

    /// Height (display-list pixels) the readout lines add to the cluster; 0
    /// without any. `WandSlotStrip` places itself below them.
    static func readoutRowHeight(state: DisplayListState, provider: ScaledFrameProvider) -> Int {
        readoutLines(state: state).count * (provider.scaled(readoutGap) + BitmapFont.glyphHeight)
    }

    /// Height of the cluster in list pixels: the four bar rows, the status
    /// lines, the flask swatch row when the flask is not empty, and the readout lines.
    static func clusterHeight(state: DisplayListState, provider: ScaledFrameProvider) -> Int {
        let scaledBarSpacing = provider.scaled(barSpacing)
        let rowHeight = max(provider.scaled(barHeight), BitmapFont.glyphHeight)
        let barsHeight = labels.count * rowHeight + (labels.count - 1) * scaledBarSpacing
        let swatchRowHeight = state.flaskContents.isEmpty ? 0 : scaledBarSpacing + provider.scaled(flaskSize)
        return barsHeight + statusBlockHeight(state: state, provider: provider) + swatchRowHeight
            + readoutRowHeight(state: state, provider: provider)
    }

    /// Whether `state` shows the in-game HUD rather than a full-screen menu.
    /// Title, seed entry, settings (also when opened from pause, where
    /// `pauseOpen` stays true), the slot picker and the sandbox list each own
    /// the screen, so the vitals stay hidden. The pause overlay alone and the
    /// death summary keep them.
    static func isInGameHudContext(state: DisplayListState) -> Bool {
        !(state.titleScreen || state.seedEntryOpen || state.settingsOpen
            || state.slotPicker != nil || state.sandboxList != nil)
    }

    public mutating func render(into list: inout DisplayList, state: DisplayListState) {
        renderScaled(into: &list, state: state, provider: .standard)
    }

    public mutating func renderScaled(into list: inout DisplayList, state: DisplayListState, provider: ScaledFrameProvider) {
        guard state.sandboxPlayback == nil, Self.isInGameHudContext(state: state) else {
            frame = ComponentFrame(origin: .zero, size: .zero)
            return
        }
        let outerPadding = provider.scaled(provider.outerPadding)
        let scaledBarWidth = provider.scaled(Self.barWidth)
        let scaledBarHeight = provider.scaled(Self.barHeight)
        let scaledBarSpacing = provider.scaled(Self.barSpacing)
        let scaledFlaskSize = provider.scaled(Self.flaskSize)
        let scaledFlaskSpacing = provider.scaled(Self.flaskSpacing)
        // Insets are canvas pixels; the list is canvas pixels × scale.
        let safeTop = provider.scaled(state.safeAreaInsets.top)
        let safeRight = provider.scaled(state.safeAreaInsets.right)

        // Row geometry: label | gap | bar, each row tall enough for one text line.
        let labelWidth = Self.labels.map { BitmapFont.textWidth($0) }.max() ?? 0
        let labelGap = scaledBarSpacing
        let rowHeight = max(scaledBarHeight, BitmapFont.glyphHeight)
        let rowWidth = Self.rowWidth(provider: provider)
        let barsHeight = Self.labels.count * rowHeight + (Self.labels.count - 1) * scaledBarSpacing

        let swatches = state.flaskContents.sorted { $0.key.rawValue < $1.key.rawValue }
        let swatchRowWidth = swatches.isEmpty
            ? 0 : swatches.count * scaledFlaskSize + (swatches.count - 1) * scaledFlaskSpacing

        let statusLines = Self.statusLines(state.playerStatuses, maxWidth: rowWidth)
        let statusHeight = Self.statusBlockHeight(state: state, provider: provider)

        let readoutLines = Self.readoutLines(state: state)
        let readoutWidths = readoutLines.map { BitmapFont.textWidth($0) }
        let readoutHeight = Self.readoutRowHeight(state: state, provider: provider)

        let totalWidth = Self.clusterWidth(state: state, provider: provider)
        let totalHeight = Self.clusterHeight(state: state, provider: provider)

        // Top-right anchor; a canvas narrower than the cluster keeps its left edge on screen.
        let clusterRight = list.width - safeRight - outerPadding
        let originX = max(0, clusterRight - totalWidth)
        let originY = safeTop + outerPadding
        frame = ComponentFrame(
            origin: ComponentPoint(x: originX, y: originY),
            size: ComponentSize(width: totalWidth, height: totalHeight)
        )
        let rightEdge = originX + totalWidth
        let barX = rightEdge - scaledBarWidth
        let labelX = barX - labelGap - labelWidth

        let totalFluid = state.flaskContents.values.reduce(0, +)
        let rows: [(label: String, value: (current: Int, max: Int)?, color: DisplayColor)] = [
            ("HP", Self.meter(state.health, state.maxHealth), DisplayColor.rgba(200, 40, 40)),
            // MP is the active wand's mana pool; LV the levitation energy.
            ("MP", Self.meter(Int(state.manaPool.current), Int(state.manaPool.maximum)), DisplayColor.rgba(40, 100, 220)),
            ("LV", Self.meter(state.energy, state.maxEnergy), DisplayColor.rgba(150, 110, 230)),
            ("FL", state.flaskCapacity > 0 ? (totalFluid, state.flaskCapacity) : nil, DisplayColor.rgba(100, 180, 60)),
        ]

        // Rows keep fixed slots so a missing meter does not shift the others.
        for (index, row) in rows.enumerated() {
            guard let value = row.value else { continue }
            let rowY = originY + index * (rowHeight + scaledBarSpacing)
            drawBar(
                into: &list,
                rect: DisplayRect(x: barX, y: rowY + (rowHeight - scaledBarHeight) / 2,
                                  width: scaledBarWidth, height: scaledBarHeight),
                current: value.current,
                max: value.max,
                bgColor: DisplayColor.barBg,
                fgColor: row.color
            )
            list.append(.text(
                rect: DisplayRect(x: labelX, y: rowY, width: labelWidth, height: rowHeight),
                runs: [DisplayTextRun(text: row.label, color: DisplayColor.white, bold: true)],
                baselineFromTop: BitmapFont.centeredBaseline(inHeight: rowHeight)
            ))
        }

        // Status entries, right-aligned directly under the bars, one text per line.
        let statusGap = String(repeating: " ", count: Self.statusGapGlyphs)
        var statusY = originY + barsHeight
        for line in statusLines {
            var runs: [DisplayTextRun] = []
            for status in line {
                guard let effect = state.playerStatuses[status] else { continue }
                if !runs.isEmpty { runs.append(DisplayTextRun(text: statusGap, color: DisplayColor.white, bold: true)) }
                runs.append(DisplayTextRun(text: Self.statusText(effect), color: Self.statusColor(status), bold: true))
            }
            let width = runs.reduce(0) { $0 + BitmapFont.textWidth($1.text) }
            statusY += provider.scaled(Self.readoutGap)
            list.append(.text(
                rect: DisplayRect(x: rightEdge - width, y: statusY, width: width, height: BitmapFont.glyphHeight),
                runs: runs,
                baselineFromTop: BitmapFont.centeredBaseline(inHeight: BitmapFont.glyphHeight)
            ))
            statusY += BitmapFont.glyphHeight
        }

        // Flask contents visual (small material swatches), right-aligned under the status lines.
        let flaskY = originY + barsHeight + statusHeight + scaledBarSpacing
        var swatchX = rightEdge - swatchRowWidth
        for (material, count) in swatches {
            let swatchRect = DisplayRect(x: swatchX, y: flaskY, width: scaledFlaskSize, height: scaledFlaskSize)
            list.append(.fillRect(rect: swatchRect, color: DisplayColor.material(material)))
            list.append(.strokeRect(rect: swatchRect, color: DisplayColor.rgba(60, 60, 60), lineWidth: 1))
            if count > 1 {
                list.append(.text(
                    rect: swatchRect,
                    runs: [DisplayTextRun(text: "\(count)", color: DisplayColor.white, bold: true)],
                    baselineFromTop: scaledFlaskSize - 2
                ))
            }
            swatchX += scaledFlaskSize + scaledFlaskSpacing
        }

        var readoutY = originY + totalHeight - readoutHeight
        for (line, width) in zip(readoutLines, readoutWidths) {
            readoutY += provider.scaled(Self.readoutGap)
            list.append(.text(
                rect: DisplayRect(x: rightEdge - width, y: readoutY, width: width, height: BitmapFont.glyphHeight),
                runs: [DisplayTextRun(text: line, color: DisplayColor.white, bold: true)],
                baselineFromTop: BitmapFont.centeredBaseline(inHeight: BitmapFont.glyphHeight)
            ))
            readoutY += BitmapFont.glyphHeight
        }
    }

    private static func meter(_ current: Int?, _ max: Int?) -> (current: Int, max: Int)? {
        guard let current, let max, max > 0 else { return nil }
        return (current, max)
    }

    private func drawBar(
        into list: inout DisplayList,
        rect: DisplayRect,
        current: Int,
        max: Int,
        bgColor: DisplayColor,
        fgColor: DisplayColor
    ) {
        // Background
        list.append(.fillRect(rect: rect, color: bgColor))
        list.append(.strokeRect(rect: rect, color: DisplayColor.rgba(60, 60, 60), lineWidth: 1))

        // Fill
        let fillWidth = Swift.max(0, Swift.min(rect.width, Int(Float(current) / Float(max) * Float(rect.width))))
        if fillWidth > 0 {
            let fillRect = DisplayRect(x: rect.x, y: rect.y, width: fillWidth, height: rect.height)
            list.append(.fillRect(rect: fillRect, color: fgColor))
        }
    }
}
