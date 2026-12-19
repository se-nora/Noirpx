/// Display-list layouts of the full-canvas screens: settings, pause overlay,
/// title screen, seed entry, and death summary (the sandbox scenario list and
/// playback panel are in `SandboxScreens.swift`). Pure, deterministic, Int-only;
/// sized from the canvas height. The `GameUI.standard` screen components draw
/// them; the in-game HUD lives in its own components (`HudBar`,
/// `InGameComponents.swift`).
import Foundation
import SimulationCore

public enum HUDLayout {
    // MARK: - Settings screen

    /// Attribution of the generated sound effects (docs/audio-licences.md).
    static let soundEffectsCredit = "Sound effects powered by Stability AI"

    /// Full-screen settings overlay: dim scrim + panel with a tab bar
    /// (Audio/Graphics/Controls/Accessibility) and the selected tab's content.
    /// A Close button in the title row dismisses the panel; the panel background
    /// has a `.hudPanel` hit region that absorbs clicks/taps on empty space
    /// (preventing accidental scrim dismissal). The panel lies inside the safe-area
    /// rect, and tabs and controls are placed from the panel's width: the tab bar
    /// takes fewer columns, option buttons wrap, and a control moves under its label
    /// when the panel is narrow. Spacing tightens when the roomy rows are too tall
    /// for the panel. The sound-effects credit closes the panel on every tab, on
    /// two lines when it is too wide for one.
    public static func settingsScreen(width: Int, height: Int, state: DisplayListState) -> DisplayList {
        var list = DisplayList(width: width, height: height)
        guard width > 0, height > 0 else { return list }

        let lh = lineHeight(forFontSize: fontSize(forHeight: height))
        let op = outerPadding(forHeight: height)
        let ip = innerPadding(forHeight: height)

        // ---- Scrim (full-screen dim) + modal hitRegion ----
        let canvas = DisplayRect(x: 0, y: 0, width: width, height: height)
        list.append(.fillRect(rect: canvas, color: .rgba(0, 0, 0, 160)))
        list.append(.hitRegion(rect: canvas, actionTag: .settingsClose))

        // ---- Panel, centered in the safe area ----
        let safe = state.safeAreaInsets
        let safeWidth = width - safe.left - safe.right
        let panelW = max(0, min(580, safeWidth - 2 * op))
        let panelH = max(0, height - safe.top - safe.bottom - 2 * op)
        let panelX = safe.left + (safeWidth - panelW) / 2
        let panelY = safe.top + op
        let panelRect = DisplayRect(x: panelX, y: panelY, width: panelW, height: panelH)

        // Panel hitRegion for absorption (appended AFTER scrim hitRegion).
        // Since hitTest iterates reversed, panel hitRegion wins over scrim for panel interior,
        // and body hitRegions (appended last) win over panel for tab/control areas.
        list.append(.hitRegion(rect: panelRect, actionTag: .hudPanel))

        // Panel visuals.
        list.append(.roundRect(rect: panelRect, color: .rgba(0, 0, 0, 220), cornerRadius: 8))
        list.append(.strokeRect(rect: panelRect, color: .rgba(160, 160, 160, 255), lineWidth: 1))

        // A narrow panel pads its sides less, down to 6, so two tab columns fit.
        let twoTabColumns = 2 * settingsTabMinimumWidth + settingsTabNarrowGap
        let sidePadding = min(ip, max(6, (panelW - twoTabColumns) / 2))
        let contentX = panelX + sidePadding
        let contentW = max(0, panelW - 2 * sidePadding)
        let contentBottom = panelY + panelH - ip
        let creditLines = BitmapFont.textWidth(soundEffectsCredit) <= contentW
            ? [soundEffectsCredit]
            : ["Sound effects powered by", "Stability AI"]
        let creditTop = contentBottom - creditLines.count * lh
        let bodyBottom = creditTop - 6

        func body(_ metrics: SettingsMetrics) -> (items: [DisplayItem], bottom: Int) {
            var body = DisplayList(width: width, height: height)

            // Title row is 44px tall to give the close button a 44×44 hit region fully inside the panel.
            // The SETTINGS title text remains vertically centered in the 44px row (using lh for text).
            // Tab bar starts below the 44px title row + sectionGap. Three-tier fitting (roomy/compact/veryCompact)
            // ensures content fits on all canvases including 480×270 short.
            let titleRowHeight = 44
            let closeTextW = BitmapFont.textWidth("Close")
            let closeW = max(44, closeTextW + 16)
            let closeRect = DisplayRect(x: contentX + contentW - closeW, y: panelY + ip, width: closeW, height: titleRowHeight)
            settingsButton("Close", rect: closeRect, fill: .rgba(60, 60, 60, 255), tag: .settingsClose, into: &body, metrics: metrics)

            body.append(.text(rect: DisplayRect(x: contentX, y: panelY + ip, width: max(0, contentW - closeW - 8), height: titleRowHeight), runs: [DisplayTextRun(text: "SETTINGS", color: .rgba(255, 255, 255, 255), bold: true)], baselineFromTop: BitmapFont.centeredBaseline(inHeight: titleRowHeight)))

            // Tab bar below title row (44px) + sectionGap.
            let tabBarY = panelY + ip + titleRowHeight + metrics.sectionGap
            let tabsBottom = settingsTabBar(into: &body, x: contentX, y: tabBarY, width: contentW, state: state, metrics: metrics)
            let y = tabsBottom + metrics.sectionGap
            let bottom: Int
            switch state.settingsTab {
            case .audio:
                bottom = audioTabContent(into: &body, x: contentX, y: y, width: contentW, state: state, metrics: metrics)
            case .graphics:
                bottom = stubTabContent(into: &body, title: "Graphics", subtitle: "Coming soon", x: contentX, y: y)
            case .controls:
                bottom = stubTabContent(into: &body, title: "Controls", subtitle: "Coming soon", x: contentX, y: y)
            case .accessibility:
                bottom = accessibilityTabContent(into: &body, x: contentX, y: y, width: contentW, state: state, metrics: metrics)
            }
            return (body.items, bottom)
        }

        let roomy = body(SettingsMetrics(lineHeight: lh, rowHeight: lh + 20, rowGap: 12, sectionGap: 16))
        let fitted: (items: [DisplayItem], bottom: Int)
        if roomy.bottom <= bodyBottom {
            fitted = roomy
        } else {
            let compact = body(SettingsMetrics(lineHeight: lh, rowHeight: max(24, lh + 8), rowGap: 4, sectionGap: 6))
            if compact.bottom <= bodyBottom {
                fitted = compact
            } else {
                fitted = body(SettingsMetrics(lineHeight: lh, rowHeight: max(24, lh + 8), rowGap: 2, sectionGap: 2))
            }
        }
        list.append(contentsOf: fitted.items)

        for (index, line) in creditLines.enumerated() {
            list.append(.text(rect: DisplayRect(x: contentX, y: creditTop + index * lh, width: BitmapFont.textWidth(line), height: lh), runs: [DisplayTextRun(text: line, color: .rgba(180, 180, 180, 255))], baselineFromTop: BitmapFont.centeredBaseline(inHeight: lh)))
        }

        return list
    }

