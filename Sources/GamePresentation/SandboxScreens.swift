/// The sandbox screens of the standard HUD tree: the scenario list (opened
/// from the title screen's Sandbox button) and the playback panel drawn over a
/// playing showcase scenario. GamePresentation does not depend on the
/// scenario library: the host hands the catalog over as strings
/// (`SandboxListDisplay`, `SandboxPlaybackDisplay`). Layouts are pure,
/// deterministic, Int-only, sized from the canvas height like the other
/// screens (`HUDLayout`), and keep every control inside the canvas safe area
/// (`DisplayListState.safeAreaInsets`; the standard tree draws at scale 1, so
/// canvas pixels are display-list pixels).
import Foundation
import SimulationCore

/// What the scenario list shows.
public struct SandboxListDisplay: Equatable, Sendable {
    /// Scenario titles in catalog order: entry `i` plays catalog index `i`.
    public let titles: [String]
    /// Requested page, 0-based; the layout clamps it into the page range.
    public let page: Int
    /// Catalog failure, shown in place of the entries (the host then passes no titles).
    public let error: String?

    public init(titles: [String], page: Int = 0, error: String? = nil) {
        self.titles = titles
        self.page = page
        self.error = error
    }
}

/// What the playback panel shows over a playing scenario.
public struct SandboxPlaybackDisplay: Equatable, Sendable {
    /// Title of the playing scenario.
    public let title: String
    /// The time box has run out and the run holds its final tick.
    public let finished: Bool
    /// Runner failure, shown under the controls.
    public let error: String?

    public init(title: String, finished: Bool = false, error: String? = nil) {
        self.title = title
        self.finished = finished
        self.error = error
    }
}

extension DisplayListState {
    /// The display state of scenario playback. Every in-run field keeps its
    /// default (no meters, panels, touch controls, map, or death summary), so
    /// the standard tree draws only the playback panel over the world; this is
    /// the only way to build a playback state.
    public static func sandboxPlayback(
        _ playback: SandboxPlaybackDisplay,
        version: String,
        viewportWidth: Int,
        viewportHeight: Int,
        safeAreaInsets: HUDInsets = .zero,
        minimumTouchTarget: Int = 44,
        textScale: Float = 1.0,
        reducedMotion: Bool = false,
        highContrast: Bool = false,
        colorblindMode: String = "none"
    ) -> DisplayListState {
        DisplayListState(
            version: version,
            worldKind: .cave,
            seed: 0,
            worldWidth: 0,
            worldHeight: 0,
            tick: 0,
            selectedMaterial: .sand,
            minimumTouchTarget: minimumTouchTarget,
            textScale: textScale,
            reducedMotion: reducedMotion,
            highContrast: highContrast,
            colorblindMode: colorblindMode,
            viewportWidth: viewportWidth,
            viewportHeight: viewportHeight,
            safeAreaInsets: safeAreaInsets,
            sandboxPlayback: playback
        )
    }
}

extension HUDLayout {
    /// How the scenario list splits the catalog into pages on one canvas.
    public struct SandboxListPaging: Equatable, Sendable {
        /// Entries that fit between the heading and the bottom controls (at least 1).
        public let entriesPerPage: Int
        /// Pages needed for every entry (at least 1).
        public let pageCount: Int
        /// The requested page clamped into `0..<pageCount`.
        public let page: Int
        /// Catalog indices of the entries on `page`.
        public let entryRange: Range<Int>
    }

    /// Text drawn by the sandbox screens.
    static let sandboxHeading = "Sandbox"
    static let sandboxEmptyText = "No scenarios"
    static let sandboxFinishedText = "Finished"

    private static let sandboxGap = 6
    private static let sandboxMaxEntryWidth = 360
    private static let sandboxBackground = DisplayColor.rgba(10, 10, 16, 255)
    private static let sandboxPanel = DisplayColor.rgba(0, 0, 0, 255)
    private static let sandboxError = DisplayColor.rgba(255, 90, 90, 255)
    private static let sandboxDim = DisplayColor.rgba(120, 120, 120, 255)
    private static let sandboxFinished = DisplayColor.rgba(255, 215, 0, 255)

