/// Builds the main HUD display list from a `DisplayListState`.
/// Pure, deterministic, Int-only layout. Reuses `HostLayout` constants scaled by height
/// to match the legacy HeadlessHUD visual content.
/// Appends in fixed order: panel bg → text lines top-down → wand slots + mana →
/// palette bar (Erase first, then discovered sorted by rawValue) → buttons →
/// status lines → overlays (stats, help, crafting).
import Foundation
import SimulationCore

public enum HUDLayout {
    // MARK: - Public layout API

    /// Panel background only (rounded rect). gameUI builds on this and appends
    /// text, wand/mana, pill, palette, and buttons below it.
    public static func hudPanel(width: Int, height: Int, state: DisplayListState) -> DisplayList {
        var list = DisplayList(width: width, height: height)
        guard state.hudVisible, width > 0, height > 0 else { return list }

        let fs = fontSize(forHeight: height)
        let lh = lineHeight(forFontSize: fs)
        let op = outerPadding(forHeight: height)
        let ip = innerPadding(forHeight: height)
        let pw = panelWidth(forWidth: width, height: height)
        let panelX = op
        let panelTop = op

        let pillHeight = lh + 12
        let pillBottomMargin = max(2, fs * 35 / 100)
        let bottomReserved = pillHeight + pillBottomMargin
        let maxPanelHeight = max(0, height - 2 * panelTop - bottomReserved)

        // Count lines to size the panel (same line set as gameUI).
        var lines: [HUDLine] = []
        lines.append(HUDLine(text: "NOIRPX v\(state.version)", bold: true))
        lines.append(HUDLine(text: state.worldKind == .cave ? "CAVE RUN" : "BEACON RUN", bold: true))
        lines.append(HUDLine(text: "Seed \(state.seed)"))
        lines.append(HUDLine(text: "Size \(state.worldWidth)×\(state.worldHeight)"))
        if let pos = state.position {
            lines.append(HUDLine(text: "Pos (\(pos.x), \(pos.y))"))
        }
        lines.append(HUDLine(text: "Tick \(state.tick)"))
        if let depth = state.depth {
            lines.append(HUDLine(text: "Depth \(depth)"))
        }
        lines.append(contentsOf: statusLines(state: state))
        lines.append(buildWandLine(state: state, fs: fs))
        lines.append(buildManaLine(state: state))
        if let fps = state.framesPerSecond, let chunks = state.renderedChunks {
            lines.append(HUDLine(text: "FPS: \(Self.formatFPS(fps))  Chunks: \(chunks)"))
        }
        if let err = state.errorMessage {
            lines.append(HUDLine(text: err, color: .rgba(255, 165, 0)))
        }

        let maxLines = max(1, (maxPanelHeight - 2 * (op + ip)) / lh)
        let shownLines = Array(lines.prefix(maxLines))
        let panelHeight = min(maxPanelHeight, shownLines.count * lh + 2 * (op + ip))

        let panelRect = DisplayRect(x: panelX, y: panelTop, width: pw, height: panelHeight)
        list.append(.roundRect(rect: panelRect, color: .rgba(0, 0, 0, 190), cornerRadius: 8))
        return list
    }