    private struct SettingsMetrics {
        let lineHeight: Int
        let rowHeight: Int
        let rowGap: Int
        let sectionGap: Int
        var buttonHeight: Int { lineHeight + 8 }
    }

    /// Where a tab's labels and controls go. Every row of a tab shares one
    /// control column right of the widest label; when that column would be too
    /// narrow, controls span the full width under their labels instead.
    private struct SettingsColumns {
        let x: Int
        let width: Int
        let controlX: Int
        let controlWidth: Int
        let stacked: Bool

        init(x: Int, width: Int, labels: [String]) {
            let labelColumn = (labels.map { BitmapFont.textWidth($0) }.max() ?? 0) + 20
            stacked = width - labelColumn < 120
            self.x = x
            self.width = width
            controlX = stacked ? x : x + labelColumn
            controlWidth = max(0, stacked ? width : width - labelColumn)
        }
    }

    /// Draws a row's label and returns the y of the row's control line.
    private static func settingsLabel(_ label: String, into list: inout DisplayList, y: Int, columns: SettingsColumns, metrics: SettingsMetrics) -> Int {
        let boxHeight = columns.stacked ? metrics.lineHeight : metrics.rowHeight
        list.append(.text(rect: DisplayRect(x: columns.x, y: y, width: BitmapFont.textWidth(label), height: metrics.lineHeight), runs: [DisplayTextRun(text: label, color: .rgba(255, 255, 255, 255))], baselineFromTop: BitmapFont.centeredBaseline(inHeight: boxHeight)))
        return columns.stacked ? y + metrics.lineHeight : y
    }

    /// A bordered button with a centered label and its hit region.
    /// The hit region matches the visual rect.
    private static func settingsButton(_ title: String, rect: DisplayRect, fill: DisplayColor, stroke: DisplayColor = .rgba(160, 160, 160, 255), lineWidth: Int = 1, textColor: DisplayColor = .rgba(255, 255, 255, 255), tag: DisplayActionTag, into list: inout DisplayList, metrics: SettingsMetrics) {
        list.append(.roundRect(rect: rect, color: fill, cornerRadius: 4))
        list.append(.strokeRect(rect: rect, color: stroke, lineWidth: lineWidth))
        let textWidth = BitmapFont.textWidth(title)
        list.append(.text(rect: DisplayRect(x: rect.x + (rect.width - textWidth) / 2, y: rect.y, width: textWidth, height: metrics.lineHeight), runs: [DisplayTextRun(text: title, color: textColor)], baselineFromTop: BitmapFont.centeredBaseline(inHeight: rect.height)))
        list.append(.hitRegion(rect: rect, actionTag: tag))
    }

