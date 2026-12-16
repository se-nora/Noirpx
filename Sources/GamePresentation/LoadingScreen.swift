import Foundation

/// Input for rendering the in-game loading screen via the GPU pipeline.
/// Defined in GamePresentation so it has no AppleHost/SwiftUI dependencies.
/// Sendable to cross actor boundaries (simulation worker → main thread → renderer).
public struct LoadingScreenInput: Equatable, Sendable {
    public enum Stage: String, Sendable, Equatable, CaseIterable {
        case worldGen
        case creaturePlacement
        case audioSetup
        case error
    }

    public let stage: Stage
    public let current: Int?
    public let total: Int?
    public let message: String?

    public init(stage: Stage, current: Int? = nil, total: Int? = nil, message: String? = nil) {
        self.stage = stage
        self.current = current
        self.total = total
        self.message = message
    }
}

/// Builds a full-screen loading screen display list.
/// Pure Swift, deterministic, no platform dependencies.
public enum LoadingScreen {
    /// Dark backdrop color matching SwiftUI LoadingView: rgba(5, 5, 10, 0.95)
    private static let backdropColor = DisplayColor.rgba(5, 5, 10, 242)

    /// Panel background color matching SwiftUI: black with 0.5 opacity
    private static let panelColor = DisplayColor.rgba(0, 0, 0, 128)

    /// Text color: white
    private static let textColor = DisplayColor.white

    /// Secondary text color: gray
    private static let secondaryTextColor = DisplayColor.rgba(180, 180, 180, 255)

    /// Error text color: red
    private static let errorColor = DisplayColor.rgba(255, 80, 80, 255)

    /// Progress bar background
    private static let barBgColor = DisplayColor.rgba(50, 50, 60, 255)

    /// Progress bar foreground
    private static let barFgColor = DisplayColor.rgba(80, 160, 255, 255)

    /// Border color for panel
    private static let borderColor = DisplayColor.rgba(160, 160, 180, 255)

    /// The loading screen as the app presents it: the display list rastered
    /// over opaque black (`DisplayListRaster.rasterize`), so the translucent
    /// backdrop and panel blend over a defined colour and every pixel is
    /// opaque. RGBA bytes, top-down row-major, width*height*4 bytes.
    public static func pixels(width: Int, height: Int, input: LoadingScreenInput) -> [UInt8] {
        DisplayListRaster.rasterize(displayList(width: width, height: height, input: input))
    }

    /// Builds the loading screen display list for the given viewport size and input.
    /// - Parameters:
    ///   - width: Viewport width in pixels
    ///   - height: Viewport height in pixels
    ///   - input: Loading screen input (stage, progress, message)
    /// - Returns: A DisplayList covering the full viewport
    public static func displayList(width: Int, height: Int, input: LoadingScreenInput) -> DisplayList {
        var list = DisplayList(width: width, height: height)

        // Full-screen dark backdrop
        let backdropRect = DisplayRect(x: 0, y: 0, width: width, height: height)
        list.append(.fillRect(rect: backdropRect, color: backdropColor))

        // Centered panel dimensions
        let panelPadding = 48
        let panelMaxWidth = min(width - panelPadding * 2, 600)
        let panelWidth = panelMaxWidth
        let panelX = (width - panelWidth) / 2

        // Text metrics using BitmapFont (6x8 cell)
        let glyphH = BitmapFont.glyphHeight
        let lineSpacing = 4
        let lineHeight = glyphH + lineSpacing

        // Build text lines
        var lines: [(String, DisplayColor)] = []

        // Main stage text
        let mainText = mainText(for: input.stage)
        lines.append((mainText, textColor))

        // Optional message
        if let msg = input.message, !msg.isEmpty {
            lines.append((msg, secondaryTextColor))
        }

        // Optional numeric progress
        if let current = input.current, let total = input.total, total > 0 {
            let pct = Int((Double(current) / Double(total)) * 100.0)
            lines.append(("\(current) / \(total) (\(pct)%)", textColor))
        }

        // Error state extra line
        if input.stage == LoadingScreenInput.Stage.error {
            lines.append((input.message ?? "Initialization failed", errorColor))
        }

        // Calculate panel height: top/bottom padding + lines + optional progress bar
        let vPadding = 24
        let lineCount = lines.count
        let textBlockHeight = lineCount * lineHeight - lineSpacing
        let showProgressBar = (input.current != nil && input.total != nil && (input.total ?? 0) > 0)
        let progressBarHeight = showProgressBar ? 16 : 0
        let progressBarGap = showProgressBar ? 16 : 0
        let panelHeight = vPadding * 2 + textBlockHeight + progressBarGap + progressBarHeight

        let panelY = (height - panelHeight) / 2
        let panelRect = DisplayRect(x: panelX, y: panelY, width: panelWidth, height: panelHeight)

        // Panel background
        list.append(.roundRect(rect: panelRect, color: panelColor, cornerRadius: 16))
        // Panel border
        list.append(.strokeRect(rect: panelRect, color: borderColor, lineWidth: 2))

        // Draw text lines centered in panel
        let textStartY = panelY + vPadding

        for (i, (text, color)) in lines.enumerated() {
            let lineY = textStartY + i * lineHeight
            let textWidth = BitmapFont.textWidth(text)
            let textX = panelX + (panelWidth - textWidth) / 2
            let textRect = DisplayRect(x: textX, y: lineY, width: textWidth, height: glyphH)
            list.append(.text(
                rect: textRect,
                runs: [DisplayTextRun(text: text, color: color)],
                baselineFromTop: BitmapFont.centeredBaseline(inHeight: glyphH)
            ))
        }

        // Progress bar (below text block)
        if showProgressBar {
            let barY = textStartY + textBlockHeight + progressBarGap
            let barWidth = panelWidth - 64 // 32px margin each side
            let barX = panelX + (panelWidth - barWidth) / 2
            let barRect = DisplayRect(x: barX, y: barY, width: barWidth, height: 16)

            // Progress bar background
            list.append(.roundRect(rect: barRect, color: barBgColor, cornerRadius: 8))

            // Progress bar fill
            let current = input.current ?? 0
            let total = input.total ?? 1
            let fillWidth = max(0, min(barWidth - 4, Int((Double(current) / Double(total)) * Double(barWidth - 4))))
            if fillWidth > 0 {
                let fillRect = DisplayRect(x: barX + 2, y: barY + 2, width: fillWidth, height: 12)
                list.append(.roundRect(rect: fillRect, color: barFgColor, cornerRadius: 6))
            }
        }

        return list
    }

    private static func mainText(for stage: LoadingScreenInput.Stage) -> String {
        switch stage {
        case .worldGen: return "Generating world…"
        case .creaturePlacement: return "Placing creatures…"
        case .audioSetup: return "Loading audio…"
        case .error: return "Error"
        }
    }
}