    public static func gameUI(width: Int, height: Int, state: DisplayListState) -> DisplayList {
        var list = DisplayList(width: width, height: height)
        guard state.hudVisible, width > 0, height > 0 else { return list }

        let fs = fontSize(forHeight: height)
        let lh = lineHeight(forFontSize: fs)
        let op = outerPadding(forHeight: height)
        let ip = innerPadding(forHeight: height)
        let pw = panelWidth(forWidth: width, height: height)
        let panelX = op
        let panelTop = op
        let contentX = panelX + op + ip
        let contentTop = panelTop + op + ip
        let contentInset = 2 * (op + ip)

        let pillHeight = lh + 12
        let pillBottomMargin = max(2, fs * 35 / 100)
        let bottomReserved = pillHeight + pillBottomMargin
        let maxPanelHeight = max(0, height - 2 * panelTop - bottomReserved)

        // SANCTUARY MODE: render sanctuary shop instead of normal HUD
        if state.inSanctuary, let inventory = state.sanctuaryShopInventory {
            return sanctuaryShopUI(width: width, height: height, state: state, inventory: inventory, fs: fs, lh: lh, op: op, ip: ip, pw: pw, panelX: panelX, panelTop: panelTop, contentX: contentX, contentTop: contentTop, contentInset: contentInset, maxPanelHeight: maxPanelHeight)
        }

        // ---- Build text lines ----
        var lines: [HUDLine] = []
        lines.append(HUDLine(text: "NOIRPX v\(state.version)", bold: true))
        lines.append(HUDLine(text: state.worldKind == .cave ? "CAVE RUN" : "BEACON RUN", bold: true))
        lines.append(HUDLine(text: "Seed \(state.seed)"))
        lines.append(HUDLine(text: "Size \(state.worldWidth)×\(state.worldHeight)"))
        if let pos = state.position {
            lines.append(HUDLine(text: "Pos (\(pos.x), \(pos.y))"))
        }
        lines.append(HUDLine(text: "Tick \(state.tick)"))
        if let level = state.level, let biomeName = state.biomeName {
            lines.append(HUDLine(text: "Level \(level) • \(biomeName)"))
        }
        if let depth = state.depth {
            lines.append(HUDLine(text: "Depth \(depth)"))
        }
        lines.append(HUDLine(text: "Gold \(state.runGold)"))
        // Outcome / objective
        lines.append(contentsOf: statusLines(state: state))
        lines.append(buildWandLine(state: state, fs: fs))
        lines.append(buildManaLine(state: state))
        // Flask (cave only)
        if state.worldKind == .cave, state.flaskCapacity > 0 {
            let total = state.flaskContents.values.reduce(0, +)
            var parts = ["Flask \(total)/\(state.flaskCapacity)"]
            for (mat, count) in state.flaskContents.sorted(by: { $0.key.rawValue < $1.key.rawValue }) {
                parts.append("\(mat.wandName) \(count)")
            }
            lines.append(HUDLine(text: parts.joined(separator: " ")))
        }
        // FPS / chunks
        if let fps = state.framesPerSecond, let chunks = state.renderedChunks {
            lines.append(HUDLine(text: "FPS: \(Self.formatFPS(fps))  Chunks: \(chunks)"))
        }
        // Error
        if let err = state.errorMessage {
            lines.append(HUDLine(text: err, color: .rgba(255, 165, 0)))
        }

        let maxLines = max(1, (maxPanelHeight - contentInset) / lh)
        let shownLines = Array(lines.prefix(maxLines))
        let panelHeight = min(maxPanelHeight, shownLines.count * lh + contentInset)

        // ---- Panel background ----
        let panelRect = DisplayRect(x: panelX, y: panelTop, width: pw, height: panelHeight)
        list.append(.roundRect(rect: panelRect, color: .rgba(0, 0, 0, 190), cornerRadius: 8))

        // ---- Text lines (clipped to panel) ----
        list.append(.clip(rect: panelRect))
        var lineTop = contentTop
        var wandSlotRects: [DisplayRect] = []
        for line in shownLines {
            let tw = line.totalWidth
            let textRect = DisplayRect(x: contentX, y: lineTop, width: max(tw, 1), height: lh)
            list.append(.text(rect: textRect, runs: line.runs, baselineFromTop: 6))
            if case .wandSlots = line.kind {
                // Slot hit regions match the text advance: each slot part occupies
                // slotWidths[i] cells; separators ("  ") advance 2 cells (12 px).
                var sx = contentX
                let count = line.slotWidths.count
                for i in 0..<count {
                    let slotRect = DisplayRect(x: sx, y: lineTop, width: line.slotWidths[i], height: lh)
                    wandSlotRects.append(slotRect)
                    sx += line.slotWidths[i] + (i < count - 1 ? 12 : 0)
                }
            }
            lineTop += lh
        }
        list.append(.clip(rect: nil))

        // ---- Wand slot hit regions (below panel text) ----
        for (i, rect) in wandSlotRects.enumerated() {
            let tag: DisplayActionTag = .cycleWandSlot(i)
            list.append(.hitRegion(rect: rect, actionTag: tag))
        }
        // ---- Mana bar (below wand line) ----
        if let manaRect = manaBarRect(state: state, contentX: contentX, lineTop: lineTop, lh: lh) {
            list.append(.fillRect(rect: manaRect.bg, color: .rgba(80, 80, 80, 255)))
            list.append(.strokeRect(rect: manaRect.bg, color: .rgba(160, 160, 160, 255), lineWidth: 1))
            if manaRect.filled > 0 {
                list.append(.fillRect(rect: manaRect.fill, color: .rgba(0, 120, 255, 255)))
            }
        }

        // ---- Flask fill bar (cave only) ----
        if state.worldKind == .cave, state.flaskCapacity > 0 {
            let barWidth = 80
            let total = state.flaskContents.values.reduce(0, +)
            let filled = min(barWidth * total / max(state.flaskCapacity, 1), barWidth)
            let barBg = DisplayRect(x: contentX, y: lineTop, width: barWidth + 4, height: lh)
            list.append(.fillRect(rect: barBg, color: .rgba(80, 80, 80, 255)))
            list.append(.strokeRect(rect: barBg, color: .rgba(160, 160, 160, 255), lineWidth: 1))
            if filled > 0 {
                let barFill = DisplayRect(x: contentX + 2, y: lineTop + 2, width: max(filled, 0), height: max(lh - 4, 1))
                list.append(.fillRect(rect: barFill, color: .rgba(0, 200, 100, 255)))
            }
            // Flask swatches row (compact)
            let swatchSize = 10
            let swatchGap = 2
            let swatchY = lineTop + lh + 2
            var swatchX = contentX
            for (mat, count) in state.flaskContents.sorted(by: { $0.key.rawValue < $1.key.rawValue }) {
                let swatchRect = DisplayRect(x: swatchX, y: swatchY, width: swatchSize, height: swatchSize)
                list.append(.fillRect(rect: swatchRect, color: .material(mat)))
                list.append(.strokeRect(rect: swatchRect, color: .rgba(160, 160, 160, 255), lineWidth: 1))
                // count label
                let label = "\(count)"
                let labelWidth = BitmapFont.textWidth(label)
                let labelRect = DisplayRect(x: swatchX + max(0, (swatchSize - labelWidth) / 2), y: swatchY + swatchSize + 1, width: labelWidth, height: lh)
                list.append(.text(rect: labelRect, runs: [DisplayTextRun(text: label, color: .rgba(255, 255, 255, 255))], baselineFromTop: 6))
                swatchX += swatchSize + swatchGap
            }
            lineTop += lh + swatchSize + lh + 4
        }

        // ---- Bottom material pill ----
        let pillText = state.selectedMaterial == .empty ? "Erase" : state.selectedMaterial.wandName
        let radiusText = state.brushRadius > 1 ? " R\(state.brushRadius)" : ""
        let displayText = state.isCasting ? "\(pillText)\(radiusText) (casting)" : "\(pillText)\(radiusText)"
        let pillTextWidth = BitmapFont.textWidth(displayText)
        let hPad = max(4, fs * 8 / 10)
        let pillWidth = pillTextWidth + 2 * hPad
        let pillX = (width - pillWidth) / 2
        let pillY = height - pillBottomMargin - pillHeight
        let pillRect = DisplayRect(x: pillX, y: pillY, width: pillWidth, height: pillHeight)
        list.append(.roundRect(rect: pillRect, color: .rgba(0, 0, 0, 180), cornerRadius: max(3, fs / 2)))
        let pillTextRect = DisplayRect(x: pillX + hPad, y: pillY, width: pillTextWidth, height: pillHeight)
        let pillColor: DisplayColor = state.selectedMaterial == .empty ? .rgba(200, 200, 200, 255) : .material(state.selectedMaterial)
        list.append(.text(rect: pillTextRect, runs: [DisplayTextRun(text: displayText, color: pillColor)], baselineFromTop: BitmapFont.centeredBaseline(inHeight: pillHeight)))
        list.append(.hitRegion(rect: pillRect, actionTag: .selectErase)) // pill selects material / erase

        // ---- Palette bar: Erase first, then discovered sorted by rawValue ----
        var paletteItems: [Material] = [.empty]
        paletteItems.append(contentsOf: state.discoveredMaterials.sorted { $0.rawValue < $1.rawValue })
        let swatchSize: Int = 14
        let swatchGap: Int = 6
        let paletteY = height - pillBottomMargin - pillHeight - swatchSize - 8
        var paletteX = contentX
        for (idx, mat) in paletteItems.enumerated() {
            let swatchRect = DisplayRect(x: paletteX, y: paletteY, width: swatchSize, height: swatchSize)
            let color: DisplayColor = mat == .empty ? .rgba(255, 255, 255, 60) : .material(mat)
            list.append(.fillRect(rect: swatchRect, color: color))
            list.append(.strokeRect(rect: swatchRect, color: .rgba(160, 160, 160, 255), lineWidth: 1))
            let tag: DisplayActionTag = mat == .empty ? .selectErase : .selectMaterial(mat)
            list.append(.hitRegion(rect: swatchRect, actionTag: tag))
            // material title under swatch
            let title = mat == .empty ? "Erase" : mat.wandName
            let titleWidth = BitmapFont.textWidth(title)
            let titleX = paletteX + max(0, (swatchSize - titleWidth) / 2)
            let titleRect = DisplayRect(x: titleX, y: paletteY + swatchSize + 2, width: titleWidth, height: lh)
            list.append(.text(rect: titleRect, runs: [DisplayTextRun(text: title, color: .rgba(255, 255, 255, 255))], baselineFromTop: 6))
            paletteX += swatchSize + swatchGap
        }

        // ---- Buttons: Restart, New Run, Stats, Help, Craft ----
        let buttonHeight = lh + 8
        let buttonGap: Int = 8
        let buttonY = paletteY - buttonHeight - 8
        let buttons: [(String, DisplayActionTag)] = [
            ("Restart", .restart),
            ("New Run", .newRun),
            ("Stats", .stats),
            ("Help", .help),
        ]
        var bx = contentX
        for (title, tag) in buttons {
            let bw = max(52, BitmapFont.textWidth(title) + 16)
            let brect = DisplayRect(x: bx, y: buttonY, width: bw, height: buttonHeight)
            list.append(.roundRect(rect: brect, color: .rgba(60, 60, 60, 255), cornerRadius: 4))
            list.append(.strokeRect(rect: brect, color: .rgba(160, 160, 160, 255), lineWidth: 1))
            let tRect = DisplayRect(x: bx + 8, y: buttonY, width: bw - 16, height: lh)
            list.append(.text(rect: tRect, runs: [DisplayTextRun(text: title, color: .rgba(255, 255, 255, 255))], baselineFromTop: BitmapFont.centeredBaseline(inHeight: buttonHeight)))
            list.append(.hitRegion(rect: brect, actionTag: tag))
            bx += bw + buttonGap
        }
        // Craft button (only when crafting allowed)
        if state.craftingAllowed {
            let bw = max(52, BitmapFont.textWidth("Craft") + 16)
            let brect = DisplayRect(x: bx, y: buttonY, width: bw, height: buttonHeight)
            list.append(.roundRect(rect: brect, color: .rgba(100, 100, 100, 255), cornerRadius: 4))
            list.append(.strokeRect(rect: brect, color: .rgba(160, 160, 160, 255), lineWidth: 1))
            let tRect = DisplayRect(x: bx + 8, y: buttonY, width: bw - 16, height: lh)
            list.append(.text(rect: tRect, runs: [DisplayTextRun(text: "Craft", color: .rgba(255, 255, 255, 255))], baselineFromTop: BitmapFont.centeredBaseline(inHeight: buttonHeight)))
            list.append(.hitRegion(rect: brect, actionTag: .craft))
            bx += bw + buttonGap
        }
        // Crafting toggle (only when crafting allowed). Mirrored by the app in slice 2.
        if state.craftingAllowed {
            let toggleTitle = state.showCraftingGrid ? "Hide Spells" : "Show Spells"
            let bw = max(52, BitmapFont.textWidth(toggleTitle) + 16)
            let brect = DisplayRect(x: bx, y: buttonY, width: bw, height: buttonHeight)
            list.append(.roundRect(rect: brect, color: .rgba(100, 100, 100, 255), cornerRadius: 4))
            list.append(.strokeRect(rect: brect, color: .rgba(160, 160, 160, 255), lineWidth: 1))
            let tRect = DisplayRect(x: bx + 8, y: buttonY, width: bw - 16, height: lh)
            list.append(.text(rect: tRect, runs: [DisplayTextRun(text: toggleTitle, color: .rgba(255, 255, 255, 255))], baselineFromTop: BitmapFont.centeredBaseline(inHeight: buttonHeight)))
            list.append(.hitRegion(rect: brect, actionTag: .toggleCrafting))
            bx += bw + buttonGap
        }

        // ---- Crafting grid overlay ----
        if state.showCraftingGrid && state.craftingAllowed {
            list.append(contentsOf: CraftingLayout.craftingPanel(width: width, height: height, state: state).items)
        }
        // ---- Stats overlay ----
        if state.overlays.stats {
            list.append(contentsOf: StatsLayout.statsOverlay(width: width, height: height, state: state).items)
        }
        // ---- Help overlay ----
        if state.overlays.help {
            list.append(contentsOf: GuideLayout.helpOverlay(width: width, height: height, state: state).items)
        }
        // ---- World map overlay ----
        if state.overlays.map, let map = state.worldMap {
            list.append(contentsOf: WorldMapOverlay.makeItems(
                map: map,
                screenRect: DisplayRect(x: 0, y: 0, width: width, height: height),
                playerWorldPos: state.position
            ))
        }

        // ---- Death summary overlay (full screen, dimmed) ----
        if state.outcome == .died {
            list.append(contentsOf: summaryOverlay(width: width, height: height, state: state).items)
        }

        // ---- Pause overlay (full-screen modal) ----
        if state.pauseOpen && !state.settingsOpen {
            list.append(contentsOf: pauseOverlay(width: width, height: height, state: state).items)
        }

        // ---- Settings overlay (full-screen modal, replaces pause overlay) ----
        if state.settingsOpen {
            list.append(contentsOf: settingsScreen(width: width, height: height, state: state).items)
        }

        return list
    }

    // MARK: - Settings screen

