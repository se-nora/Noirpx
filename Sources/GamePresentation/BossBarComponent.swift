import Foundation
import SimulationCore

/// What the boss bar shows.
public struct BossBarState: Equatable, Sendable {
    public let name: String
    public let health: Int
    public let maxHealth: Int

    public init(name: String, health: Int, maxHealth: Int) {
        self.name = name
        self.health = health
        self.maxHealth = maxHealth
    }

    /// Nil unless the boss is engaged, the run is playing and it is outside a
    /// sanctuary.
    public init?(boss: BossEncounter?, outcome: DisplayOutcome?, sanctuaryState: SanctuaryState?) {
        guard let boss, boss.status == .engaged, outcome == .playing else { return nil }
        if case .inSanctuary = sanctuaryState { return nil }
        self.init(name: BossEncounter.displayName, health: boss.health, maxHealth: BossEncounter.maxHealth)
    }
}

/// The engaged boss's name, health numbers and health bar (`state.bossBar`),
/// centred in the top gap between the touch buttons (or the left safe edge) and
/// the `HudBar` cluster, or below the `WandSlotStrip` where that gap is too
/// narrow. Display-only, no hit regions; panels draw over it. Hidden wherever
/// the `HudBar` is.
public struct BossBarComponent: UIComponent, Sendable {
    public let id: String = "bossBar"
    public var frame: ComponentFrame = ComponentFrame()

    /// Sizes in logical pixels.
    private static let preferredWidth = 200
    /// The narrowest top gap the bar still goes into.
    private static let minimumGapWidth = 140
    private static let barHeight = 6
    private static let nameGap = 2
    /// Vertical gap below the wand slot strip.
    private static let stripGap = 8

    private static let fillColor = DisplayColor.rgba(210, 50, 70)

    public init() {}

    /// Whether the bar draws on `state`: for a boss bar state, wherever the
    /// `HudBar` draws.
    static func isDrawn(state: DisplayListState) -> Bool {
        guard let boss = state.bossBar else { return false }
        return boss.maxHealth > 0 && state.sandboxPlayback == nil && HudBar.isInGameHudContext(state: state)
    }

    /// The bar's rect on a list `width` pixels wide.
    static func placement(state: DisplayListState, provider: ScaledFrameProvider, width: Int) -> DisplayRect {
        let padding = provider.scaled(provider.outerPadding)
        let safeLeft = provider.scaled(state.safeAreaInsets.left)
        let safeRight = provider.scaled(state.safeAreaInsets.right)
        let preferred = provider.scaled(preferredWidth)
        let height = BitmapFont.glyphHeight + provider.scaled(nameGap) + provider.scaled(barHeight)

        let buttonsRight = state.touchControls
            ? TouchControlsComponent.topLeftRight(state: state, provider: provider) : safeLeft
        let left = buttonsRight + padding
        let right = width - safeRight - 2 * padding - HudBar.clusterWidth(state: state, provider: provider)
        if right - left >= provider.scaled(minimumGapWidth) {
            let barWidth = min(preferred, right - left)
            return DisplayRect(x: left + (right - left - barWidth) / 2,
                               y: provider.scaled(state.safeAreaInsets.top) + padding,
                               width: barWidth, height: height)
        }
        let available = width - safeLeft - safeRight - 2 * padding
        let barWidth = max(0, min(preferred, available))
        return DisplayRect(x: safeLeft + padding + (available - barWidth) / 2,
                           y: WandSlotStrip.bottomEdge(state: state, provider: provider) + provider.scaled(stripGap),
                           width: barWidth, height: height)
    }

    public mutating func renderScaled(into list: inout DisplayList, state: DisplayListState, provider: ScaledFrameProvider) {
        frame = ComponentFrame()
        guard Self.isDrawn(state: state), let boss = state.bossBar else { return }
        let rect = Self.placement(state: state, provider: provider, width: list.width)
        frame = ComponentFrame(origin: ComponentPoint(x: rect.x, y: rect.y),
                               size: ComponentSize(width: rect.width, height: rect.height))

        let health = "\(boss.health)/\(boss.maxHealth)"
        let healthWidth = BitmapFont.textWidth(health)
        let nameWidth = max(0, min(BitmapFont.textWidth(boss.name), rect.width - healthWidth - BitmapFont.glyphWidth))
        let baseline = BitmapFont.centeredBaseline(inHeight: BitmapFont.glyphHeight)
        let nameRect = DisplayRect(x: rect.x, y: rect.y, width: nameWidth, height: BitmapFont.glyphHeight)
        list.append(.clip(rect: nameRect))
        list.append(.text(rect: nameRect,
                          runs: [DisplayTextRun(text: boss.name, color: .white, bold: true)],
                          baselineFromTop: baseline))
        list.append(.clip(rect: nil))
        list.append(.text(rect: DisplayRect(x: rect.x + rect.width - healthWidth, y: rect.y,
                                            width: healthWidth, height: BitmapFont.glyphHeight),
                          runs: [DisplayTextRun(text: health, color: .white, bold: true)],
                          baselineFromTop: baseline))

        let barHeight = provider.scaled(Self.barHeight)
        let bar = DisplayRect(x: rect.x, y: rect.y + rect.height - barHeight, width: rect.width, height: barHeight)
        list.append(.fillRect(rect: bar, color: DisplayColor.barBg))
        list.append(.strokeRect(rect: bar, color: DisplayColor.rgba(60, 60, 60), lineWidth: 1))
        let fillWidth = max(0, min(bar.width, bar.width * boss.health / boss.maxHealth))
        if fillWidth > 0 {
            list.append(.fillRect(rect: DisplayRect(x: bar.x, y: bar.y, width: fillWidth, height: bar.height),
                                  color: Self.fillColor))
        }
    }
}