    /// The longest tab label with a 4 px inset on each side.
    private static var settingsTabMinimumWidth: Int {
        (SettingsTab.allCases.map { BitmapFont.textWidth($0.label) }.max() ?? 0) + 8
    }
    private static let settingsTabNarrowGap = 2

    /// Tabs in 4, 2, or 1 equal columns: the most that still hold the longest
    /// label. The gap narrows before a second column is given up. Returns the
    /// bottom of the bar.
    private static func settingsTabBar(into list: inout DisplayList, x: Int, y: Int, width: Int, state: DisplayListState, metrics: SettingsMetrics) -> Int {
        let tabs = SettingsTab.allCases
        let gap = width >= 2 * settingsTabMinimumWidth + 8 ? 8 : settingsTabNarrowGap
        let tabHeight = metrics.lineHeight + 10
        func cellWidth(_ columns: Int) -> Int { min(120, (width - (columns - 1) * gap) / columns) }
        let columns = [4, 2].first { cellWidth($0) >= settingsTabMinimumWidth } ?? 1
        let tabWidth = max(0, cellWidth(columns))

        var bottom = y
        for (index, tab) in tabs.enumerated() {
            let rect = DisplayRect(x: x + (index % columns) * (tabWidth + gap), y: y + (index / columns) * (tabHeight + gap), width: tabWidth, height: tabHeight)
            let active = state.settingsTab == tab
            settingsButton(tab.label, rect: rect,
                           fill: active ? .rgba(90, 90, 90, 255) : .rgba(60, 60, 60, 255),
                           textColor: active ? .rgba(255, 255, 255, 255) : .rgba(180, 180, 180, 255),
                           tag: .settingsTab(tab), into: &list, metrics: metrics)
            bottom = rect.y + rect.height
        }
        return bottom
    }

    /// Slider track, fill up to `fillProgress`, and thumb at `thumbProgress`
    /// (both 0...1), centered in the row at `y`.
    /// Returns the track geometry and thumb size for building track-only hit regions.
    @discardableResult
    private static func settingsSlider(into list: inout DisplayList, x: Int, y: Int, width: Int, fillProgress: Float, thumbProgress: Float, metrics: SettingsMetrics) -> (trackX: Int, trackY: Int, trackW: Int, trackH: Int, thumbSize: Int) {
        let trackHeight = 8
        let trackY = y + (metrics.rowHeight - trackHeight) / 2
        let trackRect = DisplayRect(x: x, y: trackY, width: width, height: trackHeight)
        list.append(.fillRect(rect: trackRect, color: .rgba(80, 80, 80, 255)))
        list.append(.strokeRect(rect: trackRect, color: .rgba(160, 160, 160, 255), lineWidth: 1))

        let fillWidth = max(1, Int((fillProgress * Float(width)).rounded()))
        list.append(.fillRect(rect: DisplayRect(x: x, y: trackY, width: fillWidth, height: trackHeight), color: .rgba(200, 200, 50, 255)))

        let thumbSize = 24
        let thumbX = x + max(0, Int((thumbProgress * Float(width - thumbSize)).rounded()))
        let thumbRect = DisplayRect(x: thumbX, y: y + (metrics.rowHeight - thumbSize) / 2, width: thumbSize, height: thumbSize)
        list.append(.roundRect(rect: thumbRect, color: .rgba(240, 240, 240, 255), cornerRadius: 4))
        list.append(.strokeRect(rect: thumbRect, color: .rgba(160, 160, 160, 255), lineWidth: 1))

        return (trackX: x, trackY: trackY, trackW: width, trackH: trackHeight, thumbSize: thumbSize)
    }

    private static func settingsValue(_ text: String, into list: inout DisplayList, x: Int, y: Int, metrics: SettingsMetrics) {
        list.append(.text(rect: DisplayRect(x: x, y: y, width: BitmapFont.textWidth(text), height: metrics.lineHeight), runs: [DisplayTextRun(text: text, color: .rgba(180, 180, 180, 255))], baselineFromTop: BitmapFont.centeredBaseline(inHeight: metrics.rowHeight)))
    }