    /// Full-screen settings overlay: dim scrim + centered panel with tab bar
    /// (Audio/Graphics/Controls/Accessibility) and content area.
    /// Audio tab shows Master/SFX/Music sliders + Mute toggle; other tabs are
    /// labeled stubs. Pure Int-only layout; mirror of pauseOverlay sizing.
    public static func settingsScreen(width: Int, height: Int, state: DisplayListState) -> DisplayList {
        var list = DisplayList(width: width, height: height)
        guard width > 0, height > 0 else { return list }

        let fs = fontSize(forHeight: height)
        let lh = lineHeight(forFontSize: fs)
        let op = outerPadding(forHeight: height)
        let ip = innerPadding(forHeight: height)

        // ---- Scrim (full-screen dim) + modal hitRegion ----
        list.append(.fillRect(
            rect: DisplayRect(x: 0, y: 0, width: width, height: height),
            color: .rgba(0, 0, 0, 160)
        ))
        list.append(.hitRegion(
            rect: DisplayRect(x: 0, y: 0, width: width, height: height),
            actionTag: .settingsClose
        ))

        // ---- Panel ----
        let panelW = max(0, min(420, width - 2 * op))
        let panelH = max(200, height - 2 * op)
        let panelX = max(op, (width - panelW) / 2)
        let panelY = max(op, (height - panelH) / 2)
        let panelRect = DisplayRect(x: panelX, y: panelY, width: panelW, height: panelH)
        list.append(.roundRect(rect: panelRect, color: .rgba(0, 0, 0, 220), cornerRadius: 8))
        list.append(.strokeRect(rect: panelRect, color: .rgba(160, 160, 160, 255), lineWidth: 1))

        // ---- Title ----
        let titleRect = DisplayRect(x: panelX + ip, y: panelY + ip, width: panelW - 2 * ip, height: lh)
        list.append(.text(rect: titleRect, runs: [DisplayTextRun(text: "SETTINGS", color: .rgba(255, 255, 255, 255), bold: true)], baselineFromTop: 6))

        // ---- Tab bar ----
        let tabHeight = lh + 10
        let tabGap: Int = 8
        let tabBarY = panelY + ip + lh + 16
        let tabTitles: [(String, SettingsTab, DisplayActionTag)] = [
            ("Audio", .audio, .settingsTab(.audio)),
            ("Graphics", .graphics, .settingsTab(.graphics)),
            ("Controls", .controls, .settingsTab(.controls)),
            ("Accessibility", .accessibility, .settingsTab(.accessibility)),
        ]

        var tabX = panelX + ip
        var tabRects: [DisplayRect] = []
        for (title, tab, tag) in tabTitles {
            let tw = BitmapFont.textWidth(title)
            let tbw = max(120, tw + 32)
            let trect = DisplayRect(x: tabX, y: tabBarY, width: tbw, height: tabHeight)
            tabRects.append(trect)
            let active = state.settingsTab == tab
            let bgColor: DisplayColor = active ? .rgba(90, 90, 90, 255) : .rgba(60, 60, 60, 255)
            list.append(.roundRect(rect: trect, color: bgColor, cornerRadius: 4))
            list.append(.strokeRect(rect: trect, color: .rgba(160, 160, 160, 255), lineWidth: 1))
            let textColor: DisplayColor = active ? .rgba(255, 255, 255, 255) : .rgba(180, 180, 180, 255)
            let textRect = DisplayRect(x: tabX + (tbw - tw) / 2, y: tabBarY + (tabHeight - lh) / 2, width: tw, height: lh)
            list.append(.text(rect: textRect, runs: [DisplayTextRun(text: title, color: textColor)], baselineFromTop: 6))
            list.append(.hitRegion(rect: trect, actionTag: tag))
            tabX += tbw + tabGap
        }

        // ---- Content area ----
        let contentY = tabBarY + tabHeight + 16
        let contentRect = DisplayRect(x: panelX + ip, y: contentY, width: panelW - 2 * ip, height: panelH - (contentY - panelY) - ip)

        switch state.settingsTab {
        case .audio:
            list.append(contentsOf: audioTabContent(width: contentRect.width, height: contentRect.height, x: contentRect.x, y: contentRect.y, state: state).items)
        case .graphics:
            stubTabContent(into: &list, title: "Graphics", subtitle: "Coming soon", x: contentRect.x, y: contentRect.y)
        case .controls:
            stubTabContent(into: &list, title: "Controls", subtitle: "Coming soon", x: contentRect.x, y: contentRect.y)
        case .accessibility:
            list.append(contentsOf: accessibilityTabContent(width: contentRect.width, height: contentRect.height, x: contentRect.x, y: contentRect.y, state: state).items)
        }

        return list
    }

    /// Audio tab: Master/SFX/Music sliders + Mute toggle rows.
    private static func audioTabContent(width: Int, height: Int, x: Int, y: Int, state: DisplayListState) -> DisplayList {
        var list = DisplayList(width: width, height: height)

        let lh = lineHeight(forFontSize: fontSize(forHeight: height))
        let rowHeight = lh + 20
        let sliderW = max(200, width - 160)

        let rows: [(String, Float, DisplayActionTag)] = [
            ("Master", state.masterVolume, .setMasterVolume(0)),
            ("SFX", state.sfxVolume, .setSfxVolume(0)),
            ("Music", state.musicVolume, .setMusicVolume(0)),
        ]

        var rowY = y
        for (label, volume, tag) in rows {
            // Label
            let lw = BitmapFont.textWidth(label)
            let labelRect = DisplayRect(x: x, y: rowY, width: lw, height: lh)
            list.append(.text(rect: labelRect, runs: [DisplayTextRun(text: label, color: .rgba(255, 255, 255, 255))], baselineFromTop: BitmapFont.centeredBaseline(inHeight: rowHeight)))

            // Slider track
            let trackX = x + lw + 20
            let trackW = sliderW
            let trackH = 8
            let trackY = rowY + (rowHeight - trackH) / 2
            let trackRect = DisplayRect(x: trackX, y: trackY, width: trackW, height: trackH)
            list.append(.fillRect(rect: trackRect, color: .rgba(80, 80, 80, 255)))
            list.append(.strokeRect(rect: trackRect, color: .rgba(160, 160, 160, 255), lineWidth: 1))

            // Fill
            let fillW = max(1, trackW * Int(round(volume * Float(trackW))) / max(trackW, 1))
            let fillRect = DisplayRect(x: trackX, y: trackY, width: fillW, height: trackH)
            list.append(.fillRect(rect: fillRect, color: .rgba(200, 200, 50, 255)))

            // Thumb
            let thumbSize = 24
            let thumbX = trackX + (trackW - thumbSize) * Int(round(volume * Float(trackW - thumbSize))) / max(trackW - thumbSize, 1)
            let thumbY = rowY + (rowHeight - thumbSize) / 2
            let thumbRect = DisplayRect(x: max(trackX, thumbX), y: thumbY, width: thumbSize, height: thumbSize)
            list.append(.roundRect(rect: thumbRect, color: .rgba(240, 240, 240, 255), cornerRadius: 4))
            list.append(.strokeRect(rect: thumbRect, color: .rgba(160, 160, 160, 255), lineWidth: 1))

            // Value text
            let valueText = "\(Int(volume * 100))%"
            let vw = BitmapFont.textWidth(valueText)
            let valueRect = DisplayRect(x: trackX + trackW + 8, y: rowY, width: vw, height: lh)
            list.append(.text(rect: valueRect, runs: [DisplayTextRun(text: valueText, color: .rgba(180, 180, 180, 255))], baselineFromTop: BitmapFont.centeredBaseline(inHeight: rowHeight)))

            // Hit region over entire row
            let hitRect = DisplayRect(x: x, y: rowY, width: width, height: rowHeight)
            list.append(.hitRegion(rect: hitRect, actionTag: tag))

            rowY += rowHeight + 12
        }

        // Mute toggle row
        let muteLabel = state.isMuted ? "Muted" : "Unmuted"
        let muteRect = DisplayRect(x: x, y: rowY, width: max(120, BitmapFont.textWidth(muteLabel) + 32), height: lh + 8)
        list.append(.roundRect(rect: muteRect, color: .rgba(60, 60, 60, 255), cornerRadius: 4))
        list.append(.strokeRect(rect: muteRect, color: .rgba(160, 160, 160, 255), lineWidth: 1))
        let muteTextRect = DisplayRect(x: muteRect.x + 16, y: muteRect.y, width: muteRect.width - 32, height: lh)
        list.append(.text(rect: muteTextRect, runs: [DisplayTextRun(text: muteLabel, color: .rgba(255, 255, 255, 255))], baselineFromTop: BitmapFont.centeredBaseline(inHeight: muteRect.height)))
        list.append(.hitRegion(rect: muteRect, actionTag: .settingsToggleMute))

        return list
    }