    /// `text` (normalized to the bitmap font) when it is at most `maxWidth`
    /// pixels wide; otherwise its longest prefix that fits with "..." appended;
    /// "" when not even "..." fits.
    public static func fitText(_ text: String, maxWidth: Int) -> String {
        let normalized = BitmapFont.normalize(text)
        if BitmapFont.textWidth(normalized) <= maxWidth { return normalized }
        let ellipsis = "..."
        let room = maxWidth - BitmapFont.textWidth(ellipsis)
        guard room >= 0 else { return "" }
        var prefix = String(normalized.prefix(room / BitmapFont.glyphWidth))
        while prefix.last == " " { prefix.removeLast() }
        return prefix + ellipsis
    }

    /// Geometry of the scenario list on one canvas.
    ///
    /// Bold heading at the top of the safe area; Back at the bottom left; when
    /// the catalog needs more than one page, Prev, "page/count", and Next at
    /// the bottom right (in their own row above Back when the canvas is too
    /// narrow for both); the entries fill the band between.
    private struct SandboxListGeometry {
        let lineHeight: Int
        let left: Int
        let right: Int
        let top: Int
        /// Height of entries and buttons: a text line plus padding, at least
        /// the minimum touch target.
        let controlHeight: Int
        let bandTop: Int
        let backRowY: Int
        /// Row of Prev / page / Next; nil when there is only one page.
        let pagerRowY: Int?
        let paging: HUDLayout.SandboxListPaging
        let count: Int

        var contentWidth: Int { max(0, right - left) }

        init(width: Int, height: Int, state: DisplayListState) {
            let lh = HUDLayout.lineHeight(forFontSize: HUDLayout.fontSize(forHeight: height))
            let op = HUDLayout.outerPadding(forHeight: height)
            let gap = HUDLayout.sandboxGap
            let safe = state.safeAreaInsets
            let display = state.sandboxList
            let count = display?.error == nil ? (display?.titles.count ?? 0) : 0
            let controlHeight = max(lh + 8, state.minimumTouchTarget)

            let left = safe.left + op
            let right = width - safe.right - op
            let top = safe.top + op
            let backRowY = height - safe.bottom - op - controlHeight
            let bandTop = top + lh + gap

            func perPage(bandBottom: Int) -> Int {
                max(1, (bandBottom - bandTop + gap) / (controlHeight + gap))
            }
            func pages(_ perPage: Int) -> Int {
                max(1, (count + perPage - 1) / perPage)
            }

            var entriesPerPage = perPage(bandBottom: backRowY - gap)
            var pagerRowY: Int?
            if pages(entriesPerPage) > 1 {
                let inline = HUDLayout.sandboxBackWidth(state: state) + gap
                    + HUDLayout.sandboxPagerWidth(count: count, state: state) <= max(0, right - left)
                if inline {
                    pagerRowY = backRowY
                } else {
                    let row = backRowY - gap - controlHeight
                    pagerRowY = row
                    entriesPerPage = perPage(bandBottom: row - gap)
                }
            }
            let pageCount = pages(entriesPerPage)
            let page = min(max(0, display?.page ?? 0), pageCount - 1)
            let first = min(count, page * entriesPerPage)
            let last = min(count, first + entriesPerPage)

            self.lineHeight = lh
            self.left = left
            self.right = right
            self.top = top
            self.controlHeight = controlHeight
            self.bandTop = bandTop
            self.backRowY = backRowY
            self.pagerRowY = pageCount > 1 ? pagerRowY : nil
            self.paging = HUDLayout.SandboxListPaging(entriesPerPage: entriesPerPage, pageCount: pageCount,
                                                      page: page, entryRange: first..<last)
            self.count = count
        }
    }

    /// Width of a sandbox button labeled `title`: the label plus padding, at
    /// least the minimum touch target.
    private static func sandboxButtonWidth(_ title: String, state: DisplayListState) -> Int {
        max(BitmapFont.textWidth(title) + 16, state.minimumTouchTarget)
    }

    private static func sandboxBackWidth(state: DisplayListState) -> Int {
        sandboxButtonWidth("Back", state: state)
    }

    /// Width of the page label: wide enough for "count/count", an upper bound
    /// on every "page/pageCount".
    private static func sandboxPageLabelWidth(count: Int) -> Int {
        BitmapFont.textWidth("\(count)/\(count)")
    }

    private static func sandboxPagerWidth(count: Int, state: DisplayListState) -> Int {
        sandboxButtonWidth("Prev", state: state) + sandboxGap
            + sandboxPageLabelWidth(count: count) + sandboxGap
            + sandboxButtonWidth("Next", state: state)
    }

    /// Paging of the scenario list for `state.sandboxList` on a `width` x
    /// `height` canvas.
    public static func sandboxListPaging(width: Int, height: Int, state: DisplayListState) -> SandboxListPaging {
        SandboxListGeometry(width: width, height: height, state: state).paging
    }

