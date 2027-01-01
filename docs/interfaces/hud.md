# HUD

The window holds one Metal view, edge to edge, and nothing is drawn over it.
Every screen (title, seed entry, sandbox scenario list, pause, settings, death
summary) and the in-game HUD are drawn by the Metal renderer from one HUD tree,
`GameUI.standard(canvas:)`. The app (`MetalRenderer`) and the headless
renderers (`CaptureComparison`, `HUDRender`) build the same tree, so a headless
capture shows the HUD the player sees.

Why one tree: a second, host-native HUD drifts from the rendered one (layout,
gating, hit-testing) and cannot be captured headlessly. Drawing everything from
a `DisplayList` keeps the HUD a pure function of `DisplayListState`, testable
without a window and identical on macOS and iOS.

## Canvas and rendering

- **Canvas**: `HUDCanvas(destinationWidth:destinationHeight:)` picks an integer
  `pixelScale = max(1, destinationHeight / 450)` and a canvas of
  `destination / pixelScale` pixels, centered in the destination at
  `placement`. `DisplayListState.viewportWidth/Height` carry the canvas size
  and `safeAreaInsets` the window insets in canvas pixels.
- **Tree**: `GameUI.standard` lays out its children at scale 1 on the canvas,
  in draw order: `HudBar`, `WandSlotStrip`, `BossBar`, `HoverLabel`, `InventoryPanel`,
  `MaterialPicker`, `DebugPanel`, `WandEditPanel`, `WorldMap`, `TouchControls`,
  `SanctuaryPanel`, `SanctuaryPerkPanel`, `WandAssemblyPanel`, `HostErrorBanner`,
  `SandboxPlayback`, then the screens `TitleScreen`, `SeedEntry`,
  `SandboxList`, `DeathSummary`, `CraftingPanel`, `PauseOverlay`,
  `SlotPicker`, `SlotConfirmDialog`, `SettingsScreen`. The brush outline
  (`BrushOutline`) is drawn beneath all of them. Later children draw over
  earlier ones, so a screen covers the in-game HUD. The crafting panel opens
  during play, centered and clear of the wand slot strip, which shows where the
  crafted spell lands; the slot picker and its confirmation dialog sit above
  the pause overlay they open from (on the title nothing draws between seed
  entry and the picker); settings is modal and sits above all. Its Close button
  (`.settingsClose`), its scrim (`.settingsScrim`) and Escape return to the
  screen that opened it; its panel swallows presses on empty space
  (`.hudPanel`). `elementSpecs` leaves out the scrim and the panel by tag, so
  the button is the only Close element.
- **Raster**: every primitive composites by straight-alpha source-over and
  blends each pixel it covers exactly once, so a translucent round rect or
  stroke has one uniform colour and a scrim or panel dims what lies beneath
  it. Over the world the list is rasterized at canvas resolution onto a
  transparent canvas (`DisplayListRaster.overlay`, which keeps each pixel's
  straight alpha), scaled by `pixelScale` with nearest-neighbour sampling, and
  blended over the world by HUD alpha (`mix(base, hud.rgb, hud.a)` in the
  Metal fragment shader). `HeadlessHUD.composite(state:canvas:onto:width:height:)`
  does the same on the CPU for the headless renderers. The loading screen
  (`LoadingScreen.pixels`) and HUD-only frames are rasterized over opaque
  black (`DisplayListRaster.rasterize`), because they are the whole picture.
  A screen draws the world only when it belongs to a run
  (`GameModel.showsRunWorld`): the title, the sandbox list, and the menus
  opened from them (seed entry, slot picker, settings) present through the
  HUD-only path over black, never over the last frame of an abandoned run;
  settings opened from pause and the death screen show the run dimmed.

## Input and hit-testing

Interactive items register `hitRegion` items with a `DisplayActionTag`.
`MetalRenderer.hitTest` maps a view point to canvas pixels and returns the tag
of the last region containing it (topmost wins). A left press or touch on a HUD
region is dispatched to `GameModel.handleActionTag`; no press on a HUD region
reaches the world (paint, aim, cast), and a press elsewhere goes to the world.

- **Press / release**: a left mouse press or touch that begins on a HUD region
  dispatches its tag on press. A right mouse press that begins on a HUD region
  dispatches nothing, and its drag and release never aim or cast. Releasing a
  left press or touch over a different region dispatches
  `DisplayActionTag.releaseAction(pressed:released:)`, which is non-nil only
  for a wand slot dragged onto a wand drop target, so a wand edit works as
  tap-tap or drag-and-drop.
- **Sliders**: the volume tags (`adjustMasterVolume`, `adjustSfxVolume`,
  `adjustMusicVolume`) carry their track geometry and a 0...100 progress.
  `hitTest` sets the progress from x (`DisplayActionTag.sliderTag(atListX:)`).
  A press that starts on a slider captures it: until release only x drives it
  (`MetalRenderer.sliderDrag`), clamped to the track, over any other region or
  off the HUD. A slider is identified by its case and geometry, not by its
  progress.
- **`handleActionTag` is exhaustive**: every tag has an explicit case, with no
  default. Tags with no current emitter are explicit no-ops.
- **Accessibility**: `HUDAccessibility` gives every tag a label and hint (and a
  value where it has state, such as the world map "Open" / "Closed"). A slider
  spec is adjustable: VoiceOver increment and decrement step it 10 points,
  clamped to 0...100, through the same `adjust*Volume` tags, and its value
  reads "N%". A spec list that keeps every element's identity (frame, label,
  kind; for a slider its case and geometry) updates the existing elements in
  place, so VoiceOver focus stays. iOS exposes every control as an element;
  macOS exposes only the sliders, as `NSAccessibilityElement` slider children of
  the Metal view. Runtime VoiceOver behavior is unverified on both platforms.

## In-game components

Each in-game element is its own unit with its own trigger; no flag hides the
HUD as a whole. Why: a single visibility switch couples unrelated elements
(hiding the health bar to make room for a panel, or the map closing because
another panel opened), so every element reads only its own state. The panels
that open and close (inventory, material picker, debug panel, world map)
each have an open flag in `DisplayListState` (`inventoryOpen`,
`materialPickerOpen`, `debugPanelOpen`, `worldMapOpen`), owned by `GameModel`.
They toggle only while a run is played (`appScreen == .playing`), so a key
pressed on a menu never carries into the next run, and every run starts with
all of them closed. Once the run has ended (`runEnded`) the in-game
components are hidden under the death summary, so their hit regions never
catch clicks through it.