    private static func accessibilityTabContent(width: Int, height: Int, x: Int, y: Int, state: DisplayListState) -> DisplayList {
        var list = DisplayList(width: width, height: height)

        let lh = lineHeight(forFontSize: fontSize(forHeight: height))
        let rowHeight = lh + 20
        let sliderW = max(200, width - 160)

        // Colorblind mode selector row (segmented option buttons)
        let colorblindLabel = "Colorblind"
        let colorblindLabelWidth = BitmapFont.textWidth(colorblindLabel)
        let colorblindLabelRect = DisplayRect(x: x, y: y, width: colorblindLabelWidth, height: lh)
        list.append(.text(rect: colorblindLabelRect, runs: [DisplayTextRun(text: colorblindLabel, color: .rgba(255, 255, 255, 255))], baselineFromTop: BitmapFont.centeredBaseline(inHeight: rowHeight)))

        let colorblindModes: [(String, String)] = [
            ("Off", "none"),
            ("Protanopia", "protanopia"),
            ("Deuteranopia", "deuteranopia"),
            ("Tritanopia", "tritanopia"),
            ("Achromatopsia", "achromatopsia"),
        ]
        let buttonH = lh + 8
        let buttonGap = 8
        let colorblindStartX = x + colorblindLabelWidth + 20
        var buttonX = colorblindStartX
        for (label, mode) in colorblindModes {
            let bw = max(80, BitmapFont.textWidth(label) + 16)
            let bRect = DisplayRect(x: buttonX, y: y + (rowHeight - buttonH) / 2, width: bw, height: buttonH)
            let isActive = state.colorblindMode == mode
            let bgColor = isActive ? DisplayColor.rgba(80, 120, 80, 255) : DisplayColor.rgba(60, 60, 60, 255)
            let strokeColor = isActive ? DisplayColor.rgba(120, 200, 120, 255) : DisplayColor.rgba(160, 160, 160, 255)
            list.append(.roundRect(rect: bRect, color: bgColor, cornerRadius: 4))
            list.append(.strokeRect(rect: bRect, color: strokeColor, lineWidth: isActive ? 2 : 1))
            let textRect = DisplayRect(x: bRect.x + 8, y: bRect.y, width: bRect.width - 16, height: lh)
            list.append(.text(rect: textRect, runs: [DisplayTextRun(text: label, color: .rgba(255, 255, 255, 255))], baselineFromTop: BitmapFont.centeredBaseline(inHeight: buttonH)))
            list.append(.hitRegion(rect: bRect, actionTag: .setColorblindMode(mode)))
            buttonX += bw + buttonGap
        }

        var rowY = y + rowHeight + 12

        // Text scale slider row — 5 discrete steps (0.75, 1.0, 1.25, 1.5, 2.0)
        let textScaleLabel = "Text Scale"
        let textScaleLabelWidth = BitmapFont.textWidth(textScaleLabel)
        let textScaleLabelRect = DisplayRect(x: x, y: rowY, width: textScaleLabelWidth, height: lh)
        list.append(.text(rect: textScaleLabelRect, runs: [DisplayTextRun(text: textScaleLabel, color: .rgba(255, 255, 255, 255))], baselineFromTop: BitmapFont.centeredBaseline(inHeight: rowHeight)))

        // Slider track
        let trackX = x + textScaleLabelWidth + 20
        let trackW = sliderW
        let trackH = 8
        let trackY = rowY + (rowHeight - trackH) / 2
        let trackRect = DisplayRect(x: trackX, y: trackY, width: trackW, height: trackH)
        list.append(.fillRect(rect: trackRect, color: .rgba(80, 80, 80, 255)))
        list.append(.strokeRect(rect: trackRect, color: .rgba(160, 160, 160, 255), lineWidth: 1))

        // 5 discrete text scale steps matching Colorblind.TextScale enum
        let steps: [Float] = [0.75, 1.0, 1.25, 1.5, 2.0]

        // Determine current step index from state.textScale (nearest step, ties round up)
        var currentStep = 0
        var bestDist = abs(state.textScale - steps[0])
        for (i, step) in steps.enumerated() {
            let dist = abs(state.textScale - step)
            if dist < bestDist || (dist == bestDist && step > steps[currentStep]) {
                bestDist = dist
                currentStep = i
            }
        }

        // Fill from track start to center of current step
        let stepCenterProgress = (Float(currentStep) + 0.5) / Float(steps.count)
        let fillW = trackW * Int(round(stepCenterProgress * Float(trackW))) / max(trackW, 1)
        let fillRect = DisplayRect(x: trackX, y: trackY, width: max(1, fillW), height: trackH)
        list.append(.fillRect(rect: fillRect, color: .rgba(200, 200, 50, 255)))

        // Thumb at center of current step
        let thumbSize = 24
        let thumbProgress = (Float(currentStep) + 0.5) / Float(steps.count)
        let thumbX = trackX + (trackW - thumbSize) * Int(round(thumbProgress * Float(trackW - thumbSize))) / max(trackW - thumbSize, 1)
        let thumbY = rowY + (rowHeight - thumbSize) / 2
        let thumbRect = DisplayRect(x: max(trackX, thumbX), y: thumbY, width: thumbSize, height: thumbSize)
        list.append(.roundRect(rect: thumbRect, color: .rgba(240, 240, 240, 255), cornerRadius: 4))
        list.append(.strokeRect(rect: thumbRect, color: .rgba(160, 160, 160, 255), lineWidth: 1))

        // Value text (e.g., "1.25x")
        let valueText = String(format: "%.2fx", steps[currentStep])
        let vw = BitmapFont.textWidth(valueText)
        let valueRect = DisplayRect(x: trackX + trackW + 8, y: rowY, width: vw, height: lh)
        list.append(.text(rect: valueRect, runs: [DisplayTextRun(text: valueText, color: .rgba(180, 180, 180, 255))], baselineFromTop: BitmapFont.centeredBaseline(inHeight: rowHeight)))

        // Segmented hit regions — one per step, each covering 1/5 of track width
        let segmentW = max(1, trackW / steps.count)
        for (i, step) in steps.enumerated() {
            let segX = trackX + i * segmentW
            let segRect = DisplayRect(x: segX, y: rowY, width: segmentW, height: rowHeight)
            list.append(.hitRegion(rect: segRect, actionTag: .setTextScale(step)))
        }

        rowY += rowHeight + 12

        // Reduced motion toggle row
        let reducedMotionLabel = "Reduced Motion"
        let reducedMotionLabelWidth = BitmapFont.textWidth(reducedMotionLabel)
        let reducedMotionLabelRect = DisplayRect(x: x, y: rowY, width: reducedMotionLabelWidth, height: lh)
        list.append(.text(rect: reducedMotionLabelRect, runs: [DisplayTextRun(text: reducedMotionLabel, color: .rgba(255, 255, 255, 255))], baselineFromTop: BitmapFont.centeredBaseline(inHeight: rowHeight)))

        let reducedMotionText = state.reducedMotion ? "On" : "Off"
        let rmRect = DisplayRect(x: x + reducedMotionLabelWidth + 20, y: rowY + (rowHeight - buttonH) / 2, width: max(80, BitmapFont.textWidth(reducedMotionText) + 32), height: buttonH)
        list.append(.roundRect(rect: rmRect, color: .rgba(60, 60, 60, 255), cornerRadius: 4))
        list.append(.strokeRect(rect: rmRect, color: .rgba(160, 160, 160, 255), lineWidth: 1))
        let rmTextRect = DisplayRect(x: rmRect.x + 16, y: rmRect.y, width: rmRect.width - 32, height: lh)
        list.append(.text(rect: rmTextRect, runs: [DisplayTextRun(text: reducedMotionText, color: .rgba(255, 255, 255, 255))], baselineFromTop: BitmapFont.centeredBaseline(inHeight: buttonH)))
        list.append(.hitRegion(rect: rmRect, actionTag: .setReducedMotion(!state.reducedMotion)))

        rowY += rowHeight + 12

        // High contrast toggle row
        let highContrastLabel = "High Contrast"
        let highContrastLabelWidth = BitmapFont.textWidth(highContrastLabel)
        let highContrastLabelRect = DisplayRect(x: x, y: rowY, width: highContrastLabelWidth, height: lh)
        list.append(.text(rect: highContrastLabelRect, runs: [DisplayTextRun(text: highContrastLabel, color: .rgba(255, 255, 255, 255))], baselineFromTop: BitmapFont.centeredBaseline(inHeight: rowHeight)))

        let highContrastText = state.highContrast ? "On" : "Off"
        let hcRect = DisplayRect(x: x + highContrastLabelWidth + 20, y: rowY + (rowHeight - buttonH) / 2, width: max(80, BitmapFont.textWidth(highContrastText) + 32), height: buttonH)
        list.append(.roundRect(rect: hcRect, color: .rgba(60, 60, 60, 255), cornerRadius: 4))
        list.append(.strokeRect(rect: hcRect, color: .rgba(160, 160, 160, 255), lineWidth: 1))
        let hcTextRect = DisplayRect(x: hcRect.x + 16, y: hcRect.y, width: hcRect.width - 32, height: lh)
        list.append(.text(rect: hcTextRect, runs: [DisplayTextRun(text: highContrastText, color: .rgba(255, 255, 255, 255))], baselineFromTop: BitmapFont.centeredBaseline(inHeight: buttonH)))
        list.append(.hitRegion(rect: hcRect, actionTag: .setHighContrast(!state.highContrast)))

        return list
    }

    /// Labeled stub for non-Audio tabs.
    private static func stubTabContent(into list: inout DisplayList, title: String, subtitle: String, x: Int, y: Int) {
        list.append(.text(rect: DisplayRect(x: x, y: y, width: BitmapFont.textWidth(title), height: 24), runs: [DisplayTextRun(text: title, color: .rgba(255, 255, 255, 255), bold: true)], baselineFromTop: 6))
        list.append(.text(rect: DisplayRect(x: x, y: y + 28, width: BitmapFont.textWidth(subtitle), height: 20), runs: [DisplayTextRun(text: subtitle, color: .rgba(160, 160, 160, 255))], baselineFromTop: 6))
    }

    // MARK: - Title screen

    private static func sanctuaryShopUI(
        width: Int, height: Int, state: DisplayListState, inventory: SanctuaryShopInventory,
        fs: Int, lh: Int, op: Int, ip: Int, pw: Int, panelX: Int, panelTop: Int,
        contentX: Int, contentTop: Int, contentInset: Int, maxPanelHeight: Int
    ) -> DisplayList {
        var list = DisplayList(width: width, height: height)

        // Build sanctuary shop lines
        var lines: [HUDLine] = []
        lines.append(HUDLine(text: "SANCTUARY", bold: true, color: .rgba(255, 215, 0))) // Gold header
        lines.append(HUDLine(text: "Gold \(state.runGold)", bold: true))
        lines.append(HUDLine(text: "")) // spacer

        // Spell offers
        for (index, offer) in inventory.spellOffers.enumerated() {
            let spellName = offer.spell?.blueprint.name ?? "Unknown Spell"
            let priceText = "\(offer.price)g"
            lines.append(HUDLine(text: "  [\(index + 1)] \(spellName)  —  \(priceText)"))
        }

        // Wand offer
        if let wandOffer = inventory.wandOffer, let wand = wandOffer.wand {
            let wandDesc = "CAP:\(wand.capacity) CD:\(wand.castDelayTicks) RC:\(wand.rechargeTimeTicks) MANA:\(wand.manaMax)/\(wand.manaRegenPerTick)/tick SPREAD:\(wand.spreadDegrees)deg"
            lines.append(HUDLine(text: "  [W] Wand: \(wandDesc)  —  \(wandOffer.price)g"))
        }

        lines.append(HUDLine(text: "")) // spacer
        lines.append(HUDLine(text: "Press Continue to proceed"))

        let maxLines = max(1, (maxPanelHeight - contentInset) / lh)
        let shownLines = Array(lines.prefix(maxLines))
        let panelHeight = min(maxPanelHeight, shownLines.count * lh + contentInset)

        // Panel background
        let panelRect = DisplayRect(x: panelX, y: panelTop, width: pw, height: panelHeight)
        list.append(.roundRect(rect: panelRect, color: .rgba(0, 0, 0, 200), cornerRadius: 8))

        // Text lines (clipped to panel)
        list.append(.clip(rect: panelRect))
        var lineTop = contentTop
        for (lineIndex, line) in shownLines.enumerated() {
            let tw = line.totalWidth
            let textRect = DisplayRect(x: contentX, y: lineTop, width: max(tw, 1), height: lh)
            list.append(.text(rect: textRect, runs: line.runs, baselineFromTop: 6))

            // Add hit regions for spell offers
            let offerCount = inventory.spellOffers.count
            if lineIndex < offerCount {
                let offer = inventory.spellOffers[lineIndex]
                let buyRect = DisplayRect(x: contentX, y: lineTop, width: pw - 2 * (op + ip), height: lh)
                list.append(.hitRegion(rect: buyRect, actionTag: .buySanctuarySpell(lineIndex)))
            }
            // Wand offer hit region
            if lineIndex == offerCount {
                let buyRect = DisplayRect(x: contentX, y: lineTop, width: pw - 2 * (op + ip), height: lh)
                list.append(.hitRegion(rect: buyRect, actionTag: .buySanctuaryWand))
            }
            // Edit Wand hit region (right-aligned on wand offer line)
            if lineIndex == offerCount, inventory.wandOffer != nil {
                let editTitle = "Edit Wand"
                let ew = max(60, BitmapFont.textWidth(editTitle) + 16)
                let editRect = DisplayRect(x: contentX + pw - 2 * (op + ip) - ew, y: lineTop, width: ew, height: lh)
                list.append(.hitRegion(rect: editRect, actionTag: .enterWandEdit))
            }
            // Continue button hit region (last line)
            if lineIndex == shownLines.count - 1 {
                let continueRect = DisplayRect(x: contentX, y: lineTop, width: pw - 2 * (op + ip), height: lh)
                list.append(.hitRegion(rect: continueRect, actionTag: .exitSanctuary))
            }

            lineTop += lh
        }
        list.append(.clip(rect: nil))

        // Bottom Continue button (prominent)
        let buttonHeight = lh + 12
        let buttonY = panelTop + panelHeight + 8
        let continueTitle = "Continue"
        let bw = max(120, BitmapFont.textWidth(continueTitle) + 32)
        let bx = (width - bw) / 2
        let brect = DisplayRect(x: bx, y: buttonY, width: bw, height: buttonHeight)
        list.append(.roundRect(rect: brect, color: .rgba(60, 120, 60, 255), cornerRadius: 6))
        list.append(.strokeRect(rect: brect, color: .rgba(160, 200, 160, 255), lineWidth: 2))
        let tRect = DisplayRect(x: bx + 16, y: buttonY, width: bw - 32, height: lh)
        list.append(.text(rect: tRect, runs: [DisplayTextRun(text: continueTitle, color: .rgba(255, 255, 255, 255))], baselineFromTop: BitmapFont.centeredBaseline(inHeight: buttonHeight)))
        list.append(.hitRegion(rect: brect, actionTag: .exitSanctuary))

        // Wand edit panel overlay (when wand edit mode is active)
        if state.wandEditMode {
            list.append(contentsOf: WandEditLayout.wandEditPanel(width: width, height: height, state: state).items)
        }

        return list
    }

