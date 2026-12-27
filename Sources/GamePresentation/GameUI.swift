import Foundation
import SimulationCore

/// Root component for the custom in-game UI component tree.
///
/// GameUI owns the component tree, scale factor (derived from output height),
/// and the interactive hit-rect registry. It builds the display list for a
/// given `DisplayListState` and provides hit-test dispatch.
public struct GameUI: Sendable {
    /// Scale factor applied to logical frames to produce display-list pixels:
    /// `outputHeight / designHeight`. The app host builds GameUI at its
    /// `HUDCanvas` with `designHeight == outputHeight` (scale 1), because the
    /// canvas already carries the whole-number pixel magnification.
    public let scale: Float

    /// Outer padding in logical pixels (before scale).
    public let outerPadding: Int

    /// Font size in logical pixels (before scale).
    public let fontSize: Int

    /// Line height in logical pixels (before scale).
    public let lineHeight: Int

    /// The component tree children.
    public private(set) var children: [any UIComponent] = []

    /// Hit-rect registry populated during the last render.
    public private(set) var hitRegistry: HitRectRegistry = HitRectRegistry()

    public init(
        outputHeight: Int,
        designHeight: Int = 450,
        outerPadding: Int = 8,
        fontSize: Int = 12,
        lineHeight: Int = 14
    ) {
        self.scale = Float(outputHeight) / Float(designHeight)
        self.outerPadding = outerPadding
        self.fontSize = fontSize
        self.lineHeight = lineHeight
    }

    /// Add a child component to the tree.
    @discardableResult
    public mutating func addChild(_ component: some UIComponent) -> GameUI {
        children.append(component)
        return self
    }

    /// Build the display list for the given state.
    ///
    /// Returns the DisplayList and populates hitRegistry for hit-test dispatch.
    /// Components render in tree order; later components are drawn on top. The
    /// brush outline lies under all of them.
    public mutating func displayList(state: DisplayListState) -> DisplayList {
        // The HUD is screen-space: when the host has published its HUD canvas
        // (`viewportWidth/Height`, see `HUDCanvas`), the list covers exactly
        // that canvas. States without a canvas (headless tests, early init)
        // size the list from the world.
        let size = Self.listSize(state: state, scale: scale)
        var list = DisplayList(width: size.width, height: size.height)
        hitRegistry = HitRectRegistry()

        // Create a scaled frame provider for children
        let provider = ScaledFrameProvider(
            scale: scale,
            outerPadding: outerPadding,
            fontSize: fontSize,
            lineHeight: lineHeight
        )

        // Render each child in order, writing back mutated frames
        for i in children.indices {
            var child = children[i]
            child.renderScaled(into: &list, state: state, provider: provider)
            children[i] = child
        }

        // Register all hit regions from the display list into the registry
        for item in list.items {
            if let tag = item.actionTag, let rect = item.frame {
                hitRegistry.register(rect: rect, tag: tag)
            }
        }

        return underlaidWithBrushOutline(list, state: state, provider: provider)
    }

    /// `list` over the brush outline, unless no run is being played or the
    /// pointer is on a HUD control.
    private func underlaidWithBrushOutline(_ list: DisplayList, state: DisplayListState,
                                           provider: ScaledFrameProvider) -> DisplayList {
        guard BrushOutline.isVisible(state), let pointer = state.brushPointer,
              list.hitTest(x: provider.scaled(pointer.sample.canvasX),
                           y: provider.scaled(pointer.sample.canvasY)) == nil,
              let center = BrushOutline.center(paintHeld: pointer.paintHeld, paintCell: pointer.paintCell,
                                               pointerCell: pointer.sample.pointerCell,
                                               hoverPreview: pointer.hoverPreview) else { return list }
        var framed = DisplayList(width: list.width, height: list.height)
        framed.append(contentsOf: BrushOutline.items(
            center: center, radius: state.brushRadius,
            tint: BrushOutline.tint(selectedMaterial: state.selectedMaterial,
                                    explosion: state.explosionBrushSelected),
            viewCenter: pointer.sample.viewCenter, columns: pointer.sample.columns, rows: pointer.sample.rows,
            width: list.width, height: list.height))
        framed.append(contentsOf: list.items)
        return framed
    }

