import GamePresentation
import SimulationCore

/// Transitional adapter over `GameplayInput` and `HeldInput`: the caller
/// mutates those (and the selection properties), and `tick` reports them as a
/// snapshot. It reads no device and ignores bindings.
///
/// Legacy, like the `GameplayInput`, `GameplayInputResult`,
/// `GameplayControls`, `GameplayControl` and `HeldInput` types it wraps: the
/// live input path until `remove-legacy-gameplay-input` deletes them. New input
/// code uses `InputAdapter`; `scripts/legacy-input-check.sh` fails on any new
/// line naming them beyond `Tests/LegacyInputBaseline.txt`.
@MainActor public final class ShimInputAdapter: InputAdapter {
    public static let adapterID = "shim"
    public static let displayName = "Legacy input (shim)"

    public var gameplayInput = GameplayInput()
    public var heldInput = HeldInput()
    public var castAim: CellPosition?
    public var selectedMaterial: Material = .sand
    public var explosionBrushSelected = false

    public init(bindings: BindingStore) {}

    /// Consumes the pending jump, paint press and cast press, so each appears
    /// in exactly one snapshot. The legacy types latch those edges themselves,
    /// so `previous` is not read.
    public func tick(previous _: InputSnapshot) -> InputSnapshot {
        let controls = gameplayInput.consumeTick()
        let snapshot = InputSnapshot(
            horizontal: Int8(clamping: controls.horizontal),
            heldJump: controls.heldJump,
            paintHeld: heldInput.paintHeld,
            paintCell: heldInput.paintCell,
            castHeld: heldInput.castHeld,
            castAim: castAim,
            brushRadius: UInt8(clamping: heldInput.brushRadius),
            selectedMaterial: selectedMaterial,
            explosionBrushSelected: explosionBrushSelected,
            jump: controls.jump,
            paintPressed: heldInput.paintPressed,
            paintPressCell: heldInput.paintPressCell,
            castPressed: heldInput.castPressed
        )
        heldInput.clearPaintPress()
        heldInput.clearCastPress()
        return snapshot
    }

    /// Also restores the aim and the selections, so the next tick is `.empty`.
    public func reset() {
        gameplayInput.reset()
        heldInput.reset()
        castAim = nil
        selectedMaterial = .sand
        explosionBrushSelected = false
    }
}