    // MARK: - Pause overlay

    /// Full-screen pause overlay: dim scrim (with modal hitRegion) + centered panel with 6 buttons.
    /// Buttons shrink to fit small viewports; touch target ≥ 44×44 at design height 450.
    public static func pauseOverlay(width: Int, height: Int, state: DisplayListState) -> DisplayList {
        var list = DisplayList(width: width, height: height)
        guard width > 0, height > 0 else { return list }

        let fs = fontSize(forHeight: height)
        let lh = lineHeight(forFontSize: fs)
        let op = outerPadding(forHeight: height)
        let ip = innerPadding(forHeight: height)

        // ---- Scrim (full-screen dim) + modal hitRegion ----
        list.append(.fillRect(
            rect: DisplayRect(x: 0, y: 0, width: width, height: height),
            color: .rgba(0, 0, 0, 160)
        ))
        // Scrim hitRegion catches taps outside panel/buttons for modal consumption.
        list.append(.hitRegion(
            rect: DisplayRect(x: 0, y: 0, width: width, height: height),
            actionTag: .pauseResume
        ))

        // ---- Panel ----
        let panelW = max(0, min(360, width - 2 * op))
        var buttonH = max(44, lh + 8)
        var buttonGap = 12
        let availableButtonsH = height - 2 * op - 3 * ip - lh - 8
        var totalButtonsH = 6 * buttonH + 5 * buttonGap

        // Shrink to fit: reduce gap first (min 4), then button height (min 1).
        if totalButtonsH > availableButtonsH {
            buttonGap = max(4, (availableButtonsH - 6 * buttonH) / 5)
            totalButtonsH = 6 * buttonH + 5 * buttonGap
            if totalButtonsH > availableButtonsH {
                buttonH = max(1, (availableButtonsH - 5 * buttonGap) / 6)
                totalButtonsH = 6 * buttonH + 5 * buttonGap
            }
        }

        let panelH = 2 * ip + lh + 8 + totalButtonsH + ip
        let panelX = max(op, (width - panelW) / 2)
        let panelY = max(op, (height - panelH) / 2)
        let panelRect = DisplayRect(x: panelX, y: panelY, width: panelW, height: panelH)
        list.append(.roundRect(rect: panelRect, color: .rgba(0, 0, 0, 220), cornerRadius: 8))
        list.append(.strokeRect(rect: panelRect, color: .rgba(160, 160, 160, 255), lineWidth: 1))

        // ---- Title ----
        let titleRect = DisplayRect(x: panelX + ip, y: panelY + ip, width: panelW - 2 * ip, height: lh)
        list.append(.text(rect: titleRect, runs: [DisplayTextRun(text: "PAUSED", color: .rgba(255, 255, 255, 255), bold: true)], baselineFromTop: 6))

        // ---- Buttons ----
        let buttonW = max(0, panelW - 2 * ip)
        let buttonX = panelX + ip
        var buttonY = panelY + ip + lh + 8

        let buttons: [(String, DisplayActionTag)] = [
            ("Resume", .pauseResume),
            ("Settings", .pauseSettings),
            ("Save & Quit", .pauseSaveQuit),
            ("Restart", .pauseRestart),
            ("New Run", .pauseNewRun),
            ("Quit to Menu", .pauseQuitMenu),
        ]

        for (title, tag) in buttons {
            let brect = DisplayRect(x: buttonX, y: buttonY, width: buttonW, height: buttonH)
            list.append(.roundRect(rect: brect, color: .rgba(60, 60, 60, 255), cornerRadius: 6))
            list.append(.strokeRect(rect: brect, color: .rgba(160, 160, 160, 255), lineWidth: 1))
            let textRect = DisplayRect(x: buttonX + 16, y: buttonY, width: max(0, buttonW - 32), height: lh)
            list.append(.text(rect: textRect, runs: [DisplayTextRun(text: title, color: .rgba(255, 255, 255, 255))], baselineFromTop: BitmapFont.centeredBaseline(inHeight: buttonH)))
            list.append(.hitRegion(rect: brect, actionTag: tag))
            buttonY += buttonH + buttonGap
        }

        return list
    }

    // MARK: - Title screen

