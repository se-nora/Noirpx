# Game states: getting there and knowing where you are

For anyone checking the running app. A capture is evidence only if it shows the
state under test, so never infer the state from the command you ran: read
`appScreen`, then open the PNG.

## The game in short

A 2D side-view cave game in which every pixel is a material. The character is a
small witch in a dark purple robe and pointed hat who holds a wand with a
glowing tip; her hit box is 5 x 9 cells. The app opens on the title menu; launch
options and settings never start a run by themselves.

- **Cave Run** (New Run, then a seed; or Daily Run): the real game, with
  health, creatures, wands and a map. Falling far kills.
- **Streamed Run**: an experimental, much larger world. Walking, casting and
  painting (materials and the Explosion brush) work; creatures spawn near the
  character as the world streams in, and bite. Creatures, fire, lava, acid and
  long falls hurt and can kill: the HUD shows the health, and a death opens
  the death screen with the depth, the gold and the cause (its summary shows
  Level 1 and Kills 0, which streamed runs do not track). Gold cells within
  reach and the drops of killed creatures are collected. The HUD shows the
  depth below the world's top and `Gold <n>` under it, and `m` opens a map of
  what has been seen, with the start and the character marked.
- **Sandbox**: scripted showcase scenes that play by themselves; input does not
  affect them.

