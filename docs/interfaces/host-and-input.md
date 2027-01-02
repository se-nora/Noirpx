# Host and input

The Apple app runs a `CaveRun`, a `StreamedRun` or a sandbox scenario with a
host-owned monotonic 60 Hz accumulator, independently of display callbacks. It
performs at most four ticks per timer callback and discards excess elapsed time rather than
skipping ticks. Lifecycle changes reset the time baseline and accumulated time.
Leaving active also pauses a run on the playing screen, and coming back does not
resume it (see "Leaving active" under hold-to-draw input).
The Metal renderer reads complete immutable snapshots; each frame uses a fresh
RGBA texture held by its command buffer through GPU completion. The camera
tracks the character's center and covers 427 cells along the drawable's long edge (`FixtureViewport.longEdgeCells`), with the short edge
rounded to the nearest whole cell (at least one). Its viewport is uniformly
scaled to fit and may have small margins; nearest-neighbor sampling does not
guarantee equal-sized display pixels at fractional scales. Full re-rasterizing
handles skipped snapshots and removed chunks; it is not a measured upload
strategy for a larger world.

The host computes the visible chunk rectangle from the viewport, including
partially visible chunks, and extends it by twice its chunk width and height
on each respective side for physics. The region updates on drawable size changes
and after every character tick, independently of display callbacks;
the simulation waits for a valid viewport before ticking. Rendering skips chunks
outside the visible rectangle. Frozen chunks remain in complete snapshots.