    /// Builds the title screen display list: full-screen background, a large
    /// "NOIRPX" logo via `BitmapFont` at scale 3, the version string, and a
    /// centered button panel (New Run, Continue, Settings, Quit on macOS).
    /// Returns an empty `DisplayList` when `state.titleScreen == false`.
    /// Pure: takes state in, returns a DisplayList out; never mutates the world.
    public static func titleScreen(width: Int, height: Int, state: DisplayListState) -> DisplayList {
        var list = DisplayList(width: width, height: height)
        guard state.titleScreen, width > 0, height > 0 else { return list }

        let fs = fontSize(forHeight: height)
        let lh = lineHeight(forFontSize: fs)
        let op = outerPadding(forHeight: height)
        let logoScale = 3
        let logoHeight = BitmapFont.glyphHeight * logoScale

        // ---- Full-screen background ----
        list.append(.fillRect(
            rect: DisplayRect(x: 0, y: 0, width: width, height: height),
            color: .rgba(10, 10, 16, 255)
        ))

        // ---- Logo: "NOIRPX" centered in top third ----
        let logoText = "NOIRPX"
        let logoWidth = BitmapFont.textWidth(logoText, scale: logoScale)
        let logoRect = DisplayRect(
            x: max(0, (width - logoWidth) / 2),
            y: height / 3 - logoHeight / 2,
            width: logoWidth,
            height: logoHeight
        )
        list.append(.text(
            rect: logoRect,
            runs: [DisplayTextRun(text: logoText, color: .rgba(255, 255, 255, 255), scale: logoScale)],
            baselineFromTop: BitmapFont.centeredBaseline(inHeight: logoHeight, scale: logoScale)
        ))

        // ---- Version string below logo ----
        let versionText = state.versionString.isEmpty ? "NOIRPX" : state.versionString
        let versionWidth = BitmapFont.textWidth(versionText)
        let versionRect = DisplayRect(
            x: max(0, (width - versionWidth) / 2),
            y: logoRect.y + logoRect.height + lh / 2,
            width: versionWidth,
            height: lh
        )
        list.append(.text(
            rect: versionRect,
            runs: [DisplayTextRun(text: versionText, color: .rgba(200, 200, 200, 255))],
            baselineFromTop: 6
        ))

        // ---- Button panel (centered vertical stack) ----
        // Deterministic fit for small viewports (shrink-only, never stretch).
        // Reserve space for slot-info line when Continue is enabled and saveSlots non-empty.
        let slotInfoHeight = (state.continueEnabled && !state.saveSlots.isEmpty) ? lh + 4 : 0
        let available = height - (versionRect.y + versionRect.height + lh) - slotInfoHeight
        let minGap = 4
        let maxGap = 10
        let isMacOS = {
            #if os(macOS)
            return true
            #else
            return false
            #endif
        }()
        // Buttons rendered: New Run, Daily Run, Continue (always rendered, enabled/disabled), Settings, Quit (macOS only)
        let buttonCount = isMacOS ? 5 : 4
        // buttonHeight: clamp between lh+4 and lh+8, shrink to fit
        let buttonHeight = max(lh + 4, min(lh + 8, (available - (buttonCount - 1) * minGap) / buttonCount))
        // buttonGap: clamp between minGap and maxGap, distribute remaining space
        let buttonGap = buttonCount > 1 ? min(maxGap, max(minGap, (available - buttonCount * buttonHeight) / (buttonCount - 1))) : 0

        let buttonW = max(180, width / 2)
        let bx = (width - buttonW) / 2
        var by = versionRect.y + versionRect.height + lh

        func addButton(title: String, rect: DisplayRect, tag: DisplayActionTag, enabled: Bool = true, textColor: DisplayColor = .rgba(255, 255, 255, 255)) {
            list.append(.roundRect(rect: rect, color: .rgba(60, 60, 60, 255), cornerRadius: 6))
            list.append(.strokeRect(rect: rect, color: .rgba(160, 160, 160, 255), lineWidth: 1))
            // Center the label in its button.
            let titleWidth = BitmapFont.textWidth(title)
            let textRect = DisplayRect(x: rect.x + max(0, (rect.width - titleWidth) / 2), y: rect.y,
                                       width: min(titleWidth, rect.width), height: rect.height)
            list.append(.text(
                rect: textRect,
                runs: [DisplayTextRun(text: title, color: textColor)],
                baselineFromTop: BitmapFont.centeredBaseline(inHeight: rect.height)
            ))
            if enabled {
                list.append(.hitRegion(rect: rect, actionTag: tag))
            }
        }

        // New Run
        var newRunRect = DisplayRect(x: bx, y: by, width: buttonW, height: buttonHeight)
        addButton(title: "New Run", rect: newRunRect, tag: .titleNewRun)
        by += buttonHeight + buttonGap

        // Daily Run
        let dailyRunRect = DisplayRect(x: bx, y: by, width: buttonW, height: buttonHeight)
        addButton(title: "Daily Run", rect: dailyRunRect, tag: .titleDailyRun)
        by += buttonHeight + buttonGap

        // Continue (disabled when !continueEnabled: grayed, no hit region)
        let continueRect = DisplayRect(x: bx, y: by, width: buttonW, height: buttonHeight)
        addButton(
            title: "Continue",
            rect: continueRect,
            tag: .titleContinue,
            enabled: state.continueEnabled,
            textColor: state.continueEnabled ? .rgba(255, 255, 255, 255) : .rgba(120, 120, 120, 255)
        )
        // Render latest save slot metadata below Continue button when available
        // Use the same most-recent selection as .titleContinue (max by saveDate, tiebreak slotIndex)
        if state.continueEnabled, let latestSlot = state.saveSlots.max(by: { lhs, rhs in
            if lhs.saveDate == rhs.saveDate {
                return lhs.slotIndex < rhs.slotIndex
            }
            return lhs.saveDate < rhs.saveDate
        }) {
            let slotInfo = "Level \(latestSlot.level) \u{2022} \(latestSlot.biomeName) \u{2022} Depth \(latestSlot.depthY) \u{2022} Gold \(latestSlot.runGold) \u{2022} \(formatPlayTime(latestSlot.playTimeTicks))"
            let infoWidth = BitmapFont.textWidth(slotInfo)
            let infoRect = DisplayRect(
                x: max(0, (width - infoWidth) / 2),
                y: by + buttonHeight,
                width: infoWidth,
                height: lh
            )
            list.append(.text(
                rect: infoRect,
                runs: [DisplayTextRun(text: slotInfo, color: .rgba(160, 160, 160, 255))],
                baselineFromTop: 6
            ))
            by += lh + 4
        }
        by += buttonHeight + buttonGap

        // Settings
        let settingsRect = DisplayRect(x: bx, y: by, width: buttonW, height: buttonHeight)
        addButton(title: "Settings", rect: settingsRect, tag: .titleSettings)
        by += buttonHeight + buttonGap

        // Quit (macOS only)
#if os(macOS)
        let quitRect = DisplayRect(x: bx, y: by, width: buttonW, height: buttonHeight)
        addButton(title: "Quit", rect: quitRect, tag: .titleQuit)
#endif

        return list
    }

    // MARK: - Title seed entry

    /// Geometry of the seed entry screen for one canvas size.
    ///
    /// Wide canvases put Random and Start in a column right of the 3x4 keypad;
    /// canvases too narrow for four key columns put them in a row below it.
    /// The vertical stack (title, value, three modifier rows, keypad) keeps
    /// its spacing and starts a quarter down the canvas when it fits there, is
    /// centered when only the spacing fits, and tightens its gaps (and, on
    /// very short canvases, its control height) otherwise.
    struct SeedEntryMetrics: Equatable {
        /// Random and Start sit in a column right of the keypad (else in a row below it).
        let buttonsBesideKeypad: Bool
        let keyWidth: Int
        /// Height of keys, buttons, and modifier checkboxes.
        let controlHeight: Int
        /// Gap between keys, buttons, and modifier rows.
        let rowGap: Int
        let gridX: Int
        let titleY: Int
        /// Gap between the title and the seed value.
        let titleGap: Int
        /// Gap between the seed value and the first modifier row.
        let valueGap: Int
        /// Extra gap between the last modifier row and the keypad.
        let sectionGap: Int

        static let keyGap = 8
        static let maxKeyWidth = 120
        static let modifierRowCount = 3
        static let keyRowCount = 4

        init(width: Int, height: Int, lineHeight lh: Int, outerPadding op: Int) {
            let keyGap = Self.keyGap
            // Narrowest key whose longest label ("Backspace") still fits inside it.
            let minKeyWidth = BitmapFont.textWidth("Backspace") + 8

            // Horizontal: keypad centered with Random/Start flush to its right.
            var keyWidth = min(Self.maxKeyWidth, (width - 4 * op) / 3)
            var gridX = max(op, (width - (3 * keyWidth + 2 * keyGap)) / 2)
            var besideKeypad = true
            if gridX + 4 * keyWidth + 2 * keyGap > width - op {
                // Center keypad and button column together, with narrower keys if needed.
                let fourColumnKeyWidth = min(keyWidth, (width - 2 * op - 2 * keyGap) / 4)
                if fourColumnKeyWidth >= minKeyWidth {
                    keyWidth = fourColumnKeyWidth
                    gridX = max(op, (width - (4 * keyWidth + 2 * keyGap)) / 2)
                } else {
                    // Narrow: three key columns; Random/Start become a row below.
                    // Below about 210 px wide the "Backspace" label outgrows its key;
                    // full-screen phone and tablet canvases are wider than that.
                    besideKeypad = false
                    keyWidth = min(Self.maxKeyWidth, (width - 2 * op - 2 * keyGap) / 3)
                    gridX = max(op, (width - (3 * keyWidth + 2 * keyGap)) / 2)
                }
            }
            let controlRows = Self.modifierRowCount + Self.keyRowCount + (besideKeypad ? 0 : 1)

            // Vertical: full spacing first, tightened only when it does not fit.
            let naturalControl = max(44, lh + 12)
            func stackHeight(titleGap: Int, valueGap: Int, sectionGap: Int, control: Int, rowGap: Int) -> Int {
                // Every modifier row is followed by rowGap; key rows (and, in narrow
                // mode, the Random/Start row after them) have rowGap between them.
                2 * lh + titleGap + valueGap + sectionGap
                    + controlRows * control + (controlRows - 1) * rowGap
            }
            let available = height - 2 * op
            let natural = stackHeight(titleGap: lh, valueGap: 2 * lh, sectionGap: lh,
                                      control: naturalControl, rowGap: keyGap)
            let quarterY = height / 4 - lh / 2
            if quarterY + natural <= height {
                self.init(besideKeypad, keyWidth, naturalControl, keyGap, gridX, quarterY, lh, 2 * lh, lh)
            } else if natural <= available {
                self.init(besideKeypad, keyWidth, naturalControl, keyGap, gridX, (height - natural) / 2, lh, 2 * lh, lh)
            } else {
                let rowGap = 6
                let compactFixed = stackHeight(titleGap: lh / 2, valueGap: lh, sectionGap: 0, control: 0, rowGap: rowGap)
                let control = max(lh + 4, min(naturalControl, (available - compactFixed) / controlRows))
                let compact = compactFixed + controlRows * control
                self.init(besideKeypad, keyWidth, control, rowGap, gridX,
                          max(0, (height - compact) / 2), lh / 2, lh, 0)
            }
        }

        private init(_ besideKeypad: Bool, _ keyWidth: Int, _ controlHeight: Int, _ rowGap: Int,
                     _ gridX: Int, _ titleY: Int, _ titleGap: Int, _ valueGap: Int, _ sectionGap: Int) {
            self.buttonsBesideKeypad = besideKeypad
            self.keyWidth = keyWidth
            self.controlHeight = controlHeight
            self.rowGap = rowGap
            self.gridX = gridX
            self.titleY = titleY
            self.titleGap = titleGap
            self.valueGap = valueGap
            self.sectionGap = sectionGap
        }
    }