Controls are listed in the [README](../README.md#playing-cave-run).

## Reach a state

Build the Release app first ([README](../README.md#headless-mode)).

```sh
scripts/noirpx-headless states
scripts/noirpx-headless goto streamed-run --out build/launch/<new-name>
scripts/noirpx-headless send --out build/launch/<new-name> "key d hold=2000"
scripts/noirpx-headless send --out build/launch/<new-name> "capture walked"
scripts/noirpx-headless stop --out build/launch/<new-name>
```

`goto` leaves the session running, so continue from the state it reached. Each
route is a headless script in `scripts/headless-states/`, with the screen it
ends on and what its capture must show. A new screen or mode adds a route
there; `HeadlessStateRouteTests` fails if a route stops working or an
`AppScreen` has none.
Route waits write no `timeout=`: a bare `until` waits up to 600 s and returns as
soon as its condition holds, so a route whose event never comes fails with
`timed out after 600000 ms (screen X)`.

## Know where you are

- `send ... state` gives `screen`: `title`, `playing`, `paused`, `settings`,
  `died`, `sandboxList` or `sandbox`. In a run (`playing`, `paused`, `died`) it
  also gives `world` (`cave` or `streamed`), `position` (`x`, `y`; falling
  lowers `y`) and `health` (0 once dead). Take numbers from here, not from pixels in a capture.
  `footprintBytes` and `footprintPeakBytes` are the app's memory footprint.
  `workerTiming` holds `tickP50Us`, `tickP95Us`, `publishP50Us`, `publishP95Us`
  (microseconds) and `tickWindowSamples`, `publishWindowSamples` (capped at
  600). It refreshes every 30 playing frames, so it lags up to 29 frames; it is
  zero or stale on the title and sandbox screens, and a clock reset clears it.
- The seed keypad also reports `title`; its `seedEntry` is not null.
- Headless captures do not draw the title bar. At the world's top the camera
  runs past the edge, so a band of lit background shows above the world; its
  height is `manifest.json` `safeAreaInsets.top` (points) times the backing
  scale.
- `playing` covers cave, daily and streamed runs, and the map, inventory and
  material overlays. `key ^` opens the debug panel, which names the mode
  (`CAVE RUN`, `STREAMED RUN`), position and depth.
- The boss arena is `screen=playing` on level 8: a walled room with the boss
  (Facet Regent), and the boss bar with its health while the fight is on.
  `goto boss-arena` gets there: `boss-arena SEED` (headless only) starts a run
  on that level with the character inside the arena, `until boss-windup` waits
  until the boss marks its next attack, and the capture shows that mark. The
  boss keeps attacking, so a character left standing dies. The exit stays
  sealed until the boss is defeated, and `dig-to-exit` fails at once there.
- The sanctuary is `screen=playing` with the sanctuary panel (gold, one row per
  offer, Assemble Wand, Edit Wand and Continue) and the free perk choice (up to
  three perks, one to take), reached by descending to the cave's exit band.
  `goto sanctuary` gets there: its `dig-to-exit` command (headless only) has the
  worker clear a shaft under the character every simulation tick until it falls
  into the exit band, and returns once the run is in the sanctuary (or on the
  next level in worlds without one); it fails if the character dies, the run is
  replaced, or after 600 s (the shared hang limit). The panel's tags are
  `buySanctuaryOffer:<i>` (one per offer row, `i` its 0-based position), `takeSanctuaryPerk:<perk>`,
  `rerollSanctuaryShop`, `openWandAssembly`, `enterWandEdit` and `exitSanctuary`; its keys are `return`
  (Continue), `e` (Edit Wand), `p` (Assemble Wand), `g h j k l u` (buy offer
  rows 1-6) and `y i o` (take perk 1-3). The perk choice is its own panel under
  the wand slot strip, or in the strip's place; on a screen with room for
  neither, the shop lists the perks instead of its offers (and `g h j k l u`
  buy nothing until a perk is taken). A full shop on a landscape phone always
  lists the perks in its own rows. One perk can be taken per visit; the panel
  then reads `Perk taken`. `goto sanctuary-perk-taken` takes the first one with
  `key y`. `goto sanctuary-shop-bought` takes it, grants 1000 gold and buys four
  offers (a perk, a flask fill, a wand and a spell), so the shop list is four
  rows shorter than in `sanctuary-perk-taken`.
  The `Reroll 10 gold` button in the shop's header row replaces the unsold
  offers once per visit and has no key. `goto sanctuary-shop-rerolled` takes
  the first perk with `key y`, grants 1000 gold, captures
  `sanctuary-shop-before-reroll`, clicks `rerollSanctuaryShop` and captures
  `sanctuary-shop-rerolled`: new offers of the same kinds, 10 gold less and the
  button dim. The button shows only where the panel with its taller header row
  still clears the player; at the headless window size it does.
  `grant-gold N` (headless only) adds gold to buy with.
  Save & Quit is available in the sanctuary (only hardcore runs lack it), and
  loading a sanctuary save returns to the sanctuary panel.
- The wand assembly panel replaces the sanctuary panel. `grant-wand-parts`
  (headless only) carries two parts of each type, and
  `goto sanctuary-wand-assembly` grants them and opens the panel. Its tags are
  `cycleWandAssemblyPart:core`, `:grip`, `:emitter`, `confirmWandAssembly` and
  `cancelWandAssembly`; `escape` closes it.
- `send ... ui` lists what can be clicked now, for `click-tag`. In a run with no
  overlay open the list is empty and keys are the way to act; the sanctuary is
  the exception, where it lists the panel's tags (an unaffordable offer is not
  listed, and neither is `rerollSanctuaryShop` once the reroll is used, with
  under 10 gold, on the perk page, or where the layout leaves the button out:
  a dim or absent Reroll has no hit region and no accessibility element).
- A failed command prints why. Stop and read it; later commands act on whatever
  screen you are really on.

## Judging whether an input did something

A changed picture does not show that your input changed it: the character
falls, materials flow and creatures move on their own.

- Name the one value the claim is about, read it before and after the input,
  and write both down. Walking left or right changes `position.x` in `state`; a
  changed `y` alone is falling, not walking.
- If that value did not change, the claim is not shown, whatever else changed.
  Report it as such. A wall may be in the way: look, and try from a place with
  room.
- The title's Streamed Run button picks a random seed on every start, so its
  surroundings differ from run to run. The routes type a fixed seed on the seed
  keypad instead.

## Other states

Start from the nearest route and continue with `ui`, `click-tag` and keys: for
example `goto sandbox-list`, then `click-tag sandboxScenario:<n>` for the scene
you need. `goto streamed-run` and `goto explosion-brush` start seed 7 at the
spawn pad, and `goto streamed-gallery` starts seed 7 in the band 0 gallery. A
deeper streamed start is `goto streamed-run --streamed-run corridor:<depth>`
(80...32000) or `gallery:<band>` (0...7); it still runs seed 7, and a seed
checked at one start is not guaranteed safe at another. `goto streamed-run
--streamed-run corridor:2048` runs seed 7 and the character dies of the fall
(tick 222, depth 2696), the same on every retry because the seed is fixed; `goto
streamed-corridor` is the checked start for the depth 2048 shaft (seed 28).
`goto streamed-creature` starts the band 0 gallery of seed 2 through the seed
keypad, with a creature in view of the character. `goto
explosion-brush` picks the Explosion brush in a streamed run and blasts the
spawn chamber's walls at a small and a large radius. `goto brush-outline` rests
the pointer over rock in the cave run and captures the brush outline at radius 6
and at radius 48; the outline is drawn only for a mouse resting over the world
(not over the HUD) or a held paint. `goto streamed-map-local`
starts the gallery of seed 7 through the seed keypad, blasts the floor twice
with the Explosion brush at radius 96 (the character drops about 290 cells and
loses about half its health; walking along a gallery stops at a climb in many
seeds) and opens the streamed map, which shows the area around the character.
`goto streamed-map` does the same and then presses the map's view button to
show the whole world. `goto streamed-hurt` starts seed 2 in the depth
2048 corridor and waits until the character has landed hurt (a 136-cell fall,
health 78); `goto streamed-died` starts seed 351 in the depth 1000 corridor,
whose character dies of the fall at tick 412, and ends on the death screen.
`goto streamed-corridor` is seed 28 in the depth 2048 corridor after its
landing. `goto streamed-sanctuary` starts seed 6275742153477980177 in the
depth 4190 corridor above the sanctuary at the first band boundary, and
captures the character above the room, inside it and below it after walking
through both floors. A run from the Streamed Run button, or a route moved to
another start with `--streamed-run`, can die before you act on it: a fall of
about 250 cells or more, or a creature, ends it, and `state` then reports
`screen` `died` and `health` 0. `until hurt` waits for a run whose
health is below its maximum, `until sanctuary` for a character in a sanctuary
and `until depth=N` for one at HUD depth N or deeper.
