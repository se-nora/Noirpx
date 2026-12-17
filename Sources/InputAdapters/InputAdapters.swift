/// InputAdapters — platform-agnostic input contracts and adapters.
///
/// - `InputSnapshot`: the input of one simulation tick, with the one-shot
///   values it carries (`FluidAction`, `CraftingAction`, `RunControlRequest`).
/// - `InputAction`, `BindingStore`: actions and the inputs bound to them.
/// - `InputAdapter`, `InputAdapterFactory`: the adapter protocol and registry.
///   Adapters are main-actor bound; the snapshot is `Sendable`.
/// - `ShimInputAdapter`: transitional adapter over GamePresentation's
///   `GameplayInput` and `HeldInput`.
///
/// The app's `InputSlot` stores and hands the snapshot to the simulation
/// worker; the worker still applies paint clicks and strokes, fluid, wand-slot,
/// crafting and run-control one-shots from its command queue.