    /// The display list's size in pixels for `state` at `scale`. The HUD is
    /// screen-space: when the host has published its HUD canvas
    /// (`viewportWidth/Height`, see `HUDCanvas`), the list covers exactly that
    /// canvas. States without a canvas (headless tests, early init) size the
    /// list from the world.
    public static func listSize(state: DisplayListState, scale: Float) -> (width: Int, height: Int) {
        let hasCanvas = state.viewportWidth > 0 && state.viewportHeight > 0
        let baseW = hasCanvas ? state.viewportWidth : state.worldWidth
        let baseH = hasCanvas ? state.viewportHeight : state.worldHeight
        let width = Int(Float(baseW) * scale)
        let height = Int(Float(baseH) * scale)
        return (max(1, width), max(1, height))
    }

    /// Hit-test against the interactive regions registered during the last render.
    ///
    /// Returns the action tag of the topmost region containing (x, y) in
    /// display-list logical pixel coordinates, or nil if none.
    public func hitTest(x: Int, y: Int) -> DisplayActionTag? {
        hitRegistry.hitTest(x: x, y: y)
    }
}

extension GameUI {
    /// The HUD component tree the app (`MetalRenderer`) and every headless
    /// renderer (`CaptureComparison`, `HUDRender`) draw, so they show the same
    /// HUD for the same state. Built at scale 1 on `canvas`: the canvas carries
    /// the pixel magnification.
    ///
    /// The brush outline (`BrushOutline`) is under every child. Children in draw
    /// order (later draws on top and wins hit tests): the
    /// in-game HUD (`HudBar`, wand slot strip, boss bar, hover label, then the panels
    /// that open on their own triggers: inventory, material picker, debug
    /// panel; the wand edit panel, the world map, the touch controls, and the
    /// sanctuary, sanctuary perk and wand assembly panels, and the host error
    /// banner), the sandbox playback panel, then the title,
    /// seed entry, and sandbox scenario list screens, the death summary, the
    /// crafting panel (open only during play, over the in-game HUD), the pause
    /// overlay, the slot picker (over the title, or over the pause overlay in
    /// save mode) with its confirmation dialog, and last the settings modal,
    /// which sits above all.
    public static func standard(canvas: HUDCanvas) -> GameUI {
        var ui = GameUI(outputHeight: canvas.height, designHeight: canvas.height)
        ui.addChild(HudBar())
        ui.addChild(WandSlotStrip())
        ui.addChild(BossBarComponent())
        ui.addChild(HoverLabelComponent())
        ui.addChild(InventoryPanelComponent())
        ui.addChild(MaterialPickerComponent())
        ui.addChild(DebugPanelComponent())
        ui.addChild(WandEditPanelComponent())
        ui.addChild(WorldMapComponent())
        ui.addChild(TouchControlsComponent())
        ui.addChild(SanctuaryPanelComponent())
        ui.addChild(SanctuaryPerkPanelComponent())
        ui.addChild(WandAssemblyPanelComponent())
        ui.addChild(HostErrorBannerComponent())
        ui.addChild(SandboxPlaybackComponent())
        ui.addChild(TitleScreenComponent())
        ui.addChild(SeedEntryComponent())
        ui.addChild(SandboxListComponent())
        ui.addChild(DeathSummaryComponent())
        ui.addChild(CraftingPanelComponent())
        ui.addChild(PauseOverlayComponent())
        ui.addChild(SlotPickerComponent())
        ui.addChild(SlotConfirmDialogComponent())
        ui.addChild(SettingsScreenComponent())
        return ui
    }
}

/// Provides scaled frames to child components during render.
public struct ScaledFrameProvider: Sendable {
    public let scale: Float
    public let outerPadding: Int
    public let fontSize: Int
    public let lineHeight: Int

    /// The provider of the app's HUD: scale 1 on the canvas, with `GameUI`'s
    /// default padding, font and line height.
    public static let standard = ScaledFrameProvider(scale: 1, outerPadding: 8, fontSize: 12, lineHeight: 14)

    /// Convert a logical size to display-list pixels.
    public func scaled(_ logical: Int) -> Int {
        Int(Float(logical) * scale)
    }

    /// Convert a logical point to display-list pixels.
    public func scaled(_ point: ComponentPoint) -> ComponentPoint {
        ComponentPoint(x: scaled(point.x), y: scaled(point.y))
    }

    /// Convert a logical frame to display-list pixels.
    public func scaled(_ frame: ComponentFrame) -> ComponentFrame {
        ComponentFrame(origin: scaled(frame.origin), size: ComponentSize(width: scaled(frame.size.width), height: scaled(frame.size.height)))
    }
}

/// Protocol extension to allow components to render with a frame provider.
extension UIComponent {
    /// Default implementation: calls `render` for backward compatibility.
    /// Components that need scaled frames should override `renderScaled`.
    public mutating func renderScaled(into list: inout DisplayList, state: DisplayListState, provider: ScaledFrameProvider) {
        render(into: &list, state: state)
    }

