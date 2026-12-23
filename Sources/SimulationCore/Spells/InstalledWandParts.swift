/// The identity of the three parts a wand was assembled from, in slot order.
/// A wand holds all three or no record at all.
public struct InstalledWandParts: Equatable, Sendable {
    public let core: WandPart.SaveState
    public let grip: WandPart.SaveState
    public let emitter: WandPart.SaveState

    public init(core: WandPart.SaveState, grip: WandPart.SaveState, emitter: WandPart.SaveState) {
        self.core = core
        self.grip = grip
        self.emitter = emitter
    }

    /// Core, grip, emitter.
    public var inSlotOrder: [WandPart.SaveState] { [core, grip, emitter] }

    /// The recorded parts in slot order, as `WandComposer.composeWand` takes them.
    public var parts: [WandPart] { inSlotOrder.map { WandPart(saveState: $0) } }
}
