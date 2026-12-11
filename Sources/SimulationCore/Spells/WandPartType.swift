/// The three slots of a composed wand: each part type contributes a different
/// group of stat deltas (see `WandPartStats.tierZeroDeltas(for:)`).
public enum WandPartType: UInt8, CaseIterable, Sendable, Equatable {
    /// Body of the wand: adds spell capacity and mana ceiling.
    case core = 0
    /// Handle: shortens cast delay and recharge time.
    case grip = 1
    /// Tip: narrows spread and adds mana regeneration.
    case emitter = 2
}
