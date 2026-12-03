import Foundation
import SimulationCore

/// Noita-style floating HUD bar component: health, mana/energy, and flask.
///
/// Anchored to the HUD cluster top-left at (outerPadding, outerPadding).
/// Size scales proportionally to fontSize/lineHeight via the ScaledFrameProvider.
public struct HudBar: UIComponent, Sendable {
    public let id: String = "hudBar"

    /// Frame computed at render time from the provider.
    public var frame: ComponentFrame = ComponentFrame(origin: .zero, size: .zero)

    /// Bar dimensions in logical pixels (before scale).
    private let barWidth: Int = 80
    private let barHeight: Int = 6
    private let barSpacing: Int = 4
    private let flaskSize: Int = 16
    private let flaskSpacing: Int = 6

    public init() {}

    public mutating func render(into list: inout DisplayList, state: DisplayListState) {
        renderScaled(into: &list, state: state, provider: ScaledFrameProvider(scale: 1, outerPadding: 8, fontSize: 12, lineHeight: 14))
    }

    public mutating func renderScaled(into list: inout DisplayList, state: DisplayListState, provider: ScaledFrameProvider) {
        // Scale all dimensions
        let s = provider.scale
        let oPad = provider.scaled(provider.outerPadding)
        let bW = provider.scaled(barWidth)
        let bH = provider.scaled(barHeight)
        let bSpc = provider.scaled(barSpacing)
        let fSize = provider.scaled(flaskSize)
        let fSpc = provider.scaled(flaskSpacing)
        let fnt = provider.scaled(provider.fontSize)
        let lnH = provider.scaled(provider.lineHeight)

        // Compute frame: starts at outerPadding, outerPadding
        // Total width = max(barWidth, flask cluster width)
        // Total height = 3 bars * (barHeight + barSpacing) + flask area
        let totalWidth = max(bW, fSize * 5 + fSpc * 4)
        let totalHeight = 3 * bH + 2 * bSpc + fSize + fSpc

        frame = ComponentFrame(
            origin: ComponentPoint(x: oPad, y: oPad),
            size: ComponentSize(width: totalWidth, height: totalHeight)
        )

        var y = frame.origin.y

        // Health bar
        if let health = state.health, let maxHealth = state.maxHealth, maxHealth > 0 {
            drawBar(
                into: &list,
                rect: DisplayRect(x: frame.origin.x, y: y, width: bW, height: bH),
                current: health,
                max: maxHealth,
                bgColor: DisplayColor.barBg,
                fgColor: DisplayColor.rgba(200, 40, 40),
                label: "HP",
                fontSize: fnt
            )
        }
        y += bH + bSpc

        // Energy/mana bar
        if let energy = state.energy, let maxEnergy = state.maxEnergy, maxEnergy > 0 {
            drawBar(
                into: &list,
                rect: DisplayRect(x: frame.origin.x, y: y, width: bW, height: bH),
                current: energy,
                max: maxEnergy,
                bgColor: DisplayColor.barBg,
                fgColor: DisplayColor.rgba(40, 100, 220),
                label: "MP",
                fontSize: fnt
            )
        }
        y += bH + bSpc

        // Flask bar (charge level if flask has contents)
        if state.flaskCapacity > 0 {
            let totalFluid = state.flaskContents.values.reduce(0, +)
            drawBar(
                into: &list,
                rect: DisplayRect(x: frame.origin.x, y: y, width: bW, height: bH),
                current: totalFluid,
                max: state.flaskCapacity,
                bgColor: DisplayColor.barBg,
                fgColor: DisplayColor.rgba(100, 180, 60),
                label: "FL",
                fontSize: fnt
            )
        }
        y += bH + bSpc

        // Flask contents visual (small material swatches)
        if !state.flaskContents.isEmpty {
            let flaskY = y
            var x = frame.origin.x
            for (material, count) in state.flaskContents.sorted(by: { $0.key.rawValue < $1.key.rawValue }) {
                let swatchRect = DisplayRect(x: x, y: flaskY, width: fSize, height: fSize)
                list.append(.fillRect(rect: swatchRect, color: DisplayColor.material(material)))
                list.append(.strokeRect(rect: swatchRect, color: DisplayColor.rgba(60, 60, 60), lineWidth: 1))
                // Count text if > 1
                if count > 1 {
                    let countRect = DisplayRect(x: x, y: flaskY, width: fSize, height: fSize)
                    list.append(.text(
                        rect: countRect,
                        runs: [DisplayTextRun(text: "\(count)", color: DisplayColor.white, bold: true)],
                        baselineFromTop: fSize - 2
                    ))
                }
                x += fSize + fSpc
            }
        }

        // Register hit regions for each bar (for future interaction)
        // Health bar hit region
        if state.health != nil && state.maxHealth != nil && state.maxHealth! > 0 {
            list.append(.hitRegion(
                rect: DisplayRect(x: frame.origin.x, y: frame.origin.y, width: bW, height: bH),
                actionTag: .toggleCrafting // placeholder tag; will add dedicated tags later
            ))
        }
        // Energy bar hit region
        if state.energy != nil && state.maxEnergy != nil && state.maxEnergy! > 0 {
            list.append(.hitRegion(
                rect: DisplayRect(x: frame.origin.x, y: frame.origin.y + bH + bSpc, width: bW, height: bH),
                actionTag: .toggleCrafting // placeholder
            ))
        }
        // Flask bar hit region
        if state.flaskCapacity > 0 {
            list.append(.hitRegion(
                rect: DisplayRect(x: frame.origin.x, y: frame.origin.y + 2 * (bH + bSpc), width: bW, height: bH),
                actionTag: .toggleCrafting // placeholder
            ))
        }
    }

    private func drawBar(
        into list: inout DisplayList,
        rect: DisplayRect,
        current: Int,
        max: Int,
        bgColor: DisplayColor,
        fgColor: DisplayColor,
        label: String,
        fontSize: Int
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

        // Label text
        let labelRect = DisplayRect(x: rect.x, y: rect.y - fontSize - 2, width: rect.width, height: fontSize)
        list.append(.text(
            rect: labelRect,
            runs: [DisplayTextRun(text: label, color: DisplayColor.white, bold: true)],
            baselineFromTop: fontSize - 2
        ))
    }
}