    /// One button (filled, outlined, centered label); `enabled` buttons
    /// register `tag`, disabled ones draw grayed with no hit region.
    private static func appendSandboxButton(_ title: String, rect: DisplayRect, tag: DisplayActionTag,
                                            enabled: Bool = true, into list: inout DisplayList) {
        let label = fitText(title, maxWidth: rect.width - 8)
        let labelWidth = BitmapFont.textWidth(label)
        list.append(.roundRect(rect: rect, color: .rgba(60, 60, 60, 255), cornerRadius: 6))
        list.append(.strokeRect(rect: rect, color: .rgba(160, 160, 160, 255), lineWidth: 1))
        list.append(.text(
            rect: DisplayRect(x: rect.x + (rect.width - labelWidth) / 2, y: rect.y, width: labelWidth, height: rect.height),
            runs: [DisplayTextRun(text: label, color: enabled ? .white : sandboxDim)],
            baselineFromTop: BitmapFont.centeredBaseline(inHeight: rect.height)
        ))
        if enabled {
            list.append(.hitRegion(rect: rect, actionTag: tag))
        }
    }

    /// One line of text at (`x`, `y`), `height` tall, fitted to `maxWidth`.
    /// Returns the drawn width (0 when nothing fits).
    @discardableResult
    private static func appendSandboxLine(_ text: String, x: Int, y: Int, height: Int, maxWidth: Int,
                                          color: DisplayColor, bold: Bool = false,
                                          into list: inout DisplayList) -> Int {
        let fitted = fitText(text, maxWidth: maxWidth)
        let width = BitmapFont.textWidth(fitted)
        guard width > 0 else { return 0 }
        list.append(.text(
            rect: DisplayRect(x: x, y: y, width: width, height: height),
            runs: [DisplayTextRun(text: fitted, color: color, bold: bold)],
            baselineFromTop: BitmapFont.centeredBaseline(inHeight: height)
        ))
        return width
    }

    // MARK: - Scenario list

    /// The scenario list over an opaque full-canvas background: the "Sandbox"
    /// heading, the entries of the current page (each plays its catalog
    /// index), Back, and the pager when the catalog needs several pages (Prev
    /// and Next grayed with no hit region at the ends). An empty catalog shows
    /// "No scenarios"; a catalog error shows the error and no entries. Returns
    /// an empty list when `state.sandboxList` is nil.
    public static func sandboxList(width: Int, height: Int, state: DisplayListState) -> DisplayList {
        var list = DisplayList(width: width, height: height)
        guard let display = state.sandboxList, width > 0, height > 0 else { return list }
        let geometry = SandboxListGeometry(width: width, height: height, state: state)
        let lh = geometry.lineHeight
        let contentWidth = geometry.contentWidth
        let gap = sandboxGap

        list.append(.fillRect(rect: DisplayRect(x: 0, y: 0, width: width, height: height), color: sandboxBackground))

        // Heading, centered.
        let heading = fitText(sandboxHeading, maxWidth: contentWidth)
        appendSandboxLine(heading, x: geometry.left + (contentWidth - BitmapFont.textWidth(heading)) / 2,
                          y: geometry.top, height: lh, maxWidth: contentWidth, color: .white, bold: true,
                          into: &list)

        // Entries, or the error / empty notice.
        let entryWidth = min(contentWidth, sandboxMaxEntryWidth)
        let entryX = geometry.left + (contentWidth - entryWidth) / 2
        if let error = display.error {
            appendSandboxLine(error, x: geometry.left, y: geometry.bandTop, height: lh, maxWidth: contentWidth,
                              color: sandboxError, into: &list)
        } else if geometry.count == 0 {
            let notice = fitText(sandboxEmptyText, maxWidth: contentWidth)
            appendSandboxLine(notice, x: geometry.left + (contentWidth - BitmapFont.textWidth(notice)) / 2,
                              y: geometry.bandTop, height: lh, maxWidth: contentWidth, color: sandboxDim, into: &list)
        } else {
            var entryY = geometry.bandTop
            for index in geometry.paging.entryRange {
                let rect = DisplayRect(x: entryX, y: entryY, width: entryWidth, height: geometry.controlHeight)
                appendSandboxButton(display.titles[index], rect: rect, tag: .sandboxScenario(index), into: &list)
                entryY += geometry.controlHeight + gap
            }
        }

        // Back, bottom left.
        let backRect = DisplayRect(x: geometry.left, y: geometry.backRowY,
                                   width: sandboxBackWidth(state: state), height: geometry.controlHeight)
        appendSandboxButton("Back", rect: backRect, tag: .sandboxBack, into: &list)

        // Pager, bottom right.
        if let pagerY = geometry.pagerRowY {
            let page = geometry.paging.page
            let pageCount = geometry.paging.pageCount
            let nextWidth = sandboxButtonWidth("Next", state: state)
            let prevWidth = sandboxButtonWidth("Prev", state: state)
            let labelWidth = sandboxPageLabelWidth(count: geometry.count)
            let nextX = geometry.right - nextWidth
            let labelX = nextX - gap - labelWidth
            let prevX = labelX - gap - prevWidth
            appendSandboxButton("Prev", rect: DisplayRect(x: prevX, y: pagerY, width: prevWidth, height: geometry.controlHeight),
                                tag: .sandboxPage(page - 1), enabled: page > 0, into: &list)
            let label = "\(page + 1)/\(pageCount)"
            let labelTextWidth = BitmapFont.textWidth(label)
            list.append(.text(
                rect: DisplayRect(x: labelX + (labelWidth - labelTextWidth) / 2, y: pagerY,
                                  width: labelTextWidth, height: geometry.controlHeight),
                runs: [DisplayTextRun(text: label, color: .white)],
                baselineFromTop: BitmapFont.centeredBaseline(inHeight: geometry.controlHeight)
            ))
            appendSandboxButton("Next", rect: DisplayRect(x: nextX, y: pagerY, width: nextWidth, height: geometry.controlHeight),
                                tag: .sandboxPage(page + 1), enabled: page < pageCount - 1, into: &list)
        }

        return list
    }