    /// Builds the seed entry keypad screen: full-screen background, centered
    /// "Seed" title, seed value display, modifier checkboxes, 3x4 numeric
    /// keypad grid (1-2-3 / 4-5-6 / 7-8-9 / Backspace-0-Clear), and the
    /// Random and Start buttons (a column right of the keypad, or a row below
    /// it on narrow canvases; see `SeedEntryMetrics`). Start has no hit region
    /// (disabled) when the current entry does not parse as a UInt64. Returns an
    /// empty `DisplayList` when `state.seedEntryOpen == false` or size is
    /// non-positive.
    /// Pure: takes state in, returns a DisplayList out; never mutates state.
    public static func seedEntryScreen(width: Int, height: Int, state: DisplayListState) -> DisplayList {
        var list = DisplayList(width: width, height: height)
        guard state.seedEntryOpen, width > 0, height > 0 else { return list }

        let fs = fontSize(forHeight: height)
        let lh = lineHeight(forFontSize: fs)
        let op = outerPadding(forHeight: height)
        let metrics = SeedEntryMetrics(width: width, height: height, lineHeight: lh, outerPadding: op)

        // ---- Full-screen background ----
        list.append(.fillRect(
            rect: DisplayRect(x: 0, y: 0, width: width, height: height),
            color: .rgba(10, 10, 16, 255)
        ))

        // ---- Title: "Seed" centered ----
        let titleText = "Seed"
        let titleWidth = BitmapFont.textWidth(titleText)
        let titleRect = DisplayRect(
            x: max(0, (width - titleWidth) / 2),
            y: metrics.titleY,
            width: titleWidth,
            height: lh
        )
        list.append(.text(
            rect: titleRect,
            runs: [DisplayTextRun(text: titleText, color: .rgba(255, 255, 255, 255), bold: true)],
            baselineFromTop: 6
        ))

        // ---- Seed value display below title ----
        let valueText = state.seedEntryValue.isEmpty ? "-" : state.seedEntryValue
        let valueWidth = BitmapFont.textWidth(valueText)
        let valueRect = DisplayRect(
            x: max(0, (width - valueWidth) / 2),
            y: titleRect.y + titleRect.height + metrics.titleGap,
            width: valueWidth,
            height: lh
        )
        let valueColor: DisplayColor = state.seedEntryValue.isEmpty ? .rgba(120, 120, 120, 255) : .rgba(0, 255, 160, 255)
        list.append(.text(
            rect: valueRect,
            runs: [DisplayTextRun(text: valueText, color: valueColor)],
            baselineFromTop: 6
        ))

        // ---- Modifier checkbox rows ----
        let modifierRows: [(RunModifiers, String)] = [
            (.hardcore, "Hardcore"),
            (.noSanctuary, "No Sanctuary"),
            (.pacifist, "Pacifist"),
        ]
        let checkboxSize = metrics.controlHeight
        let checkboxGap = metrics.rowGap
        let checkboxLabelGap: Int = 10
        let keyW = metrics.keyWidth
        let keyGap = SeedEntryMetrics.keyGap
        let gridX = metrics.gridX
        let checkboxX = gridX // align with keypad left edge
        var checkboxY = valueRect.y + valueRect.height + metrics.valueGap

        for (modifier, label) in modifierRows {
            let isChecked = state.pendingRunModifiers.contains(modifier)
            let checkboxRect = DisplayRect(x: checkboxX, y: checkboxY, width: checkboxSize, height: checkboxSize)
            let boxColor: DisplayColor = isChecked ? .rgba(0, 180, 120, 255) : .rgba(60, 60, 60, 255)
            list.append(.roundRect(rect: checkboxRect, color: boxColor, cornerRadius: 4))
            list.append(.strokeRect(rect: checkboxRect, color: .rgba(160, 160, 160, 255), lineWidth: 1))
            if isChecked {
                let checkText = "✓"
                let checkWidth = BitmapFont.textWidth(checkText)
                let checkRect = DisplayRect(
                    x: checkboxX + max(0, (checkboxSize - checkWidth) / 2),
                    y: checkboxY,
                    width: checkWidth,
                    height: lh
                )
                list.append(.text(
                    rect: checkRect,
                    runs: [DisplayTextRun(text: checkText, color: .rgba(255, 255, 255, 255))],
                    baselineFromTop: BitmapFont.centeredBaseline(inHeight: checkboxSize)
                ))
            }
            let labelWidth = BitmapFont.textWidth(label)
            let labelRect = DisplayRect(
                x: checkboxX + checkboxSize + checkboxLabelGap,
                y: checkboxY,
                width: labelWidth,
                height: lh
            )
            list.append(.text(
                rect: labelRect,
                runs: [DisplayTextRun(text: label, color: .rgba(255, 255, 255, 255))],
                baselineFromTop: BitmapFont.centeredBaseline(inHeight: checkboxSize)
            ))
            let hitRect = DisplayRect(
                x: checkboxX,
                y: checkboxY,
                width: checkboxSize + checkboxLabelGap + labelWidth,
                height: checkboxSize
            )
            list.append(.hitRegion(rect: hitRect, actionTag: .titleModifierToggle(modifier)))
            checkboxY += checkboxSize + checkboxGap
        }

        // ---- Keypad grid: 3x4 (1-2-3 / 4-5-6 / 7-8-9 / Backspace-0-Clear) ----
        let keyH = metrics.controlHeight
        let gridTop = checkboxY + metrics.sectionGap
        var gridY = gridTop

        let keyRows: [[(String, DisplayActionTag?)]] = [
            [("1", .titleSeedDigit(1)), ("2", .titleSeedDigit(2)), ("3", .titleSeedDigit(3))],
            [("4", .titleSeedDigit(4)), ("5", .titleSeedDigit(5)), ("6", .titleSeedDigit(6))],
            [("7", .titleSeedDigit(7)), ("8", .titleSeedDigit(8)), ("9", .titleSeedDigit(9))],
            [("Backspace", .titleSeedBackspace), ("0", .titleSeedDigit(0)), ("Clear", .titleSeedClear)],
        ]

        for row in keyRows {
            var gx = gridX
            for (label, tag) in row {
                let keyRect = DisplayRect(x: gx, y: gridY, width: keyW, height: keyH)
                let isBackspaceClear = label == "Backspace" || label == "Clear"
                list.append(.roundRect(rect: keyRect, color: isBackspaceClear ? .rgba(70, 70, 70, 255) : .rgba(60, 60, 60, 255), cornerRadius: 6))
                list.append(.strokeRect(rect: keyRect, color: .rgba(160, 160, 160, 255), lineWidth: 1))
                let textWidth = BitmapFont.textWidth(label)
                let textRect = DisplayRect(x: gx + max(0, (keyW - textWidth) / 2), y: gridY, width: textWidth, height: lh)
                list.append(.text(
                    rect: textRect,
                    runs: [DisplayTextRun(text: label, color: .rgba(255, 255, 255, 255))],
                    baselineFromTop: BitmapFont.centeredBaseline(inHeight: keyH)
                ))
                if let tag { list.append(.hitRegion(rect: keyRect, actionTag: tag)) }
                gx += keyW + keyGap
            }
            gridY += keyH + metrics.rowGap
        }

        // ---- Random, Start: column right of the keypad, or row below it ----
        let buttonH = keyH
        let randomRect: DisplayRect
        let startRect: DisplayRect
        if metrics.buttonsBesideKeypad {
            let buttonX = gridX + 3 * keyW + 2 * keyGap
            randomRect = DisplayRect(x: buttonX, y: gridTop, width: keyW, height: buttonH)
            startRect = DisplayRect(x: buttonX, y: gridTop + buttonH + metrics.rowGap, width: keyW, height: buttonH)
        } else {
            let rowWidth = 3 * keyW + 2 * keyGap
            let buttonW = (rowWidth - keyGap) / 2
            randomRect = DisplayRect(x: gridX, y: gridY, width: buttonW, height: buttonH)
            startRect = DisplayRect(x: gridX + rowWidth - buttonW, y: gridY, width: buttonW, height: buttonH)
        }

        // Random button
        list.append(.roundRect(rect: randomRect, color: .rgba(60, 60, 60, 255), cornerRadius: 6))
        list.append(.strokeRect(rect: randomRect, color: .rgba(160, 160, 160, 255), lineWidth: 1))
        let randomTextWidth = BitmapFont.textWidth("Random")
        let randomTextRect = DisplayRect(x: randomRect.x + max(0, (randomRect.width - randomTextWidth) / 2), y: randomRect.y, width: randomTextWidth, height: lh)
        list.append(.text(
            rect: randomTextRect,
            runs: [DisplayTextRun(text: "Random", color: .rgba(255, 255, 255, 255))],
            baselineFromTop: BitmapFont.centeredBaseline(inHeight: buttonH)
        ))
        list.append(.hitRegion(rect: randomRect, actionTag: .titleSeedRandom))

        // Start button (disabled/no hit region when seed value doesn't parse as UInt64)
        let canStart = UInt64(state.seedEntryValue) != nil
        list.append(.roundRect(rect: startRect, color: .rgba(canStart ? 60 : 30, 60, 60, 255), cornerRadius: 6))
        list.append(.strokeRect(rect: startRect, color: .rgba(160, 160, 160, 255), lineWidth: 1))
        let startTextColor: DisplayColor = canStart ? .rgba(255, 255, 255, 255) : .rgba(120, 120, 120, 255)
        let startTextWidth = BitmapFont.textWidth("Start")
        let startTextRect = DisplayRect(x: startRect.x + max(0, (startRect.width - startTextWidth) / 2), y: startRect.y, width: startTextWidth, height: lh)
        list.append(.text(
            rect: startTextRect,
            runs: [DisplayTextRun(text: "Start", color: startTextColor)],
            baselineFromTop: BitmapFont.centeredBaseline(inHeight: buttonH)
        ))
        if canStart {
            list.append(.hitRegion(rect: startRect, actionTag: .titleSeedStart))
        }

        return list
    }

    // MARK: - Death summary overlay

    /// Renders a dimmed full-screen summary when `outcome == .died`.
    public static func summaryOverlay(width: Int, height: Int, state: DisplayListState) -> DisplayList {
        var list = DisplayList(width: width, height: height)

        // Dim scrim behind the summary panel.
        list.append(.fillRect(rect: DisplayRect(x: 0, y: 0, width: width, height: height),
                              color: .rgba(0, 0, 0, 140)))

        let lh = lineHeight(forFontSize: fontSize(forHeight: height))
        let op = outerPadding(forHeight: height)

        // Panel sized to fit all lines plus padding.
        let lineCount = summaryLines(state: state).count + 3 // header + buttons spacing
        let panelWidth = min(300, width - 2 * op)
        let panelHeight = lineCount * lh + 4 * op
        let panelX = max(op, (width - panelWidth) / 2)
        let panelY = max(op, (height - panelHeight) / 2)
        let panelRect = DisplayRect(x: panelX, y: panelY, width: panelWidth, height: panelHeight)
        list.append(.roundRect(rect: panelRect, color: .rgba(0, 0, 0, 220), cornerRadius: 8))

        // Text lines inside the panel.
        let contentX = panelX + op
        var lineTop = panelY + op
        for line in summaryLines(state: state) {
            let textRect = DisplayRect(x: contentX, y: lineTop, width: max(line.totalWidth, 1), height: lh)
            list.append(.text(rect: textRect, runs: line.runs, baselineFromTop: 6))
            lineTop += lh
        }

        // Buttons: Return to Title, New Run (fresh seed).
        let buttonHeight = lh + 8
        let buttonGap: Int = 8
        let buttonY = lineTop + op / 2
        let buttons: [(String, DisplayActionTag)] = [
            ("Return to Title", .deathToTitle),
            ("New Run", .titleNewRun),
        ]
        var bx = contentX
        for (title, tag) in buttons {
            let bw = max(52, BitmapFont.textWidth(title) + 16)
            let brect = DisplayRect(x: bx, y: buttonY, width: bw, height: buttonHeight)
            list.append(.roundRect(rect: brect, color: .rgba(60, 60, 60, 255), cornerRadius: 4))
            list.append(.strokeRect(rect: brect, color: .rgba(160, 160, 160, 255), lineWidth: 1))
            let tRect = DisplayRect(x: bx + 8, y: buttonY, width: bw - 16, height: lh)
            list.append(.text(rect: tRect, runs: [DisplayTextRun(text: title, color: .rgba(255, 255, 255, 255))], baselineFromTop: BitmapFont.centeredBaseline(inHeight: buttonHeight)))
            list.append(.hitRegion(rect: brect, actionTag: tag))
            bx += bw + buttonGap
        }

        return list
    }