The material brush maps mouse or single-touch strokes through the same
following drawable viewport as the renderer, ignores letterboxing and cells
outside the world, and fills gaps between sampled cells. The overlay shows Erase
first (no shortcut), then Explosion, then discovered drawable materials (keys
1–9, 0 for the first ten). Each click or drag segment is enqueued in event order
for the next tick as one `.paintStroke` of the brush radius; with the Explosion
brush, events enqueue nothing and blasts come from the held state. A stroke
leaving the viewport is disconnected until it re-enters.
The host surfaces enqueue and tick-overflow failures; `--record-replay` records
the input each tick consumes (see [Replay recording](#replay-recording)).
Missing Metal devices, renderer initialization failures, simulation
errors and GPU command errors are displayed; a missing drawable skips a frame.
On macOS, each window attachment owns its keyboard monitor and focus observer.
Detaching, replacing the view, or destroying it cancels each registration at most
once; a detached view cannot leave an old keyboard monitor installed.

### Host integration (non-normative)

The macOS/iOS app hosts `CaveRun` with a 60 Hz monotonic accumulator (max 4
ticks per callback). The host computes `activeChunks` from the camera viewport
extended by two chunk widths/heights. Rendering reads `simulation.snapshot` and
must not mutate the world. Painting is disabled when `outcome != .playing`.
Blocking material paint inside the character body is rejected by `CaveRun.paint`.

#### CaveRun host wiring (this increment)

- **Camera policy:** `FixtureViewport` centered on the interpolated render camera
  center (`GameModel.renderCameraCenter`, matching `MetalRenderer`'s
  `Int(renderCamera.position.rounded())`) with
  `longEdgeCells: FixtureViewport.longEdgeCells` (427). The renderer constructs
  a separate **render viewport** each frame (`MetalRenderer.worldViewport`: the
  render camera's center, the world bounds, and the view's safe-area insets) and
  delivers it to `InputMetalView` via `renderViewport` on `InputMetalViewProtocol`.
  Input mapping uses this render viewport through `InputViewport.cell(...)`, so it
  is the viewport the frame draws. The simulation viewport (world bounds, zero
  inset) remains separate and drives `activeChunks` (300 cells per edge)
  independently of render viewport scale.
- **Pointer location:** `InputMetalViewProtocol.pointerLocation` is the mouse
  or painting touch in view points from the top-left, set from input events and
  nil once the pointer leaves the view or the paint touch ends.
- **Entity interpolation:** In a run, `MetalRenderer` passes the camera's frame
  pair and alpha (`CameraController.entityInterpolation(for:)`) to
  `RenderGraph.execute(previousFrame:interpolationAlpha:)`, which draws matched
  creatures (id and kind) and projectiles (id and blueprint) that fraction of
  the way from the previous to the current tick, rounded half away from zero
  and in Q8 for projectiles, while spawned entities, jumps of more than 32 cells
  per axis, stale frames, and scenario playback draw at the frame's own tick and
  removed entities are not drawn. The frame's witch is blended with them as one
  body, in Q8: every joint, or the current joints when there is no previous
  witch, her discontinuity counter changed, or her root moved more than 32 cells
  on an axis. The camera drops the previous frame when the run generation
  changes, so a new run never blends with the old one. The renderer draws her
  from `RenderFrame.drawnWitch(previous:alpha:)` with the same pair and alpha
  ([ragdoll.md](ragdoll.md#witch-layer)). Every other layer input, including the
  hazard marks, debris, particles, and lights, stays at the current tick
  (PLAN.md, "Rendering and scheduling").
- **Explosion camera events:** Render frames carry `CameraEvent(kind: .explosion(radius:center:))` for explosions created on that tick (radius = half the larger side of the flash bounding box, minimum 1.0 cell). The host captures events at the bundle publication boundary and delivers them to `CameraController` in tick order, including events from frames that were never rendered (see `MetalRenderer` implementation).
- **Default world size:** 256 × 128 cells. Minimum playable: 128 × 64.
- **Input mapping (CaveRun mode):**
  - macOS: A/← left, D/→ right, W/Space/↑ jump, [ / ] cycle material, R restart, N new run, **M toggle world map**
  - iOS: Metal-drawn touch controls (`TouchControlsComponent`, see [hud.md](hud.md)): left/right/jump held per touch, cycle material, world map, pause, inventory, material picker; no cast, wand slot or spell crafting control in CaveRun (wands are edited and assembled with the sanctuary panel's buttons)
- **Restart / New Run:** Restart reuses same seed; New Run advances seed by
  golden-ratio constant `0x9e3779b97f4a7c15` (Knuth).
- **Boss arena start:** `.startBossArena(seed:)` is headless tooling only:
  `GameModel.startHeadlessBossArena(seed:)` (macOS) is its one sender. The
  worker starts a run as for `.newRun`, but on `CaveRun.bossLevel` and with
  `CaveRun.placeCharacterInBossArena()` applied before the first frame. A later
  restart starts level 1 of the same seed.
- **Sanctuary run control:** `.exitSanctuary`,
  `.purchaseSanctuaryOffer(offerId:)` and `.grantGold(amount)` target tick 0 and
  apply as soon as the worker drains them. A purchase or grant outside the
  sanctuary does nothing; either one republishes the run's frame with a wand
  controller built from the run's first wand. `.grantGold` is headless tooling
  only: `GameModel.grantHeadlessGold(_:)` (macOS) is its one sender, and it
  returns false unless the app is playing a Cave Run that is in the sanctuary,
  with no error showing. `.grantWandParts` is its twin for wand parts
  (`GameModel.grantHeadlessWandParts()`, same conditions): it adds
  `CaveRun.headlessWandPartGrant` to the carried parts, keeping the
  `CaveRun.maxCarriedParts` cap. `.assembleWand(coreId:gripId:emitterId:)` is
  the wand assembly panel's confirm: the worker calls `CaveRun.assembleWand`
  only in the sanctuary and republishes only when it assembled, which leaves
  the wand controller idle with full mana. `.takeSanctuaryPerk(_:)` is the
  perk panel's take: the worker calls `CaveRun.takeSanctuaryPerk` only in the
  sanctuary and republishes only when it returned `.taken`, so a second take,
  an unoffered perk or a call on a level changes nothing. The republish
  rebuilds the wand controller with the run's wand perk values
  (`CaveRun.wandPerkValues`) and mana regeneration, so wand perks act from the
  next cast; it does not rotate the replay recording, as a purchase does not.
  `GameModel.handleActionTag(.takeSanctuaryPerk(_:))` sends it only while the
  visit's choice is open and offers that perk. `.rerollSanctuaryShop` (target
  tick 0) is the shop's reroll: the worker calls `CaveRun.rerollSanctuaryShop` with the
  registry's recipe ids only in the sanctuary, on a copy of the run, and applies
  it through `applyRunControl` (a republish, as a take does) only when the
  result is `.rerolled`, so a second reroll, too little gold or a call on a
  level changes nothing. `GameModel.handleActionTag(.rerollSanctuaryShop)`
  sends it only in the sanctuary and only while
  `SanctuaryPanelComponent.rerollAvailable` holds (the visit has not rerolled
  and the run's gold covers the price); the Reroll button has no key.
  `GameModel.handleActionTag(.buySanctuaryOffer(_:))` resolves its index in the
  visit's `shopInventory.offers` to an offer id and sends
  `.purchaseSanctuaryOffer(offerId:)`; an index outside the list sends nothing.
  `.clearExitShaft(runGeneration:)` is headless tooling
  too: `GameModel.digToExit()` (macOS) is its one sender, and it returns false
  unless a Cave Run is being played above the exit band. The worker drops the
  command when its generation is not the current run's; otherwise it clears a
  4-row by 9-column window under the character (her columns and one each side)
  on every tick until the run latches the exit band, dies, or is replaced, so
  the character falls through the band whatever the tick it was sent on.
- **Sanctuary panel keys (macOS):** after its other keys, the view's key monitor
  offers a key to `onPanelKey` as a `SanctuaryPanelKey` (Return, E, P, one
  letter per shop row and Y, I, O for the three perk rows). Movement keys and Command, Control or Option chords are
  never offered. `GameModel.handleSanctuaryPanelKey(_:fire:)` claims the key
  only while `SanctuaryPanelComponent.isShown` holds for the current display
  state; otherwise the event passes through. A claimed key is consumed, and only
  its first key-down (not a repeat or key-up) runs the row's action, through the
  same `handleActionTag` path as a click.
- **Exit readout:** `SnapshotBundle.cellsToExit` is the Cave Run's
  `cellsToExitBand` floored at 0, nil in the sanctuary, while a boss keeps the
  exit shut, and in streamed runs; `GameModel` passes it to
  `DisplayListState.cellsToExit`.
- **Boss:** `SnapshotBundle.boss` is the Cave Run's `CaveRun.boss` (nil outside
  a boss level); both cave builders also pass it to `RenderFrameBuilder.make`.
- **Exit marker:** the host passes the Cave Run's `exitBoundaryRow` to
  `RenderFrameBuilder.make(..., exitBoundaryRow:)` (nil in the sanctuary,
  after completion latches, and in streamed runs); the renderer draws
  `ExitBandMarker` on that row after lighting and under the HUD, projected
  with the frame's camera and stepped by `RenderFrame.tick`.
- **Background:** `RenderFrame.background` (a `BackgroundBiomeSource`, passed
  as `RenderFrameBuilder.make(..., background:)`) names the biome background
  that `.empty` cells show; every other material keeps its colour.
  `SnapshotPublisher` sets `.cave(run.biomeName)` for a Cave Run (a roster
  biome's `.uniform(style:)`; `.none`, the legacy `0xff1f140f`, for the
  sanctuary and any name without a style) and
  `.streamed(generator:residentChunks:)` for a streamed run: `.uniform` when
  the resident span lies inside one depth band, otherwise `.columns`, a
  `BackgroundBiomeColumns` table of each column's band per depth with hard
  edges at `StreamedWorldGenerator.bandBoundaryDepth(_:atX:)` (a cell at the
  boundary depth or deeper is in the deeper band). Outside the resident span
  the lookup clamps to the nearest edge column and to the span's first or
  last band. `BackgroundPattern` holds one `BackgroundStyle` (base and accent
  colour, a `BackgroundMotif`) per roster biome, indexed by
  `BackgroundPattern.styleIndex(forBiome:)`; its 128-cell tile is keyed by
  world cell, so the background is world-locked: the CPU paths
  (`FixturePixels.rasterizeChunk(chunk:frame:background:)`,
  `FixturePixels.backgroundPixels`, `MaterialPassCPU`) and the Metal base seed
  (`BackgroundPattern.fill`) paint the same pixel for the same cell. The
  background sits in layer 1 under lighting, so lights and their soft shadows
  shade it like any material; layer 1 stays opaque and overwrites every
  atlas pixel in view, so the background is not a chunk-atlas reset key (a
  cave biome changes only with a level change or a sanctuary restart, which
  reset the atlas, and streamed chunk pixels depend only on cell and
  generator).
- **Error handling:** `CaveRun(seed:, width:, height:)` throws
  `SimulationError.worldGenerationFailed` on invalid size (< 128×64) or layout
  failure; host surfaces error in HUD, clears on Restart/New Run.
- **Snapshot:** Host publishes `run.simulation.snapshot` (immutable value) for
  renderer; `activeChunks` updated per tick from camera.

#### Streamed run host wiring

Opt-in; the contract of `StreamedRun` itself is in
[World streaming](world-streaming.md#streamed-run-in-the-app); what tests and
the running app cover is in that section's "Verification status" paragraph.

- **Entry:** the title action `.titleStreamedRun`, or New Run while
  `SettingsStore.streamedRunStart` is set (read once at init from the
  `noirpx.settings.debug.streamedRun` key: `spawn`, `corridor:<depth>`,
  `gallery:<band>`; anything else is nil; no setter). The button uses that
  start if set, else the spawn pad. `GameModel` holds the active start so New
  Run keeps the mode, and clears it on the title's New Run, Daily Run and
  return to the title. A loaded save sets it to the loaded run's start (from
  `onLoadCompleted`'s third argument), or clears it for a Cave Run.
- **Worker:** holds either a `CaveRun` or a `StreamedRun`, never both.
  `.newStreamedRun(seed:start:)` builds a `StreamedRun`, and `.restart` repeats
  it until `.newRun` or a Cave Run `.loadRunFromSlot` starts a Cave Run, both through
  the same run-start path and loading screen as Cave Run (the recenter runs
  behind it), with the seed rule of `CaveRunSession` (`.restart(newSeed: false)`
  reuses the seed, otherwise the seed advances by the golden-ratio constant). A
  failed start emits error progress and publishes `.empty`, as for Cave Run.
  `.saveRun` refuses a dead streamed run (`RunSaveRefusal.died`, through
  `RunSavePreparation.streamedSaveBytes`) and leaves the slot as it was;
  otherwise it encodes the run and the worker's wand controller with
  `StreamedRunCodec` in full, then hands the bytes to `SaveStore`. `.loadRunFromSlot(payload:request:)` is the host's load
  command: `GameModel.loadRun(slot:)` opens the slot with
  `SaveStore.openPayload(slot:)` on the main thread (every synchronous error is
  thrown there) and enqueues the command with the open `SlotPayload`; the
  worker reads the bytes with `SlotPayload.readBytes()` off the main thread,
  so a large streamed save never stalls the main thread, and a read failure
  reaches the host through `onLoadFailed` like any load failure. It then
  applies the same load path as `.loadRun(slot:bytes:...)`, which stays as a
  test driver with no production caller. Loading NRSW bytes decodes them (vitals
  and wand included), then
  installs the run and the decoded wand state with a fresh `StreamedRunCamera`
  through the same install step as a new streamed run (a new `runGeneration`,
  one published bundle); a new streamed run (New Run, Restart) installs the
  seed's starting wand (`WandController.streamedRunStart(seed:)`) instead. A
  decode error, for a Cave Run or a streamed save, leaves the current run, the
  sandbox and `runGeneration` unchanged.
  `.nextLevel`, `.exitSanctuary`, `.purchaseSanctuaryOffer`, `.takeSanctuaryPerk`, `.rerollSanctuaryShop`, `.assembleWand`,
  `.grantGold`, `.grantWandParts` and `.clearExitShaft` do nothing.
  The streamed run is mutated in place (never copied: its chunk table has
  131,072 slots). Beside it the worker owns the run's `StreamedRunCamera`,
  fresh at every streamed run start: its viewport history belongs to one run.
- **Tick:** `advanceStreamedRun` mirrors the Cave Run step: input, wand,
  commands, casts from the body center, the held brush (strokes are clipped to
  the simulated region, not to `activeChunks`), then
  `StreamedRun.advance`. Inside that step, after the character moves, the run
  asks a copy of the camera for the residency of the post-move focus, so the
  world never installs for a stale view; the worker keeps the copy only if the
  step succeeds. `StreamedRun.advance` itself is transactional, but the
  worker has already ticked the wand, enqueued brush work and spawned projectiles
  before calling it, so those effects are not rolled back. A throw is treated
  as an invariant violation: it is logged once per run and nothing is
  published.
- **Bundle:** `SnapshotPublisher` builds a streamed run's bundle
  (`AppleHost/SnapshotPublisher.swift`). It fills the snapshot, character,
  incremental snapshot and `residentChunks` from the run, `worldBounds` with
  `StreamedWorld.worldCells` (negative y), `worldSize` 16,384 × 32,768,
  `worldSpawnY` -1, `worldSpawn` the character's start, `cellsToExit` nil,
  `creatures` the run's (`StreamedRun.creatures`), the run's vitals
  (`health`, `outcome` and `causeOfDeath` from `StreamedRun.vitals`, `maxHealth`
  `PlayerVitals.baseMaxHealth`), `runGold` the run's
  (`StreamedRun.runGold`), the render frame's pickups from `StreamedRun.pickups`,
  and neutral Cave Run-only
  values (level 1, no perks, flask contents or kills). `biomeName` is the run's
  own: the roster name of the band the character is in (`StreamedRun.biomeName`),
  and `inStreamedSanctuary` is true while `StreamedRun.sanctuaryIndex` is set.
  `residentChunks` is nil and `inStreamedSanctuary` false for Cave Run. The core run underneath takes
  creature, contact and fall damage and can die (`StreamedRun.vitals`), after
  which it refuses writes and its character stands still. The worker then
  neither steps nor publishes, so the died bundle stays until Restart or New
  Run; commands still apply.
- **Camera and input:** `FixtureViewport` clamps against `worldBounds`
  (negative y, floor division throughout); the focus uses the same clamp with a
  zero safe-area inset (the renderer's clamp may also run past a world edge by
  the inset, see World-bounded camera).
- **Renderer:** `MetalRenderer` passes `bundle.residentChunks` to
  `ChunkAtlas.retainOnly`, restricts the shimmer re-upload to the visible
  chunks, and draws `UnloadedChunkFill` over `plan.unloaded` after the base
  layer (rules in [World streaming](world-streaming.md#streamed-run-in-the-app)).
- **Map and discovery:** `GameModel` creates no `WorldMap` when
  `residentChunks` is non-nil, and its discovery scan (`MaterialDiscoveryScan`)
  counts only the chunks of the 427-cell view around the focus
  (`StreamedRunCamera.visibleChunks`), where a cave run counts every live chunk
  (rules in [HUD](hud.md#material-discovery-and-selection)).

#### Daily run host wiring

`GameModel` records the deepest depth of a daily run under the day it started.
Why: the title shows one best depth per UTC day, and a run that crosses
midnight still belongs to the day whose seed it plays.

- **Mark:** `dailyRun()` starts the run through `newRun` (which ends any
  earlier daily run) and then marks the new run with the `dateHash` of the
  start day, taken from `dailyDateProvider` (the same date that gives the
  seed). Only `dailyRun()` sets the mark.
- **Tracking:** each frame that consumes a bundle, a marked run keeps the
  maximum of its depth and `bundle.worldSpawnY - bundle.character.position.y`,
  the per-level depth the HUD shows. Sandbox bundles return before this step.
- **Recording:** `finishDailyRun()` clears the mark and calls
  `recordDailyBest(depth:dateHash:)`. It runs when the bundle reports
  `.died`, on `returnToTitle()`, and in the shared run reset (restart and New
  Run replace the run, so they end the daily run). Because the mark clears
  first, a run records at most once.
- **Storage:** `recordDailyBest` writes the settings-storage key
  `noirpx.dailyBest.<dateHash>` only when the depth is above 0 and above the
  stored value, so each day keeps its maximum. `dailyBestDepth(dateHash:)`
  reads it.
- **Nothing recorded:** loaded saves, runs started with a seed through the
  title or New Run (even the daily seed), sandbox playback, and an app kill
  mid-run carry no mark, so they record nothing.
- **Title:** while the title screen is shown, `displayState.dailyBestDepth` is
  read from today's key (`dateHash` of `dailyDateProvider()` at that frame), not
  the start day's. A run that crosses midnight records under its start day, and
  the title then shows the new day's value.

#### Hold-to-draw input (this increment, v0.31.0)

- **Held state model:** `HeldInput` (GamePresentation) is the shim's held state:
  `paintHeld` + `paintCell` (left button / touch) and `castHeld` (right button,
  macOS only). The worker reads the same fields from the `InputSnapshot`.
  `GameModel` holds an `InputAdapter` (by default the `ShimInputAdapter`, whose
  `HeldInput` the legacy setters drive). Each rendered frame on the playing path
  `GameModel.update(at:)` copies the aim and the brush selections into the
  shim, calls `inputAdapter.tick(previous:)`, strips `runControl` from the
  snapshot and dispatches it to the run actions (`restart(newSeed:)`,
  `newRun(seed:modifiers:)`, `nextLevel`, `exitSanctuary`,
  `purchaseSanctuaryOffer`), then writes the snapshot with
  `SimulationWorker.writeInput`. A `runControl` request that arrives while a
  load or a run start is pending is dropped, not re-delivered.
  `inputAdapter.tick(previous:)` runs once per rendered frame, not once per
  simulation tick; the worker reuses the latest snapshot across catch-up ticks
  with its one-shots cleared after the first. The legacy setters (`setKeyboard`,
  `setTouch`, `activateControl`, `setPaintHeld`, `updatePaintHeldCell`,
  `setCastHeld`, `startCasting`, `stopCasting`) forward to the shim and do
  nothing with any other adapter; `GameModel.heldInput` is the shim's.
- **Held brush:** once per tick the worker calls `BrushAction.held(...)` with the
  fields of the consumed snapshot: while `paintHeld` and `paintCell != nil`, one
  dab of the brush radius, or with the Explosion brush the blast due this tick,
  if any. It ignores `paintCell` unless `paintHeld` and `paintPressCell` unless
  `paintPressed`, and clamps the radius to `1...BrushShape.maxRadius`. A run
  start in the same tick drops the press. Cursor movement while held updates
  `paintCell` via `mouseDragged`/`touchesMoved`, and each drag segment is also
  enqueued as its own `.paintStroke`. The cave clips strokes to `activeChunks`.
- **Wand cast (hold, macOS right button):** `rightMouseDown` sets `castHeld=true`
  (unless it lands on a HUD region, which consumes it together with its drag and
  up). Each tick the worker calls `WandController.tryStartCast()` (gated by
  cooldown and mana) when `HeldCastRule.shouldAttempt(...)` holds: cast is held or
  was pressed since the last tick, no cast is running, and attack is not blocked.
  Only Cave Run passes `attackBlocked`. While `isCasting`, the
  existing per-tick ray advancement runs. When the ray completes and the button is
  still held, the next tick attempts a new cast. `rightMouseUp` sets
  `castHeld=false`; the next tick `HeldCastRule.shouldStop(...)` holds for a
  running cast and the worker calls `WandController.cancelCast()`, which refunds
  mana if no batch was placed.
- **iOS:** touch hold drives material paint only; no right-button equivalent, so
  `castHeld` stays false on iOS.
- **Reset:** starting a run, resetting the clock and leaving the sandbox call
  `resetInput()`, which resets the adapter (all held and pending input, the
  keyboard included) and the last written snapshot. `pause()`, `nextLevel`,
  `exitSanctuary`, `saveRun` and `loadRun` call `releaseHeldInput()`, which
  releases the shim's held paint and cast (its keyboard and touch controls stay),
  or resets any other adapter, and clears the last written snapshot.
  `pause()` moves to `.paused`, where `update(at:)` returns
  before the adapter is ticked, and releases held input once: the shim's held
  paint and cast (its keyboard and touch controls stay), or one `reset()` of any
  other adapter. The `.playing` screen with the paused flag set is a defensive
  guard in `update(at:)` that writes nothing and releases the shim's held paint
  and cast; a real pause does not rely on it. Nothing is written to the worker
  while paused; leaving active empties its input slot, unconsumed presses
  included.
- **Leaving active:** the app or its window ceasing to be the active one calls
  `GameModel.resignActive()`. A scene phase change from `.active` to any other
  phase does (`HostView.leavesActive(from:to:)`; every other phase change only
  calls `resetClock()`), and so does, on macOS, the game window resigning key
  (`InputMetalView.onResignActive`). `resignActive()` resets as `resetClock()`
  does and empties the worker's input slot, on every screen, so held movement,
  jump and cast are released and no press that a tick had not consumed acts
  later. On the `.playing` screen only, it then calls `pause()`. A slot load
  pending at the event finishes on `.paused` without passing through
  `.playing`; a failed load behaves as it does without the event, and no later
  run inherits it. Every other screen stays as it is, open panels stay open
  under the pause menu, and becoming active again does not resume. The worker
  reads its paused flag after draining commands and again before each run step,
  and abandons a tick whose drain started a run when it is paused, so a new run
  whose start is pending or under way when the pause arrives holds at its first
  tick. `resetClock()` itself never pauses (the headless host calls it).
- **Paint press latch:** `ShimInputAdapter.tick` reports `paintPressed` once and
  clears it, so `GameModel.update(at:)` writes it to the worker a single time.
  `InputSlot` keeps an unconsumed press and its cell
  when a later frame has no press, so a click released before the next tick
  still reaches the worker; pausing and starting a run drop it
  (`InputSlot.clearPaintPress`), and a run start also resets the blast trail.
- **Determinism:** held state is part of tick-indexed input. Same seed + same
  sequence of (tick, held, cell) pairs reproduces identical snapshot digests.
  No wall-clock timers are used; the held brush acts at most once per tick.
- **Brush types (GamePresentation):** `HeldInput` latches `paintPressed` /
  `paintPressCell` for the shim when paint goes from up to down, until
  `clearPaintPress()`; the worker's edge is the snapshot's `paintPressed`, which
  `consumeTransient()` clears. The radius is `1...BrushShape.maxRadius`, and
  `BrushRadius.stepped` walks the radius ladder. `BrushAction.held(...)`, to which
  `HeldInput.brushAction(explosionSelected:material:trail:)` delegates, gives at
  most one `BrushAction` per tick: a `.stroke`, or a `.blast` timed by
  `PaintedBlastTrail` (a press fires once even if already released; a held
  brush fires again after moving `radius` cells or `repeatTicks` ticks).

#### World-bounded camera (this increment, v0.38.0)

- **Bounds source:** `GameModel` derives `FixtureViewport.CellRange` from the
  active `CaveRun.world.extents` and publishes it as `worldBounds` (cleared if
  no world is active or the viewport cannot be constructed).
- **Clamping:** `FixtureViewport(..., worldBounds:, safeAreaInsets:)` clamps the
  camera center so the visible cell rectangle stays inside those bounds, except
  for the safe-area band: `safeAreaInsets` (`FixtureViewport.Insets`, drawable
  pixels, default `.zero`) lets the view run past a world edge by the part of
  the inset beyond the letterbox margin, in whole cells rounded up (1e-6
  guard), capped so one world row or column stays visible. When the world is
  smaller than the viewport on an axis, the center is pinned to that axis's
  world midpoint instead, and the inset does nothing there. Negative or
  non-finite inset components make the initializer return `nil`. Only the clamp
  changes: scale, the 427 long edge, the lighting projection and the HUD do not.
- **Shared by input:** `InputMetalView` receives the renderer's viewport of the
  frame (`renderViewport`) and the same `worldBounds` (the renderer coordinator
  updates it on every SwiftUI update), so mouse/touch mapping and
  rasterization use the same clamped viewport. Input outside the visible
  rectangle returns `nil`, as does input in the band past a world edge;
  resolved cells stay inside the world.
- **Frame source:** `MetalRenderer` passes `snapshot.tick` as the shimmer
  `frame:` argument, so one snapshot always rasterizes to the same pixels
  regardless of display callback rate.

#### Held-jump input for levitation

`GameplayInput.consumeTick()` returns a `GameplayInputResult` with two jump
values:

- **`jump`** is a one-shot press edge. It is set when jump goes from up on both
  keyboard and touch to down on either, and it is kept until `consumeTick()`
  returns it, so a press and release between two ticks still counts. A second
  source pressed while jump is already held adds no edge. `reset()` discards a
  pending edge.
- **`heldJump`** is `keyboard.jump || touch.jump` at the time of the call. It
  drives [levitation](character.md#levitation-energy).

`consumeTick()` does not buffer a jump pressed in the air: it returns each edge
once, and the simulation core buffers it (see [character](character.md)).

- **macOS:** `InputMetalView` tracks key down and key up events and reports
  `GameplayControls.jump` as true while any of W, Space or Up is held.
- **iOS:** `InputMetalView` reports jump as pressed when a touch begins on the
  jump button and as released when that touch ends or is cancelled, wherever it
  has moved. If several touches hold the button, the last one to end releases
  it. `GameModel` passes both to `GameplayInput.setTouch(_:pressed:)`.
- **`activate(.jump)`** sets `jump` but not `heldJump`.
  `GameModel.handleActionTag` calls it for a `.touchControl(.jump)` tag, but no
  input view sends that tag: the iOS view passes jump-button touches to
  `setTouch`, and macOS draws no touch controls.

#### Listener-relative spatial audio (this increment)

- **Spatial audio constants** (defined in `AppleHost/SpatialAudio.swift`):
  - `panRadius: Float = 24.0` — horizontal distance in cells at which pan saturates to ±1.0 (hard left/right). Pan is linear in x only: `pan = clamp((eventX - listenerX) / panRadius, -1, 1)`. The pan is audible in `.real` playback through the stereo bus mixers (see "Stereo graph" under "Playback" in "Sound effects").
  - `maxDistance: Float = 60.0` — Euclidean distance in cells at which gain reaches 0 (silent). Gain is linear falloff: `gain = clamp(1 - distance / maxDistance, 0, 1)`, where `distance = hypotf(eventX - listenerX, eventY - listenerY)`.
- **Occlusion** (`SpatialAudio.occlusionGain`): applies only while `AudioEngine.worldProvider` is set, and the factor is 1.0 while it is nil.
  - During each Cave Run pump the simulation worker installs a `SnapshotWorldProvider` over the last published snapshot, which is the previous tick's completed state, through `AudioOcclusionWorldSink.setTickOcclusionWorld`; cells changed earlier in the same tick are not seen, so an explosion's sound plays before its cells are destroyed. The worker clears the provider when the pump ends. The provider returns nil for cells outside `Simulation.coordinateBounds` and `.empty` for chunks the snapshot lacks; both are open. In `.deterministic` and `.disabled` the per-tick install is a no-op and only a directly assigned provider applies. Streamed runs and the sandbox get no live occlusion.
  - The occluding materials (`SpatialAudio.occludesAudio`) are the rigid walls (solid, sanctuaryWall, crystal, sandstone, denseRock, volcanicRock, wood, metal, glass) and gold. Granular and friable materials, among them sand, pitch, ice, gunpowder, topsoil, permafrost and coal, do not occlude. This rule is separate from collision and hardness.
  - Each occluding cell multiplies gain by 0.5. The walk counts the cells the centre-to-centre segment crosses, both end cells excluded. At an exact corner crossing it steps diagonally and counts neither side cell, so a wall whose cells touch only at corners does not block a ray passing exactly through those corners.
  - Gain becomes 0 once below 1/1024. Cells for which the provider returns nil are open. The result is the same in both directions.
  - `worldProvider` (a `WorldProvider`, held strongly, nil by default) is read once per `play()` in non-deterministic modes, and once per `drainPending()` batch in `.deterministic` mode for occlusion. The walk runs only with a listener set and a spatial gain above 0, and the provider is never called under an engine lock. In `.deterministic` mode, `play()` computes and stores spatial gain (pan + distance attenuation) at play time using the play-time listener; `drainPending()` reads provider and listener once per batch and applies only occlusion at drain time using the drain-time listener. The 60-cell bound (`SpatialAudio.maxDistance`) is enforced at drain time: if drain-time distance >= 60, the item is silenced (spatial gain 0) and occlusion is skipped entirely. Listener at drain time affects occlusion only, not spatial gain or pan.
- **Doppler** (`SpatialAudio.mix3D`): pitch multiplier `(speedOfSound + vl) / (speedOfSound - vs)`, `speedOfSound = 60` cells per tick; `vs` is the event velocity toward the listener and `vl` the listener velocity toward the event, cells per tick (`CellVelocity`, Int8 components); clamped to `minDopplerShift...maxDopplerShift` (0.5...2.0); a source at or above speedOfSound toward the listener plays at 2.0. In gameplay only spell casts, creature hurt and creature death carry velocity; at these speeds the shift is mostly a few percent (about 5 % at 3 cells per tick), and `speed_up` modifiers raise it for the casts they speed up. Explosions are emitted with zero velocity. In a run the listener velocity is the smoothed listener's last-tick displacement (see Listener position): walking (1 cell per tick) shifts a sound by about 1.7 % and falling (up to 3 cells per tick) by about 5 %. Positionless events (`.ambientBed`), events at the listener's own cell and events with no listener set play at 1.0. `.real` playback applies the rate, `.skipped` reports it in `MixerTrace.rate`, `.deterministic` resamples each event by it and reports it to `deterministicSink`. **Vocal pitch variation** applies to `.creatureHurt` and `.creatureDeath` only: a deterministic ±1 semitone multiplier (via `VocalPitchVariation.vocalRate`, SplitMix64 seeded from `creatureId` and `tick`) is multiplied with the Doppler shift and the result clamped to [0.5, 2.0]. The **combined rate** for any event is Doppler shift × vocal pitch multiplier (where vocal pitch = 1.0 for non-vocal events).
- **Listener position**: the target is the character body center (`FixtureCharacter.cameraCenter`), which `GameModel.update(at:)` passes with `bundle.tick` to `AudioEngine.updateListener(target:tick:)` every frame. The engine steps an exponential filter once per elapsed tick (`s += (target - s) * alpha`, `alpha = 1 - exp2f(-1 / h)`, half-life `h` = 6 ticks, clamped to 1...600, at most 32 h steps per call). It publishes `listenerPosition` as `s` rounded to a cell, and `listenerVelocity` as the last step's displacement rounded and clamped to Int8. A call at the same tick changes nothing. The first call, a backward tick, a new `runGeneration` and any call after a nil target re-seed at the target with zero velocity. The `listenerPosition` setter is an immediate hard set that clears the filter; setting nil also zeroes `listenerVelocity`. No listener ⇒ pan 0, gain 1, rate 1.0.
  - **Lag**: at a constant v cells per tick the published listener trails the body center by `v (1 - alpha) / alpha` ~ 8.17 v cells: 8 cells walking, about 24 falling at 3 cells per tick. After a stop the gap halves every 6 ticks.
- **Event positions**: Carried by `AudioEvent` payloads (`.explosion(center:)`, `.spellCast(origin:)`, `.creatureHurt(_, position:)`, `.creatureDeath(_, position:)`, `.materialContact(_, _, position:)`, `.playerHurt(position:)`, `.playerDeath(position:)`, `.goldPickup(position:)`, `.flaskCollect(position:)`, `.flaskPour(position:)`, `.flaskThrow(impact:)`, `.spellHit(position:)`). The player's own events carry her body center. They play centred while she stands still. While she moves they are heard from the trailing listener. Walking right, an own sound pans +8/24 ~ +0.33 (toward the direction of travel), its distance gain is 52/60 ~ 0.87 and it plays 61/60 sharp. Falling at 3 cells per tick, the gain is about 0.6 and the sound about 5 % sharp, with pan unchanged. Occlusion is traced from the trailing listener cell, so terrain between the trail and the body (a crest, a ledge lip, an overhang) can muffle her own sounds. `.ambientBed` is positionless → pan 0, gain 1.
- **Determinism**: `SpatialAudio` is pure `Float` arithmetic (`hypotf`, division, clamp); no SIMD, transcendental functions, or RNG. Deterministic for identical inputs on a given platform; repeated calls produce identical results. The occlusion walk is integer-only. Listener smoothing in `AudioEngine` is same-architecture deterministic: its coefficient comes from `exp2f` (a libm call, made once per half-life set), and each tick is plain `Float` add, subtract and multiply. The same target and tick sequence therefore gives bit-identical positions and velocities on one architecture and toolchain, not necessarily across them.
- **Non-goals**: True 3D audio (AVAudioEnvironmentNode), reverb, elevation, y-panning, ambientBed spatialization.

A pooled voice changes pitch through `AudioRateResampler` (linear interpolation, rate 0.25 to 4, same format as the input), applied on `audioQueue` before the buffer is scheduled. `AVAudioPlayerNode.rate` has no effect outside an `AVAudioEnvironmentNode`, and one Varispeed unit per voice would bypass the bus-mixer volume and pan. The `.real` drain passes each item's `PendingItem.rate` (its Doppler shift); a rate of exactly 1.0 schedules the decoded take itself, and any other rate schedules a resampled copy made on `audioQueue` for that event.

#### Music

The host chooses the music from what it shows. `GameModel` asks
`MusicDirector` (`AppleHost/MusicDirector.swift`) for a `MusicCue` and passes it
to `AudioEngine.setMusicCue(_:)` when it changes. The input is the screen, the
loading screen and the last run frame `update(at:)` accepted; starting or
loading a run or scenario, and returning to the title, forget that frame, so the
previous run's biome never plays over a new one. Simulation audio events do not
select music.

- **Cue rules**, first match wins:

  | Shown | Cue |
  |---|---|
  | Sandbox list or scenario, its loading screen included | `sandbox/workshop_a`, `sandbox/workshop_b` on alternate visits |
  | Loading screen | `loading/descent_hum` |
  | Title | `title/main_theme` or `title/nocturne`, alternating per launch (settings key `music.titleTrackIndex`) |
  | Death summary | `run_summary/aftermath`, `run_summary/elegy` on alternate deaths |
  | Streamed run | silence |
  | Sanctuary | `sanctuary/hearth` |
  | Level in a biome at low health | `state/low_health` |
  | Level in a biome | `biome/<slug>/explore_a` or `explore_b`; silence for an unknown biome name |
  | Pause, settings, or a run without a frame yet | the previous cue |

- **Variant.** `MusicVariant.usesAlternate(seed:level:)` (a SplitMix64
  finaliser) picks a biome's `explore_b`, so a seed and level play the same
  track on every launch.
- **Low health.** In a biome level, `state/low_health` replaces the biome track
  once `health * 10 <= maxHealth * 3` (30%) and stays until
  `health * 100 >= maxHealth * 45` (45%); between the two the cue holds. The
  director keeps that state between frames. It is cleared by the loading screen,
  the title, the death summary, the sandbox, a sanctuary, a streamed run, an
  unknown biome, a frame with no maximum health, and by a new, restarted or
  loaded run (`MusicDirector.startNewRun()`), so such a run starts without it
  until its first frame decides. Pause, settings and a failed load keep it. A
  frame at 0 health or less changes nothing: it arrives before the death screen.
  The ambience bed stays the biome's. The rule is a plain ratio, so a hardcore
  run (1 of 100 HP) plays low-health music from the first frame until a
  sanctuary heals it, and Hardcore with No Sanctuary plays it the whole run.
- **Playback.** Files are streamed, never decoded whole: each loop keeps two
  segments of the manifest's loop region queued (`music` in
  `AudioManifest.json`). A change of cue key is a 120-step (2 s) equal-power
  crossfade. `explore_a` starts its base and `layer1` files at one host time;
  `layer1` follows the base's crossfade, scaled by the music intensity (see
  "Music intensity"). At most four music files are open, a playing stinger
  included; the quietest track is dropped to stay within that. A cue whose
  files cannot be opened logs an error and plays silence. The music bus is
  stereo and keeps each file's channels through `musicMixer` and the master
  mixer (see "Stereo graph" under "Playback" in "Sound effects").
- **Stingers.** `AudioEngine.playStinger(_:)` plays a one-shot stinger once
  over the music, by its source key: `sting/run_start`, `sting/level_complete`,
  `sting/perk_taken`, `sting/new_best` or `sting/death` (the manifest's
  `stingers` section). `GameModel` plays them at the run moments below. The file is streamed on a
  player of its own that feeds the master mixer, bypassing the music mixer, at
  the music volume (0 when muted); a new stinger replaces the playing one. It
  is no cue: the cue, the crossfade and the cue log stay as they are, except
  that when the stinger needs the outgoing crossfade track's slot, that track
  is dropped (never the crossfade target or the stinger). While it plays the
  music bus stays ducked (see "Bus ducking"). An unknown key or unreadable
  file logs one error per key and plays nothing; while the engine cannot play
  (interrupted, failed or not running) each call logs one line and opens
  nothing. An interruption or engine restart stops the stinger and it is never
  resumed.
- **Stinger moments.** `GameModel` compares each accepted run frame with the
  previous one (`MusicMomentDetector`) and plays at most one stinger per frame,
  the first row that matches:

  | Moment | Stinger | When |
  |---|---|---|
  | Death or new best | `sting/new_best` instead of `sting/death` when the session best depth was above 0 and rose; else `sting/death` | the death screen appears |
  | Run start | `sting/run_start` | there is no previous frame (a run start or the title forgot it), at level 1 and outside the sanctuary |
  | Level complete | `sting/level_complete` | the level rose, which is at sanctuary exit |
  | Perk taken | `sting/perk_taken` | the perk count rose |

  Streamed and sandbox frames play none but still count as the previous frame.
  Every run start and the title forget the previous frame. The first frame
  after a completed load is a silent baseline. A failed load keeps the previous
  frame and the run generation, so the old run plays on silently. Paused,
  settings and death screens accept no frames. The rule is pure and lives in
  `AppleHost/MusicMomentDetector.swift`. Known limit: `sting/new_best` does not
  play until the session-best death latch is fixed (goal
  `session-best-death-latch`).
- **Volume.** The master and music volume settings and mute apply to the live
  tracks at once, from launch on. `--muted`, `--sound` or `NOIRPX_MUTED`
  (`AudioRouter.startMutedOverride`) sets the starting mute state for one
  process without saving it.
- **Engine modes.** `.skipped` engines (hosted tests) are muted and run no
  step timer (tests step the crossfade, the bus ducking and the music
  intensity themselves),
  `.disabled` (headless) ignores cues, and `.deterministic` records the cue
  and renders no music. `.disabled` and `.deterministic` ignore stingers.

### Sandbox playback

The title screen's Sandbox button plays a `SandboxScenario` (see PLAN.md
"Sandbox scenarios") through the same worker, double buffer, and renderer as a
run. `GameModel` has two extra screens: `AppScreen.sandboxList` and
`AppScreen.sandbox`. `advancesSimulation` (true for `.playing` and `.sandbox`)
decides whether the worker is unpaused.

- **Commands.** `SimulationCommand.startSandbox(SandboxScenario)` is a run
  start (enqueue it with `enqueueRunStart`, like `.restart` and `.newRun`): it
  bumps the run generation, drops the cave run or streamed run and the wand
  controller, builds
  a `SandboxRunner`, resets the scheduler and step count, and publishes the
  tick-0 bundle. `.endSandbox` is not a run start: it drops the runner and
  any recorded failure and, if a scenario had been installed (even one whose
  runner failed to build), publishes `.empty`; with nothing installed it does
  nothing. `.restart`, `.newRun`, `.startBossArena` and `.newStreamedRun` call
  the same end step first; `.loadRunFromSlot` and the test-only `.loadRun` call
  it only once the save is accepted. So any run replaces a scenario, and a
  refused load leaves it installed.
- **Stepping.** While a runner is installed, `pump(steps:)` drains commands and
  then, unless paused, calls only `SandboxRunner.step()`, up to `steps` times
  and never past `durationTicks`. A step that throws holds the run at that
  tick, publishes nothing and calls `onSandboxFailed(scenarioId, message)`; a
  runner that fails to build publishes `.empty`
  (`SnapshotPublisher.publishEmpty()`) and calls it too. Input, the viewport,
  active chunks, and audio are not read. After `durationTicks` the last bundle
  stays the front buffer and no more bundles are published (hold, not loop).
  `GameModel` ignores gameplay input commands, paint, cast, flasks, wand and
  crafting actions, save, load, and new run on the sandbox screens, so none
  reaches the worker.
- **`runGeneration` and `SnapshotBundle.sandbox`.** The worker bumps a
  `UInt64` run counter at every run start (restart, new run, load, next level,
  sanctuary exit, scenario start) and calls
  `SnapshotPublisher.beginRunGeneration()`, which drops the previous run's
  undrained timing samples and creature animation tracking and publishes
  nothing. Every bundle of a run carries the counter as
  `SnapshotBundle.runGeneration`, so the renderer can tell two runs with equal
  seed and level apart. A load bumps it only once the save is accepted. Next
  level and sanctuary exit bump it only once the
  level is built; a failed build keeps the generation, leaves the run latched
  at the exit or in its sanctuary, and calls
  `onNextLevelFailed(runGeneration)`, so `GameModel` shows one error; it never
  asks again for a latched run. `SnapshotBundle.sandbox` is nil outside sandbox mode;
  otherwise it holds `SandboxPlaybackState` (`scenarioId`, the scenario's
  `cameraCenter` and `cameraLongEdgeCells`, `completedTicks`,
  `durationTicks`, and `isFinished` once `completedTicks >= durationTicks`).
  A sandbox bundle's `worldBounds` is the scenario's whole world
  (`0...worldWidth - 1`, `0...worldHeight - 1`), as in the headless render.
- **Leave window.** `GameModel` enqueues `.endSandbox` when it leaves for the
  title (button, `Esc`) and pauses the worker. A pump that drained its commands
  before `.endSandbox` arrived and read its paused flag before the pause was set
  may take one more sandbox tick; the next pump drains `.endSandbox`
  and writes `.empty`. The `.playing` branch of `update(at:)` ignores any
  bundle whose `sandbox` is non-nil (no publish, discovery, session best,
  world map, or death screen), so that tick is not treated as a run.
- **Invariant.** `.paused` and `.playing` are never entered while a runner is
  installed: `pause()`, `resume()`, `togglePause()`, `newRun`, `saveRun`, and
  `loadRun` return at once on the sandbox screens, `Esc` leaves instead of
  pausing, and every path to a run first ends the sandbox on the worker.
- **Framing.** `MetalRenderer.worldViewport(drawableSize:followCenter:sandbox:worldBounds:safeAreaInsets:)`
  builds the world `FixtureViewport`: with a sandbox state it uses the
  scenario's `cameraCenter` and `cameraLongEdgeCells`, otherwise the follow
  camera's center and `FixtureViewport.longEdgeCells`; both clamp to the world
  bounds. `safeAreaInsets` (drawable pixels, default `.zero`; the renderer passes
  the view's safe area times the backing scale, `drawableSafeAreaInsets`) widens
  the clamp for a run only: with a sandbox state the inset is zero whatever is
  passed, so the viewport equals the headless `ScenarioRender` viewport (a test
  checks it), and a scenario clamped at the world's top still sits under the title bar.
  Playback does not run `CameraController` (no follow, shake, or zoom), and
  the viewport is not delivered through `onViewport` (only a run's frame
  records the drawable size and reports it). `RenderCamera.longEdgeCells` is
  unread and `LightingPass.projectionCamera` hardcodes 427, so only the
  `FixtureViewport` frames the scenario.
- **Atlas.** `MetalRenderer.atlasAction(last:next:hasAtlas:hasIncremental:)`
  compares an `AtlasSyncState` (run generation, seed, level, viewport columns
  and rows, tick, `isSandbox`). Without an atlas or previous sync, or after a
  change of generation, seed, level, viewport size, mode, or an earlier tick,
  the atlas resets (new `ChunkAtlas`, visible chunks rasterized from the full
  snapshot). On sandbox playback the same atlas is kept: an unchanged tick
  does nothing and a new tick re-rasterizes every visible chunk of the full
  snapshot (bundles skipped between draws carry no usable incremental
  snapshot), assuming the scenario's chunk set is fixed within one
  generation. A run applies its incremental snapshot, or resets without one.
- **UI.** Sandbox actions are `DisplayActionTag` cases (see [hud.md](hud.md)),
  and the playback panel ("Finished" once `isFinished` and the start request has
  been applied) is the only HUD drawn over the world. A scenario cannot reach
  a death summary, save slot, daily or session best, or material discovery.

### Chunk priority bands (not wired)

`ViewportTracker` (GamePresentation) assigns a `ChunkPriority` (SimulationCore)
to every chunk in a queried `ChunkRegion`. No host code calls it; the simulation
advances every chunk in `activeChunks`.

- **Distance:** `max(|gapX|, |gapY|)` in chunks from `viewport.visibleChunks`,
  where a gap is 0 inside the visible range and otherwise the number of columns
  or rows beyond the nearest visible edge. Distance 0-1 is `critical`, 2-4 is
  `high`, and 5 or more is `low` or `frozen`. Only the far bands depend on
  camera history.
- **Approach:** a far chunk is `low` when, on an axis whose gap equals the
  distance, the camera heading is unknown or points toward the chunk; otherwise
  it is `frozen`. When both gaps equal the distance, either axis is enough.
- **Heading:** each axis starts unknown and takes the sign of any centre motion
  at once, including reversals. The 30th consecutive update without motion on an
  axis settles it, so that axis approaches nothing until it moves. A centre
  change of more than 64 cells on either axis in one update is a teleport: both
  headings become unknown and both still counts restart. Exactly 64 cells is
  ordinary motion.
- **Calling rule:** call `update` exactly once per simulation tick and use a
  fresh tracker for each run. The first update only records the centre. A
  repeated centre counts as still, including a resize that does not move it.
- **Region:** the result has exactly one entry per position in the region and
  the region never affects tracker state. Regions whose `chunkCount` overflows
  are unsupported.
- **Determinism:** results depend only on the viewport sequence and the region.
  Dictionary order is unspecified; iterate `region.positions` or sort the keys.
- **Wiring constraints:** use a viewport covering the rendered extent
  (`FixtureViewport.longEdgeCells`, 427 cells), not the 300-cell simulation
  viewport. Decide unloading by distance, because a far chunk can alternate
  between `low` and `frozen`. The 30-update and 64-cell limits are untuned
  assumptions.

#### Sound effects

Sound effects are generated recordings, several takes per sound, so a sound
heard often does not repeat as one recording. The host maps each `AudioEvent`
to a catalog key, decodes every key's takes ahead of play, and picks a take at
play time. Nothing here feeds back into the simulation.

**Where they play.** Only a Cave Run plays simulation sound effects: the
simulation worker installs the audio sink on every `CaveRun` it starts,
restarts or loads. A streamed run and a sandbox scenario have no sink, so their
explosions, casts, creature sounds and material contacts are silent, and so is
damage to the streamed run's player. Music is separate (see the cue table under
"Music"): the sandbox plays its workshop tracks, and a streamed run has loading
and death summary music but no music, bed or stinger during play. Sound effects
for the streamed run are the goal `streamed-run-sound-effects`.

**Files.** `scripts/bundle-sfx-assets.sh [--source DIR] [--dest DIR]` copies the
takes the game uses from `Assets/audio/sfx/` unchanged into
`AppleHost/Resources/Audio/sfx/` and writes the `sounds`, `beds` and `loops`
sections of `AudioManifest.json`; its key tables name the source sound, gain and retrigger
window of every key. It validates every row before writing, rejects a Git LFS
pointer, and a second run changes nothing. The Xcode project bundles `sfx/` as a
folder reference, which an incremental build may not copy again when only file
contents change, so make a clean build after running the script.
`material-contact.caf` is the one procedural sound
(`scripts/generate-audio-assets.py`).
`scripts/check-bundle-audio-origin.py` fails a bundle that holds an audio file
of unknown origin.

**Manifest** (`AudioManifest.json`, version 3):

```
{ "version": 3,
  "music":  { ... },
  "sounds": { "<key>": { "gain": Float, "retriggerTicks": Int?,
                         "takes": [ { "resource": String,
                                      "startFrame": Int?, "frames": Int? } ] } },
  "beds":   { "ambientBed-<slug>": { "resource": String, "loopStartFrame": Int,
                                     "loopFrames": Int, "gain": Float } },
  "loops":  { "impact-fire": { "resource": String, "loopStartFrame": Int, "loopFrames": Int, "gain": Float } },
  "stingers": { "music-sting-<name>": { "source": "sting/<name>" } } }
```

- `resource` is a path below the bundle's resource directory, with extension.
- An `.m4a` take plays the region `startFrame` + `frames`; a `.caf` take has
  neither and is decoded whole.
- `startFrame` and `frames` count frames as the Apple decoder returns them. The
  source manifest counts the encoder's 2048 padding frames, which CoreAudio
  removes by trimming 2112 priming frames, so the bundle script writes
  `max(0, start_frame - 2112)` and moves the region end by the same 2112.
- `retriggerTicks` defaults to 4; `impact-fire`, the reaction pair keys
  `impact-acid-*` and `impact-lava-water`, and `impact-rock`, `impact-sand`
  and `impact-lava` use 45; `goldPickup`, `flaskCollect` and `flaskPour` use 6.
- `loops` (optional; written by `scripts/bundle-sfx-assets.sh`) names the take
  that loops while contacts of that key continue. Its region, like a bed's, is
  the source manifest's `loop_start_frame` and `loop_frames` without priming
  correction, because the file wraps 1 s of its own audio on each side. An entry
  that cannot play rejects the document.
- `stingers` (optional; written by `scripts/bundle-music-assets.sh`) names
  each one-shot music file by asset name, without extension, and its source
  key, which `SoundCatalog.stingers` is keyed by. A stinger has no loop region:
  an entry with `loopStartFrame` or `loopFrames`, a name without the
  `music-sting-` prefix, a source without `sting/`, or a repeated source
  rejects the document.
- `SoundCatalog` fails closed: another version, or any entry that cannot play,
  rejects the whole document, which logs one line and leaves every sound effect
  silent.

**Keys.** The key tables are built at `AudioEngine.init`.

| Event | Key | Fallback |
|---|---|---|
| `explosion` | `explosionLow`, `explosionMedium`, `explosionHigh` by `SoundID` | none |
| `spellCast` | `spellCast-<spellId>` (the 12 spell blueprint ids) | `spellCast` |
| `creatureHurt` | `creatureHurt-<speciesId>` (24 species; `hexmage`, `summoner` and `minion` list the generic hurt and death takes) | `creatureHurt` |
| `creatureDeath` | `creatureDeath-<speciesId>` | `creatureDeath` |
| `materialContact` | the first catalog key of the chain below | silent |
| `ambientBed`, `ambientStop` | none: reported to sinks, no buffer | |
| `playerHurt` | `playerHurt` | none |
| `playerDeath` | `playerDeath` | none |
| `goldPickup` | `goldPickup` | none |
| `flaskCollect` | `flaskCollect` | none |
| `flaskPour` | `flaskPour` | none |
| `flaskThrow` | `flaskThrow` | none |
| `spellHit` | `spellHit` | none |

`playerHurt` arrives at most once per 20 ticks, with the drop in shown health as
its damage.

`speciesId` is `species(for: kind).id` (e.g. `smallworm` for `.smallWorm`).

A material contact takes the first of these the catalog holds
(`AudioEngine.resolveMaterialContactKey`), looked up for every material pair at
init:

1. `impact-<a>-<b>`, the two `assetName`s in alphabetical order
2. `impact-water`, if either material is water
3. `impact-fire`, if either material is fire
4. `impact-<primary>`
5. `materialContact`

The bundled contact keys are `impact-water` (splash), `impact-fire` (ignite),
`impact-acid-<b>` for every material acid dissolves (`rock`, `sand`, `corpse`,
`topsoil`, `sandstone`, `denseRock`, `volcanicRock`, `permafrost`, `coal`,
`wood`; acid sizzle, one shared gain), `impact-lava-water` (steam hiss),
`impact-rock` (rock crumble), `impact-sand` (sand pour), `impact-lava` (lava bubble), and
`materialContact` for every other pair. Pair keys come first, so lava meeting
water hisses while fire or oil meeting water splashes.

Splashes (`SplashDetection`) carry the falling material first, sand or water, and
the liquid it hit second. A splash with water in it plays `impact-water`, except
water onto lava, which plays `impact-lava-water`; sand into acid plays
`impact-acid-sand`, and sand into oil, blood, slime or magic liquid plays
`impact-sand`.

No emitter yet: the simulation never emits a contact whose first material is
rock, and lava emits only lava + water (`MaterialContact.classify`), so
`impact-rock` and `impact-lava` resolve but do not play until
`audio-contact-emitters` lands.

**Event contract.** `AudioEvent.creatureHurt` and `.creatureDeath` carry
`kind: Creature.Kind`. `Simulation.emitCreatureHurtAudio` /
`emitCreatureDeathAudio` emit them from `CreatureTick.advance` at 3 hurt
sites (material hazard, projectile, explosion) and 1 death site. Parent death
audio fires at `wasAlive && !creature.alive`, before split-on-death children
spawn. After the tick's last step `CaveRun` emits the player's summed gold once,
and `.playerHurt` when the shown health (`CaveRun.health`) dropped during the
tick: its `damage` is that drop, it comes at most once per 20 ticks
(`CaveRun.hurtAudioSpacingTicks`), and the death tick has none. Death has one
emission site, and `Simulation` allows one flask collect or pour sound per 6
ticks while the action itself always runs.

**Preload.** Every take is decoded once, off the tick thread, into a mono
float32 44.1 kHz buffer (the average of the two channels) with the key's gain
multiplied into the samples, because a player node's volume stops at 1. Keys that
name the same take at the same gain share one buffer, process-wide. A `.real`
engine preloads in key order on the utility queue
`noirpx.audio.preload` and publishes each key as it is ready; `.skipped` and
`.deterministic` engines preload inside `init`, and `.disabled` decodes nothing.
A take that fails to decode is left out, and a key with no take stays silent.

**Playback.**

- `play()` does one locked dictionary lookup and no file I/O. A key that is not
  loaded is silent and logged once (`.skipped` engines still report it to
  sinks). Volume is the router's effective volume times the spatial gain
  (distance falloff, and in non-deterministic modes times occlusion
  when a `worldProvider` is set; the simulation worker installs one per Cave Run pump, otherwise the factor is 1.0), and
  for a material contact times `intensity / 255`. In `.deterministic` mode,
  `play()` computes pan, gain (distance attenuation) and the Doppler rate
  (`mix3D` `dopplerShift`) at play time from the play-time listener position
  and velocity; no occlusion. The spatial gain is baked into the item's volume
  and the rate is stored in the item. `drainPending()` reads the
  provider and listener once per batch and applies only occlusion and the range cutoff at drain time using
  the drain-time listener and provider. The 60-cell bound
  (`SpatialAudio.maxDistance`) is enforced at drain time: if drain-time distance
  >= 60, the item is silenced and occlusion is skipped. `worldProvider == nil`
  means no occlusion (factor 1.0) at drain time.
- The pending queue holds 256 items; on overflow the oldest item among those
  with the lowest `SoundID.priority` is dropped. `drainPending()` is dispatched
  to `audioQueue` only when the queue goes from empty to non-empty.
- Retrigger cooldown: per key and 16 x 16 cell bucket (floor division, so
  negative coordinates work), for the key's `retriggerTicks`, measured in event
  ticks. An event with an earlier tick than the recorded one plays, so a new run
  on the same engine is not silenced. The table is cleared above 4096 entries.
  Exception: while the fire loop is live, an `impact-fire` contact plays no
  one-shot and does not touch the table, except the contact that started the
  loop (see "Fire loop").
- Takes: `TakePicker`, a seeded SplitMix64 generator, picks one per event that
  passes the cooldown, never the same take of a key twice in a row. The same
  seed and event sequence pick the same takes.
- Stereo graph: `sfxMixer`, `ambientMixer`, `musicMixer`, `voiceMixer`,
  `masterMixer` and the master-to-main connection use the stereo 44.1 kHz
  `busOutputFormat`. Voice and SFX players connect mono, so the pan from
  `play()` is applied by `AVAudioMixing` at the bus mixer input and is audible
  (hard left leaves the right channel silent). The ambience bed player
  connects at the file's processing format into the stereo `ambientMixer`, so
  a stereo bed stays stereo through the master path (no render test covers
  it). The fire loop player connects at its file's processing format into the
  stereo `sfxMixer`. No gain compensation: a voice panned hard to one side carries twice the
  energy (+3 dB) on that channel of the same voice centred, and a one-sided
  music file plays at full level on its side. `.deterministic` mode never
  builds the graph and still renders the mono buffer below.

#### Ambience beds

Each of the 8 biomes has one looped bed. `MusicDirector.bedSlug` names it and
`GameModel` passes each change to `AudioEngine.setAmbienceBed(_:)`:

| Shown | Bed |
|---|---|
| Level in a biome | that biome's |
| Pause, settings, or a run without a frame yet | the previous one |
| Loading, sanctuary, streamed run, unknown biome name | none |
| Title, death summary, sandbox list or scenario | none |

The bed's loop region is streamed with `MusicStream` on a player of its own
under the ambient mixer; no bed is decoded whole. Its volume is the effective
master and music volume (0 when muted) times the bed's gain, applied to the
playing bed at once when settings change. It restarts after an interruption or
engine restart. A missing or unreadable bed logs and is silent;
`.deterministic` records the key and renders no bed.

#### Fire loop

Sustained fire plays one looping crackle, and the ignite one-shot plays when the
loop starts. The manifest's `loops` entry `impact-fire` is streamed with
`MusicStream` on a player of its own under the sfx mixer; it takes no pool
voice. `AudioEngine` looks at each drained batch once, before the retrigger
cooldown: the loudest audible fire contact (distance and occlusion gain times
intensity, above 0; the first wins a tie) refreshes a live loop, or starts one
on a running engine that is not interrupted. A contact the cooldown drops
counts too. While the loop is live, fire contacts play no one-shot, except that
the contact that started it goes through the cooldown to the ignite sound.

`FireLoopLevel` (`AppleHost/AudioFireLoop.swift`, no clock, mutated on
`audioQueue`) steps the loop at 1/60 s. A contact holds it for 90 steps, then it
fades out over 30 steps and stops; it fades in over 30 steps too, and a contact
during the fade raises the same stream again. The level moves toward the last
batch's loudest contact by at most 1/120 a step and the pan by at most 1/60.
A burning bucket may wait 30 ticks between events, so the 90 host steps bridge
it down to one third of full simulation speed; below that the loop may stop and
start again. Pause and run end need no call: contacts stop and the hold ends the
loop.

The player's volume is the effective master and SFX volume (0 when muted) times
the loop's gain, the envelope and the level, applied to the playing loop at once
when settings change. An interruption or engine restart stops the loop and it is
never resumed. Without a loop that can play (no `loops` entry, a missing or
unreadable file, a region past its end) the engine logs one line and every fire
contact plays the ignite sound under the cooldown. `.deterministic` renders no
loop and keeps its ignite sounds.

#### Bus ducking

A loud explosion lowers the music, ambient and voice buses so it stays clear
of them. `SoundID.triggersDucking` (an exhaustive switch) is true for
`explosionMedium` and `explosionHigh` only. `AudioEngine` notes a trigger when
it drains such an item and the item got a voice: a cooldown-demoted or
unallocated item does not duck, and `.deterministic` and `.disabled` never do.

`BusDucker` (`AppleHost/AudioBusDucker.swift`, no clock, mutated on
`audioQueue`) steps each bus at 1/60 s:

| Bus | Duck gain | Attack | Release |
|---|---|---|---|
| Music | 0.2 | 3 steps | 60 steps |
| Ambient | 0.5 | 6 steps | 120 steps |
| Voice | 0.7 | 12 steps | 30 steps |

The sfx and master buses are never ducked. Steps 1 to 30 after the last
trigger attack and hold, and step 31 is the first release move, so music is
back at exactly 1.0 at step 90, ambient at step 150 and voice at step 60. Each
bus keeps an integer depth, so a step moves the gain by a fixed amount and the
target and 1.0 are reached exactly, with no tolerance, even when a trigger
lands mid-release.

A stinger holds the music duck: it starts a music hold of its file's length in
steps, rounded up (`noteMusicHold(steps:)`, which replaces any hold still
running), and its end, replacement or stop ends the hold. While the hold has
steps left the music bus attacks to and stays at 0.2 whatever the trigger age,
and releases over 60 steps after it; ambient and voice follow the triggers
only. A trigger during a hold keeps music ducked until the later of the hold's
end and step 30 after the trigger. The ducker is not at rest while a hold has
steps left, so the step timer keeps running.

The music, ambient and voice bus mixers' `outputVolume` carries only the duck
gain; the bus and master volume settings stay in
`AudioRouter.effectiveVolume` and the player volumes. One 1/60 s step timer
(`.real` only) also steps the music crossfade, the music intensity and the fire
loop and stops when all four are idle.
`MixerTrace.duckGain` is the duck gain of the drained item's own bus
(test sink, `.skipped`).

Routing today: only the ambience bed sounds route to `.music` and every other
sound to `.sfx`; nothing routes to `.ambient` or `.voice`. The voice duck is
therefore inaudible, the ambient duck affects only the bed player, and an
`.ambientBed` trace reports the music gain while the bed is attenuated by the
ambient gain.

#### Music intensity

Combat sounds bring in a biome track's second layer.
`SoundID.musicIntensityContribution` (an exhaustive switch) is 0.5 for `explosionHigh`, 0.3 for `explosionMedium`
and `creatureDeath`, 0.2 for `creatureHurt`, and 0 for every other sound.
`AudioEngine` adds it when a drained item gets a voice while a live music
track has a `layer1` (a biome cue, including one still fading out); with none
live, combat sounds raise nothing, and `.deterministic` and `.disabled` keep no
intensity. `MusicIntensity` (`AppleHost/AudioMusicIntensity.swift`, no clock,
mutated on `audioQueue`) keeps an integer gain and target in 600 units, so 0,
0.5 and 1 are exact. An add raises the target (capped at 1) and restarts a
180-step (3 s) hold; the gain rises toward the target by 1/30 per step (0 to 1
in 30 steps), and once the hold ends the target falls 1/600 per step (1 to 0
in 600 steps, 10 s) with the gain following it. Each live track's `layer1`
volume is the music volume times the track's crossfade gain times the
intensity gain; the base layer ignores it. Intensity resets to 0 on
`.ambientStop` and on an engine restart. Explosions also duck the music bus,
so the layer's onset is partly under the duck.

#### Engine lifecycle

`AudioEngine` registers its lifecycle observers once in `init` and removes them in `deinit`: interruptions (iOS `AVAudioSession.interruptionNotification`, macOS app resign and become active), `AVAudioEngineConfigurationChange` for its own `AVAudioEngine` on both platforms (the engine stops itself when the output device's sample rate or channel count changes: headphones, Bluetooth, a new default output), and on iOS `AVAudioSession.routeChangeNotification`, where only `oldDeviceUnavailable`, `newDeviceAvailable` and `override` count. Handlers only dispatch to `audioQueue`, and only `.real` engines react. One restart serves every trigger: stop the engine, start it, then restart every player (voices stopped, music tracks and the bed restarted at their current gains, a playing stinger stopped, music intensity reset, the fire loop stopped, even when the start fails). An interruption also closes the fire loop, and the next audible fire contact starts it again. A configuration or route change restarts only an engine that is not running, reactivating the iOS session first, so all the notifications for one change, and any a restart posts itself, restart it once. Nothing restarts or reactivates during an interruption (its end restarts) or before the first sound or cue configured the graph. A failed start logs one error and leaves the engine stopped and silent until the next configuration change, route change or interruption end; drains and cues do not retry it, and cues and beds chosen meanwhile are recorded. The restart that ends a failure replays the last requested cue and bed from silence. Sounds drained while the engine is stopped, and on iOS while it is paused for an interruption, are dropped.

#### Deterministic render mode

`AudioEngine(engineStartMode: .deterministic, deterministicSamplesPerTick: 735)` is a hardware-free test mode that renders the same event sequence to the same bytes **when the drain-time `worldProvider` and `listenerPosition` snapshots are identical**, so replays can be compared with `memcmp` instead of by ear. It never activates an audio session, configures the node graph or starts `AVAudioEngine`; takes are preloaded inside `init`, takes are picked by the same seeded picker as in `.real`, and an event whose sound is not loaded is dropped in `play()` as in `.real`, so the rendered set equals the played set. `drainPending()` mixes every event that passes the retrigger cooldown into one mono float32 44.1 kHz buffer: the sample offset is `(event tick - firstTick) * deterministicSamplesPerTick`, where `firstTick` is the tick of the first event ever mixed, so how `audioQueue` batches the drains cannot change the output. Each event is resampled at its **combined rate** = Doppler shift × creature vocal pitch, then added at its effective volume. An event whose tick precedes `firstTick` is a precondition failure, because it would need a negative offset. The buffer doubles its capacity when an event ends past it and never wraps or drops. Excluded from the samples: ambient beds and stops (reported only), pan (reported only), and voice allocation and stealing (every event that passes the cooldown is mixed in full). The pending cap of 256 does not apply in this mode, because which events survive the overflow drop depends on drain timing; pending grows without bound, which a test-only mode accepts. `renderDeterministicBuffer()` drains on `audioQueue` and returns a copy whose `frameLength` is the last written frame, or `nil` in any other mode. `AudioRouter.deterministicSink` receives `(soundID, volume, pan, eventTick, rate)` for every mixed event and every ambient bed or stop; `rate` is the combined pitch multiplier (Doppler × vocal pitch), or `1.0` for ambient beds/stops. Identity holds for one CPU architecture and Swift toolchain, not across them.

In `.deterministic` mode, `play()` computes pan, gain (distance attenuation) and the Doppler rate (`mix3D` `dopplerShift`) from the play-time listener position and velocity; no listener uses the event's own cell (pan 0, gain 1, rate 1.0). The rate is fixed at play time and no occlusion is applied. `drainPending()` reads `worldProvider` and `listenerPosition` **once per batch** and applies occlusion gain for each positioned item with positive volume using the **drain-time** listener and provider. The 60-cell bound (`SpatialAudio.maxDistance`) is enforced at drain time: if drain-time distance >= 60, the item is silenced and occlusion is skipped. `worldProvider == nil` means no occlusion (factor 1.0) at drain time. Because the drain-time snapshots affect output, **how `audioQueue` batches the drains can change the result when `worldProvider` or `listenerPosition` changes between drains**. Drain affects only occlusion and the range cutoff. Existing deterministic audio replays are incompatible unless they reproduce the drain-time provider and listener snapshots.

Each mixed event is the take resampled by its rate (`AudioRateResampler`; exactly 1.0 mixes the take unmodified), `max(1, floor(frames / rate))` frames, times its volume; a silenced event still mixes 0 over the shifted length. The sample offset is `(event tick - firstTick) * deterministicSamplesPerTick`, where `firstTick` is the tick of the first event ever mixed. An event whose tick precedes `firstTick` is a precondition failure, because it would need a negative offset. The buffer doubles its capacity when an event ends past it and never wraps or drops. Excluded from the samples: ambient beds and stops (reported only), pan (reported only), and voice allocation and stealing (every event that passes the cooldown is mixed in full, at its own rate). The pending cap of 256 does not apply in this mode, because which events survive the overflow drop depends on drain timing; pending grows without bound, which a test-only mode accepts. `renderDeterministicBuffer()` drains on `audioQueue` and returns a copy whose `frameLength` is the last written frame, or `nil` in any other mode. `AudioRouter.deterministicSink` receives `(soundID, volume, pan, eventTick, rate)` for every mixed event and every ambient bed or stop; `rate` is the combined pitch multiplier (Doppler × vocal pitch), or `1.0` for ambient beds/stops. Volume includes drain-time occlusion. Identity holds for one CPU architecture and Swift toolchain, not across them.

### Input snapshot contract (carried by InputSlot)

The `InputAdapters` target describes the input of one simulation tick as an
`InputSnapshot`. It depends on SimulationCore and GamePresentation, and on
macOS also imports AppKit, for the keyboard and mouse adapter's `NSEvent`
bridge only. The app's `InputSlot` stores one snapshot under one lock and hands
it to the simulation worker, whose tick reads the snapshot. `GameModel` holds
an `InputAdapter` (default `ShimInputAdapter(bindings: .defaults)`, injectable
through its `inputAdapter:` initializer parameter) and writes the snapshot of
its `tick(previous:)` to the slot. `GameModel.update(at:)` calls
`inputAdapter.tick(previous:)` once per rendered frame on the playing path, not
once per simulation tick. The worker reuses the latest snapshot across catch-up
ticks with its one-shots cleared after the first. `GameModel` strips
`runControl` from the snapshot and dispatches it to the run actions itself. The
keyboard and mouse and touch adapters are not wired to `GameModel`: the
shim is the only adapter the app creates.

- **Held fields** describe the state at the tick: `horizontal`, `heldJump`,
  `paintHeld`, `paintCell`, `castHeld`, `castAim`, `brushRadius`,
  `selectedMaterial` and `explosionBrushSelected`.
- **One-shot fields** describe events since the previous tick and apply once:
  `jump`, `paintPressed`, `paintPressCell`, `castPressed`, `paintClicks`,
  `paintStrokes`, `fluidActions`, `wandSlotDelta`, `craftingActions` and
  `runControl`. `clearOneShots()` resets exactly these, for a snapshot reused
  by a later tick.
- **`horizontal`** counts as held, but an accessibility
  `activate(.left)`/`activate(.right)` pulse lasts one tick and
  `clearOneShots()` leaves it in place, so reusing a snapshot across catch-up
  ticks repeats the nudge.
- **Order** is kept within each array only. No order is defined across
  `paintClicks`, `paintStrokes`, `fluidActions` and `craftingActions` (the
  host's `SimulationCommand` queue is one FIFO across them), so a consumer
  fixes one apply order.
- **Range checks:** the initializers clamp `horizontal` to -1...1 and a brush
  radius to 1...`InputSnapshot.maxBrushRadius`. Property assignment and
  decoding do not validate, and `wandSlotDelta` is unbounded. A radius of 0 or
  200 trips the precondition of `Simulation.enqueuePaintStroke`, so consumers
  clamp.
- **Movement bridge:** `InputSnapshot.characterInput` (`InputAdapters`)
  converts `horizontal`, `jump` and `heldJump` to the core's
  [`CharacterInput`](cave-world-and-cave-run.md#character-input), the input of
  `CaveRun.advance(input:activeChunks:)`. It clamps `horizontal` to -1...1
  even when the raw field was assigned after init or decoded. Each tick the
  worker passes `characterInput` of the consumed snapshot to
  `CaveRun.advance(input:activeChunks:)`, and its `horizontal`, `jump` and
  `heldJump` to `StreamedRun.advance`; it never clamps or converts
  `horizontal` itself. Held paint and cast run on the snapshot's fields through
  `BrushAction.held` and `HeldCastRule`.
- **Input slot:** `InputSlot.write(_:)` merges each frame into the
  unconsumed snapshot. Held fields come from the newest frame; `jump` and
  `castPressed` OR together; an older paint press and its cell survive only if
  the new frame has no press; `paintClicks`, `paintStrokes`, `fluidActions` and
  `craftingActions` concatenate in write order; `wandSlotDelta` sums and clamps
  to `Int8`; the newer `runControl` wins, else the older one is kept.
  `read()` returns the stored snapshot. `consumeTransient()` returns it as
  written and clears its one-shots (`clearOneShots()`) in the same lock
  section, so catch-up ticks do not repeat them. `clearPaintPress()` clears
  `paintPressed` and `paintPressCell`.
- **Queue authority:** the `SimulationCommand` queue (`enqueueCommand`,
  `drainCommands`, its own lock) is the only path for paint clicks and
  strokes, fluid, wand-slot, crafting and run-control one-shots. The worker
  ignores the snapshot's `paintClicks`, `paintStrokes`, `fluidActions`,
  `craftingActions`, `wandSlotDelta` and `runControl`, and no caller fills
  them, so nothing is applied twice.
- **Legacy input state:** `GameModel` owns no `GameplayInput` or `HeldInput` of
  its own; the shim does.
- **JSON:** encoding is synthesized: keys are property names and nil optionals
  are omitted. `CellPosition` is `{"x":…,"y":…}`, `Material` is its raw number,
  and a `FluidAction`, `CraftingAction` or `RunControlRequest` is an object
  keyed by its case name. Decoding is custom: a missing or `null` key takes the
  `.empty` value and unknown keys are ignored, while a wrong type, an unknown
  material or an unknown case name fails to decode.
- **Not carried:** wand edit commit and discard, save and load, sandbox
  playback, streamed-run start, the headless gold grant and the clock reset.
  `CraftingAction.tryCraft` has no spell or request id.
- **Adapters:** `InputAdapter` implementations are main-actor bound, where raw
  input arrives; only the `Sendable` snapshot is meant to cross to another
  thread. `InputAdapterFactory` builds one by ID and returns nil for an unknown
  ID. It registers `shim`, `gamepad` (a stub), `touch` and, on macOS only,
  `keyboard-mouse`.
- **Keyboard and mouse:** `KeyboardMouseAdapter` (ID `keyboard-mouse`, macOS
  only) turns `KeyboardMouseInput` events into one snapshot per `tick`.
  `KeyboardMouseInput` is the seam: key down (with modifiers and a repeat
  flag), key up, mouse down, drag and up per button, pointer move and pointer
  exit, with no windowing type. Its points are in whatever space the host's
  `cellResolver` (point to `CellPosition?`) expects; the adapter never reads
  them itself, and without a resolver the pointer never has a cell.
  `init?(NSEvent)` translates an AppKit event in window coordinates and
  returns nil for any other event type.
  - **Edges** are resolved when the event arrives, with the pointer cell at
    that moment, and held until the next `tick`. A caller that stops ticking
    calls `reset()` or `suspend()`, so the pending queues stay bounded.
  - **Ordering:** a key repeat sets held state only and fires no one-shot.
    `jump` fires only when no jump key was already held. A mouse button's
    press edge fires once until it is released; a repeat or drag of an unheld
    button restores held state without a press. `paintHeld` needs a resolved
    pointer cell, and a drag that newly enters a cell latches no press. The
    cell is the latest press for `paintPressCell`, one entry per press for
    `paintClicks`, and fluid actions need a cell. `runControl` is the last
    press, one `toggleGrid` is queued per press, and brush radius steps are
    clamped one at a time, so +1 then -1 at the maximum gives one below it.
    `selectedMaterial` and `explosionBrushSelected` carry over from the
    previous snapshot, and a click paints that material.
  - **Blocked keys:** a key down with Command, Control or Option held fires
    nothing and is not held, so system shortcuts never trigger game actions.
    Key up still releases.
  - **Lifecycle:** `attach(to: NSWindow)` registers a local key-event monitor
    filtered to that window and a reset when it resigns key; `detach()` removes
    both and resets. The monitor passes every event on unchanged and covers key
    events only. The host feeds mouse events itself, in the coordinates its
    resolver expects. `suspend()` resets and drops events until `resume()`
    (`isSuspended`); suppressing input while a text field has focus is the
    host's job, through `suspend()`.
  - **Unmapped:** a digit key and Escape have no action, because `InputAction`
    has no case for them, and `pause`, the map, the inventory and the analog
    actions are left unmapped.
- **Touch:** `TouchAdapter` (ID `touch`, name "Touch Screen") turns
  `TouchInput` events into one snapshot per `tick`. It is registered but
  not yet wired into the host: the iOS view still uses its own touch handling.
  The core has no platform code; only `init?(UITouch, in: UIView)` in
  `TouchAdapterUIKit.swift` (iOS only) imports UIKit, and it has no runtime
  test, since a `UITouch` cannot be constructed; the iOS simulator build
  compiles it. Its control rules are fixed and it reads no bindings.
  `TouchInput` is `began`, `moved`, `ended` (each with an `id` and a point,
  view-local with the origin top left and y down) and `cancelled`; the host
  sets a `cellResolver` (point to `CellPosition?`) and may set a `fallbackAim`.
  - **Controls:** the host hit-tests its on-screen controls. A finger that lands
    on one goes to `press(action, touch:)` and `release(touch:)`, a finger that
    lands in the world goes to `handle`; both share one id space, a finger
    keeps its role until it ends, and `ended` or `cancelled` also release a
    control. The actions are `moveLeft`, `moveRight`, `jump` and `cast`; other
    actions do nothing. `jump` and `cast` set their one-shot (`jump`,
    `castPressed`) when the first finger lands and stay held (`heldJump`,
    `castHeld`) until the last one lifts; a press released between ticks keeps
    its one-shot. `horizontal` is 0 while both directions are held.
    `pulse(action)` gives the one-shot, or one tick of direction, with nothing
    held, for accessibility activation; a direction pulse counts only while
    held movement gives none.
  - **World touch and aim:** one world finger counts at a time, further ones
    are ignored, and it never casts. With paint mode off its point is the aim.
    The point outlives the finger and `castAim` is resolved from it on every
    tick, so the aim follows the camera. While there is no point, or it
    resolves to no cell, `castAim` is `fallbackAim`'s cell. `clearAim()`
    forgets the point; a finger that is down sets it again only when it moves.
  - **Paint mode:** with `paintMode` on the world finger paints and leaves the
    aim alone. `paintPressed` and `paintPressCell` fire once, at the first cell
    the touch resolves to, even if it ends before the next tick; `paintHeld`
    with `paintCell` follow while the point resolves. There are no
    `paintClicks` and no `paintStrokes`. A change of `paintMode` ends the
    current world touch.
  - **Events:** a point that is not finite is ignored: a `began` with one makes
    no touch and an `ended` with one ends the touch where it was. A `began` or
    a `press` with a live id cancels that touch first; an unknown id is
    ignored. `brushRadius`, `selectedMaterial` and `explosionBrushSelected`
    carry over from the previous snapshot; the other one-shots stay empty.
  - **Lifecycle:** as for the keyboard adapter, a caller that stops ticking
    calls `reset()` or `suspend()`, because records of touches that never get
    `ended` or `cancelled` stay until then. `reset()` drops fingers and pending
    one-shots and keeps the aim point, `paintMode` and the closures.
    `suspend()` resets and drops input until `resume()` (`isSuspended`).
- **Keyboard and touch parity:** with the default keyboard bindings, the same
  resolver and no `fallbackAim` set, both adapters give equal snapshots for
  moving, both directions held, a held jump, a jump between two ticks, and a
  cast with an aim. With paint mode on, `paintPressed`, `paintPressCell`,
  `paintHeld` and `paintCell` also match. They differ in three ways:
  - **Clicks:** a mouse press also adds a `paintClick`; touch adds none.
  - **Aim while painting:** the pointer is the keyboard's aim also while
    painting; a painting finger does not move the touch aim.
  - **Aim after the finger:** the keyboard's aim ends when the pointer leaves
    the view; the touch aim outlives the finger.

  `InputParityTests` pins this for the adapters only; no host uses either yet.
  `PlatformBoundaryTests` keeps AppKit, UIKit and GameController out of
  `SimulationCore`. In `InputAdapters` it allows them only in the two bridge
  files (`KeyboardMouseAppKit.swift`, `TouchAdapterUIKit.swift`) and the
  macOS-only `KeyboardMouseAdapter.swift`, under their platform guards.
- **Shim:** `ShimInputAdapter` (ID `shim`) is the transitional adapter
  `GameModel` uses by default. Its caller mutates a `GameplayInput`, a
  `HeldInput`, the aim and the selections, and each tick consumes the pending
  jump, paint press and cast press. `GameModel` copies its aim, selected
  material, explosion brush and brush radius into the shim right before each
  tick. The shim's `reset()` also restores `selectedMaterial` and `castAim`,
  and the host's per-run reset keeps `selectedMaterial`; `GameModel` pushes its
  own selections again before the next tick, so a reset does not lose them.
- **Bindings:** `InputAction` names 18 digital and 3 analog actions.
  `BindingStore` holds `keyboard`, `gamepad` and `touch` sections (used for
  `.macOS`, `.gamepad` and `.iOS`), each a JSON object keyed by action name
  mapping to input identifier strings; only the adapter reading a string
  interprets it. Keyboard entries are `key:N`, with N the decimal macOS virtual
  key code (`key:49` is Space), or `mouse:left` / `mouse:right`. `defaults` use
  the current macOS keys for the actions that exist; keys with no `InputAction`
  (F, Q, 1-0, debug and Sanctuary panel keys) are not in the file. The `touch`
  section is empty by default and no adapter reads it; it stays a required key.
  Gamepad entries are placeholder names the stub `GamepadAdapter` does not
  read. The iOS view does not read this file yet and keeps its own touch
  handling. The file is
  `<Application Support>/Noirpx/bindings.json`, or
  `<NOIRPX_SAVE_DIR>/bindings.json` when that is set; an empty or relative
  override fails. Only a missing file yields the defaults, and nothing is
  written; an unreadable file, malformed JSON, an unknown top-level key, a
  missing section or an unknown action throws and the file is left as is. An
  action absent from a present file is unbound. Saving creates parent
  directories and writes atomically. The app does not read or write the file
  yet, and the shim ignores bindings. `KeyboardMouseAdapter` reads the
  `keyboard` section for the key and mouse actions it maps: it ignores a
  malformed entry (not `key:` followed by decimal digits within a 16-bit
  code) and one of the wrong kind (a `mouse:` string on a key action or the
  reverse), and an empty section leaves every action unbound, with no built-in
  key table.

### Replay recording

The host can write the input each simulation tick consumes to a JSON Lines
file, so a session's input is kept for inspection and, later, playback.
Recording is off unless the app is launched with `--record-replay`, which
`HostView` reads once. The files go to
`~/Library/Application Support/Noirpx/replays`, or to `NOIRPX_REPLAY_DIR` when
that is set; the override must be an absolute path, and an empty or relative
value disables recording with one line on stderr and no fallback to the default
folder. Each window has its own `ReplayRecorder`
(`Sources/InputAdapters/ReplayRecorder.swift`), so two windows never write the
same file; a worker whose own start failed never writes into, or closes, a file
another worker opened.

A recorder names its files `<sessionId>-<sequence>.jsonl`: `sessionId` is fixed
per recorder, and `sequence` is six digits counting up from `000001` as files
open. A file is created exclusively and never reopened.

**Format version 1.** Line 1 is the header; every later line is one tick. Keys
are sorted and nil fields are left out, so equal input gives equal bytes. The
header keys are `biome`, `level`, `modifiers` (only when the run has them),
`seed`, `size` (`height`, `width`), `startTick`, `timestamp` (ISO-8601 UTC, whole
seconds) and `version` (1). A tick line is `{"input":<InputSnapshot>,"tick":N}`.
A header, an empty tick and a tick with aim, fluid, crafting and run-control
fields look like this:

```
{"biome":"test-biome","level":1,"modifiers":0,"seed":42,"size":{"height":512,"width":1024},"startTick":0,"timestamp":"2027-01-15T08:00:00Z","version":1}
{"input":{"brushRadius":1,"castHeld":false,"castPressed":false,"craftingActions":[],"explosionBrushSelected":false,"fluidActions":[],"heldJump":false,"horizontal":0,"jump":false,"paintClicks":[],"paintHeld":false,"paintPressed":false,"paintStrokes":[],"selectedMaterial":2,"wandSlotDelta":0},"tick":1}
{"input":{"brushRadius":1,"castAim":{"x":3,"y":-4},"castHeld":false,"castPressed":false,"craftingActions":[{"toggleGrid":{}}],"explosionBrushSelected":false,"fluidActions":[{"pour":{"at":{"x":1,"y":2}}}],"heldJump":false,"horizontal":-1,"jump":false,"paintClicks":[],"paintHeld":false,"paintPressed":false,"paintStrokes":[],"runControl":{"restart":{"newSeed":true}},"selectedMaterial":2,"wandSlotDelta":0},"tick":2}
```

A header without modifiers (a streamed run) is:

```
{"biome":"spawn","level":1,"seed":7,"size":{"height":32768,"width":16384},"startTick":0,"timestamp":"2027-01-15T08:00:00Z","version":1}
```

`N` is the worker's consumed-input index within the file, not the simulation
tick: `startTick` is 0, the first tick line is 1, and each consumed input adds
one. `SimulationWorker.totalSteps` is not used, because it restarts at a run
install (a clock reset leaves it as it is) and skips a step that throws or finds
the run dead, while a throwing or dead step still consumes and records its
input. The recorder rejects a line
whose `N` is not the previous one plus one and then stops writing. A run
started by a command drained inside a tick is recorded from that tick: the
input of the tick that installed the run is line 1 of the new file. A tick
abandoned because the worker was paused by then records nothing, so line 1 is
then the run's first tick after Resume.

**Files and runs.** A file holds the input of one installed level world and its
header describes that world. The worker closes the current file and opens one
with a new header when:

| Event | Action |
|---|---|
| Restart (same seed or new seed) installs a run, cave or streamed | new file |
| New run or headless boss arena start installs a run | new file |
| New streamed run installs a run | new file |
| Next level: into the sanctuary, or with the no-sanctuary modifier into the next level | new file |
| Exit sanctuary into the next level | new file |
| Load run installs a run, cave or streamed | new file |
| Sandbox start | the file closes and no new one opens |
| Worker stop | the file closes |
| A start, load or level build that fails, a sanctuary purchase, wand assembly or grant, a gold grant, end sandbox, a clock reset, a pause | the current file continues |

The sanctuary file's header has the level just completed, biome `sanctuary` and
that level's seed. The next-level file's header has level N+1 and the level seed
mixed from the completed level's seed and the new level index, and carries the run's
modifiers. A loaded cave run's file starts at `startTick` 0 with the loaded
run's seed, level, biome and modifiers; nothing of its saved state is written.
A streamed run's header always has level 1 and size 16384x32768, and its biome
is the biome at the spawn point, so a reader must not take it as the biome the
run later reaches.

**What is not recorded.** Only the consumed `InputSnapshot` is. The
`SimulationCommand`s (paint, fluid, wand slot, crafting, cast aim, run control,
sanctuary and save requests) travel through the command queue, not the
snapshot, and are not in the file. The worker clears the paint press of a run
started inside the same drain; the file holds the value consumed, before that
clear. Carried state (health, wands, gold) and the run's saved state are not
written either. A file alone therefore does not reproduce a run. `ReplayPlayer`
reads a file back (see [Replay playback](#replay-playback)); playing it into a
hosted run is future work.

**Durability.** Each line is one `write(2)` straight to the file with no
buffer, so a quit or crash loses nothing already recorded. A last line without
a final `\n` (a full disk or a power loss) is truncated and must be ignored. A
write failure latches at the first failure: the worker closes the file, logs the
failure, and the earlier lines stay valid. A run left on a death screen keeps
recording, about 330 bytes per tick or tens of megabytes per hour, and a run
paused on the title screen keeps its file open until the next run start or
quit.

**Reader notes.** A seed above 2^53 loses precision in a JavaScript reader that
parses numbers as doubles; parse the digits as an integer.

**Cost.** With no recorder a tick pays one Bool check
(the `guard ownsReplayRecording` in `SimulationWorker.recordReplayTick`).
Recording adds one JSON encode and one `write(2)` per consumed input on the
worker thread; a local measurement on a development Mac gave a median of about
91 microseconds per `record()` for a fully populated snapshot, which is not
iPhone evidence.

### Replay playback

`ReplayPlayer` (`Sources/InputAdapters/ReplayPlayer.swift`) reads a version-1
file made by `ReplayRecorder` and returns its header and its `InputSnapshot`s
in tick order. It is pure: it reads only the file it is given, uses no clock
and no randomness, and one lock serializes its calls, so a player may be shared
between threads. Nothing in the app plays a file into a run yet.

```swift
let player = ReplayPlayer()
let header = try player.startPlayback(url: url)   // reads the file and the header
while let snapshot = try player.nextSnapshot() { /* one tick of input */ }
player.stopPlayback()                             // no-op when already stopped
```

- `startPlayback(url:)` returns the `ReplayHeader` and throws while a file is
  already open. `isPlaying` is true from a successful start until the end of
  the file, an error or `stopPlayback()`. `header` is nil whenever the player is
  not playing.
- `ReplayHeader` holds `version` (1), `timestamp` (whole seconds) and `runInfo`,
  the `ReplayRunInfo` the recorder was given; `seed`, `width`, `height`,
  `level`, `biome`, `startTick` and `modifiers` forward to it. The player does
  not check the header against a live run.
- `nextSnapshot()` returns the snapshot as written, without clamping, and nil at
  the end of the file, which ends playback. A last line without its final `\n`
  is a truncated write (see Durability above) and counts as the end.
- The first error ends playback: a replay that skips a tick diverges without a
  trace, so the player never skips a line. Each tick line must carry the
  previous tick plus one, starting at `startTick + 1`.

| Error | When |
|---|---|
| `notFound(path:)` | No file at the URL. |
| `cannotRead(path:reason:)` | The file exists but cannot be read (a folder, no permission). |
| `corrupted(path:line:reason:)` | A line that is not valid JSON of its shape, a header timestamp that is not ISO-8601, or a tick that is not the previous plus one. `line` is 1-based and the header is line 1; an empty file or a header without `\n` is line 1. |
| `unsupportedVersion(path:version:)` | The header's `version` is not 1. The version is read before the rest of the header, so a later format with another shape is unsupported, not corrupted. |
| `alreadyPlaying` | `startPlayback` while a file is open; the open file is unchanged. |
| `notPlaying` | `nextSnapshot` with no file open. |

A failed start leaves the player stopped. The whole file is read into memory on
start and each line is decoded on demand, so an error is reported at its line.
That is fine for tests and inspection (tens of megabytes per recorded hour) and
not meant for streaming. Stopping frees the data; a restart reads the file
fresh.

Compatibility lives in `InputSnapshot` decoding (see the JSON bullet of the
input snapshot contract): a missing or `null` key takes the `.empty` value and
unknown keys are ignored, so adding or removing a snapshot field needs no format
version; an unknown header or tick key is ignored too. A changed line shape
needs a new format version.

**What playback cannot reproduce yet.** A file holds only the consumed snapshot. The worker still takes paint clicks and strokes, fluid, wand-slot, crafting and run-control one-shots from the `SimulationCommand` queue, so a hosted replay needs one of two routes: the worker applies those snapshot fields itself (`worker-snapshot-one-shots`), which makes the recorded snapshot authoritative for them with no format change, or the recorder also writes the drained commands (`replay-record-commands`). Actions the snapshot has no field for (wand edit commit and discard, save and load, streamed-run start, the headless gold grant, the clock reset) bypass the file on either route. `CaveRun` driven by `characterInput` alone replays tick for tick; a test checks digest, position, health and outcome per tick.

## Headless mode (macOS)

`Noirpx --headless --out <dir> [--size WxH] [--scale 1-4]
[--streamed-run <start>]` (the `noirpx.settings.debug.streamedRun` value;
headless settings are in memory, so the launch argument does not apply) plus exactly one of
`--script <file>` or `--serve [--idle-timeout <seconds>]` (default 600). Usage
errors exit 64 and a missing GUI session or GPU exits 69, before the run starts.

### Host

- The real `HostView` sits in an `NSWindow` that is never ordered in; the app's
  activation policy is `.prohibited`. The window has the windowed game's style,
  so the safe area matches.
- `MetalRenderer.frameTargetProvider` supplies one persistent offscreen
  `.bgra8Unorm` texture. The draw code is the same as for the drawable. A menu
  frame skipped as unchanged leaves the previous picture in place.
- A 60 Hz main-queue timer draws frames for the whole run, so the game is live
  between commands.
- Isolation: in-memory settings and audio settings, no audio output, and
  `NOIRPX_SAVE_DIR=<out>/saves` (an inherited value is overwritten).

### Input

Mouse events are synthesized `NSEvent`s handed to `InputMetalView`'s overrides;
key events go through `NSApp.sendEvent` to the view's key monitor. Coordinates
are capture pixels, origin top-left, and a point outside the capture is an
error. A `move` while buttons are held is a drag of each held button. `click`
is move, down, one frame, up. Every input command draws a few more frames
before it replies. Only keys the key monitor handles have names; `type` takes
the rest of the line and accepts only those characters. Pressing a held key or
button, or releasing one that is not down, is an error.

### Commands

One grammar (`HeadlessCommand`) serves both modes; `size` is in points, `MS`
in milliseconds. `until` waits for an app screen, or for `loaded` (playing,
with the first world frame published). Its default timeout is 600 000 ms
(600 s), the hosted tests' hang limit; `timeout=MS` sets another.
`ui` lists each HUD element a click would reach: `tag`
(`DisplayActionTag.jsonString`), `rect` in capture pixels, and `label`; panel
backgrounds and covered elements are omitted. `click-tag` clicks the centre of
a listed element. `click-tag` finds a slider by its type and track, whatever
its stored percentage. `state` reports the screen, loading stage, error, seed,
tick, seed-entry text, frame, pointer, size, held input and recording, and the
process's physical footprint in bytes: `footprintBytes` now and
`footprintPeakBytes`, its highest so far (`MemoryFootprint`, from
`task_info(TASK_VM_INFO)`, so Metal and every other charge to the process
count). When the footprint cannot be read, `state` fails instead of omitting
the fields. `state` also reports `workerTiming`: `tickP50Us`, `tickP95Us`,
`publishP50Us`, `publishP95Us` (microseconds, from `GameModel.telemetrySummary`)
and `tickWindowSamples`, `publishWindowSamples` (the samples in those windows,
capped at 600). The summary refreshes every 30 playing frames, so the values
lag by up to 29 frames; they are zero or stale on the title and sandbox
screens, and a clock reset clears them. `dig-to-exit`
has the worker clear a shaft under a Cave Run's character on every simulation
tick until it falls into the exit band, and returns (`elapsedMs`) once the run
is in the sanctuary, or on the next level in a world without one. It fails
outside a played Cave Run, at once while an undefeated boss seals the exit
(`GameModel.bossSealsExit`), if the character dies, if the run is replaced, and
after 600 s (the shared hang limit, status 4); it exists to reach the sanctuary
without aiming drags. `boss-arena SEED` (a `UInt64`, headless only) starts a run
on the boss level with the character in the arena, in place of any run being
played; it fails on a sandbox screen and while another run start is loading.
`until boss-windup` waits for an engaged boss in an attack windup.
`grant-gold N` (1...1000000, headless only) adds gold to
the run in the sanctuary and fails anywhere else. `grant-wand-parts` (headless
only) adds the fixed wand parts there, two of each type, and fails anywhere
else.

`key`, `keydown` and `keyup` take these names: `a d w r n c v b t f q m`,
`e g h j k l p u`, `0`-`9`, `[ ] - = ^`, `escape`, `tab`, `space`, `return`,
`left`, `right` and `up`.

### Replies and exit status

Each command yields one JSON line, `{"ok":true,...}` or
`{"ok":false,"error":"..."}`. A line that does not parse has no side effect.
A script is parsed whole before the app starts; it stops at the first failure
and exits 64 (parse error), 4 (`until` timeout) or 1 (anything else).

### Outputs

`--out` must not already hold a run (`trace.jsonl` is created exclusively).

- `NAME.png` and `NAME.mp4`: `NAME` is a plain file stem; nothing is
  overwritten.
- `NAME.mp4`: H.264, one sample per drawn frame with real-time timestamps (odd
  last row or column dropped; the size cannot change while recording).
  It is finalised on `record stop`, end of script, `quit`, the in-game Quit,
  idle timeout, `SIGTERM` and `SIGINT`.
- `trace.jsonl`: time, frame index, command and reply for every command.
- `manifest.json`, replaced atomically after each capture: app version, build
  configuration, pid, window size, scale, safe-area insets, and per capture the
  file, SHA-256, pixel size, frame, app screen, tick, pointer, `screenLocked`
  and `onConsole` (from `CGSessionCopyCurrentDictionary`).

### Session transport

`--serve` listens on `/tmp/noirpx-headless-<pid>.sock` (mode 0600), then writes
`<out>/session.json` (pid, socket, out, pixel size, scale, idle timeout); its
presence means the session is ready. A client sends command lines and reads one
reply line each. Connections are served one at a time, and one that sends
nothing for 30 s is dropped. Socket and `session.json` are removed when the
session ends. Sessions are independent, so several run at once.
`scripts/noirpx-headless` (`start`, `send`, `stop`) is the client; `stop`
signals only the process serving that folder.

## RenderFrame publish contract

The renderer consumes one immutable `RenderFrame` per display cycle, published
through `SnapshotBundle.renderFrame` → `DoubleBuffer` → `MetalRenderer`, with
GPU completion gating slot reuse in `FrameInFlightGate`/`LightingFrameRing`
(AppleHost only). This section describes the contract as implemented by
`RenderFrame.swift`, `SnapshotBundle.swift`, `SnapshotPublisher.swift`,
`DoubleBuffer.swift`, `LightingFrameRing.swift` and `MetalRenderer.swift`; it
documents existing behavior and introduces no new runtime behavior.

### RenderFrame (actual fields)

`RenderFrame` is an immutable, `Equatable`, `Sendable` value type built once per
completed simulation tick by `RenderFrameBuilder.make`. The renderer receives a
read-only copy and cannot mutate simulation state:

- `creatures: [RenderCreature]` — creatures to render
  this frame: the living ones, and a dead one for the 6 ticks from the start of
  its death. `CreatureAnimationTracking` keeps the tick at which each creature's
  `animationState` began, which times the corpse and the ease into an attack.
  The caller passes it `inout` to `make` and keeps it between frames.
  `SnapshotPublisher` owns the game's tracking and resets it to `.runStart` with
  each run generation, so creatures already dead when a run starts are never
  drawn.
  The list is in ascending order of `id`. `facing` is the
  sign of `Creature.direction`, `joints` the figure's pose
  ([creatures](creatures.md#states)), `isFrozen` the frozen status and
  `windUpProgress` how far a wind-up has come ([creatures](creatures.md#figure)). A
  host that draws between ticks takes the creatures from
  `drawnCreatures(previous:alpha:)`, which blends only the joints, so the wind-up
  cue starts and ends on its tick.
- `particleEmitters: [RenderParticleEmitter]` — active emitters (explosions,
  blood, magic, environmental).
- `lightSources: [RenderLightSource]` (`internal(set) var`) — light sources for
  the light-map pass at this tick, among them the
  [wand light](ragdoll.md#wand-light) while the witch holds her wand. A host that
  draws between ticks lights the scene with
  `drawnLightSources(previous:alpha:)` instead, so the wand light stays at the
  drawn wand tip.
- `camera: CameraData` — `targetCenter: SIMD2<Float>` (sub-cell precision),
  `zoom: Float`, `events: [CameraEvent]` (trauma/shake events). The target
  center lives in `CameraData.targetCenter`; there is no `cameraTarget`
  shorthand field.
- `tick: UInt64` — simulation tick this frame corresponds to.
- `projectiles: [ProjectileSnapshot]` (`internal(set) var`) — projectiles from
  `snapshot.projectiles`.
- `debris: [DebrisParticleSnapshot]` — debris from `snapshot.debris`.
- `blastFlash: BlastFlash` — blast flash overlay from `snapshot.blastFlash`.
  Every pixel covered by a flash cell or a shockwave ring is blended exactly
  once per frame, however many cells or rings cover it. A cell whose own pixel
  is outside the viewport draws neither itself nor its ring.
  `FixturePixels.applyBlastFlash` is the only implementation; every renderer
  calls it.
- `pickups: [RenderPickup]` — loot pickups, ascending id, from `CaveRun.pickups`
  or `StreamedRun.pickups`.
- `boss: RenderBoss?` — body and attack marks of the boss from `CaveRun.boss`
  (`nil` without a boss and once it is defeated). Drawn after creatures and
  before pickups, never interpolated; its lights are in `lightSources`.
- `exitBoundaryRow: Int?` — world row of the cave's exit boundary (`nil` in the
  sanctuary, after completion latches, while a boss keeps the exit shut, and in
  streamed runs).
- `background: BackgroundBiomeSource` — which biome background empty cells show
  (`.none` keeps the legacy colour).
- `witch: RenderWitch?` (`internal(set) var`) — a copy of the run's `witchBody`
  ([ragdoll.md](ragdoll.md#published-form)). `RenderFrameBuilder.make` takes it
  as `witch:` with no default, so each caller states it; `nil` for a frame built
  without a run, which draws an idle witch at `playerPosition`
  (`drawnWitch(previous:alpha:)`). Its `freeHat` is her hat while it is
  [off her head](ragdoll.md#hat-off-her-head).
- `playerPosition: CellPosition`: the lower-left cell of the player's box at
  this tick, from the run's character; never interpolated. An initialiser
  argument of `nil` derives it from the camera target.

`MetalRenderer` draws the witch from her own 96 x 96 `rgba8Unorm` picture
(`WitchLayer`, [ragdoll.md](ragdoll.md#witch-layer)), one per frame of the
lighting ring, at fragment texture 3. Fragment `buffer(1)` is a `float4`: the
grid cell of the picture's top left corner in `xy`, the grid size (columns,
rows) in `zw`. A hat off her head has a second such picture at fragment texture
4, placed by `buffer(2)`. It is uploaded only while the hat is off; otherwise
its corner lies outside the grid. The shader replaces the cell colour by the
hat's texel, or by hers where the hat's is empty, before lighting, raises the
light of a glow texel to the self-light floor, and blends the HUD on top. A quad
without a world (menus, loading) binds a blank texture to both and corners
outside the grid.

The creatures follow her in the same encoder as one instanced draw with the
pipeline `figureVertex` and `figureFragment`, one quad for each window of
`CreatureFigureLayer` ([creatures.md](creatures.md#figure)). Their pictures share
an `rgba8Unorm` atlas, 16 slots of 64 x 64 pixels to a row. It has 1024 rows of
pixels for 256 windows and doubles up to 4096 for the limit of 1024. Its height
follows the largest number of windows the renderer has seen, not the current one,
so a count that falls and rises again creates no texture. Atlas and instance
buffer are resources of the lighting ring, requested in every lit frame, also
without a creature. The fragment shader discards empty texels, lights the others as
the witch's are lit, and blends the HUD on top. Windows beyond the limit are left
out and reported once.

### Ownership

The renderer owns the frame for one display cycle: read-only and immutable
outside `GamePresentation`. `SnapshotPublisher` owns building and publishing,
on the worker thread; `GameModel` owns the front-buffer read and its
`@Published renderFrame` for UI/HUD; the gate and ring own GPU-completion
bookkeeping.

### Lifetime

`SnapshotBundle.renderFrame: RenderFrame?` (`Sendable`) carries the frame.
`DoubleBuffer` swaps front/back atomically under `os_unfair_lock`; each slot
stamps its publication time, and `readPublished` returns bundle +
`publishedAt` from one front-buffer read, so the reader gets a consistent
immutable copy from one snapshot read. `DoubleBuffer` itself does NOT tie
recycling to GPU completion.

### Synchronization

GPU completion runs before the corresponding snapshot/ring slot is recycled or
reused: `MTLCommandBuffer.addCompletedHandler` (registered through
`FramePermit.commit` at `MetalRenderer.commit`) → `FrameInFlightGate` release
→ the slot comes round again only after the frame that last committed it has
completed. `LightingFrameRing` (`slotCount = 3`) flags
`slotReusedWhileBusyCount` when a slot's last buffer has not completed; the
gate (`maxFramesInFlight = 3`) bounds frames in flight so this stays zero. The
gate and ring are AppleHost-only (they import `Metal`/`MetalKit`); `DoubleBuffer`
does not participate in GPU-completion gating.

### Determinism

Same seed + same inputs → identical `RenderFrame` sequence (covered by
`RenderFrameContractTests` in `GamePresentationTests`).