    // MARK: - Scenario playback

    /// Widest share of a landscape canvas (wider than tall) the playback panel
    /// takes, in percent of the canvas width, unless Restart and Title alone
    /// need more.
    static let sandboxPanelMaxWidthPercent = 45
    /// Narrowest room for the title beside the buttons: when the row leaves
    /// less (and the title is wider), the title gets its own row above them.
    private static let sandboxMinInlineTitleWidth = 12 * BitmapFont.glyphWidth

    /// The playback panel: an opaque black panel in the top-left corner of the
    /// safe area, only as large as its contents plus the inner padding, so the
    /// rest of the world stays in view. One row holds the scenario title
    /// (fitted), Restart, and Title, followed by "Finished" once the time box
    /// has run out. The title moves to its own row above the buttons when the
    /// row leaves it less than `sandboxMinInlineTitleWidth`; "Finished" moves
    /// below the buttons when it does not fit after them; the runner error,
    /// when there is one, takes the last row. On landscape canvases the panel
    /// is at most `sandboxPanelMaxWidthPercent` of the canvas width; on
    /// portrait canvases it may use the safe width. The panel is the first
    /// item. Returns an empty list when `state.sandboxPlayback` is nil.
    public static func sandboxPlayback(width: Int, height: Int, state: DisplayListState) -> DisplayList {
        var list = DisplayList(width: width, height: height)
        guard let playback = state.sandboxPlayback, width > 0, height > 0 else { return list }
        let lh = lineHeight(forFontSize: fontSize(forHeight: height))
        let op = outerPadding(forHeight: height)
        // At most `op`, so the panel stays inside the safe area.
        let ip = innerPadding(forHeight: height)
        let gap = sandboxGap
        let safe = state.safeAreaInsets
        let left = safe.left + op
        let top = safe.top + op
        let controlHeight = max(lh + 8, state.minimumTouchTarget)
        let restartWidth = sandboxButtonWidth("Restart", state: state)
        let titleButtonWidth = sandboxButtonWidth("Title", state: state)
        let buttonsWidth = restartWidth + gap + titleButtonWidth

        var maxContentWidth = max(0, width - safe.right - op - left)
        if width > height {
            let capped = width * sandboxPanelMaxWidthPercent / 100 - 2 * ip
            maxContentWidth = min(maxContentWidth, max(buttonsWidth, capped))
        }

        var items = DisplayList(width: width, height: height)
        var contentRight = left

        // The scenario title: beside the buttons, or on its own row above them.
        let inlineRoom = maxContentWidth - buttonsWidth - gap
        let fullTitleWidth = BitmapFont.textWidth(BitmapFont.normalize(playback.title))
        var rowY = top
        var buttonX = left
        if inlineRoom >= min(fullTitleWidth, sandboxMinInlineTitleWidth) {
            let shown = appendSandboxLine(playback.title, x: left, y: rowY, height: controlHeight,
                                          maxWidth: inlineRoom, color: .white, bold: true, into: &items)
            if shown > 0 { buttonX = left + shown + gap }
        } else {
            let shown = appendSandboxLine(playback.title, x: left, y: rowY, height: lh,
                                          maxWidth: maxContentWidth, color: .white, bold: true, into: &items)
            contentRight = max(contentRight, left + shown)
            rowY += lh + gap
        }

        // Restart and Title.
        let restartRect = DisplayRect(x: buttonX, y: rowY, width: restartWidth, height: controlHeight)
        appendSandboxButton("Restart", rect: restartRect, tag: .sandboxRestart, into: &items)
        let titleRect = DisplayRect(x: restartRect.x + restartRect.width + gap, y: rowY,
                                    width: titleButtonWidth, height: controlHeight)
        appendSandboxButton("Title", rect: titleRect, tag: .sandboxToTitle, into: &items)
        contentRight = max(contentRight, titleRect.x + titleRect.width)
        var bottom = rowY + controlHeight

        // "Finished": after the buttons when it fits, else on the next row.
        if playback.finished {
            let finishedWidth = BitmapFont.textWidth(sandboxFinishedText)
            let inlineX = titleRect.x + titleRect.width + gap
            if inlineX + finishedWidth <= left + maxContentWidth {
                appendSandboxLine(sandboxFinishedText, x: inlineX, y: rowY, height: controlHeight,
                                  maxWidth: finishedWidth, color: sandboxFinished, bold: true, into: &items)
                contentRight = max(contentRight, inlineX + finishedWidth)
            } else {
                let shown = appendSandboxLine(sandboxFinishedText, x: left, y: bottom + gap, height: lh,
                                              maxWidth: maxContentWidth, color: sandboxFinished, bold: true,
                                              into: &items)
                contentRight = max(contentRight, left + shown)
                bottom += gap + lh
            }
        }

        // The runner error.
        if let error = playback.error {
            let shown = appendSandboxLine(error, x: left, y: bottom + gap, height: lh, maxWidth: maxContentWidth,
                                          color: sandboxError, into: &items)
            contentRight = max(contentRight, left + shown)
            bottom += gap + lh
        }

        let panelY = top - ip
        let panel = DisplayRect(x: left - ip, y: panelY, width: contentRight - left + 2 * ip,
                                height: min(height - panelY, bottom - top + 2 * ip))
        list.append(.fillRect(rect: panel, color: sandboxPanel))
        list.append(contentsOf: items.items)
        return list
    }
}