    private static func summaryLines(state: DisplayListState) -> [HUDLine] {
        let red = DisplayColor.rgba(255, 0, 0, 255)
        let white = DisplayColor.rgba(255, 255, 255, 255)

        var lines: [HUDLine] = []
        lines.append(HUDLine(text: "RUN ENDED — DIED", bold: true, color: red))

        if let level = state.level, let biome = state.biomeName {
            lines.append(HUDLine(text: "Level \(level) • \(biome)"))
        } else if let level = state.level {
            lines.append(HUDLine(text: "Level \(level)"))
        }

        if let depth = state.depth {
            lines.append(HUDLine(text: "Depth \(depth)"))
        }

        lines.append(HUDLine(text: "Gold \(state.runGold)"))
        lines.append(HUDLine(text: "Time \(formatPlayTime(state.playTimeTicks))"))
        lines.append(HUDLine(text: "Kills \(state.kills)"))

        let cause = state.causeOfDeath ?? "unknown"
        lines.append(HUDLine(text: "Cause: \(cause)"))

        lines.append(HUDLine(text: "Session Best: Level \(state.sessionBestLevel) / Depth \(state.sessionBestDepth)", bold: true))

        let active: [String] = state.runModifiers.modifierNames
        lines.append(HUDLine(text: active.isEmpty ? "Modifiers: none" : "Modifiers: \(active.joined(separator: ", "))"))

        return lines
    }

    private static func formatPlayTime(_ ticks: UInt64) -> String {
        let seconds = Int(ticks / 60)
        return String(format: "%02d:%02d", seconds / 60, seconds % 60)
    }

    // MARK: - Public layout API (convenience wrappers for test/integration)

    /// Crafting panel only.
    public static func craftingPanel(width: Int, height: Int, state: DisplayListState) -> DisplayList {
        CraftingLayout.craftingPanel(width: width, height: height, state: state)
    }

    /// Stats overlay only.
    public static func statsOverlay(width: Int, height: Int, state: DisplayListState) -> DisplayList {
        StatsLayout.statsOverlay(width: width, height: height, state: state)
    }

    /// Help overlay only.
    public static func helpOverlay(width: Int, height: Int, state: DisplayListState) -> DisplayList {
        GuideLayout.helpOverlay(width: width, height: height, state: state)
    }

    // MARK: - Private helpers

    private enum LineKind { case normal, wandSlots }
    private struct HUDLine {
        var runs: [DisplayTextRun]
        var bold: Bool = false
        var color: DisplayColor = .rgba(255, 255, 255)
        var kind: LineKind = .normal
        // wand slot info — sized to wand capacity
        var slotWidths: [Int] = []
        var slotWidthTotal: Int = 0

        init(text: String, bold: Bool = false, color: DisplayColor = .rgba(255, 255, 255)) {
            self.runs = [DisplayTextRun(text: text, color: color, bold: bold)]
            self.bold = bold
            self.color = color
        }
        init(runs: [DisplayTextRun], bold: Bool = false, color: DisplayColor = .rgba(255, 255, 255)) {
            self.runs = runs
            self.bold = bold
            self.color = color
        }
        var totalWidth: Int {
            runs.reduce(0) { $0 + BitmapFont.textWidth($1.text) }
        }
    }

    private static func buildWandLine(state: DisplayListState, fs: Int) -> HUDLine {
        let lh = lineHeight(forFontSize: fs)
        var parts: [(text: String, color: DisplayColor)] = []
        var slotWidths: [Int] = Array(repeating: 0, count: state.wand.capacity)
        var slotTotal = 0
        for (i, slot) in state.wand.slots.enumerated() {
            let isActive = i == state.wand.activeSlotIndex
            if let spell = slot {
                let name = spell.blueprint.name
                var t = name
                if spell.cooldownRemaining > 0 {
                    t += " CD:\(spell.cooldownRemaining)"
                    parts.append((t, .rgba(255, 165, 0)))
                } else {
                    parts.append((t, isActive ? .rgba(255, 165, 0) : .rgba(255, 255, 255)))
                }
                if spell.blueprint.manaCost > 0 {
                    parts.append((" ⚡\(spell.blueprint.manaCost)", .rgba(0, 160, 255)))
                }
            } else {
                parts.append(("—", isActive ? .rgba(255, 165, 0) : .rgba(160, 160, 160)))
            }
            // width estimate: each part text width
            let w = parts.last.map { BitmapFont.textWidth($0.text) } ?? 0
            slotWidths[i] = max(w, lh)
            slotTotal += slotWidths[i]
            if i < state.wand.slots.count - 1 { parts.append(("  ", .rgba(255, 255, 255))) }
        }

        // Wand stat line: CAP CD RC MANA SPREAD
        let wandStats = "  CAP:\(state.wand.capacity) CD:\(state.wand.castDelayTicks) RC:\(state.wand.rechargeTimeTicks) MANA:\(state.wand.manaMax)/\(state.wand.manaRegenPerTick)/tick SPREAD:\(state.wand.spreadDegrees)deg"
        parts.append((wandStats, .rgba(160, 160, 160)))

        var runs: [DisplayTextRun] = []
        for (t, c) in parts {
            runs.append(DisplayTextRun(text: t, color: c, bold: false))
        }
        var line = HUDLine(runs: runs)
        line.kind = .wandSlots
        line.slotWidths = slotWidths
        line.slotWidthTotal = slotTotal
        return line
    }

    private static func buildManaLine(state: DisplayListState) -> HUDLine {
        let barWidth = 80
        let filled = barWidth * Int(state.manaPool.current) / max(Int(state.manaPool.maximum), 1)
        let empty = barWidth - filled
        let bar = String(repeating: "█", count: filled) + String(repeating: "░", count: empty)
        let text = "MANA \(bar) \(state.manaPool.current)"
        return HUDLine(text: text)
    }

    private struct ManaBarRect { var bg: DisplayRect; var fill: DisplayRect; var filled: Int }
    private static func manaBarRect(state: DisplayListState, contentX: Int, lineTop: Int, lh: Int) -> ManaBarRect? {
        let barWidth = 80
        let filled = barWidth * Int(state.manaPool.current) / max(Int(state.manaPool.maximum), 1)
        let bg = DisplayRect(x: contentX, y: lineTop, width: barWidth + 4, height: lh)
        let fill = DisplayRect(x: contentX + 2, y: lineTop + 2, width: max(filled, 0), height: max(lh - 4, 1))
        return ManaBarRect(bg: bg, fill: fill, filled: filled)
    }

    private static func statusLines(state: DisplayListState) -> [HUDLine] {
        if state.worldKind == .beacon {
            var lines: [HUDLine] = []
            lines.append(HUDLine(text: HUDGuideText.objective(outcome: beaconOutcome(state.outcome), collected: state.collectedBeacons)))
            if let warden = state.warden {
                lines.append(HUDLine(text: wardenLine(warden)))
            }
            return lines
        }
        guard let outcome = state.outcome else { return [] }
        switch outcome {
        case .playing:
            return [HUDLine(text: "Descend the shaft.")]
        case .won:
            return [HUDLine(text: "Run complete", bold: true, color: .rgba(0, 255, 0))]
        case .fell:
            return [HUDLine(text: "You fell too far. Try again!", bold: true, color: .rgba(255, 165, 0))]
        case .exhausted:
            return [HUDLine(text: "Run exhausted", bold: true, color: .rgba(255, 165, 0))]
        case .died:
            return [HUDLine(text: "You died", bold: true, color: .rgba(255, 0, 0))]
        }
    }

    private static func beaconOutcome(_ outcome: DisplayOutcome?) -> BeaconRun.Outcome? {
        switch outcome {
        case .playing: return .playing
        case .won: return .won
        case .fell: return .fell
        case .exhausted: return .exhausted
        case .died: return .exhausted
        case nil: return nil
        }
    }

    private static func wardenLine(_ warden: DisplayWarden) -> String {
        guard warden.alive else { return "Warden down" }
        var text = "Warden shield \(warden.shield)"
        if warden.burning { text += " • burning" }
        if let hazard = warden.lastHazardName { text += " • hit by \(hazard)" }
        return text
    }

    // MARK: - Layout constants (Int-only, scaled by height)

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
    private static func panelWidth(forWidth width: Int, height: Int) -> Int {
        if width >= 400 {
            return width * 45 / 100
        }
        return max(0, width - 2 * outerPadding(forHeight: height))
    }

    private static let fpsLocale = Locale(identifier: "en_US_POSIX")
    private static func formatFPS(_ fps: Double) -> String {
        if fps >= 1000 { return "999+" }
        let tenths = Int(fps * 10)
        return fps >= 100 ? "\(tenths / 10)" : "\(tenths / 10).\(tenths % 10)"
    }
}

// MARK: - Material name extension (display name)

extension SimulationCore.Material {
    /// Display name for HUD labels. `.empty` reads "Empty" (unlike wandName "Erase").
    var hudName: String {
        self == .empty ? "Empty" : wandName
    }
}