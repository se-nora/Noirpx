/// InputAdapters — platform-agnostic input contracts and adapters.
///
/// - `InputSnapshot`: the input of one simulation tick, with the one-shot
///   values it carries (`FluidAction`, `CraftingAction`, `RunControlRequest`).
/// - `InputAction`, `BindingStore`: actions and the inputs bound to them.
/// - `InputAdapter`, `InputAdapterFactory`: the adapter protocol and registry.
///   Adapters are main-actor bound; the snapshot is `Sendable`.
/// - `ShimInputAdapter`: transitional adapter over GamePresentation's
///   `GameplayInput` and `HeldInput`.
/// - `GamepadAdapter`: a stub that returns empty snapshots.
/// - `TouchAdapter`: touch events to snapshots under fixed control rules, with
///   no bindings read; platform-free, and its `UITouch` bridge exists on iOS
///   only.
/// - `KeyboardMouseAdapter` (macOS only): keyboard and mouse events to
///   snapshots, with the AppKit `NSEvent` bridge in this target.
/// - `ReplayRecorder`, `ReplayPlayer`: JSON Lines recording of consumed
///   snapshots, and reading them back.
///
/// The app's `InputSlot` stores and hands the snapshot to the simulation
/// worker; the worker still applies paint clicks and strokes, fluid, wand-slot,
/// crafting and run-control one-shots from its command queue.