- **`HudBar`**: top-right inside the safe area, drawn on the in-game HUD.
  The title, seed entry, settings (including when opened from pause), the
  slot picker and the sandbox list hide it; the pause overlay alone and the
  death summary keep it.
  HP (health), MP (the active wand's current mana, `manaPool`), LV
  (levitation energy) and FL (flask fill) rows with a label left of each
  bar. The LV bar fills against the character's effective maximum
  (`FixtureCharacter.effectiveMaxLevitationEnergy`, published as
  `SnapshotBundle.character`): 180 without perks, 270 with `levitationMaster`
  or `extraLevitation`, 405 with both ([character](character.md#levitation-energy)). Under the four bars the player's active statuses
  (`state.playerStatuses`) list right-aligned, one `<Label> <seconds>` entry
  each in its own color (`HudBar.statusLabel`, `statusColor`, `statusText`;
  seconds left rounded up and shown at most 99), in `CreatureStatus` order,
  two glyphs apart and wrapped at the bar row's width (`HudBar.statusLines`,
  `rowWidth`); with no status the block is empty and the cluster is as
  before. It never widens the cluster, and while a status shows the flask
  swatches, readout, `WandSlotStrip` and `SanctuaryPanel` move down by its
  height (`HudBar.statusBlockHeight`). Flask material swatches follow. Current mana lives here
  because it changes with every cast; the wand's mana cap is wand
  information and lives in the inventory. Under the swatches are
  right-aligned readout lines (`HudBar.readoutLines`). A cave run shows one,
  `Exit <n>`, the cells left down to the cave's exit (`cellsToExit`), the
  distance down to the exit boundary row, which the world shows as a dotted
  line (`ExitBandMarker`, under the HUD) once it is in view. A streamed run,
  which has no exit, shows three instead: the place, `Depth <n>`
  (`state.depth`, `StreamedWorldMap.depth(forWorldY:)` = -1 - y: cells below
  the world's top edge, not below the spawn pad, which reads about 71), then
  `Gold <n>` (`state.runGold`, also at 0). The
  place is the roster name of the biome band (`state.biomeName`), or
  `Sanctuary` while the character is inside a streamed sanctuary room
  (`state.inStreamedSanctuary`; not `sanctuaryState`, which unlocks wand
  editing). The lines are absent in a sanctuary run, which has neither an exit
  nor a depth, and in sandbox playback, which draws no `HudBar` while a cave
  scenario's world still shows the marker. `Exit <n>` and the marker are also
  absent while a boss keeps the exit shut. The `WandSlotStrip` sits below the
  lines. Showcase videos of streamed scenarios, rendered outside sandbox
  playback, draw the two streamed lines alone with `HudBar` under their caption
  (`ScenarioRender.readoutState`, `ScenarioRender.readoutUI`). Showcase videos
  of cave scenarios draw `HudBar`'s status lines alone under their caption
  while the player carries a status (`ScenarioRender.caveStatusState`), and
  no HUD otherwise. The streamed run publishes no statuses.
  Display-only: no hit regions, so clicks over it reach the world.
- **`WandSlotStrip`**: a horizontal strip anchored at the safe-area
  left edge (`safeLeft`), 8 pt below the `HudBar` bottom, showing the active
  wand's spell slots. Each slot is a square cell: spell color (mapped by name
  keyword: spark/bolt=yellow, fire=orange, ice=cyan, acid/poison=green,
  heal=pink, shield=light blue, default=purple) as a filled square with a
  thin border; active slot highlighted with `HUDPanelStyle.selectedRow`; next-
  to-fire slot marked with a `>` glyph (`BitmapFont` ">") in
  `HUDPanelStyle.next` at the cell's leading edge; one capped-width
  column right of the cells names the selected slot only, with its effective
  mana cost (`Nmp`, `spellEfficiency` applied through
  `WandPerkValues(activePerks: state.activePerks)`; a spell that costs nothing
  shows none) and cooldown (`cdN`), or `-` when it is empty (one line of text holds
  one name; `[`/`]` reads the others); empty slots have a dim border; cooldown bar (orange,
  `HUDPanelStyle.cooldown`) fills the cell bottom proportional to remaining
  cooldown. Draws only while a run is playing
  (`DisplayListState.outcome == .playing`) and neither the inventory nor the
  wand edit panel is open: those cover the strip's place and list the same
  slots. Display-only: no hit regions, clicks pass through to the world.
- **`BossBar`** (`BossBarComponent`): the boss name ("Facet Regent"),
  `health/max` and a health bar, drawn from `state.bossBar`
  (`BossBarState`), which is non-nil only while the boss is engaged, the run is
  playing and it is outside a sanctuary; hidden wherever `HudBar` is.
  200 logical px wide, centred in the top gap between the touch buttons (or the
  left safe edge) and the `HudBar` cluster (`HudBar.clusterWidth`), shrinking
  to the gap; a gap under 140 px centres it 8 px below the `WandSlotStrip`
  (`bottomEdge`) instead. Display-only; panels draw over it.
- **`HoverLabel`**: the name of the material under the cursor or touch and that
  cell's temperature in whole degrees, "Lava (1100°C)", in a pill at the bottom
  left inside the safe area. An empty cell reads the ambient temperature of
  its biome, "Empty (-5°C)" (`SimulationSnapshot.temperatureCelsius(at:)`).
  The pill sits above the touch controls when they are shown.
  Display-only, and no other component reserves room for it, so it never
  pushes the rest of the HUD up.
- **`InventoryPanel`** (`Tab`, `INV`): top-left inside the safe area, below
  the top-left touch buttons when they are shown. The active wand's stats
  (capacity, cast delay, effective recharge, mana cap), its slots in order with each spell's name,
  effective mana cost (as on the wand strip) and cooldown (empty slots dashed), the slot that fires next
  (`>`, the first occupied slot from `nextWandSlot`, as `WandController`
  picks it), the selected slot (highlighted row; `[` / `]` cycle it), and
  the second held wand when there is one.
  Display-only. `GameModel.toggleInventory()` closes the world map and opens
  the inventory when the map is open, and otherwise toggles the inventory.
  The wand data is the worker's live `WandController` wand
  (`SnapshotBundle.activeWand`, `nextWandSlotIndex`); in a Cave Run its slots
  and selected slot are mirrored from `CaveRun.wands[0]`, their owner.
- **`MaterialPicker`** (`Q`, `PAL`): bottom center inside the safe area, above
  the bottom touch buttons. A header naming the selected brush and its radius,
  then Erase, Explosion and every discovered drawable material
  (`DisplayListState.discoveredMaterials`, in `MaterialBrush.drawable` order)
  as a swatch with its name (materials also show their `1`–`9` / `0`
  shortcut), in rows of at most five (so it clears the debug panel on
  landscape canvases); the selected entry is outlined
  (`DisplayListState.explosionBrushSelected` selects Explosion over the
  material). The whole panel is a `.hudPanel` hit region (a background that
  swallows the click and does nothing), and each cell on top of it is a
  `.selectErase` / `.selectExplosion` / `.selectMaterial` region: a click
  anywhere else on the panel (header, padding, empty grid slots) does nothing.
  No click on the picker paints the world.
  `.hudPanel` regions are not controls, so they get no accessibility element.
- **`DebugPanel`** (`^`): bottom-right inside the safe area, above the bottom
  touch buttons when they are shown. Version, run kind, seed, world size,
  position, tick, level and biome, depth, gold, `FPS: x.x  Chunks: n` (frame
  interval median from `GameModel` telemetry, world chunks the renderer drew
  in its last frame). Display-only.
- **`HostErrorBanner`**: the host error (`errorMessage`) as one orange line at
  the top centre inside the safe area: in the gap between the touch buttons (or
  the left safe edge) and the `HudBar` cluster, the same distance from both
  screen edges, or below the `WandSlotStrip` where that gap is narrower than 224
  pixels, and below the boss bar while it draws. A message too wide is cut off
  with `...`. Shown while the in-game HUD is, until the run ends, and not during
  scenario playback; no debug panel needed. Display-only, no hit regions.
- **`CraftingPanel`**: the 3×3 spell crafting grid (`CraftingLayout`), shown
  while crafting is open and allowed (`showCraftingGrid && craftingAllowed`;
  `C` on macOS). Its slots and buttons are hit regions.
- **`WandEditPanel`**: the wand edit grid (`WandEditLayout`) while
  `wandEditMode` is on. `RC:` on its stats line is the effective recharge
  (`WandPerkValues.rechargeTicks`). The first slot picked is the source
  (`DisplayListState.wandEditSourceSlot`, outlined in gold); picking another
  slot or drop target moves the spell there; picking the source again clears
  the pick. The source pick lives in `GameModel`.
- **`WorldMap`** (`M`, `MAP`): the explored world map (below) while
  `worldMapOpen` is set. A canvas-wide `.toggleWorldMap` region under the map
  closes it on any click or tap, so the map never paints the world; the
  streamed map's view button (`.toggleWorldMapView`) sits above that region.
- **`TouchControls`**: on-screen controls, shown only on a touch
  device (iOS) while a run is playing (`DisplayListState.touchControls`).
  Corner-anchored inside the safe area: pause (`II`) and map (`MAP`) top-left,
  since the `HudBar` holds top-right, with inventory (`INV`) and material
  picker (`PAL`) under them; move left (`<`) and right (`>`)
  bottom-left; cycle material (`MAT`) and jump (`^`) bottom-right. Each button
  is at least `minimumTouchTarget` canvas pixels square, which the renderer
  sets to 44 points at the current scale.

### Touch dispatch (iOS)

The Metal view takes multiple touches. Each touch is classified when it
begins:

- On a `touchControl(_)` region: it holds that control
  (`GameModel.setTouch(_:pressed:)`) until it ends or is cancelled. A control
  is released only when no other touch still holds it, so move and jump can be
  held together with two fingers.
- On another HUD region: its tag is dispatched on press, and the release
  action on end (not on cancel).
- Elsewhere: it starts painting, if no paint touch is active.

A long press on `MAT` grows the brush by one radius step
(`BrushRadius.steps`) and a two-finger tap shrinks it by one. The two-finger tap
only receives touches off the HUD.

## Keyboard (macOS)

`Esc` pause (scenario list and playback: back to title), `R` restart
(playback: restart scenario), `N` new run, `C` crafting, `M` world map, `Tab`
inventory (Shift+Tab also passes through, for focus traversal), `Q` material
picker, `^` debug panel, `F` cycle material, `[` / `]` wand slot, `V` collect
fluid, `B` pour fluid, `T` throw flask, `-` / `=` brush radius steps, `1`–`9` and
`0` material shortcuts, `A` / `D` / arrows move, `W` / Space / Up jump. Keys
pressed with Command, Control or Option pass through to the system.

The debug key is the physical key left of `1`: key code 10 (ISO section key,
where German layouts put the `^` dead key) and 50 (ANSI grave; on ISO
keyboards that code is the `<` key, which has no other binding). A key whose
character is `^` toggles the panel too, but that check runs after every other
binding, so a layout that types `^` on a material or brush key (US Shift+6,
the Swiss `^` on the `=` position) keeps that key's binding. Matching the key
code rather than the typed character keeps a dead key working: the monitor
consumes the key down, so no `^` is left pending to compose with the next key.

## Material discovery and selection

- **Drawable materials**: `Material.allCases` minus `.empty`. `.empty` maps to
  the Erase brush only. `.solid` (rock) is drawable and included in cycling.
- **Discovery**: a material becomes discovered when a cell of it lies in the
  part of the world the run counts: every live chunk of a cave run, on screen
  or not, and the chunks of the 427-cell view around the focus in a streamed
  run (`StreamedRunCamera.visibleChunks`). Painting discovers a material only
  through such a cell, and sandbox playback discovers nothing. The host scans
  on every frame of a playing run with `MaterialDiscoveryScan`, whose answer
  depends only on the frame's snapshot, focus and discovered set, so a snapshot
  no frame read needs no catch-up. It collects material bits from the counted
  chunks' cells, eight cells to a word, stops once every drawable material is
  accounted for, and allocates nothing when it finds nothing new. The world is
  not touched: discovery lives in the presentation layer only
  (`MaterialDiscovery.observe()`), never shrinks, and persists across runs
  within a session.
- **Selection**: the selectable set is `discovered ∩ drawable`, sorted by
  `Material.rawValue`. `F` / `MAT` cycles through it.
- **Keyboard shortcuts**: the first 10 drawable materials take `1`–`9`, `0`
  (`MaterialBrush.material(forShortcut:)`). A shortcut selects its material
  only once it is discovered. Remaining materials have no shortcut.
- **Wand materials**: `WandMaterials.all == MaterialBrush.drawable`.
  `cycleWandMaterial` filters by the discovered set before cycling.
- **Derivation**: adding a case to `Material` makes it drawable (via
  `MaterialBrush.drawable` and `WandMaterials.all`). Name, color and behavior
  mappings are compile-enforced: names and colours come from the
  material's `MaterialPresentation` row (`MaterialPresentation.swift`), and
  behavior from simulation reaction code.

## Explored world map

- **Toggle**: `M` on macOS, the `MAP` touch control on iOS, or a click or tap
  on the open map (`DisplayActionTag.toggleWorldMap`), whatever the other
  panels show. It does not affect pause or the scheduler baseline. `Tab`
  with the map open closes it and opens the inventory. The map is not shown
  while a level is loading.
- **Drawing**: `WorldMapOverlay.makeItems` draws a semi-transparent dark
  backdrop and the map grid scaled to fit the canvas. When the map has more
  cells than the canvas has pixels, each drawn cell stands for a block of map
  cells and shows its first revealed cell that has a POI, else its first
  revealed cell, else fog. Cell size is floored, so the map always fits.
- **Data source**: presentation-only `WorldMap` (like `MaterialDiscovery`),
  built from immutable `SimulationSnapshot` + `FixtureViewport.visibleCellRange`.
  It never mutates the simulation; the snapshot digest is unchanged.
- **Reveal**: monotonic per tick. Each tick, cells inside the current camera
  viewport are revealed. Keyed to `snapshot.tick` for deterministic replay; a
  repeated tick is idempotent.
- **POIs on explored cells only**: gold (yellow), magic liquid (cyan),
  sanctuary wall (yellow), biome band boundaries
  (horizontal gray lines), spawn pad (orange), player position (green).
- **Legend**: top-left inside the map border: Gold, Magic Liquid, Warded wall
  (sanctuary and boss arena walls), Biome, Spawn.
- **Reset**: cleared on Restart, New Run, and level advance. Not persisted
  across app sessions.
- **Streamed run**: the same toggle opens `StreamedWorldMapOverlay` over a
  `StreamedWorldMap` instead (`state.streamedWorldMap`; the cave `worldMap`
  is nil then). Why a separate map: a cell-level `WorldMap` of the
  16,384 × 32,768 world would take about 36 MiB. The streamed map keeps one
  bit per 16 × 16 cell block (1,024 × 2,048 blocks, 262,144 bytes, allocated
  once; `retainedByteCap` 524,288 bounds it). `GameModel` owns it through
  `StreamedWorldMapTracker`: each streamed bundle reveals the blocks under
  the camera view clamped to the world as the renderer clamps it, with a zero
  safe-area inset (`StreamedWorldMap.visibleCells`), reading the published
  bundle only. Near a world edge the screen may also show up to n band rows or
  columns that hold no world cells (the renderer's clamp runs past the edge by
  the inset), so the revealed cells and the drawn ones differ by at most those
  n rows or columns. A new
  `runGeneration` (every Restart and New Run, even with the same seed and
  start) starts an empty map, a Cave Run bundle or leaving the run drops it,
  and it is never saved.
- **Streamed map views** (`StreamedWorldMapView`): the map opens on `local`,
  because the whole world fitted to a canvas draws the area around the
  character only a few pixels wide. A button switches to `world` and back
  (`DisplayActionTag.toggleWorldMapView` to `GameModel.toggleWorldMapView()`;
  no key); its label names the view a press switches to (`WORLD`, `LOCAL`).
  The choice survives closing the map within a run; every run start (New Run,
  Restart, a load, a scenario) returns to `local`.
  - `local`: one block per drawn cell of a whole number of canvas pixels (the
    first of 4, 3, 2, 1 that fits a window of 32 × 60 blocks), in a window of
    at most 256 × 192 blocks centred on the character and shifted to stay
    inside the world. The legend and button sit right of the map in a
    landscape space, below it in a portrait one. The spawn marker is drawn
    only when the spawn is inside the window.
  - `world`: the whole world, each drawn cell covering at least 6 × 6 blocks.
- **Streamed map drawing**: inside the left, right and bottom safe-area edges
  and, on touch, between the control rows (`WorldMapComponent.streamedMapFit`):
  fog, one fill per horizontal run of explored drawn cells (either view emits
  at most 33,000 display items on any canvas, about the Cave Run map's scale),
  a spawn marker (orange) and the character marker (green, outlined, drawn
  last), each 5 × 5 canvas pixels, the view button (at least a touch control's
  size), and a legend of only Explored, Spawn and You. The button is drawn only
  when both views fit beside it, so no view lacks a way back; otherwise the
  stored choice is ignored and the map shows the local view if it fits without
  the button, else the world view. No POIs, biome lines, scrolling or zoom.

## Slot picker

Continue on the title screen opens a picker with three slot cards (`SlotPicker`
in `Sources/GamePresentation/SlotPicker.swift`) instead of loading the newest
save. Why: the newest save is not always the one the player wants, and a damaged
slot used to vanish from the list without a word. Save & Quit in the pause menu
opens the same picker in save mode, so the player chooses the slot to write.

- **State**: `DisplayListState.saveSlotStatuses` (always three
  `SaveSlotStatus` values: `.empty`, `.occupied(metadata)`, `.corrupted`),
  `slotPicker: SlotPickerMode?` (`nil` closed, `.load` or `.save` open) and
  `slotConfirmation: SlotConfirmation?` (`nil` or an open question about one
  slot; `.overwrite` or `.delete`). `continueEnabled`
  is computed: false only when all three slots are `.empty`, so a corrupted slot
  keeps Continue enabled and shows up in the picker. `saveAllowed` is computed
  from the run's modifiers alone (`SlotPickerFlow.saveAllowed(runModifiers:)`):
  false only in hardcore runs, so the sanctuary saves like any level.
- **Cards**: each shows "Slot N" and, when occupied, the save date, seed, level,
  biome, depth, gold and play time, and on a fifth row health and the active
  wand (`HP 73/100  Firebolt +2`: the first spell in slot order plus `+N`
  others, or `No spells`). A run saved in the sanctuary shows the line
  `Sanctuary  Next level N` (the sidecar's `sanctuaryNextLevel`) in place of the
  level, biome and depth line; its seed, gold, time and preview rows are as on
  any Cave Run card, and the `slot-card-sanctuary` UICatalog entry shows it.
  When that row is too wide only the spell name is
  shortened with "..."; HP and `+N` stay whole. A save whose sidecar has no
  preview fields leaves row five blank. A streamed run's card (sidecar
  `runKind` "streamed") shows the save date, `Seed S`, `Streamed run  Depth D`
  and `<band name>  Time T` instead: no level or gold, and no preview row,
  because its sidecar has no health or wand; VoiceOver reads "Seed S, streamed
  run, depth D, time T, saved <date>". Empty cards read "Empty"; corrupted
  cards carry a red "Corrupted" badge and a red Delete button in the card's
  bottom right corner (`HUDLayout.slotDeleteButtonRect`, at least the touch
  target tall on the app canvases; it never covers the card centre, and its hit
  region is appended after the card's select region, so it wins the tap in save
  mode). Every card has the same height (five rows, at most 12 px each). Three
  cards sit side by side when the canvas is wide enough, otherwise they stack.
  A Close button sits under them. `HUDLayout.slotPickerFrame` holds the card
  and Close rectangles shared by the picker and the dialog. The overwrite dialog
  repeats the summary and preview lines, and VoiceOver reads the preview facts
  too.
- **Tags**: `.slotPickerSelect(n)` (`"slotPickerSelect:3"`) and `.slotPickerClose`
  (`"slotPickerClose"`). In load mode only occupied cards carry a select region;
  empty and corrupted cards have none. `.titleContinue` opens the load picker;
  `.pauseSaveQuit` opens the save picker. A corrupted card's Delete button
  carries `.slotDeleteRequest(n)` (`"slotDeleteRequest:2"`, 1-based; a
  non-numeric suffix does not parse); the delete dialog carries
  `.slotDeleteConfirm` (`"slotDeleteConfirm"`) and `.slotDeleteCancel`
  (`"slotDeleteCancel"`). None of the three has a display value.
- **No title regions while open**: the title screen draws the background, logo,
  version and status-error line under the picker and hides its buttons while the
  picker is open, so none of their hit regions exist. The load picker renders
  only on the title screen.
- **Save mode**: header "Choose a slot to save", then all three cards, each
  selectable (an empty card reads "Empty", a corrupted one carries the red
  badge and no metadata). The picker draws only while the pause menu is open
  (not on the title, not behind settings). It dims the screen and adds a
  full-screen `.hudPanel` region that swallows clicks, and the pause overlay
  keeps its visuals but adds no hit regions (including the scrim's
  `.pauseResume`) while the picker or its dialog is open. The tag order is
  `.hudPanel`, `.slotPickerSelect(1...3)`, `.slotPickerClose`.
- **Save & Quit availability**: the pause overlay's Save & Quit button is
  enabled iff `DisplayListState.saveAllowed`. Only a hardcore run greys its label
  and drops its hit region; the sanctuary leaves it enabled. The worker still
  refuses a hardcore save as a backstop.
- **Overwrite dialog**: selecting an occupied or corrupted card in save mode
  sets `slotConfirmation` to `.overwrite` for that slot instead of saving; an
  empty card saves at once. `HUDLayout.slotConfirmDialog` (in
  `SlotConfirmDialog.swift`, drawn by `SlotConfirmDialogComponent`) shows
  "Overwrite Slot N?", the slot's saved summary (or the Corrupted badge), a
  Cancel button on the left and a red Overwrite button on the right, over its
  own scrim and a full-screen `.hudPanel` region. Tags: `.slotOverwriteCancel`
  (`"slotOverwriteCancel"`) and `.slotOverwriteConfirm`
  (`"slotOverwriteConfirm"`). While it is open the picker draws its visuals
  but adds no hit regions. A slot file is written only after an empty slot is
  chosen or Overwrite is confirmed.
- **Delete dialog**: the Delete button of a corrupted card (load or save
  picker) sets `slotConfirmation` to `.delete` for that slot. The same dialog
  component shows "Delete Slot N?", the Corrupted badge, Cancel and a red
  Delete button. Cancel and Delete normally sit left and right; when the card's
  Delete button would lie under the right-hand button (the dialog is drawn over
  the picker), Delete moves left and Cancel right, so a double tap on the same
  spot cannot confirm. `SlotPickerFlow` accepts the request only for a slot
  that is `.corrupted` in the cached statuses, with the picker open, no dialog
  and no pending load or Save & Quit; Confirm only for an open `.delete`
  dialog. Cancel, Close and Escape close just the dialog. A load-mode select is
  also ignored while a dialog is open.
- **Host**: `SlotPickerFlow.action(for:picker:confirmation:statuses:loadPending:savePending:saveAllowed:)`
  decides what a tag does; `GameModel` applies it. Opening refreshes the
  statuses from disk and, for load, closes seed entry; selecting an occupied
  slot goes through the usual load gate. A failed read shows the error and keeps
  the picker open; a successful load, Escape, Close, New Run, Seed Entry, Daily
  Run and returning to the title close it. Select and Continue are ignored
  while a load is pending.
- **Save flow**: each save-mode select re-reads the statuses first (unless a
  Save & Quit is pending), and the chosen slot goes through
  `saveRun(slot:quitOnSuccess: true)`. The picker stays open while the save is
  pending; further selects, Confirm, Save & Quit, Close and Escape are ignored
  until the worker answers. Escape steps back: dialog, then picker, then the
  pause menu. On success the game returns to the title; on failure the picker
  and dialog close and the pause menu shows the error with the run intact.
  Resume, New Run, Restart and returning to the title close everything.
- **Delete flow**: a delete request re-reads the statuses first (when a picker
  is open, no dialog is open and no Save & Quit is pending), so a slot that
  changed on disk is judged on its current state. Confirm on a marked slot
  (below) re-reads its file identity: if it still equals the marked identity,
  `SaveStore.delete(slot:)` removes it although the header reads healthy,
  otherwise the mark is dropped and Confirm falls through to
  `SaveStore.deleteCorrupted(slot:)`. That call, which also serves every
  unmarked slot, re-reads the slot and deletes it only if it is still
  corrupted. The dialog closes, the picker stays open in its mode, and the
  statuses are re-read; nothing is saved or loaded, and the save-mode pause
  menu stays. A failed removal sets the status error "Failed to delete slot
  N: ..." and leaves the slot corrupted; a failed removal of a marked slot
  keeps the mark, and so does Cancel. Known limitation: when the slot is no
  longer corrupted at Confirm (`deleteCorrupted` returns `false`), nothing is
  deleted and no message is shown; the list only refreshes. In save mode the
  error line is drawn under the dim scrim.
- **Failed content**: when the worker rejects a slot's content
  (`RunLoadFailureKind.damagedContent`), the host marks the slot in memory
  (`CorruptedSlotMarks`). A mark holds the identity of the failed slot file
  (device, inode, size, modification time and status-change time), never its
  bytes, and is set only when the identity seen at open equals the file's
  identity after the failed load. A marked slot reads Corrupted, with its
  Delete button, only while its file identity equals the mark. The mark ends on
  delete, a successful save to the slot, an identity change, or relaunch. Any
  identity change drops it, a byte-identical rewrite, a chmod or a touch
  included, so the slot is offered as loadable again. A save made for another
  version of the game, a save naming an unknown creature kind, biome hazard
  kind, material or blueprint identifier, and a read failure mark nothing; a
  read that sees the file change while it reads is a read failure ("could not
  read") and is never marked. On no path is a slot payload read or compared on
  the main thread; the main thread still stats the slot file and reads its
  24-byte header and the sidecar.
- The slot list refreshes on events only (launch, picker open, save-mode
  select, delete request, delete, load completion, load that fails to start,
  load failure, save completion, return to title), never per frame.

## Sandbox screens

The title screen's button panel is New Run, Daily Run, Streamed Run, Continue,
Sandbox, Settings, and Quit (macOS only). The Sandbox button registers
`.titleSandbox` and opens the scenario list; see
[host-and-input.md](host-and-input.md) "Sandbox playback" for the model and
worker side.

The Daily Run button (`.titleDailyRun`) shows today's best depth.
`DisplayListState.dailyBestDepth` (0 when none is recorded, and 0 off the
title screen) is drawn as "Daily best: N" right-aligned inside the button, with
the "Daily Run" label moved to the button's left edge. The text appears only
when N > 0 and label, gap and text fit the button width; otherwise it is
omitted and the label stays centered. The button's rect and hit region are the
same either way. The host fills the field from today's key (see
[host-and-input.md](host-and-input.md) "Daily run host wiring"). The UI
catalog entry `title-daily-best` shows the button with a recorded depth.

- **`SandboxList`** (`SandboxListComponent`, `HUDLayout.sandboxList`): drawn
  while `DisplayListState.sandboxList` is set (an opaque full-canvas screen
  with a "Sandbox" heading). One button per scenario title on the current
  page (`.sandboxScenario(index)` plays catalog index `index`), Back at the
  bottom left (`.sandboxBack`), and, when the catalog needs several pages,
  Prev, "page/count", and Next at the bottom right (`.sandboxPage(page)`;
  grayed with no hit region at the ends). The entries per page follow the
  canvas size and the requested page is clamped into range. An empty catalog
  shows "No scenarios"; a catalog error shows the error text and no entries.
- **`SandboxPlayback`** (`SandboxPlaybackComponent`,
  `HUDLayout.sandboxPlayback`): drawn while `DisplayListState.sandboxPlayback`
  is set. An opaque black panel in the top-left corner of the safe area, only
  as large as its rows plus the inner padding, holds the scenario title
  (fitted), Restart (`.sandboxRestart`), and Title (`.sandboxToTitle`) on one
  row, then "Finished" once the time box has run out (after the buttons, or on
  the next row when it does not fit), and the runner error on the last row if
  there is one. The title moves to its own row above the buttons when the
  button row leaves it less than 12 glyphs. On landscape canvases the panel
  is at most 45% of the canvas width (unless Restart and Title alone need
  more); on portrait canvases it may use the safe width. The panel is the
  first display-list item and the component's frame. It is opaque black so its
  text stays legible over any scenario content. It is the
  only HUD drawn over the world in playback: the state is built with
  `DisplayListState.sandboxPlayback(...)`, which leaves every in-run field at
  its default, and the wand slot strip draws nothing on it.
- **Tags.** `.titleSandbox` (`"titleSandbox"`), `.sandboxScenario(Int)`
  (`"sandboxScenario:3"`), `.sandboxPage(Int)` (`"sandboxPage:1"`),
  `.sandboxBack` (`"sandboxBack"`), `.sandboxRestart` (`"sandboxRestart"`), and
  `.sandboxToTitle` (`"sandboxToTitle"`). On the sandbox screens
  `GameModel.handleActionTag` acts only on the last five (the title button is
  reached from the title screen); every other tag is ignored there.

## Sanctuary panel

`SanctuaryPanelComponent` is the sanctuary's shop and way out. It shows only
while the player is playing in a sanctuary (`inSanctuary`, run not ended, no
sandbox playback) with no title, pause, settings, slot or crafting screen, no
inventory, material picker, debug panel or world map, and no wand edit or wand
assembly open over the game. Either one therefore replaces it, and it comes
back when that closes.

- **Layout**: the panel's bottom edge is at the bottom of the safe area, above
  the touch button row and the hover-label pill. Top to bottom: `Gold
  <runGold>`, one row per offer in shop order, which groups the kinds (spells,
  wands, flask fills, perks; the title is the spell's name, `Wand (N slots)`,
  `Flask: <cells> <material>` or `Perk: <name>`), then `Assemble Wand`, `Edit Wand` and `Continue` buttons, side by
  side or wrapped into rows when the width is too narrow for one; where the
  `Reroll 10 gold` button goes is described below. An empty shop
  shows `Sold out`. Rows and buttons are as tall as a touch button (offer rows
  and Reroll's own row can be lower, as the Fallback and Reroll items below
  say), and so is
  the header row while it holds the Reroll button (one text line otherwise); a title too
  wide for its column is cut and ended with `..`. The panel keeps clear of the
  player: the sanctuary world is the one 32x24 cell room, so the player is
  always inside the room's screen rect, a rect of the room's size centred on the
  canvas (`playerScreenRect`). Viewport centring shifts the room up to 1 cell
  right and 1.5 cells up of that rect, so part of its 2 cell outer wall may lie
  outside, never the interior. The first placement that fits takes the
  panel, and a placement fits when the panel's top is at or below its
  clearance top, the buttons fit its width, and each column keeps at least a
  minimum width (the widest price, the column gap and 8 title glyphs, or the
  widest whole offer when that is narrower; never less than a touch button):
  1. **Beside** (canvas wider than tall): right-aligned in the safe area, to
     the right of the room and below the HUD bar cluster; one column, else two.
  2. **Below**: centred in the safe width, below the room; one column, else
     two.
  3. **Below, relaxed**: as Below with two columns only and a minimum of 2
     title glyphs, so titles are cut short.
  4. **Fallback**: centred at the bottom of the safe area. It can cover the
     room. It takes the fewest columns (one up to one per offer) that keep its
     top at or below the safe top; when none does, one column per offer with
     the panel held at the safe top. Only when the panel's rect overlaps the
     wand slot strip or a touch button at the top left (pause, map, inventory,
     palette), and only where that clears them all, it changes: to the fewest
     further columns that keep the minimum width for 8 title glyphs and cut no
     two different titles to the same text; failing that, to offer rows as low
     as the 44 pt touch target, in the same columns or in more under the same
     two conditions. The strip counts at the width it has while the selected
     spell is on full cooldown (`WandSlotStrip.reservedFrame`), so a cooldown
     never moves the shop. A shop of 13 offers takes 3 or 4 columns on a
     landscape phone, where long titles are cut, and 2 on a portrait one.

  Columns read left to right, each filled top to bottom: offer `index` sits
  in column `index / offerLines` at line `index % offerLines`, `offerLines`
  being the offer count over the column count, rounded up. When no column
  count fits (a canvas far smaller than any phone), the shop is one line of
  one column per offer; every offer keeps its hit region, but titles and
  prices are clipped or unreadable there. In placements 1 to 3 the
  columns sit one inner padding apart, so a phone's two columns keep whole
  titles; the fallback keeps the wider column gap. Row order, and so each row's
  key and tag, is the same in every placement. The 3x phone in portrait and
  the iPad in portrait have no placement that clears the room and fall back,
  covering part of it. A full shop on a landscape phone with touch controls
  (852x393, 667x375 and the mini's 1170x540 canvas, four columns) can cover
  the inventory and palette row and the HUD bar until purchases shrink the
  shop; the pause and map buttons stay reachable, and crafting stays
  reachable through `toggleCrafting`.
- **Reroll button**: drawn on every screen, with the label built from
  `SanctuaryVisit.rerollPrice`. It is right-aligned in the header row where the
  panel with that touch-button-tall row has a placement that clears the player.
  Otherwise the header is one text line and Reroll is among the `Assemble
  Wand`, `Edit Wand` and `Continue` buttons: at the end of the first button row
  with room for it; failing that, all four share one compact row (half the gap,
  less side padding, no button narrower than a touch button); failing that,
  Reroll joins the first row that has room for it once compact; failing that,
  it takes a row of its own. Where the shop would clear the player without
  Reroll but not with it, placements 1 to 3 are tried again with offer rows as
  low as the 44 pt touch target, then with Reroll's own row that low too. The button is enabled while the visit has not
  rerolled and the run holds at least the price; used or unaffordable, it is
  drawn dim with its border and has no hit region. It is inert while the perk
  page replaces the offers (the offers it would replace are not on screen),
  whatever the gold. The perk choice does not change where it goes.
  Limitation: where Reroll needs a row of its own and rows cannot shrink enough
  to pay for it, the shop falls back and covers part of the room only because
  of that row. No iPhone or iPad checked is affected, only window sizes between
  them. With a 44 px touch target, six offers and no insets these are about 269
  to 314 px wide by 620 to 684 px tall and 563 to 665 by 372 to 400 with touch
  controls, and 200 by 720 to 784, 371 to 416 by 508 to 572 and 785 to 887 by
  320 to 348 with key hints; other offer counts move the heights. With a 22 px
  target the bands are 269 to 314 by 424 to 436 with touch controls and three
  offers, and 200 px wide or, with three offers, 340 px tall with key hints.
  The row can cost the wand slot strip the same way: the one phone checked
  where it does is an iPhone 8 Plus in portrait (270x480, touch controls) with
  11 or 12 offers.
- **Affordability**: an affordable row is a hit region. A row the run's gold
  does not cover is dim and has none.
- **Clicks**: the panel backing is a `.hudPanel` hit region, so a click on the
  panel never reaches the world. Rows send
  `DisplayActionTag.buySanctuaryOffer(index)` (`"buySanctuaryOffer:0"`, the
  offer's position in the visit's list, whatever its kind). Indices are
  re-derived from the current inventory on every frame, so after a purchase
  the next offer of that position moves into the bought index and a second
  quick tap on the same row buys that next offer. The buttons send
  `.openWandAssembly`, `.enterWandEdit` and `.exitSanctuary`; `GameModel` buys
  the offer (`purchaseSanctuaryOffer`), opens wand assembly or wand edit, or
  leaves the sanctuary. The Reroll button sends `.rerollSanctuaryShop`
  (`"rerollSanctuaryShop"`, no argument), which `GameModel` turns into the
  `.rerollSanctuaryShop` command ([host-and-input.md](host-and-input.md)). Its
  accessibility element is labelled `Reroll shop` and its hint carries the
  price (`Replaces the unsold offers for 10 gold, once per visit`). The perk rows of the
  choice below send `.takeSanctuaryPerk(perk)`
  (`"takeSanctuaryPerk:<PerkType.description>"`, e.g.
  `"takeSanctuaryPerk:fireImmunity"`); a name that is no perk does not decode.
- **Keys** (`SanctuaryPanelKey`): `Return` Continue, `E` Edit Wand, `P`
  Assemble Wand, and `G`, `H`, `J`, `K`, `L`, `U` buy the first six rows from the top; a row past those
  has no key and is click-only. The panel prints each key beside its row or
  button, except with touch controls. `actionTag(for:state:)` gives the tag a
  key stands for, nil when the panel is hidden or the row is missing or
  unaffordable. While the shop shows the perk page (below) the buy keys give
  nil, because no offer is on screen to buy. The Reroll button has no key and
  its label carries no key hint on any device.
- **Catalog**: `UICatalog` shows the shop after its reroll as
  `sanctuary-panel-reroll-used` (the index-1 offers, the button dim), and the
  iPhone SE shops with Reroll in the button rows as
  `sanctuary-shop-se-landscape` (six offers) and `sanctuary-shop-se-portrait`
  (11 offers).

### Perk choice

A sanctuary visit offers one free perk out of up to three
(`SanctuaryVisit.perkChoice`). `SanctuaryPerkPanelComponent` draws it wherever
the shop is shown, for a visit with offers; a visit with none draws nothing
and the HUD is what it was without the choice. `PerkText` holds each perk's
name (at most 18 glyphs) and one effect line (at most 28 glyphs) that names a
downside the perk carries.

- **Panel**: titled `Free perk`, then one row per offer, two lines tall: the
  name with its key (not with touch controls) and `Free` on the right, then
  the effect, dim. Rows are as tall as the shop's rows (a touch button) and
  are hit regions while the choice is open. After a take the title reads `Perk
  taken`, the taken row is marked (selected colour, row fill, `Taken`), the
  others go dim, and no row has a hit region or a key.
- **Placement**: left-aligned in the safe area, 204 pixels wide. The first
  candidate that ends above the shop's bottom edge, stays inside the safe
  width and clears both the player's screen rect and the shop takes it
  (`SanctuaryPerkPanelComponent.placement`, which the panel, the strip and the
  shop all read):
  1. **Below the strip**: one outer padding under the `WandSlotStrip`'s
     bottom edge (its `bottomEdge`; a strip that is not drawn, such as a wand
     with no slots, leaves the edge of the HUD bar and touch buttons above
     it).
  2. **Strip place**: where the strip starts, the strip then drawing nothing.
     Only this placement yields the strip; with any other the strip is as
     before.
  3. **In the shop**: the panel draws nothing and the shop shows the three
     rows in place of its offers while the choice is open. The 3x phone and
     the iPad in portrait take this, and so does a landscape phone with a
     full shop, whose columns leave no room beside it. The page keeps the shop's bottom edge and
     grows it upward by what the rows take beyond the offers' height (a shop
     with fewer offer lines than perks, or `Sold out`), never higher than one outer padding below the top of
     the safe area; its buttons stay. After a take the shop shows its offers
     again with the header `Gold N, took <name>`.
  The shop's own layout never depends on the choice except for that page: the
  shop of a screen with a panel is the shop of a visit with no choice.
- **Keys**: `Y`, `I`, `O` take the first, second and third row
  (`SanctuaryPanelKey.takePerk(row:)`) while the choice is open, whichever
  placement. `actionTag(for:state:)` gives nil for them after a take or for a
  row the choice lacks. With the page in the shop the buy keys `G` to `U` are
  inactive, so each key does what the row beside its hint does.

## Wand assembly panel

`WandAssemblyPanelComponent` builds a new active wand from carried wand parts
([assembly rules](spells-crafting.md)). It replaces the sanctuary panel, centred
at the bottom of the safe area on the sanctuary panel's bottom edge, and shows
while `DisplayListState.wandAssembly` is set and the sanctuary is uncovered (the
sanctuary panel's conditions).

- **Content** (`WandAssemblyDisplay`): the title `Assemble Wand`; one selector
  row per part type, such as `Core  Tier 3  (2/3)`, or a dim
  `Grip  none carried`; a `Stat / Now / New` table of Capacity, Cast delay,
  Recharge, Mana max, Mana regen and Spread; one message line; the `Assemble`
  and `Cancel` buttons. `New` reads `-` unless the chosen parts make a wand.
  Recharge is the effective value in `Now` and `New`
  (`WandPerkValues.rechargeTicks`); the planned wand keeps its base recharge.
  The message is `Replaces your wand; uses up these 3 parts`,
  `Missing: grip, emitter`, `Too many spells: remove N in Edit Wand` or
  `These parts cannot be assembled`.
- **Layout**: two columns (selectors and buttons, then stats and message) when
  both fit the safe width, else one. Column widths depend on the carried part
  counts, not on the chosen part, so cycling never moves a selector.
- **Clicks**: the panel backing is a `.hudPanel` hit region. A selector with a
  part sends `.cycleWandAssemblyPart(type)`
  (`"cycleWandAssemblyPart:core"`, `grip`, `emitter`), which chooses the next
  carried part of that type. `Assemble` is a hit region only when the chosen
  parts make a wand and sends `.confirmWandAssembly`; `Cancel` sends
  `.cancelWandAssembly`.
- **Host**: `.openWandAssembly` chooses the highest tier of each type, the
  earliest carried on a tie. Confirm and cycle act only while the panel is
  shown. Confirm closes the panel and sends the chosen ids to the worker.
  Cancel, Escape (while the panel is shown), leaving the sanctuary
  (`.exitSanctuary`; the Continue button and its key are not on screen while the
  panel is) and a new run close it without changing the wand or the parts.

## Death summary

`HUDLayout.summaryOverlay` draws the summary of an ended run
(`DisplayListState.outcome == .died`): a dimmed scrim, a centered panel, the
text lines, then the `Return to Title` and `New Run` buttons. It is a pure
function of the `DisplayListState`. The lines, in order:

1. `RUN ENDED - DIED`
2. `Level <n> . <biome>` (or `Level <n>`; absent without a level)
3. `Depth <n>` (absent without a depth)
4. `Gold <n>`, 5. `Time <MM:SS>`, 6. `Kills <n>`
7. `Cause: <cause>`
8. `Session Best: Level <n> / Depth <n>`
9. `Modifiers: <names>` or `Modifiers: none`
10. `Perks: <names>` or `Perks: none`
11. `Wand: <names>` or `Wand: none`

**Perks.** `DisplayListState.activePerks` (the run's `SnapshotBundle.activePerks`)
as `PerkText.name` display names. The run holds perks in a `Set` and no
acquisition order is published, so the names follow `PerkType.allCases`
declaration order: equal sets give the same text. This is a fallback; it
becomes acquisition order if a source for it is ever published.

**Wand.** The active wand (`DisplayListState.wand`): the `Spell.blueprint.name`
of each slot in slot order, empty slots skipped, no stats. A wand without
spells reads `Wand: none`. The secondary wand is not listed.

**Wrapping.** Each list is measured with `BitmapFont.textWidth` against the
panel's text width, `panelWidth - 2 * outerPadding`; no glyph count is fixed.
A line breaks after a comma (the comma counts toward the fit check; the last
item of the list has none) and continuation lines start with two spaces. The
Perks list takes at most 3 lines and the Wand list at most 2. A list that does
not fit ends its last line with `+N more`, N being the names left out, after as
many names as fit. A name wider than a whole line is cut with `...`.

**Panel height.** The panel is exactly its content:
`outerPadding + lines * lineHeight + outerPadding / 2 + buttonHeight + outerPadding`,
with `buttonHeight = lineHeight + 8`. The text starts `outerPadding` below the
panel top and the buttons `outerPadding / 2` below the last line.

**Fit at 480x270.** There `lineHeight` is 14, `outerPadding` 13, the panel
300 wide and the text 274 px wide (45 glyphs). The panel is `14 * lines + 54`
px high, so it stays inside the canvas up to 14 lines: the 9 fixed lines plus
the capped 3 and 2. At 14 lines the panel spans y 13 to 263, the text y 26 to
222 and the buttons y 228 to 250, below every text line and inside the panel.
The layout is verified to fit at 480x270; on a canvas whose height is smaller
the panel can exceed it.

## Headless renderers

- **`CaptureComparison --hud`**: composites the standard HUD on every captured
  frame through `HeadlessHUD`.
- **`HUDRender`**: renders the standard HUD for a sample state over a black
  frame (`--map`, `--inventory`, `--picker`, `--debug` open those panels;
  the world's materials stand in for the discovered set) and records the canvas (size,
  `pixelScale`, placement) in its JSON provenance.
  Its `RunScene` carries `activePerks` (applied to the scene's run with
  `selectPerk`, so the bar maximum and the displayed costs follow them) and an
  optional `levitationEnergy` that overrides the run's own energy on the bar.
  The catalog entry `hud-levitation-master` shows `levitationMaster` with 135
  energy: the LV bar half full against 270.