    /// Audio tab: Master/SFX/Music sliders + Mute toggle. Returns the content bottom.
    private static func audioTabContent(into list: inout DisplayList, x: Int, y: Int, width: Int, state: DisplayListState, metrics: SettingsMetrics) -> Int {
        let rows: [(label: String, volume: Float, tag: (Int, Int, Int, Int, Int, Int) -> DisplayActionTag)] = [
            ("Master", state.masterVolume, DisplayActionTag.adjustMasterVolume),
            ("SFX", state.sfxVolume, DisplayActionTag.adjustSfxVolume),
            ("Music", state.musicVolume, DisplayActionTag.adjustMusicVolume),
        ]
        let columns = SettingsColumns(x: x, width: width, labels: rows.map { $0.label })
        let trackW = max(0, columns.controlWidth - 8 - BitmapFont.textWidth("100%"))

        var rowY = y
        for (label, volume, tag) in rows {
            // Rounded, not truncated: Float(53) / 100 * 100 is just under 53.
            let percent = Int((volume * 100).rounded())
            let controlY = settingsLabel(label, into: &list, y: rowY, columns: columns, metrics: metrics)
            let geometry = settingsSlider(into: &list, x: columns.controlX, y: controlY, width: trackW, fillProgress: volume, thumbProgress: volume, metrics: metrics)
            settingsValue("\(percent)%", into: &list, x: columns.controlX + trackW + 8, y: controlY, metrics: metrics)
            let trackRect = DisplayRect(x: geometry.trackX, y: controlY, width: geometry.trackW, height: metrics.rowHeight)
            list.append(.hitRegion(rect: trackRect, actionTag: tag(geometry.trackX, geometry.trackY, geometry.trackW, geometry.trackH, geometry.thumbSize, percent)))
            rowY = controlY + metrics.rowHeight + metrics.rowGap
        }

        let muteLabel = state.isMuted ? "Muted" : "Unmuted"
        let muteRect = DisplayRect(x: x, y: rowY, width: min(width, 120), height: metrics.buttonHeight)
        settingsButton(muteLabel, rect: muteRect, fill: .rgba(60, 60, 60, 255), tag: .settingsToggleMute, into: &list, metrics: metrics)
        return muteRect.y + muteRect.height
    }

    /// Accessibility tab: colorblind choices, text scale, and two toggles.
    /// Returns the content bottom.
    private static func accessibilityTabContent(into list: inout DisplayList, x: Int, y: Int, width: Int, state: DisplayListState, metrics: SettingsMetrics) -> Int {
        let columns = SettingsColumns(x: x, width: width, labels: ["Colorblind", "Text Scale", "Reduced Motion", "High Contrast"])
        let buttonH = metrics.buttonHeight
        let buttonInset = (metrics.rowHeight - buttonH) / 2

        // Colorblind mode selector (segmented option buttons, wrapping)
        let colorblindModes: [(String, String)] = [
            ("Off", "none"),
            ("Protanopia", "protanopia"),
            ("Deuteranopia", "deuteranopia"),
            ("Tritanopia", "tritanopia"),
            ("Achromatopsia", "achromatopsia"),
        ]
        var controlY = settingsLabel("Colorblind", into: &list, y: y, columns: columns, metrics: metrics)
        let buttonGap = 8
        var buttonX = columns.controlX
        var buttonY = controlY + buttonInset
        for (label, mode) in colorblindModes {
            let bw = min(columns.controlWidth, max(80, BitmapFont.textWidth(label) + 16))
            if buttonX > columns.controlX && buttonX + bw > columns.controlX + columns.controlWidth {
                buttonX = columns.controlX
                buttonY += buttonH + metrics.rowGap
            }
            let isActive = state.colorblindMode == mode
            settingsButton(label, rect: DisplayRect(x: buttonX, y: buttonY, width: bw, height: buttonH),
                           fill: isActive ? .rgba(80, 120, 80, 255) : .rgba(60, 60, 60, 255),
                           stroke: isActive ? .rgba(120, 200, 120, 255) : .rgba(160, 160, 160, 255),
                           lineWidth: isActive ? 2 : 1,
                           tag: .setColorblindMode(mode), into: &list, metrics: metrics)
            buttonX += bw + buttonGap
        }

        var rowY = buttonY + buttonH + buttonInset + metrics.rowGap

        // Text scale slider: 5 discrete steps matching Colorblind.TextScale
        let steps: [Float] = [0.75, 1.0, 1.25, 1.5, 2.0]
        // Nearest step to state.textScale, ties round up
        var currentStep = 0
        var bestDist = abs(state.textScale - steps[0])
        for (i, step) in steps.enumerated() {
            let dist = abs(state.textScale - step)
            if dist < bestDist || (dist == bestDist && step > steps[currentStep]) {
                bestDist = dist
                currentStep = i
            }
        }

        controlY = settingsLabel("Text Scale", into: &list, y: rowY, columns: columns, metrics: metrics)
        let trackW = max(0, columns.controlWidth - 8 - BitmapFont.textWidth("0.00x"))
        // Fill and thumb sit at the center of the current step
        let progress = (Float(currentStep) + 0.5) / Float(steps.count)
        _ = settingsSlider(into: &list, x: columns.controlX, y: controlY, width: trackW, fillProgress: progress, thumbProgress: progress, metrics: metrics)
        settingsValue(String(format: "%.2fx", steps[currentStep]), into: &list, x: columns.controlX + trackW + 8, y: controlY, metrics: metrics)

        // Segmented hit regions, one per step, each covering 1/5 of the track
        let segmentW = max(1, trackW / steps.count)
        for (i, step) in steps.enumerated() {
            list.append(.hitRegion(rect: DisplayRect(x: columns.controlX + i * segmentW, y: controlY, width: segmentW, height: metrics.rowHeight), actionTag: .setTextScale(step)))
        }

        rowY = controlY + metrics.rowHeight + metrics.rowGap

        let toggles: [(String, Bool, DisplayActionTag)] = [
            ("Reduced Motion", state.reducedMotion, .setReducedMotion(!state.reducedMotion)),
            ("High Contrast", state.highContrast, .setHighContrast(!state.highContrast)),
        ]
        var bottom = rowY
        for (label, isOn, tag) in toggles {
            controlY = settingsLabel(label, into: &list, y: rowY, columns: columns, metrics: metrics)
            settingsButton(isOn ? "On" : "Off",
                           rect: DisplayRect(x: columns.controlX, y: controlY + buttonInset, width: min(columns.controlWidth, 80), height: buttonH),
                           fill: .rgba(60, 60, 60, 255), tag: tag, into: &list, metrics: metrics)
            bottom = controlY + metrics.rowHeight
            rowY = bottom + metrics.rowGap
        }

        return bottom
    }