// MARK: - Components

/// Draws the scenario list (`HUDLayout.sandboxList`) while `state.sandboxList` is set.
public struct SandboxListComponent: UIComponent {
    public let id: String = "sandboxList"
    public var frame: ComponentFrame = ComponentFrame(origin: .zero, size: .zero)

    public init() {}

    public mutating func renderScaled(into list: inout DisplayList, state: DisplayListState, provider: ScaledFrameProvider) {
        frame = ComponentFrame()
        guard state.sandboxList != nil else { return }
        let width = provider.scaled(state.viewportWidth)
        let height = provider.scaled(state.viewportHeight)
        frame = ComponentFrame(origin: .zero, size: ComponentSize(width: width, height: height))
        list.append(contentsOf: HUDLayout.sandboxList(width: width, height: height, state: state).items)
    }
}

/// Draws the playback panel (`HUDLayout.sandboxPlayback`) while `state.sandboxPlayback` is set;
/// its frame is the panel.
public struct SandboxPlaybackComponent: UIComponent {
    public let id: String = "sandboxPlayback"
    public var frame: ComponentFrame = ComponentFrame(origin: .zero, size: .zero)

    public init() {}

    public mutating func renderScaled(into list: inout DisplayList, state: DisplayListState, provider: ScaledFrameProvider) {
        frame = ComponentFrame()
        guard state.sandboxPlayback != nil else { return }
        let items = HUDLayout.sandboxPlayback(width: provider.scaled(state.viewportWidth),
                                              height: provider.scaled(state.viewportHeight), state: state).items
        if case .fillRect(let panel, _)? = items.first {
            frame = ComponentFrame(origin: ComponentPoint(x: panel.x, y: panel.y),
                                   size: ComponentSize(width: panel.width, height: panel.height))
        }
        list.append(contentsOf: items)
    }
}