    /// Default implementation: does nothing.
    /// Components that don't need scaled frames should override this.
    public mutating func render(into list: inout DisplayList, state: DisplayListState) {
        // Default does nothing; components must implement either render or renderScaled
    }
}

// MARK: - Screen overlay components

/// Renders the title screen (logo, version, buttons) using viewport dimensions.
public struct TitleScreenComponent: UIComponent {
    public let id: String = "titleScreen"
    public var frame: ComponentFrame = ComponentFrame(origin: .zero, size: .zero)

    public init() {}

    public mutating func renderScaled(into list: inout DisplayList, state: DisplayListState, provider: ScaledFrameProvider) {
        // The seed keypad replaces the title screen; its buttons must not stay clickable underneath.
        guard state.titleScreen && !state.seedEntryOpen else { return }
        let width = provider.scaled(state.viewportWidth)
        let height = provider.scaled(state.viewportHeight)
        frame = ComponentFrame(
            origin: ComponentPoint(x: 0, y: 0),
            size: ComponentSize(width: width, height: height)
        )
        list.append(contentsOf: HUDLayout.titleScreen(width: width, height: height, state: state).items)
    }
}

/// Renders the seed entry keypad screen using viewport dimensions.
public struct SeedEntryComponent: UIComponent {
    public let id: String = "seedEntry"
    public var frame: ComponentFrame = ComponentFrame(origin: .zero, size: .zero)

    public init() {}

    public mutating func renderScaled(into list: inout DisplayList, state: DisplayListState, provider: ScaledFrameProvider) {
        guard state.seedEntryOpen else { return }
        let width = provider.scaled(state.viewportWidth)
        let height = provider.scaled(state.viewportHeight)
        frame = ComponentFrame(
            origin: ComponentPoint(x: 0, y: 0),
            size: ComponentSize(width: width, height: height)
        )
        list.append(contentsOf: HUDLayout.seedEntryScreen(width: width, height: height, state: state).items)
    }
}

/// Renders the pause overlay (scrim + panel + buttons) using viewport dimensions.
public struct PauseOverlayComponent: UIComponent {
    public let id: String = "pauseOverlay"
    public var frame: ComponentFrame = ComponentFrame(origin: .zero, size: .zero)

    public init() {}

    public mutating func renderScaled(into list: inout DisplayList, state: DisplayListState, provider: ScaledFrameProvider) {
        guard state.pauseOpen && !state.settingsOpen else { return }
        let width = provider.scaled(state.viewportWidth)
        let height = provider.scaled(state.viewportHeight)
        frame = ComponentFrame(
            origin: ComponentPoint(x: 0, y: 0),
            size: ComponentSize(width: width, height: height)
        )
        list.append(contentsOf: HUDLayout.pauseOverlay(width: width, height: height, state: state).items)
    }
}

/// Renders the settings screen using viewport dimensions.
public struct SettingsScreenComponent: UIComponent {
    public let id: String = "settingsScreen"
    public var frame: ComponentFrame = ComponentFrame(origin: .zero, size: .zero)

    public init() {}

    public mutating func renderScaled(into list: inout DisplayList, state: DisplayListState, provider: ScaledFrameProvider) {
        guard state.settingsOpen else { return }
        let width = provider.scaled(state.viewportWidth)
        let height = provider.scaled(state.viewportHeight)
        frame = ComponentFrame(
            origin: ComponentPoint(x: 0, y: 0),
            size: ComponentSize(width: width, height: height)
        )
        list.append(contentsOf: HUDLayout.settingsScreen(width: width, height: height, state: state).items)
    }
}

/// Renders the death summary overlay using viewport dimensions.
public struct DeathSummaryComponent: UIComponent {
    public let id: String = "deathSummary"
    public var frame: ComponentFrame = ComponentFrame(origin: .zero, size: .zero)

    public init() {}

    public mutating func renderScaled(into list: inout DisplayList, state: DisplayListState, provider: ScaledFrameProvider) {
        guard state.outcome == .died else { return }
        let width = provider.scaled(state.viewportWidth)
        let height = provider.scaled(state.viewportHeight)
        frame = ComponentFrame(
            origin: ComponentPoint(x: 0, y: 0),
            size: ComponentSize(width: width, height: height)
        )
        list.append(contentsOf: HUDLayout.summaryOverlay(width: width, height: height, state: state).items)
    }
}