    /// Labeled stub for tabs without controls. Returns the content bottom.
    private static func stubTabContent(into list: inout DisplayList, title: String, subtitle: String, x: Int, y: Int) -> Int {
        list.append(.text(rect: DisplayRect(x: x, y: y, width: BitmapFont.textWidth(title), height: 24), runs: [DisplayTextRun(text: title, color: .rgba(255, 255, 255, 255), bold: true)], baselineFromTop: 6))
        list.append(.text(rect: DisplayRect(x: x, y: y + 28, width: BitmapFont.textWidth(subtitle), height: 20), runs: [DisplayTextRun(text: subtitle, color: .rgba(160, 160, 160, 255))], baselineFromTop: 6))
        return y + 48
    }

    // MARK: - Pause overlay

    /// Full-screen pause overlay: dim scrim (with modal hitRegion) + centered panel with 6 buttons.
    /// Save & Quit is greyed with no hit region unless `state.saveAllowed`. While the
    /// save picker is visible the overlay is only the dim scrim (the picker draws the screen);
    /// while a picker or confirmation is set but not visible it adds no hit regions.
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
        // While the save picker is open it draws the whole screen over this
        // scrim, so the panel and buttons stay out.
        if slotPickerVisible(state) { return list }
        // Scrim hitRegion catches taps outside panel/buttons for modal consumption.
        // While the slot picker or its confirmation is open they own every tap,
        // so the pause overlay only draws.
        let modalOpen = state.slotPicker != nil || state.slotConfirmation != nil
        if !modalOpen {
            list.append(.hitRegion(
                rect: DisplayRect(x: 0, y: 0, width: width, height: height),
                actionTag: .pauseResume
            ))
        }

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

        // Status error (failed save): the rest of the title row, right of "PAUSED".
        if let statusError = state.statusError, !statusError.isEmpty {
            let errorX = titleRect.x + BitmapFont.textWidth("PAUSED") + 2 * BitmapFont.glyphWidth
            let errorMaxWidth = max(0, titleRect.x + titleRect.width - errorX)
            let errorText = fittedLine(statusError, maxWidth: errorMaxWidth)
            if !errorText.isEmpty {
                list.append(.text(
                    rect: DisplayRect(x: errorX, y: titleRect.y, width: BitmapFont.textWidth(errorText), height: lh),
                    runs: [DisplayTextRun(text: errorText, color: HUDPanelStyle.error)],
                    baselineFromTop: 6
                ))
            }
        }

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
            let enabled = tag != .pauseSaveQuit || state.saveAllowed
            let brect = DisplayRect(x: buttonX, y: buttonY, width: buttonW, height: buttonH)
            list.append(.roundRect(rect: brect, color: .rgba(60, 60, 60, 255), cornerRadius: 6))
            list.append(.strokeRect(rect: brect, color: .rgba(160, 160, 160, 255), lineWidth: 1))
            let textRect = DisplayRect(x: buttonX + 16, y: buttonY, width: max(0, buttonW - 32), height: lh)
            let labelColor = enabled ? DisplayColor.rgba(255, 255, 255, 255) : .rgba(120, 120, 120, 255)
            list.append(.text(rect: textRect, runs: [DisplayTextRun(text: title, color: labelColor)], baselineFromTop: BitmapFont.centeredBaseline(inHeight: buttonH)))
            if enabled && !modalOpen {
                list.append(.hitRegion(rect: brect, actionTag: tag))
            }
            buttonY += buttonH + buttonGap
        }

        return list
    }

    // MARK: - Title screen

    /// Header geometry shared by the title screen and the slot picker: the
    /// logo rect, the version line's top, and the top of the content below the
    /// version line and the status-error line (the first button's y).
    static func titleHeader(width: Int, height: Int) -> (logoRect: DisplayRect, versionY: Int, contentTop: Int) {
        let lh = lineHeight(forFontSize: fontSize(forHeight: height))
        let logoHeight = BitmapFont.glyphHeight * titleLogoScale
        let logoWidth = BitmapFont.textWidth(titleLogoText, scale: titleLogoScale)
        let logoRect = DisplayRect(
            x: max(0, (width - logoWidth) / 2),
            y: height / 3 - logoHeight / 2,
            width: logoWidth,
            height: logoHeight
        )
        let versionY = logoRect.y + logoRect.height + lh / 2
        return (logoRect, versionY, versionY + lh + lh)
    }

    private static let titleLogoText = "NOIRPX"
    private static let titleLogoScale = 3

    /// Builds the title screen display list: full-screen background, a large
    /// "NOIRPX" logo via `BitmapFont` at scale 3, the version string, and a
    /// centered button panel (New Run, Daily Run, Streamed Run, Continue,
    /// Sandbox, Settings, Quit on macOS).
    /// While `state.slotPicker` is open the button panel is skipped (no
    /// drawing, no hit regions); the background, logo, version, and status
    /// error still draw.
    /// Returns an empty `DisplayList` when `state.titleScreen == false`.
    /// Pure: takes state in, returns a DisplayList out; never mutates the world.
    public static func titleScreen(width: Int, height: Int, state: DisplayListState) -> DisplayList {
        var list = DisplayList(width: width, height: height)
        guard state.titleScreen, width > 0, height > 0 else { return list }

        let fs = fontSize(forHeight: height)
        let lh = lineHeight(forFontSize: fs)
        let op = outerPadding(forHeight: height)
        let header = titleHeader(width: width, height: height)
        let logoRect = header.logoRect

        // ---- Full-screen background ----
        list.append(.fillRect(
            rect: DisplayRect(x: 0, y: 0, width: width, height: height),
            color: .rgba(10, 10, 16, 255)
        ))

        // ---- Logo: "NOIRPX" centered in top third ----
        let logoText = titleLogoText
        let logoScale = titleLogoScale
        let logoHeight = logoRect.height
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
            y: header.versionY,
            width: versionWidth,
            height: lh
        )
        list.append(.text(
            rect: versionRect,
            runs: [DisplayTextRun(text: versionText, color: .rgba(200, 200, 200, 255))],
            baselineFromTop: 6
        ))

        // ---- Status error (failed load): the `lh` gap between version and the content below ----
        if let statusError = state.statusError, !statusError.isEmpty {
            let errorText = fittedLine(statusError, maxWidth: width - 2 * op)
            if !errorText.isEmpty {
                let errorWidth = BitmapFont.textWidth(errorText)
                list.append(.text(
                    rect: DisplayRect(
                        x: max(0, (width - errorWidth) / 2),
                        y: versionRect.y + versionRect.height,
                        width: errorWidth,
                        height: lh
                    ),
                    runs: [DisplayTextRun(text: errorText, color: HUDPanelStyle.error)],
                    baselineFromTop: 6
                ))
            }
        }

        // The slot picker replaces the button panel.
        guard state.slotPicker == nil else { return list }

        // ---- Button panel (centered vertical stack) ----
        // Deterministic fit for small viewports (shrink-only, never stretch).
        let available = height - header.contentTop
        let minGap = 4
        let maxGap = 10
        let isMacOS = {
            #if os(macOS)
            return true
            #else
            return false
            #endif
        }()
        // Buttons rendered: New Run, Daily Run, Streamed Run, Continue (always rendered, enabled/disabled), Sandbox, Settings, Quit (macOS only)
        let buttonCount = isMacOS ? 7 : 6
        // buttonHeight: lh+8 at most, shrunk to fit; below lh+4 only when the
        // stack would otherwise run off a short canvas (7 buttons at 270 px),
        // never below the label's own line height.
        let buttonHeight = max(lh, min(lh + 8, (available - (buttonCount - 1) * minGap) / buttonCount))
        // buttonGap: clamp between minGap and maxGap, distribute remaining space
        let buttonGap = buttonCount > 1 ? min(maxGap, max(minGap, (available - buttonCount * buttonHeight) / (buttonCount - 1))) : 0

        let buttonW = max(180, width / 2)
        let bx = (width - buttonW) / 2
        var by = header.contentTop

        // `trailingText` sits at the button's right edge with the label moved to
        // its left edge; when both do not fit the button it is dropped and the
        // label stays centered.
        func addButton(
            title: String,
            rect: DisplayRect,
            tag: DisplayActionTag,
            enabled: Bool = true,
            textColor: DisplayColor = .rgba(255, 255, 255, 255),
            trailingText: String? = nil
        ) {
            list.append(.roundRect(rect: rect, color: .rgba(60, 60, 60, 255), cornerRadius: 6))
            list.append(.strokeRect(rect: rect, color: .rgba(160, 160, 160, 255), lineWidth: 1))
            let baseline = BitmapFont.centeredBaseline(inHeight: rect.height)
            let titleWidth = BitmapFont.textWidth(title)
            let inset = 8
            let textGap = 8
            if let trailingText,
               inset + titleWidth + textGap + BitmapFont.textWidth(trailingText) + inset <= rect.width {
                let trailingWidth = BitmapFont.textWidth(trailingText)
                list.append(.text(
                    rect: DisplayRect(x: rect.x + inset, y: rect.y, width: titleWidth, height: rect.height),
                    runs: [DisplayTextRun(text: title, color: textColor)],
                    baselineFromTop: baseline
                ))
                list.append(.text(
                    rect: DisplayRect(x: rect.x + rect.width - inset - trailingWidth, y: rect.y,
                                      width: trailingWidth, height: rect.height),
                    runs: [DisplayTextRun(text: trailingText, color: .rgba(200, 200, 200, 255))],
                    baselineFromTop: baseline
                ))
            } else {
                // Center the label in its button.
                let textRect = DisplayRect(x: rect.x + max(0, (rect.width - titleWidth) / 2), y: rect.y,
                                           width: min(titleWidth, rect.width), height: rect.height)
                list.append(.text(
                    rect: textRect,
                    runs: [DisplayTextRun(text: title, color: textColor)],
                    baselineFromTop: baseline
                ))
            }
            if enabled {
                list.append(.hitRegion(rect: rect, actionTag: tag))
            }
        }

        // New Run
        let newRunRect = DisplayRect(x: bx, y: by, width: buttonW, height: buttonHeight)
        addButton(title: "New Run", rect: newRunRect, tag: .titleNewRun)
        by += buttonHeight + buttonGap

        // Daily Run
        let dailyRunRect = DisplayRect(x: bx, y: by, width: buttonW, height: buttonHeight)
        addButton(
            title: "Daily Run",
            rect: dailyRunRect,
            tag: .titleDailyRun,
            trailingText: state.dailyBestDepth > 0 ? "Daily best: \(state.dailyBestDepth)" : nil
        )
        by += buttonHeight + buttonGap

        // Streamed Run
        let streamedRunRect = DisplayRect(x: bx, y: by, width: buttonW, height: buttonHeight)
        addButton(title: "Streamed Run", rect: streamedRunRect, tag: .titleStreamedRun)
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
        by += buttonHeight + buttonGap

        // Sandbox (the showcase scenario list)
        let sandboxRect = DisplayRect(x: bx, y: by, width: buttonW, height: buttonHeight)
        addButton(title: "Sandbox", rect: sandboxRect, tag: .titleSandbox)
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

        // Panel sized to its content: the padded lines, then the buttons.
        let panelWidth = min(300, width - 2 * op)
        let lines = summaryLines(state: state, maxTextWidth: panelWidth - 2 * op)
        let buttonHeight = lh + 8
        let buttonGap: Int = 8
        let panelHeight = op + lines.count * lh + op / 2 + buttonHeight + op
        let panelX = max(op, (width - panelWidth) / 2)
        let panelY = max(op, (height - panelHeight) / 2)
        let panelRect = DisplayRect(x: panelX, y: panelY, width: panelWidth, height: panelHeight)
        list.append(.roundRect(rect: panelRect, color: .rgba(0, 0, 0, 220), cornerRadius: 8))

        // Text lines inside the panel.
        let contentX = panelX + op
        var lineTop = panelY + op
        for line in lines {
            let textRect = DisplayRect(x: contentX, y: lineTop, width: max(line.totalWidth, 1), height: lh)
            list.append(.text(rect: textRect, runs: line.runs, baselineFromTop: 6))
            lineTop += lh
        }

        // Buttons: Return to Title, New Run (fresh seed).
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

    private static func summaryLines(state: DisplayListState, maxTextWidth: Int) -> [HUDLine] {
        let red = DisplayColor.rgba(255, 0, 0, 255)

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

        // Acquisition order is not published (runs hold perks in a Set), so the
        // perks follow PerkType declaration order: the same list for equal sets.
        // It becomes acquisition order if a source for it is ever published.
        let perks = PerkType.allCases.filter { state.activePerks.contains($0) }.map(PerkText.name)
        for text in summaryListLines(label: "Perks:", items: perks,
                                     maxLines: summaryPerkLineCap, maxWidth: maxTextWidth) {
            lines.append(HUDLine(text: text))
        }
        let spells = state.wand.slots.compactMap { $0?.blueprint.name }
        for text in summaryListLines(label: "Wand:", items: spells,
                                     maxLines: summaryWandLineCap, maxWidth: maxTextWidth) {
            lines.append(HUDLine(text: text))
        }

        return lines
    }

    private static let summaryContinuationIndent = "  "
    /// Lines the perk and wand lists take at most; 9 fixed lines plus these 5 are
    /// the most the panel holds on a 480x270 canvas.
    private static let summaryPerkLineCap = 3
    private static let summaryWandLineCap = 2

    /// `label` and `items` joined by ", " in at most `maxLines` lines, each at
    /// most `maxWidth` px wide (`BitmapFont.textWidth`); "\(label) none" when
    /// `items` is empty. Continuation lines start with two spaces. A line break
    /// falls after a comma, which counts toward the fit check; the overall last
    /// item has none. A list that does not fit ends its last line with
    /// "+N more", N counting the items left out.
    private static func summaryListLines(label: String, items: [String],
                                         maxLines: Int, maxWidth: Int) -> [String] {
        guard !items.isEmpty else { return [fittedLine("\(label) none", maxWidth: maxWidth)] }
        let lastIndex = items.count - 1
        var lines: [String] = []
        var next = 0
        while next < items.count {
            let lead = lines.isEmpty ? label + " " : summaryContinuationIndent
            if lines.count == maxLines - 1 {
                lines.append(summaryFinalListLine(lead: lead, rest: Array(items[next...]), maxWidth: maxWidth))
                break
            }
            var line = lead + items[next] + (next < lastIndex ? "," : "")
            if BitmapFont.textWidth(line) > maxWidth {
                // Not even one item fits: cut it, which still makes progress.
                lines.append(fittedLine(line, maxWidth: maxWidth))
                next += 1
                continue
            }
            next += 1
            while next < items.count {
                let candidate = line + " " + items[next] + (next < lastIndex ? "," : "")
                guard BitmapFont.textWidth(candidate) <= maxWidth else { break }
                line = candidate
                next += 1
            }
            lines.append(line)
        }
        return lines
    }

    /// The last line a list may take: all of `rest` if it fits, else the most
    /// items of it that leave room for "+N more".
    private static func summaryFinalListLine(lead: String, rest: [String], maxWidth: Int) -> String {
        let all = lead + rest.joined(separator: ", ")
        if BitmapFont.textWidth(all) <= maxWidth { return all }
        for kept in stride(from: rest.count - 1, through: 0, by: -1) {
            let shown = rest[0..<kept].joined(separator: ", ")
            let text = lead + shown + (kept > 0 ? " " : "") + "+\(rest.count - kept) more"
            if BitmapFont.textWidth(text) <= maxWidth { return text }
        }
        return fittedLine(lead + "+\(rest.count) more", maxWidth: maxWidth)
    }

    static func formatPlayTime(_ ticks: UInt64) -> String {
        let seconds = Int(ticks / 60)
        return String(format: "%02d:%02d", seconds / 60, seconds % 60)
    }

    /// `text` normalized to the bitmap font and cut to fit `maxWidth` pixels on
    /// one line: ending in "..." when it was cut, empty when even "x..." does
    /// not fit.
    static func fittedLine(_ text: String, maxWidth: Int) -> String {
        let normalized = BitmapFont.normalize(text)
        if BitmapFont.textWidth(normalized) <= maxWidth { return normalized }
        let maxChars = maxWidth / BitmapFont.glyphWidth
        guard maxChars >= 4 else { return "" }
        return String(normalized.prefix(maxChars - 3)) + "..."
    }

    // MARK: - Private helpers

    /// One line of summary text: its runs and their total advance.
    private struct HUDLine {
        var runs: [DisplayTextRun]

        init(text: String, bold: Bool = false, color: DisplayColor = .rgba(255, 255, 255)) {
            self.runs = [DisplayTextRun(text: text, color: color, bold: bold)]
        }
        var totalWidth: Int {
            runs.reduce(0) { $0 + BitmapFont.textWidth($1.text) }
        }
    }

    // MARK: - Layout constants (Int-only, scaled by height)

    static func fontSize(forHeight height: Int) -> Int {
        min(12, max(8, height * 8 / 100))
    }
    static func lineHeight(forFontSize size: Int) -> Int {
        size * 14 / 12
    }
    static func outerPadding(forHeight height: Int) -> Int {
        min(16, max(3, height * 5 / 100))
    }
    static func innerPadding(forHeight height: Int) -> Int {
        min(10, max(2, height * 35 / 1000))
    }
}
