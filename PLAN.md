# Noirpx development plan

## Vision

Noirpx is an original 2D roguelite for macOS and iOS in which every pixel is a
simulated material. The goal is to become **Noita-like**: a descent through
destructible, procedurally generated caves where fire, liquids, gases,
explosions, creatures, and the player's own spells interact through one
material simulation, and where runs end in permadeath.

Noita is a gameplay inspiration only. Use original names, assets, levels,
spells, and code; take inspiration from genre mechanics, not content.

The work queue that implements this plan is the [Goals/](Goals/) tree (one
file per goal; [GOALS.md](GOALS.md) is a pointer). Interface
contracts are in [INTERFACES.md](INTERFACES.md); commands are in
[README.md](README.md); collaboration rules are in [AGENTS.md](AGENTS.md).

### Noita-likeness pillars

1. **Living material world.** Many materials with distinct movement, heat,
   and reactions; everything destructible; explosions and debris.
2. **Spellcraft.** Spells are physical projectiles; wands have stats and slot
   order; modifiers combine into emergent builds.
3. **Hostile caves.** Creatures that are themselves physical and suffer from
   the same fire, acid, and explosions as the player.
4. **Descent and run structure.** Distinct biomes in a vertical descent, a
   safe zone between levels (heal, shop, wand editing, perks), gold, and
   permadeath with a run summary: dying deletes the run's saves, so a save
   resumes a run and never rewinds a death.
5. **Player survival kit.** Health, burning and other status effects,
   levitation, flasks of liquid.
6. **Readable, atmospheric presentation.** Per-pixel material texture,
   emissive glow, darkness, particles, sound.
7. **Scale and performance.** Large worlds that simulate only what is active,
   at a steady 60 ticks/second, on Mac and iPhone.

## Current state (main, v0.69.0, 2026-11-23)

- **App:** the macOS/iOS app runs **Cave Run**: a seeded 1024 × 512-cell cave
  with a spawn pad and a descent shaft, a following camera, character
  movement and jumping, material painting (hold to paint), wand casting
  toward the cursor (hold right mouse on macOS), mana and cooldown, a spell
  crafting grid that puts the crafted spell in the wand (in a sanctuary, or
  during play with the `craftAnywhere` perk), material discovery that
  grows the selectable materials, an always-on health bar with inventory,
  material picker, debug, and map panels that each open on their own key, and restart / new-run. The outcomes
  are playing and died (contact, explosion, fire, lava, acid, fall damage, or
  falling below the limit).
- **Simulation core (`SimulationCore`):** a deterministic, single-owner,
  fixed-tick grid of 64 × 64 chunks with seeded RNG, ordered commands, and a
  stable digest. Seventeen materials: empty, rock (`solid`), sand, water, fire,
  pitch, oil, steam, lava, acid, blood, slime, ice, gunpowder, gold, magic
  liquid, and sanctuary wall. Implemented behavior includes falling powders, flowing liquids with
  discrete density displacement, rising steam, heat exchange with latent
  heat, ignition, burning and burnout of pitch and oil, and quenching. Many of
  the newer materials only move; they do not yet react with each other.
- **Gameplay in the core:** Cave world generation (cavern-first layered
  noise with character clearance, sealed vaults, sand and material pockets, spawn template, descent shaft), `CaveRun` session, a
  fixed-tick character, spells/recipes (ten recipes) with ray-cast
  resolution, wand controller and mana pool, and save codec.
- **Streamed world (`StreamedWorld`):** a finite 16,384 × 32,768-cell world
  from a stateless integer generator (eight depth bands, one per cave biome),
  held in memory only inside a bounded window: chunks install under a
  per-tick cap (nearest to a focus cell first, or by the camera's chunk
  priorities in the app and the streamed sandbox scenarios), the 9 × 9 chunks
  around the focus are simulated on the deterministic phased schedule (worker
  count chosen by the host; results independent of it), and only externally
  written chunks persist when evicted, in a bounded store that a streamed
  run's save also holds. Unlike the resident world it is fixed-tick and
  reproducible for a seed, install budget and call sequence. It runs headless in
  `SimBenchmark --streaming` and `--streaming-priority`, and in the app
  through the opt-in `StreamedRun` session (launch argument
  `-noirpx.settings.debug.streamedRun spawn`; Cave Run stays the default; a
  depth readout and an explored map; the planned creatures live in the
  simulated region, and creature, contact and fall damage can kill; the HUD
  shows the health and a death opens the death screen with the depth and the
  cause; Save & Quit saves the run and its health to a slot, not its
  creatures).
  It is wired into the app
  behind that launch argument; core, planner and viewport behaviour is
  verified by tests. The headless Release app shows deep starts
  (`corridor:2048`, `gallery:0`) with the camera following a walk, and a
  renderer-side count found no unloaded-fill frame during the gallery walks and
  the static `corridor:2048` view; these observations were made under the
  focus-radius policy. Under the camera priority policy, headless Release
  streamed runs (`corridor:2048`, seed 13163658204222145115, (8078, -2263) to
  (8198, -2342); `gallery:0`, seed 16661834816812889748, (9214, -2500) to
  (9161, -2506)) show no unloaded fill in single frames taken right after a
  movement input, judged by eye (no pixel sampling). The fill itself is seen
  only by forcing a chunk unloaded in an uncommitted build. The hosted
  `StreamedRunHostTests`, `ChunkAtlasTests` and `SettingsStoreTests` pass. Not
  verified by execution: a real window and iPhone. The material discovery
  scan's isolated cost is under Performance, "Material discovery scan".
- **Presentation (`GamePresentation` + `AppleHost`):** a single Metal view
  that draws the world via an incremental chunk atlas updated from `IncrementalSnapshot.dirty`/`removed`/`allKeys` each frame, with the full `SimulationSnapshot` as the digest authority and fallback, and every screen and the in-game HUD from one display-list
  tree (`GameUI.standard`, shared with the headless capture tools); macOS
  keyboard/mouse and iOS multi-touch input, with HUD hit regions taking
  presses before the world.
- **Tooling:** `scripts/checks.sh`, `scripts/bump-version.sh`,
  `scripts/new-goal-worktree.sh`, the `CaptureComparison` headless frame
  capture tool with its showcase-scenario renderer (`--scenario`,
  `--list-scenarios`, `scripts/showcase-videos.sh`; see Sandbox scenarios),
  and an Xcode parallel test plan.

## Gap analysis toward Noita-like play

| Pillar | Have | Missing (goal ids in Goals/) |
| --- | --- | --- |
| Living material world | 16 materials, heat, burning, density, reactions between materials, round shadowed chain explosions, flying debris, rigid bodies | Tag-based reactions instead of hardcoded pairs (`material-reaction-graph`), rigid bodies that float and sink in liquids (`rigid-body-buoyancy`) |
| Spellcraft | Recipes, mana, cooldown, crafting grid, instant ray-cast | Projectiles (`projectile-entities`), wand stats and modifiers (`wand-stats`), terrain-shaping spells (`digging-spells`) |
| Hostile caves | A cave creature catalog with per-biome rosters and gold drops | - |
| Descent and run structure | One shaft, per-level regeneration, restart/new run; a Cave Run saved in the sanctuary resumes there with its shop as it was; the Streamed Run descends one continuous world with a sanctuary room at each of its seven band boundaries that restores health once, with no shop or perks, and collects gold from gold cells and kills with nowhere to spend it | Levels and biomes (`biome-descent`), eight-biome roster (`biome-roster-expansion`), optional branches and secrets (`cave-side-areas`), safe zone and shop (`sanctuary`), perks (`perks`), death summary (`run-summary`), persistence of runs (streamed-run save in place: `streamed-world-save-codec`, `streamed-run-save-slots`; autosave is not yet queued) |
| Survival kit | Move, jump and levitation (held jump, 180 ticks of energy, recharged on the ground); 100 health lost to creature bites, blasts and shots, fire, lava and acid contact, falls over 24 cells and falling ice in the Frozen Vault (level 5), plus burning (fire, lava) and poison (acid) damage over time; a blast stuns; frozen stops movement, casting and flask throws, stunned stops movement; water puts out burning and makes the player wet; the HUD lists the active statuses with the seconds left; a flask that collects and pours liquids. The streamed run has health, levitation, the death screen and the contact, creature and fall damage, but no statuses, falling ice or flask | Statuses driven by damage type (the type is recorded; statuses come from contacts) |
| Presentation | Flat colors, unclamped camera; in a Cave Run: generated sound effects, music, spatial mix, ambience beds and volume settings. The Streamed Run is silent during play (no sound effects, music or beds) and the sandbox plays music only | Per-cell texture and camera bounds (`pixel-look`), glow and darkness (`lighting-glow`), sound effects in the Streamed Run (`streamed-run-sound-effects`), a decision on Streamed Run music and beds (`streamed-run-music-and-beds`) |
| Scale and performance | 1024 × 512 fully resident world in the app; 16,384 × 32,768 streamed world (`StreamedWorld`), started from the title screen's Streamed Run button or the launch argument `-noirpx.settings.debug.streamedRun`, with a depth readout, an explored-world map, Cave Run's contact and fall damage with the health bar and death screen, camera-priority residency and chunk pre-generation on background workers | Benchmark (`sim-benchmark-harness`), allocation-free tick (`sim-hot-loop-allocations`), dirty rects (`sim-dirty-rects`), incremental snapshots (`snapshot-incremental`), multithreading (`sim-parallel-chunks`), larger resident baseline (`world-scale-baseline`), explored-world map (`world-map-discovery`), streamed-save cost on a heavily dug world (`streamed-save-heavy-dig-cost`) |

### The overworld

The Streamed Run is to have an open-air overworld above its caves, as in Noita.
None of it is built: today the run starts underground. The end state is an overworld with several biomes, each a playing field of its own
in terrain, materials, hazards and creatures, so that going sideways on the
surface is as much a choice as going down. Why: it gives the run a place to
start from and a second direction to explore.

The first slice is one seeded surface with the run starting on it
(`world-surface-opening`). It is to take rows from the top of band 0, so the world's
size and the band boundaries do not move. Biomes would follow
(`world-overworld-biomes`).

### World scale: Noita versus Noirpx

Noita's base map is 35,840 × 24,576 world pixels (about 880 million cells);
its main world including sky and hell is 35,840 × 73,728 (about 2.64 billion).
The map is split into 512 × 512 generation chunks that load around the camera
(about a dozen resident), while simulation runs on 64 × 64 chunks with dirty
rects. One screen shows roughly 427 × 242 cells, so the base map is about 84
screens wide and 102 tall.

Cave Run is 1024 × 512 cells (524,288) with a 427-cell viewport long edge
(`FixtureViewport.longEdgeCells`), about one Noita screen: roughly 2.4 screens wide, so the level is no
longer fully visible at once. Generation is clamped at 1,024 × 1,024
(1,048,576 cells), still 840x smaller than Noita's base map. The area ratio is
1,680x against the base map and 5,040x against the main world.

The streamed world (`StreamedWorld`) is 16,384 × 32,768 cells (536,870,912,
about 61% of the base map) and keeps at most 17 × 17 (focus steps) or 18 × 18
(priority steps) simulation chunks (1,183,744 or 1,327,104 cells) in memory, so its size is bounded by the generator, not by
memory or tick cost. The app starts it from the title screen's Streamed Run
button (or the launch argument `-noirpx.settings.debug.streamedRun`) through
the opt-in `StreamedRun`, which uses priority steps and so holds at most
18 × 18 chunks, with a depth readout, an explored map, the generator's
planned creatures (populated as their chunks enter the simulated region,
stepped by Cave Run's creature step, a kill remembered) and Cave Run's
creature, contact and fall damage, shown in the health bar and ending in the
death screen. Closing the gap in play also requires a continuous run
(`world-continuous-descent`) and content per biome
(`biome-roster-expansion`, `cave-side-areas`).

Decisions for the streamed run in the app:

- **Focus = the camera center clamped for a 427-cell view.** The focus is
  `FixtureViewport`'s clamp of the character's camera center for a 427 × 427
  view inside the world (x 213...16,170, y -32,554...-213), not the raw center:
  at the top and sides of the world the camera clamp moves the view up to about
  213 cells from the character, so the raw center is not the center of the view
  on screen. The clamp is 1-Lipschitz, so the focus keeps within
  `maxFocusStepPerTick`. The focus uses the zero-inset clamp, so the
  renderer's safe-area widening (see Camera clamp and safe area) never moves
  the focus or residency.
- **Residency follows the camera's chunk priorities.** The visible region is
  the 427-cell square around the focus, not the drawable's size, so replay and
  tick do not depend on the window size. `StreamedRunCamera` runs
  `ViewportTracker` over that region grown by 5 chunks; `.critical`, then
  `.high` chunks within gap 4 install at most 8 per tick (the whole set, up to
  256, at the start) and chunks beyond gap 5 are evicted. The run takes this as
  a closure of the focus, since only the run knows the clamped focus after the
  character's move. The tradeoff, per the owner's direction of a big world with
  close chunks first: up to 324 resident chunks (1,327,104 cells), including
  chunks a window narrower or shorter than the square never shows, and no
  `.low` prefetch, in exchange for a view with no unloaded fill, backed by the
  priority steps' visibility proof. A hole under focus-radius residency could
  not be reproduced on the scripted descent and gallery traverse (0 ticks with
  a chunk of the view grown by 16 cells missing,
  `testFocusPolicyGrownViewHoleCount`); the choice rests on residency following
  the view.
- **Character before tick.** `StreamedRun.advance` moves the character against
  the previous snapshot, asks for the residency of the new camera center's
  focus, then advances the streamed world. Cave Run ticks first and moves the
  character after; the streamed world needs the post-move camera center to
  choose its focus, so the order differs by design (a throw leaves the run
  unchanged).
- **Vitals after the world tick, on resident cells only.** The streamed run
  keeps Cave Run's contact and fall rules in a shared `PlayerVitals` and
  applies them after the world tick, to the committed state; a cell in a chunk
  that is not resident never hurts, so the generator and the store are never
  read for damage. The character's body is the world's `ownerBody` each
  tick, as in Cave Run, so owned shots pass through it. Cave Run's statuses
  (burning, poison) stay Cave Run only. A dead character stops moving and the
  writers refuse while the world keeps ticking.
- **Residency mask is nil for Cave Run.** `SnapshotBundle.residentChunks` is
  `Set<ChunkPosition>?`; nil keeps the renderer's atlas plan identical to Cave
  Run's. With a mask the renderer retains only held, resident, unremoved chunks
  and fills visible non-resident chunks with a distinct dark magenta.
- **The mode belongs to the run start, not the process.** The title screen's
  Streamed Run button starts at the spawn pad; New Run and Restart keep the
  mode until another title entry, a load (which takes the loaded run's kind)
  or a return to the title. The key
  `noirpx.settings.debug.streamedRun` (`spawn`, `corridor:<depth>`,
  `gallery:<band>`) picks another start and makes New Run streamed, for
  `screenctl` and shell use.
- **A streamed run saves to the Cave Run's slots.** One slot file holds either
  kind, told apart by magic (NRSV, NRSW) and the sidecar's `runKind`, so the
  picker, Continue and the store need no second slot set. The save keeps the
  character's vitals, its wand (loadout, cooldowns and mana) and the killed
  record, and leaves out the living creatures, the explored map and entities in
  flight. A loaded run rebuilds creatures from the spawn plan, but not the
  killed spawns, and its first population pass also leaves out the spawns within
  50 cells of the player. A save meeting queued work the codec cannot hold is
  refused and retried by the player. A dead run's save is refused for both
  run kinds, so a dead run never resumes and the slot keeps its earlier save.
- **Replay claim is narrow.** Same seed, start and inputs on the same build,
  whatever the worker count. Residency is a function of the focus sequence:
  the tracker's motion state only separates `.low` from `.frozen`, which the
  world ignores. `StreamedRunReplayTests/testTwoRunsMatchFinalState` pins one
  golden.
- **Depth is measured from the world's top.** The HUD's `Depth <n>` is
  -1 - y, so the spawn pad reads about 71 and the number means the same at
  any start; depth below the spawn would differ per seed.
- **The streamed map is a fixed coarse bitset.** `StreamedWorldMap` keeps one
  bit per 16 × 16 cell block of the whole world (1,024 × 2,048 bits, 262,144
  bytes, allocated once), not cells and not sparse tiles. A cell-level
  `WorldMap` would take about 36 MiB; sparse tiles would save memory only
  until a long run had crossed most of them, and need a growth policy. The
  fixed bitset has a known worst case (`retainedByteCap` 524,288 bounds it),
  no chunk cache and O(1) reveal per word, and it is fine enough for the
  overlay's closest view, which draws one block per 4 × 4 canvas pixels. It
  holds no materials or POIs and is not saved; the cost is that it cannot
  show what was there, only that it was seen.
- **Streamed saves are a separate, bounded format.** `StreamedRunCodec`
  ("NRSW", `docs/interfaces/save-format.md`) has its own magic, version and
  errors rather than extending the Cave codec, so neither format's
  bytes or errors change with the other; it saves the resident set, changed
  and flagged chunk content, queued commands and brush work, the character
  and its vitals, and the modified chunk store, and drops in-flight entities. Worker count
  and camera are not saved: results do not depend on the worker count, and
  residency follows the focus sequence, so a save resumes on any worker
  count with a fresh camera and, while no dropped state is live, matches the
  uninterrupted run. The store is bounded at 2,048
  chunks (168 MiB of cell buffers, 176,160,768 bytes): past the bound, the
  last store change of a step forgets the stored chunk farthest from the
  focus (earliest stored on a tie), which then regenerates. The owner prefers
  a big world over exact replayability, and the heaviest planned dig (1,536
  chunks) stays under the bound. Whether 168 MiB of store plus the run fits
  iPhone memory is unproven until measured on device.

Infrastructure goals that unblock parallel work come first: a warm-build check
script (`checks-warm-builds`), a fast default test tier (`test-suite-speed`),
splitting the host file (`host-split`), and restructuring INTERFACES.md by
subsystem (`interfaces-doc-split`).

When the queue runs low, the loop's planning pass derives new goals from this
table and the pillars. Keep the table current when goals land.

## Performance

### Budgets

- **Game:** 60 simulation ticks/second and 60 rendered frames/second; p95
  simulation tick at most 8 ms and p95 frame at most 16.67 ms in representative
  gameplay. These are hypotheses until measured on the selected physical
  devices (M4 MacBook Air, iPhone 16 Pro) in Release. Local Mac numbers are
  local results, not iPhone evidence.
- **Development loop:** default unit test tier (`scripts/run-unit-tests.py`,
  Release) at most 60 s wall time with a warm build on the development Mac;
  no default-tier test over 3 s in Release; a no-change rerun of
  `scripts/checks.sh --quick` starts tests within 5 s. Exhaustive matrices
  belong to an opt-in slow tier. Package unit tests run in Release
  configuration by default
  (`scripts/checks.sh`, `scripts/test-timings.sh`); the app host tests run
  through the `Noirpx` scheme's Test action. The full check
  (`scripts/checks.sh --full`) runs every automated test except
  `iOSDeviceTests` (physical iPhone): both unit tiers, the env-gated
  benchmarks, all of `AppleHostTests`, the script
  self-tests, the asset and repository gates, the phased replay gate under
  ThreadSanitizer and the headless smoke test. The merge gate (`--merge`) is the
  same without the iOS Simulator build and the ThreadSanitizer replay, which
  `main` gets in its periodic full check. Both fail closed: a skip point
  missing from `Tests/skip-list.tsv`, a test file in no target and an uncalled
  test script each fail them, and they print the executed and skipped counts.
  `--affected` is `--merge` without the unit test targets, hosted tests,
  headless smoke test and other long steps that nothing in the change can
  reach (`scripts/affected-checks.py`); any doubt runs everything. For
  `--checks quick` and `--checks full` alike, `merge-goal.sh` runs `--affected`
  when the script on `main` says something can be left out and `--merge`
  otherwise (a `main-red-*` goal gets `--full` in place of either); `--quick` is
  for work in progress. The selection cannot see every dependency (a path built
  at run time or read inside a library), so what it wrongly leaves out is found
  only by the periodic `--full` of `main`, which runs everything.

### Baselines (development Mac: Apple M3, 8 cores, macOS 27.2.1, Xcode 27.2)

Measured 2026-11-18 on main at v0.33.0 (Debug build numbers below) and with
SimBenchmark at v0.34.0 (Release build below). Another test run was active on
the machine for part of the serial run, so treat the absolute numbers as upper
bounds; the ranking is the useful part.

| Measurement | Result |
| --- | --- |
| `swift build --build-tests` from clean | 21.7 s |
| macOS app Debug `xcodebuild` from clean | 20.2 s |
| `swift test --skip-build`, serial | 9 min 06 s, 388 tests (1 benchmark skipped) |
| Tests over 3 s | 12 tests = 493 of 544 test-seconds |
| `CaveSpawnReplayTests.testLiveReplayAllSeedsAndSizes` | 253 s (lower bound on any parallel run) |
| `CaveWorldGenTests.testDeterminismMatrix` | 44 s |
| `CaveWorldGenTests.testSpawnContractMatrix` | 32 s |
| Other matrices and replays (8 tests) | 10–16 s each |
| `SimBenchmark` five Release scenes (600 ticks each) | sand_avalanche: P50=26.8µs P95=28.2µs MAX=40.3µs PUBLISH=26.9µs RASTER=17µs; water_oil_pool: P50=9.8µs P95=10.2µs MAX=11.7µs PUBLISH=9.8µs RASTER=7µs; fire_oil_burn: P50=12.2µs P95=12.7µs MAX=15.0µs PUBLISH=12.2µs RASTER=7µs; idle_cave: P50=2.3µs P95=2.7µs MAX=3.1µs PUBLISH=2.3µs RASTER=47µs; cave_run: P50=2.0µs P95=2.7µs MAX=3.0µs PUBLISH=2.1µs RASTER=50µs |
| `SimBenchmark --incremental` harness (1000 ticks; local M3 Release, proxy, not device) | sand_avalanche, spurious/comparable dirty for seeds 1001, 42, 123, 999 (the last three from the slow tier): 291/13895 = 0.0209, 36/13658 = 0.0026, 152/14200 = 0.0107, 131/13932 = 0.0094 (max 0.0209 ≤ 0.10 gate); all four seeds: dirty/active P95=0.1080, activeChunksMin=250, gateBinding=true, dirty/live P95=1.0000, liveChunksMax=27; seed 1001 only: dirty/active P50=0.0520, dirty/live P50=0.8667, publish proxy P50=28µs P95=41µs, draw proxy P50=314µs P95=645µs; digestMatch true for all 4 seeds (4000/4000). cave_run (seed 42): spurious/comparable dirty 0/7068 = 0.0000; dirty/active P50=0.0350 P95=0.0350, activeChunksMin=200, gateBinding=false; dirty/live P50=0.8750 P95=1.0000, liveChunksMax=8; publish proxy P50=8µs P95=12µs; draw proxy P50=149µs P95=196µs; digestMatch true for seeds 42, 123 (1000/1000 each, 2000/2000 total) |
| `SimBenchmark --streaming` (Release; phased schedule, 2 workers; local Mac under other agents' load, load average 5.52/12.04/13.29, not device) | 7,193 ticks (4,096 descent, 2,048 traverse) on the 16,384 × 32,768 streamed world, one run, creatures included (wall time varies run to run and the cause is not isolated): tick P50=535µs P95=1,110µs P99=1,498µs MAX=6,830µs; whole-process instructions inside the tick P50=5,520,002 P95=12,995,272 MAX=22,523,939 (asserted bound 79,200,000; the P95 is 1,312µs on the reference core); descent first/last 10% P95=845µs/740µs; publish proxy P50=40µs P95=97µs; generation per 64 × 64 chunk P50=76µs P95=93µs MAX=200µs (12,509 chunks, fastest of 3); initial fill 91 chunks in 8 ms; peaks 9/16 generation chunks, 221/1,024 resident and allocated simulation chunks (of 131,072 slots), 905,216/4,194,304 resident cells, 945/3,328 acting cells (P95 658), 11 live creatures; reaction growth (live / generated acting-cell peak, bands 0 to 7) 945/945, 315/106, 594/594, 734/734, 756/756, 804/804, 582/352, 512/535 (ratio 2.972 in band 1, 1.654 in band 6, 0.958 in band 7, 1.000 elsewhere); RSS 14 MiB after the fill, 51 MiB at the end (+37 MiB) |
| `SimBenchmark --streaming-priority`, background pre-generation on and off (Release; phased schedule, 2 workers; local Mac under other agents' load, load average 6.35/11.78/13.16 on, 14.08/13.24/13.67 off, not device) | 4,096 descent ticks on the streamed world, 509 × 286-cell camera, seed 5717ea3d00000001, load gap 4, keep gap 5, cap 8, one run, on then off, creatures included (cache hit rate varies run to run, 28.8% to 99.6% over four runs, and the cause is not isolated): tick P50=655µs P95=2,815µs P99=8,305µs MAX=57,266µs on, P50=717µs P95=3,180µs P99=12,472µs MAX=71,456µs off; whole-process instructions inside the tick P95=19,856,895 MAX=84,797,112 on, P95=19,070,167 MAX=28,337,284 off (bound 79,200,000, asserted on the P95); generation on the tick (re-timed after each tick on the tick thread, as SimulationCore reads no clock; an estimate) 6,866 chunks, 1,064,150µs total, P99=1,245µs MAX=48,373µs per tick on, 9,639 chunks, 1,480,879µs total, P99=1,763µs MAX=36,972µs per tick off; 2,773 cache hits (28.8%), cache peak 48/64, 3,301 worker generations; camera step (viewport, keep rectangle, tracker update over at most 304 chunks) P50=15µs P95=18µs MAX=1,826µs on, P50=15µs P95=19µs MAX=8,371µs off; initial fill 119 chunks in 17 ms; residency peak 268, first-tenth peak 268, final 136 (slack 34), 9,639 installs, 9,622 evictions, 2 stored; peaks 12/16 generation chunks, 268/1,024 simulation chunks, 1,097,728/4,194,304 resident cells, 945/3,328 acting cells, 11 live creatures; 0 ticks with a visible or simulated chunk missing, 0 chunks beyond the keep gap at the end; RSS 17 MiB after the fill, 52 MiB at the end (+35 MiB) on (the off run shares the process peak, so its growth is not independent); both PASS |
| `SimBenchmark --phased` acting-cell budget measurement (Release; phased schedule, WORKERS=2, median of 5 whole runs; Apple M3, 8 cores, macOS 27.2.1, 1-minute load average 5.6 to 24 across the runs, normal priority (ps PRI 31, nice 0); host wall-clock, not device; 2026-12-17) | idle_cave (600 ticks): 309 acting cells, P95 448µs (samples 351, 822, 892, 232, 448), c_cell 1.45µs/cell, 3,448 cells in 5,000µs; cave_run_512x256: 1,168 acting cells, P95 1,629µs (samples 1,596, 2,881, 2,158, 670, 1,629), c_cell 1.39µs/cell, 3,585 cells; deciding scene idle_cave, budget 3,328 (largest-sample sensitivity: 1,536); same session on the removed scan pass (WORKERS=0), for information: idle_cave 305 cells, P95 626µs, 2.05µs/cell; cave_run_512x256 1,178 cells, P95 2,563µs, 2.18µs/cell, would give 2,048; the five P95 samples of a scene vary 3 to 4 times |
| Headless app, Streamed Run and Cave Run (Release with temporary stderr timing lines; local Mac, headless, not device, background priority; 1343 × 767 points at scale 2; each walking right for 13 s) | Streamed Run and Cave Run figures measured against the removed scan pass. Streamed Run (`gallery:0`, seed 2234898074736690163, start (9214, −4073), ticks 332–1319, load average 11.81/29.30/31.05): worker tick P50=259µs P95=300µs; worker publish (bundle build + buffer write) P50=467µs P95=494µs (600 ticks); `GameModel.update` frame work P50=4,890µs P95=5,260µs (600 frames); app publish telemetry 1µs (168 of 600 frames had a sample; measured when publishTimeUs was taken before the bundle was built). Cave Run (seed 42, start (−495, 234), ticks 221–1174, load average 10.46/27.59/30.39): worker tick P50=6,920µs P95=7,966µs; worker publish P50=364µs P95=548µs (600 ticks); frame work P50=4,105µs P95=5,019µs (600 frames); app publish telemetry 1–2µs (measured the same way as the streamed figure); both app publish figures came from the retired one-sample-per-frame bundle field and are not comparable with `state.workerTiming`. Frames come from a 60 Hz offscreen timer; presentation, vsync and GPU compositing are not measured |
| Worker tick and publish telemetry (headless Release; local Mac only, not iPhone; load average about 5/6/8 from other sessions) | Cave Run (seed 42, tick 1291, 600-sample window): tick P50=2,377µs P95=2,806µs; publish P50=326µs P95=363µs. Streamed Run (`gallery:0`, tick 1274, 600-sample window): tick P50=391µs P95=467µs; publish P50=411µs P95=518µs. Publish covers the bundle build plus the buffer write |

`SimBenchmark` numbers are Release; idle_cave and cave_run include character
physics in the measured tick (Scene 4 keeps a stationary character per PO
confirmation, deviating from the brief's "no character"). Debug builds of a
per-cell hot loop that dispatches through class instances and builds arrays and
closures per cell, dictionary-hashed chunks, `CaveRun` setup that enqueues one
command per cell, and exhaustive seed × size matrices in the default suite.
`scripts/checks.sh` additionally builds into a fresh temporary directory every
run, so each check starts cold.

The incremental-snapshot row was measured 2026-12-10 on the snapshot-dirty-precision branch, in Release,
with `SimBenchmark --incremental`, which runs the same `runIncrementalScene` as
the `IncrementalSnapshotTests` slow tier. The
publish proxy times `snapshot`, `incrementalSnapshot` and the dirty/removed
drain in `SimulationCore`; it excludes `SnapshotBundle` and render-frame
construction, creature and character copies, and the double-buffer handoff.
The draw proxy times CPU rasterization of dirty chunks plus the renderer's
shimmer re-rasterization; it excludes texture uploads, atlas bookkeeping, the
viewport composite, overlays and all GPU work. Renderer draw ≤ 2 ms and
`SnapshotBundle` publish ≤ 2 ms are therefore not verified. The active-region
ratio is non-binding in cave_run (gateBinding false as measured) and binding
in sand_avalanche (gateBinding true), where its P95 of 10.8% misses the 5%
target; the slow tier asserts a 15% baseline ratchet there (dirty/active-chunk
ratio; the 10% spurious-dirty gate needs no ratchet). The default tier runs
cave_run (the day's seed) and a reduced
sand_avalanche (128-row column, 100 ticks, seed 1001); over seeds 1001, 42,
123 and 999 that reduced scene measures 0 spurious of 1183–1191 comparable
dirty chunks, so it gates at 10% and only prints its active-region ratio. The
full 1000-tick sand_avalanche (seeds 1001, 42, 123, 999) and cave_run (the
daily seeds) run in the slow tier.

The streamed-world row is a timed tick of streaming step plus
`Simulation.advance` on the phased schedule at the host worker count (2 on a
machine with 2 or more active cores); the run fails when its p95 tick retires
more instructions than the tick budget allows (below), or on a residency
ceiling, 128 MiB growth or the acting-cell budget. That budget,
`StreamedWorld.maxActingCellsInSimulatedRegion` = 3,328, is the 5,000 µs
material-pass share of the 8 ms tick divided by the largest p95 tick time per
acting cell of the cave scenes (1.45 µs, `idle_cave`, `SimBenchmark --phased`
on the phased schedule at 2 workers, median of 5 runs, Apple M3 under load),
rounded down to a multiple of 256; the generator's pocket thresholds keep each region
that `StreamedWorldContentBudgetTests` samples (6 per band) within 3/4 of it
once each band's generated count is scaled by its charged reaction factor, the rounded-up ratio of live to generated acting-cell
peak that `STREAMING_GROWTH` measures on the moving camera path (phased,
WORKERS=2), or the growth of the band's densest regions where that is higher:
1 in bands 0 and 2 to 5 (ratio 1.000), 6 and 5 in the lava-primary bands 1 and
6 (path ratios 2.972 and 1.654, densest regions 5.28 and 4.93), and 2 in band 7
(path ratio 0.958, dwell ratio 1.778, densest regions 1.72, magic liquid turning
its rock walls into acting products). Over 60 worlds and 2,400 regions per band
the densest generate 234, 430 and 1,007 acting cells in bands 1, 6 and 7, so
1,404, 2,150 and 2,014 at their factors, all within 2,496; the highest count
those regions reached in 1,200 ticks, every pocket opened and lit, was 1,804.
Bands 1 and 6 have the highest pocket thresholds (61,500 and
60,750) for their growth, and the run's acting-cell peak is 945 of 3,328, in
band 0. A camera held still for 3,600 ticks on the densest of 28 windows per
band measured the dwell factors 1, 2, 1, 1, 1, 1, 2, 2 (bands 0 to 7; highest
live peak 1,269, in band 7), so no band is over budget at its dwell factor; that
factor is the densest window's ratio, not a bound over every pocket. The
P95 tick retires 12,995,272 instructions, 1,312 µs on the reference core
against the 8,000 µs tick, at a peak of 945 acting cells; wall-clock P95 was
1,110 µs and P99 1,498 µs under load. The acting-cell budget is the bound
content must respect until the streamed world runs on device.

The priority-driven row is the same timed tick with the priority plan, plus the
camera step timed separately, and fails on the same budgets plus a missing
visible or simulated chunk, a chunk beyond the keep gap at the end, and
resident growth over the first-tenth peak. Its 17 ms fill and its tick P95
(2.8 ms with pre-generation, 3.2 ms without) are local Mac numbers and not
iPhone evidence.

Both streaming benchmarks judge the p95 tick in instructions retired by the
whole process inside the tick, against 8,000 × a reference rate of
instructions per CPU microsecond calibrated on the named host and toolchain,
not against 8 ms of wall time on every host. Instruction counts do not see
waits, lock contention or memory stalls, so the wall-clock tick lines stay
printed for information and on-device timing remains the frame-time evidence.
Decision (`streamed-descent-budget-load-flake`): the gate counts work instead
of wall time, so other load on the machine no longer fails it while a real
regression still does. The tradeoff is that it is stricter than wall time for
parallel work, because worker and pre-generation threads count toward the tick
in full even when they run beside it.

Decision (`on-demand-chunk-loading`): priority steps install at most 8 chunks
per tick, evict beyond a keep gap of 5 chunks from the visible range, and load
within a gap of 4. The visibility guarantee needs both camera edges between
130 and 427 cells: a cap of 4 fails both regimes (64 installs over 16 ticks
against a backlog of 99, or 93 for a 427 × 267 view, and 32 over 8 ticks against 58), and 8 is the smallest
power of two that covers them; a keep gap of 5 is the smallest that gives the
load band one chunk of hysteresis and stays within the 16-generation-chunk
ceiling (at most 8 would also do). Below a 130-cell edge the guarantee is void
(accepted input, no promise); an `advance` whose simulated region is not
resident throws `activeRegionNotResident` before any change. The proof is in
[docs/interfaces/world-streaming.md](docs/interfaces/world-streaming.md).

### Allocation baseline (development Mac: Apple M3, 8 cores, Swift 6.4.2)

Measured 2026-12-18 on commit d0423cdbfecd8163713fd518fd8df041dc67af1a with
`SimBenchmark --allocations` in a Release build (Apple M3, Swift 6.4.2).
Each value is heap allocations per tick over the 540 counted ticks that follow
the warm-up and 60 uncounted scripted ticks. The `scan` rows are measured
against the removed scan pass.

| Scene | MODE | WORKERS | ALLOCS_PER_TICK_MEAN | ALLOCS_PER_TICK_MAX | PROVENANCE |
| --- | --- | --- | --- | --- | --- |
| sand_avalanche | scan | 0 | 147338.10 | 170203 | d0423cdbf 2026-12-18 |
| sand_avalanche | phased | 1 | 69828.25 | 87138 | d0423cdbf 2026-12-18 |
| sand_avalanche | phased | 4 | 69866.04 | 87175 | d0423cdbf 2026-12-18 |
| water_oil_pool | scan | 0 | 2442386.35 | 3130660 | d0423cdbf 2026-12-18 |
| water_oil_pool | phased | 1 | 1150646.69 | 1620125 | d0423cdbf 2026-12-18 |
| water_oil_pool | phased | 4 | 1150688.92 | 1620169 | d0423cdbf 2026-12-18 |
| fire_oil_burn | scan | 0 | 2878987.99 | 3927931 | d0423cdbf 2026-12-18 |
| fire_oil_burn | phased | 1 | 1319549.64 | 2429800 | d0423cdbf 2026-12-18 |
| fire_oil_burn | phased | 4 | 1319587.63 | 2429840 | d0423cdbf 2026-12-18 |
| idle_cave | scan | 0 | 3709.21 | 4003 | d0423cdbf 2026-12-18 |
| idle_cave | phased | 1 | 1856.91 | 2216 | d0423cdbf 2026-12-18 |
| idle_cave | phased | 4 | 1889.24 | 2248 | d0423cdbf 2026-12-18 |
| cave_run | scan | 0 | 3734.78 | 4128 | d0423cdbf 2026-12-18 |
| cave_run | phased | 1 | 1722.18 | 2194 | d0423cdbf 2026-12-18 |
| cave_run | phased | 4 | 1754.63 | 2227 | d0423cdbf 2026-12-18 |
| idle_cave_512x256 | scan | 0 | 14361.52 | 16396 | d0423cdbf 2026-12-18 |
| idle_cave_512x256 | phased | 1 | 6889.03 | 9078 | d0423cdbf 2026-12-18 |
| idle_cave_512x256 | phased | 4 | 6922.66 | 9110 | d0423cdbf 2026-12-18 |
| cave_run_512x256 | scan | 0 | 14446.91 | 15984 | d0423cdbf 2026-12-18 |
| cave_run_512x256 | phased | 1 | 7319.31 | 8943 | d0423cdbf 2026-12-18 |
| cave_run_512x256 | phased | 4 | 7352.70 | 8976 | d0423cdbf 2026-12-18 |
| idle_cave_1024x512 | scan | 0 | 31119.51 | 34356 | d0423cdbf 2026-12-18 |
| idle_cave_1024x512 | phased | 1 | 15333.62 | 19089 | d0423cdbf 2026-12-18 |
| idle_cave_1024x512 | phased | 4 | 15368.09 | 19127 | d0423cdbf 2026-12-18 |
| cave_run_1024x512 | scan | 0 | 31253.70 | 35735 | ca79db9e0 2026-12-19 |
| cave_run_1024x512 | phased | 1 | 15466.87 | 19994 | ca79db9e0 2026-12-19 |
| cave_run_1024x512 | phased | 4 | 15501.36 | 20030 | ca79db9e0 2026-12-19 |
Phased on four workers counts approximately 32 to 42 more allocations per tick in the mean
than on one in every scene, and only that excess moves between runs, which points at the
worker dispatch rather than the simulation (not diagnosed); compare allocation
work against the phased-1 rows. The cave scenes' ticks include the `CaveRun` game logic.

Decision (`sim-allocation-meter`): the meter hooks libmalloc's `malloc_logger`
slot, found with `dlsym`; `libsystem_malloc.tbd` exports `_malloc_logger`, but
no public header declares it, so it has no stable contract. A fixed
calibration workload, checked when the meter installs and after the last run,
is the fail-closed guard: a mismatch exits 1 instead of printing counts.
Patching the default zone's function pointers, DYLD interposing (it needs a C
target) and `malloc_zone_statistics` (it reports net live blocks, not
allocations made) were rejected.

Decision (`snapshot-allocation-churn`): published snapshots are still held
while the next tick writes, so each written chunk array needs a second buffer.
`COWArray` recycles it on the write side: it keeps at most two replaced buffers
as spares and writes into one once nothing else references it, else it
allocates. Every write path goes through that one uniqueness check, so
`snapshot`, the publish path and their consumers need no change. A
`ChunkSnapshot` holds `COWArray.ReadOnly`, one reference per array, not the
three-reference `COWArray`: the full snapshot copies every chunk's values each
tick, and with the wider values the streamed scene's median tick time is about
15% higher (a rough figure from alternating `--snapshot-churn` runs on a loaded
local Mac). Releasing the
old snapshot before the next write is impossible (the renderer holds tick N
while N+1 runs); publish-side mirror buffers move the cost to the publish path
and double the memory of clean chunks; copying only dirty rows needs row
bookkeeping and still needs whole immutable arrays; a shared pool that
snapshots return buffers to needs cross-thread synchronization and makes the
return order depend on wall-clock lifetimes.

Tradeoff: a written chunk can retain two extra buffers per array until it
sleeps (ownership rules in
[docs/interfaces/snapshots-digest.md](docs/interfaces/snapshots-digest.md)); a
reader that holds older publishes than the app does, and each wake of a
sleeping chunk, allocate again. `SimBenchmark --snapshot-churn`, run by
`scripts/checks.sh --full`, guards the app retention model.

Decision (`publish-path-allocations`): the full snapshot is assembled from a
chunk dictionary the simulation keeps and publishes by copy-on-write, not
rebuilt each tick. Every build checks the cached position set against the live
chunks (allocated slots plus overflow), re-sorts the positions only when the
set changed, rebuilds each entry from live chunk storage and writes it into the
cache only when its buffers differ from the stored entry
(`ChunkSnapshot.sharesStorage`). No generation, tick or stamp is stored and no
buffer pool is kept: unmutated copies of a `Simulation` share the cache box
until the first advance or cell write, so any stamp kept per value or per box
can collide between copies, while a check of the live set on every build leaves
the cache correct after a skipped build, a copy or a build on another copy. `incrementalSnapshot` only reads the cache, so it is
order-independent towards `snapshot`.

Lifetime: the cache holds the buffer it stored, so `COWArray`'s uniqueness
check fails and the writer never recycles that buffer in place; a held
snapshot stays immutable, and equal buffer identities imply equal content.
Snapshot chunk tables: `IncrementalChunks.all` is a class box
(`SnapshotChunkTable`) holding the chunk entries, and the cache keeps a ring of
three such tables: the current one and two spares. A table that a snapshot
references is never written. When the current table is unique, a build updates
it in place; a build that changes no entry republishes a clean held table with
no write. A build that must write while the current table is held takes a spare
that nothing else references. Free tables are emptied (capacity kept) at the
start of `advance`, before any cell write, so their entries do not pin chunk
buffers and `COWArray`'s spare reuse works. When every table is held, the
fallback is one copy of the entries at one capacity. While a table is in the
ring, its old entries are released on the simulation thread. The fallback drops
the older spare from the ring while a reader still holds it, so that table and
its entries are freed on whichever thread lets go of it last. A
build that changes no entry never copies the chunk table or its key set (it can
still allocate the dirty array and the entity arrays).

Rejected: a generation or tick stamp per value or per box (unmutated copies
share the box); a process-wide atomic counter (global mutable state); a
per-table identity token (a missed bump fails silently); copying the box when a
copy is mutated (the two boxes would share their `SnapshotChunkTable` objects;
the mutated value takes an empty box instead); a cross-thread buffer pool
(wall-clock-dependent return order); a new representation of `all`;
`reserveCapacity` on the temporaries (a ring table is not a temporary: it
persists and is reused across builds); a ring whose free tables stay filled
(their entries pin chunk buffers and block `COWArray`'s spare reuse; the ring
kept here empties free tables at the start of `advance`, before any cell
write).

Measured 2026-12-21 with `SimBenchmark --snapshot-churn` (Release, app
retention, all heap bytes allocated per tick on any thread, three runs each,
without / with the chunk tables), and the budget the guard enforces:

| Scene | Bytes per tick, without / with | Budget |
| --- | --- | --- |
| cave | 138,056-138,082 / 136,934-136,978 | 142,452 |
| streamed | 78,748-78,762 / 45,856-45,876 | 50,463 |

The streamed budget is 110% (rounded down) of the largest figure; streamed
allocations per tick in `advance` are 262.88 without and 258.13 with the
tables. The cave budget stays at 142,452: 110% of the cave figure exceeds it,
so the cave scene's figure is not lowered by the tables. The cave's bytes are
almost all `Simulation.advance` and the run wrapper's allocations; the
streamed scene's bytes are mostly `Simulation.advance` as well.

Measured 2026-12-25 the same way (three runs each), without (443c809bf) / with
allocation-free resting slime and ice turns and retained phased pass buffers.
The last row applies the denser pocket terrain of 2b30d0a72 locally to both
sides; that terrain is not in the tree. The budgets are unchanged:

| Scene | Bytes per tick, without / with | Budget |
| --- | --- | --- |
| cave | 136,735-136,813 / 59,495-59,526 | 142,452 |
| streamed | 46,701-46,771 / 38,673-38,684 | 50,463 |
| streamed, denser pockets | 333,229-333,357 / 43,974-43,981 | 50,463 |

Measured 2026-12-13 with `SimBenchmark --snapshot-churn` (Release, 240 counted
ticks, local Mac) without recycling (bbb49d84 plus the guard) and with it.
`app` retains what the app's threads hold; `stress` adds a lagging main thread.
These are allocation counts, not tick time or memory footprint.

| Scene | Retention | Chunk array allocations per tick, without / with | Chunk array bytes per tick, without / with | Allocations per dirty chunk, without / with | Bytes per dirty chunk, without / with |
| --- | --- | --- | --- | --- | --- |
| cave | app | 32 / 0 | 623,616 / 0 | 4.087 / 0 | 79,653 / 0 |
| cave | stress | 32 / 4 | 623,616 / 77,952 | 4.087 / 0.511 | 79,653 / 9,957 |
| streamed | app | 40 / 0 | 779,520 / 0 | 20.000 / 0 | 389,760 / 0 |
| streamed | stress | 40 / 5 | 779,520 / 97,440 | 20.000 / 2.500 | 389,760 / 48,720 |

### Physical footprint (development Mac: Apple M3, 8 cores, measured 2026-12-14)

The headless `state` reply carries `footprintBytes` and `footprintPeakBytes`:
the process's current physical footprint and its lifetime peak, in bytes, from
the kernel's task VM info. `scripts/footprint-run.py` reads them from a Release
build over 420 s, sampling every 10 s (43 samples per run, each on screen
`playing` with an advancing tick):

`python3 scripts/footprint-run.py <cave-run|streamed-run> --seconds 420 --interval 10 --out <new dir> --app <Release Noirpx binary>`

Input, in a 2686x1534 view with no movement keys: `key q`, `ui`,
`click-tag selectMaterial:3` (water; else `selectMaterial:2`, sand), `key q`.
A fresh streamed save lists neither, so the script first paints one stroke pair
with the default brush (sand), sends `wait 1000` and looks again. Then every
10 s: `drag 269 307 806 307 1500`, `wait 1000`,
`drag 1880 307 2417 307 1500`.

Current rows are the code with `snapshot-allocation-churn` and the probe.
Baseline rows are bbb49d84, which lacks `snapshot-allocation-churn`, with only
the probe change applied. Footprints are bytes, current / lifetime peak.

| Run | World seed | Material | Start | Minute 7 | Max current / max peak | Load average 1/5/15, start -> end |
| --- | --- | --- | --- | --- | --- | --- |
| current cave | 42 | water | 354,812,912 / 354,812,912 | 254,772,184 / 381,895,664 | 381,862,896 / 381,895,664 | 10.52 14.76 17.61 -> 14.21 14.06 15.92 |
| current streamed | 16625897663341210577 | sand | 248,529,808 / 248,529,808 | 221,135,736 / 259,785,616 | 259,785,616 / 259,785,616 | 13.05 13.81 15.80 -> 32.23 44.80 31.62 |
| baseline cave | 42 | water | 401,654,792 / 401,671,176 | 289,981,424 / 417,367,048 | 417,317,896 / 417,367,048 | 27.96 43.47 31.30 -> 22.46 26.73 26.93 |
| baseline streamed | 11660875089944957816 | sand | 261,456,784 / 261,456,784 | 226,689,912 / 265,175,952 | 265,044,880 / 265,175,952 | 23.06 26.69 26.91 -> 32.68 22.02 23.46 |

All four runs stay under 2,000,000,000 bytes; the highest peak is 417,367,048.
The baseline is under 2 GB too, so this headless proxy does not reproduce the
reported 84 GB footprint. The runs therefore show neither that
`snapshot-allocation-churn` fixed it nor that it is fixed at all, and what
produces 84 GB is not measured here.

Limits of these numbers:

- Each row is one run under varying machine load, so the differences between
  current and baseline are not a comparison claim.
- A streamed run draws a new world seed on every start
  ([docs/game-states.md](docs/game-states.md)), so the two streamed rows are
  different worlds. The cave rows share seed 42.
- The input is light (a thin brush line along two strokes), not a stress test,
  and how much a timed drag paints depends on wall-clock time and load.
- Not covered: windowed play, iOS devices, and agreement with the macOS
  `footprint` tool.

### Device runs (iPhone 16 Pro, iOS 27.3, measured 2026-12-07)

Release build on a physical iPhone; local Mac numbers are not device evidence. The run covers the three dense scenes plus `cave_run` (CaveRun seed 42, 256×128, 600-tick scripted input), each phased on 1, 2 and 4 workers (the `scan` rows, WORKERS 0, are measured against the removed scan pass), recording P50/P95 tick time and thermal state before and after each run. The host `--phased` run has no `cave_run`; its sparse scenes are `idle_cave` and `cave_run_512x256`. The rows come from `iOSDeviceTests` ([procedure](docs/device-benchmark-procedure.md)). Its workloads are not the host `--phased` scenes (narrower water and oil, fixed active regions, no following camera in `cave_run`), so do not compare these rows with host rows.

| Scene | Schedule | WORKERS | P50_TICK_US | P95_TICK_US | Thermal |
| --- | --- | --- | --- | --- | --- |
| sand_avalanche | scan | 0 | 12001 | 16768 | nominal |
| sand_avalanche | phased | 1 | 5517 | 6017 | nominal |
| sand_avalanche | phased | 2 | 3486 | 3729 | nominal |
| sand_avalanche | phased | 4 | 3988 | 4152 | nominal |
| water_oil_pool | scan | 0 | 21257 | 22709 | nominal |
| water_oil_pool | phased | 1 | 12363 | 13700 | nominal |
| water_oil_pool | phased | 2 | 8144 | 10018 | nominal |
| water_oil_pool | phased | 4 | 6716 | 7112 | nominal |
| fire_oil_burn | scan | 0 | 29778 | 30763 | nominal |
| fire_oil_burn | phased | 1 | 15702 | 17458 | nominal |
| fire_oil_burn | phased | 2 | 11609 | 16018 | nominal |
| fire_oil_burn | phased | 4 | 9737 | 11864 | nominal |
| cave_run | scan | 0 | 399 | 516 | nominal |
| cave_run | phased | 1 | 262 | 322 | nominal |
| cave_run | phased | 2 | 202 | 238 | nominal |
| cave_run | phased | 4 | 235 | 262 | nominal |

### Device speedup summary (iPhone 16 Pro, 2026-12-07)

The Scan/P1, Scan/P2 and Scan/P4 columns are measured against the removed scan pass.

| Scene | P1/P2 | P1/P4 | Scan/P1 | Scan/P2 | Scan/P4 | Phased digest match |
| --- | --- | --- | --- | --- | --- | --- |
| sand_avalanche | 1.58 | 1.38 | 2.18 | 3.44 | 3.01 | yes |
| water_oil_pool | 1.52 | 1.84 | 1.72 | 2.61 | 3.17 | yes |
| fire_oil_burn | 1.35 | 1.61 | 1.90 | 2.57 | 3.06 | yes |
| cave_run | 1.30 | 1.11 | 1.52 | 1.98 | 1.70 | yes |

A second run on the same phone and date, P50_TICK_US (the `scan` column is measured against the removed scan pass):

| Scene | scan | phased 1 | phased 2 | phased 4 |
| --- | --- | --- | --- | --- |
| sand_avalanche | 11980 | 5335 | 3230 | 4851 |
| water_oil_pool | 20898 | 12140 | 7193 | 7512 |
| fire_oil_burn | 29345 | 15436 | 10126 | 10226 |
| cave_run | 349 | 228 | 190 | 241 |

**Interpretation:** Across both runs, phased with 2 workers is 1.8× to 3.7× faster than the removed scan pass at P50. Two workers beat 4 on `sand_avalanche` and `cave_run` in both runs. On `water_oil_pool` and `fire_oil_burn`, 4 won the first run and 2 was level or ahead in the second, so run-to-run variation is as large as the gap. Thermal state stayed nominal in every run, which says nothing about sustained load. Phased runs end on the same digest at every worker count; scan digests differ from phased in all four scenes.

Phased digests of both runs (same at 1, 2 and 4 workers): `sand_avalanche` 596690AE648FBAAF, `water_oil_pool` 8AB9C497AEB91B40, `fire_oil_burn` 962CB9C7D70A9E7B, `cave_run` 5716F942E0A055C7. The harness on the iOS Simulator reproduces them.

**Worker count:** 2 on machines with 2+ active cores, otherwise 1 (device data: 2 wins on `cave_run` and `sand_avalanche` in both iPhone runs; 2 and 4 trade wins on dense liquids). Local Release results recorded below.

### Local Release results (Apple M3, 8 cores, macOS 27.2.1, Xcode 27.2, measured 2026-12-11)

Release `SimBenchmark --phased --audio-sink` on macOS, so the runs collect material contacts as the app host does (the `scan` rows are measured against the removed scan pass); these are local Mac numbers, not device evidence. Fifteen whole invocations ran back to back at normal priority (31, nice 0) while other worktrees' builds and tests loaded the machine (1-minute load average mostly 5 to 15 at invocation start and end, peaks 29 and 49); the first five were warm-ups and are discarded. Each value is the median over the ten measured invocations of that invocation's 600-tick P50, P95 or maximum tick time in µs; P95 spread is (largest − smallest) / median of those ten P95 values. Every invocation ended each phased scene on one digest at 1, 2 and 4 workers, and each configuration played the same number of audio events in every invocation (phased identical at 1, 2 and 4 workers: 3744 on `fire_oil_burn`, 57 on `idle_cave`, 332 on `cave_run_512x256`). The host world is 1024×512; `idle_cave` is 256×128 and `cave_run_512x256` 512×256.

| Scene | Schedule | Workers | P50_TICK_US | P95_TICK_US | MAX_TICK_US | P95 spread |
| --- | --- | --- | --- | --- | --- | --- |
| sand_avalanche | scan | 0 | 24185 | 34645 | 77926 | 405.2% |
| sand_avalanche | phased | 1 | 8820 | 10334 | 45731 | 565.8% |
| sand_avalanche | phased | 2 | 6443 | 10153 | 12971 | 460.3% |
| sand_avalanche | phased | 4 | 5936 | 8933 | 41199 | 299.1% |
| water_oil_pool | scan | 0 | 313870 | 536651 | 1142409 | 146.9% |
| water_oil_pool | phased | 1 | 160756 | 228202 | 378421 | 82.5% |
| water_oil_pool | phased | 2 | 86409 | 134762 | 242122 | 120.3% |
| water_oil_pool | phased | 4 | 69276 | 109517 | 229509 | 133.5% |
| fire_oil_burn | scan | 0 | 275723 | 729272 | 1549151 | 184.5% |
| fire_oil_burn | phased | 1 | 175218 | 297695 | 897715 | 327.8% |
| fire_oil_burn | phased | 2 | 102230 | 202442 | 325504 | 88.7% |
| fire_oil_burn | phased | 4 | 71787 | 105706 | 210540 | 209.1% |
| idle_cave | scan | 0 | 512 | 646 | 1014 | 1872.1% |
| idle_cave | phased | 1 | 357 | 437 | 606 | 859.7% |
| idle_cave | phased | 2 | 350 | 449 | 882 | 3606.5% |
| idle_cave | phased | 4 | 327 | 449 | 783 | 587.8% |
| cave_run_512x256 | scan | 0 | 1907 | 2340 | 3000 | 315.9% |
| cave_run_512x256 | phased | 1 | 1047 | 1297 | 2238 | 522.9% |
| cave_run_512x256 | phased | 2 | 700 | 1031 | 4030 | 2639.7% |
| cave_run_512x256 | phased | 4 | 777 | 940 | 1618 | 3066.6% |

**Sparse regression gate, measured against the removed scan pass** (phased-2 P95 ≤ scan P95 × 1.05 on `idle_cave` and `cave_run_512x256`): the medians give 449 / 646 = 0.70 and 1031 / 2340 = 0.44, and each half of the measured invocations alone also puts phased-2 below scan (0.67 and 0.41, then 0.65 and 0.46). Within single invocations, phased-2 P95 exceeded scan P95 × 1.05 three times in ten on `idle_cave` (16434 against 12548, 1.31; 2993 against 1763, 1.70; 1176 against 909, 1.29) and once on `cave_run_512x256` (27851 against 4459, 6.25), always in invocations where scan P95 itself was 1.4 to 19 times its median, so load hit both schedules; in the other invocations phased-2 P95 was 0.54 to 0.81 of scan on `idle_cave` and 0.34 to 0.79 on `cave_run_512x256`. The spread between invocations of the same configuration is 82% to 3607%, far wider than the gate's 5% margin, so this measurement neither passes nor fails the gate; the host runs on 2 workers.

### Audio sink cost on the phased schedule (local Mac, arm64, macOS 27.2.0, Swift 6.4.2, measured 2026-12-15)

Release `SimBenchmark --allocations` and `SimBenchmark --allocations --audio-sink` on 84f0edc5 plus the working-tree changes of `audio-contact-phased-overhead`, run one after the other with `swift run -c release --scratch-path .build SimBenchmark ...`; the second command attaches `CountingAudioPlayback`, whose `play` makes no heap allocation, so the difference is the simulation's own cost of collecting and emitting material contacts. Apple Swift 6.4.2 (swiftlang-6.4.2.1.9), target arm64-apple-macosx27.2.0; the CPU brand string was not captured. Local Mac, not iPhone evidence. Each value is heap allocations per tick over 540 counted ticks after 60 to 70 uncounted ticks, depending on the scene (61 for the three dense scenes, 70 for the idle_cave scenes, 60 for the cave_run scenes), and the table comes from `python3 scripts/measure-audio-sink-cost.py allocation-table .goal/alloc/tree-off.txt .goal/alloc/tree-on.txt` (exit 0). The digest of every row with the sink equals the digest without it, and phased-1 and phased-4 play the same number of events in every scene. The `scan` rows are measured against the removed scan pass.

| Scene | MODE | WORKERS | off mean | off max | on mean | on max | delta mean | AUDIO_EVENTS |
| --- | --- | --- | --- | --- | --- | --- | --- | --- |
| sand_avalanche | scan | 0 | 147338.10 | 170203 | 147338.10 | 170203 | +0.00 | 0 |
| sand_avalanche | phased | 1 | 69828.25 | 87138 | 69828.25 | 87138 | +0.00 | 0 |
| sand_avalanche | phased | 4 | 69866.74 | 87176 | 69866.25 | 87176 | -0.49 | 0 |
| water_oil_pool | scan | 0 | 2442386.35 | 3130660 | 2442386.35 | 3130660 | +0.00 | 0 |
| water_oil_pool | phased | 1 | 1150646.69 | 1620125 | 1150646.69 | 1620125 | +0.00 | 0 |
| water_oil_pool | phased | 4 | 1150688.60 | 1620169 | 1150688.88 | 1620169 | +0.28 | 0 |
| fire_oil_burn | scan | 0 | 2878987.99 | 3927931 | 2878987.99 | 3927931 | +0.00 | 256 |
| fire_oil_burn | phased | 1 | 1319549.64 | 2429800 | 1319549.70 | 2429800 | +0.06 | 3744 |
| fire_oil_burn | phased | 4 | 1319587.71 | 2429839 | 1319587.73 | 2429839 | +0.02 | 3744 |
| idle_cave | scan | 0 | 3709.21 | 4003 | 3709.21 | 4003 | +0.00 | 72 |
| idle_cave | phased | 1 | 1856.91 | 2216 | 1856.91 | 2216 | +0.00 | 57 |
| idle_cave | phased | 4 | 1889.72 | 2249 | 1890.41 | 2249 | +0.69 | 57 |
| cave_run | scan | 0 | 3725.67 | 4118 | 3725.67 | 4118 | +0.00 | 250 |
| cave_run | phased | 1 | 1713.11 | 2180 | 1713.13 | 2180 | +0.02 | 360 |
| cave_run | phased | 4 | 1746.73 | 2214 | 1748.07 | 2215 | +1.34 | 360 |
| idle_cave_512x256 | scan | 0 | 14361.52 | 16396 | 14361.54 | 16396 | +0.02 | 671 |
| idle_cave_512x256 | phased | 1 | 6889.03 | 9078 | 6889.03 | 9078 | +0.00 | 604 |
| idle_cave_512x256 | phased | 4 | 6925.61 | 9115 | 6924.59 | 9117 | -1.02 | 604 |
| cave_run_512x256 | scan | 0 | 14437.67 | 15978 | 14437.68 | 15978 | +0.01 | 289 |
| cave_run_512x256 | phased | 1 | 7310.05 | 8937 | 7310.06 | 8937 | +0.01 | 332 |
| cave_run_512x256 | phased | 4 | 7347.39 | 8976 | 7345.56 | 8970 | -1.83 | 332 |
| idle_cave_1024x512 | scan | 0 | 31119.51 | 34356 | 31119.52 | 34356 | +0.01 | 484 |
| idle_cave_1024x512 | phased | 1 | 15333.62 | 19089 | 15333.63 | 19089 | +0.01 | 460 |
| idle_cave_1024x512 | phased | 4 | 15371.66 | 19127 | 15370.46 | 19126 | -1.20 | 460 |
| cave_run_1024x512 | scan | 0 | 33764.12 | 44241 | 33764.18 | 44241 | +0.06 | 1221 |
| cave_run_1024x512 | phased | 1 | 16842.69 | 24466 | 16842.76 | 24466 | +0.07 | 1253 |
| cave_run_1024x512 | phased | 4 | 16880.22 | 24503 | 16880.97 | 24505 | +0.75 | 1253 |

At one worker the sink adds 0.00 allocations per tick on `sand_avalanche`, `water_oil_pool`, `idle_cave` and `idle_cave_512x256`, and 0.01 to 0.07 on `fire_oil_burn` (+0.06), `cave_run` (+0.02), `cave_run_512x256` (+0.01), `idle_cave_1024x512` (+0.01) and `cave_run_1024x512` (+0.07); at four workers every delta lies between -1.83 and +1.34, within 2 allocations per tick. The parent of the `host-phased-schedule` delivery (`fef8921d^` = ab501c07, built in its own detached worktree, `SimBenchmark --allocations` exit 0) differs from the tree without the sink (84f0edc5 plus the working-tree changes) on 27 of 27 rows (`PARENT_DIFFERS 27 rows`, `.goal/alloc/table-with-parent.md`), and its mean is above the tree's on every row. At 1 worker the parent mean exceeds the tree mean by 169.56 (`sand_avalanche`) to 573055.45 (`water_oil_pool`) allocations per tick, and the 4-worker mean by 167.39 (`sand_avalanche`) to 573055.67 (`water_oil_pool`); the scan rows differ by 150.76 to 983210.31. The digests of the parent and the tree equal each other on all 27 rows. `SaveCodec.rulesVersion` is 22 on the parent and 25 here, across 93 changed `SimulationCore` files since `fef8921d^`, so equal rows were not expected, and the premise that the plain 1-worker rows equal the parent's does not hold; the 4-worker means are not within 2 of the parent's either. The parent comparison therefore gives no information about the sink; the sink's own cost is the sink-on minus sink-off delta above.

The sink's cost in instructions retired does not depend on machine load, so it needs no idle machine. `python3 scripts/measure-audio-sink-cost.py instructions-pair --out .goal/instructions` runs `SimBenchmark --phased` and `SimBenchmark --phased --audio-sink` once each, in alternating order, and appends the dense-scene counts at 4 and 1 workers to `instructions-ledger.tsv`; it has no load gate and no priority check. `INSTRUCTIONS=<n>` on a run line is the process-wide `ri_instructions` delta (`proc_pid_rusage`, `RUSAGE_INFO_V6`, all threads) around `runScene`: scene preparation, warm-up, the measured ticks with their rasterisation, and the final checks; scene construction is outside it. A failed read, a zero delta or a backwards counter fails the run with `no instructions-retired count for SCENE=<name> schedule <label>: <reason>`; there is no wall-clock fallback. `python3 scripts/measure-audio-sink-cost.py instructions-summary --out .goal/instructions` prints the tables below and a last line `RESULT workers=4 resolved=<k>/3 optimize=<scenes|none> anomalous=<scenes|none>`; it exits 0 only when all three dense scenes are resolved at 4 workers, 3 otherwise and 1 on bad input, and the 1-worker table never changes the exit code. The rules: at least 3 pairs; a pair's delta is the sink count minus the plain count of the same pair index; the plain spread is the largest minus the smallest plain count over the pairs; a scene is resolved when the absolute median delta exceeds the plain spread, so a spread of 0 with a delta of 0 is unresolved. A negative median delta that exceeds the spread is reported as resolved and anomalous (sink below plain) and never calls for optimisation. A scene is marked for optimisation only when it is resolved, the median delta is positive and the delta exceeds 1% of the median plain count. Because the counted section includes preparation, warm-up and rasterisation, the 1% denominator is larger than the simulation ticks alone would give, which biases the rule toward not optimising. When the rule fires, the sink is left untouched here and a follow-up goal takes it. The instruction figures are arm64 Mac counts, not wall-clock time and not iPhone evidence; the digests with and without the sink stay equal. The tables below come from five interleaved pairs (`python3 scripts/measure-audio-sink-cost.py instructions-pair --out .goal/instr2`, run five times in sequence, then `instructions-summary --out .goal/instr2`, last line `RESULT workers=4 resolved=3/3 optimize=none anomalous=none`) on an arm64 Apple silicon Mac, Apple Swift 6.4.2, macOS 27.2.0, commit 5c6fafe09 plus the working-tree changes of this goal. The machine was loaded during the run (`uptime` at the end reported high load averages; the output was not archived, and the idle state and `hw.ncpu` were not recorded), which does not change instructions retired. In pair 1 the plain and `--audio-sink` runs print equal digests per scene and schedule (`sand_avalanche`: the removed scan pass `578a144553938018`, phased at 1, 2 and 4 workers `4112c34acd1c08a5`), and the script requires that equality in every pair; the scan digest differs from the phased digest by the schedule, not by the sink. Counts are totals over the whole counted section, plain and sink instructions each; delta % is the median delta over the median plain count.

Instructions retired, 4 workers (required):

| Scene | pairs | median plain | plain spread | median delta | delta % | verdict | optimize |
| --- | --- | --- | --- | --- | --- | --- | --- |
| sand_avalanche | 5 | 82488095109 | 108664968 | +622391290 | +0.7545% | resolved | no |
| water_oil_pool | 5 | 1100919695456 | 1565076937 | +8411990805 | +0.7641% | resolved | no |
| fire_oil_burn | 5 | 1238992894705 | 1227861469 | +11699410850 | +0.9443% | resolved | no |

Instructions retired, 1 worker (supplementary):

| Scene | pairs | median plain | plain spread | median delta | delta % | verdict | optimize |
| --- | --- | --- | --- | --- | --- | --- | --- |
| sand_avalanche | 5 | 82125443508 | 29814455 | +640162055 | +0.7795% | resolved | no |
| water_oil_pool | 5 | 1099622744733 | 489639387 | +8337430205 | +0.7582% | resolved | no |
| fire_oil_burn | 5 | 1238308357770 | 1058217348 | +11758345439 | +0.9495% | resolved | no |

Wall-clock time stays unresolved on a loaded machine. `python3 scripts/measure-audio-sink-cost.py pair --out .goal/timing` waits for the 1-minute load average to fall below 2 and, on the measured machine, waited 1200 s without seeing it do so: 81 samples, 15 s apart, had a minimum of 6.80, a median of 17.07 and a maximum of 29.91 (25.92 / 20.53 / 17.10 for the 1, 5 and 15-minute loads when the wait ended), the cause of the load was not verified (`load-samples.tsv` records only load averages); the session ran at low priority. No pair was recorded, so `sand_avalanche`, `water_oil_pool` and `fire_oil_burn` have no plain P95 spread and no median per-pair P95 difference. Process CPU time is not separable by scene: `/usr/bin/time -l` reports one figure for a whole `--phased` invocation (five scenes, four schedules), so the script prints the whole-invocation CPU difference once, outside the per-scene rows. `pair` and `timing-summary` stay load-gated; on an idle machine, `python3 scripts/measure-audio-sink-cost.py pair --out .goal/timing` (up to five pairs, stop at the first exit 3) followed by `python3 scripts/measure-audio-sink-cost.py timing-summary --out .goal/timing` resolves it.

The sink leaves every digest unchanged, and the event counts match between phased-1 and phased-4 on every scene (sink-off rows print no event count, so the sink-on rows are the only ones compared). It adds no allocation per tick at one worker (the cadence reservation in the next paragraph), and its 4-worker allocation delta lies between -0.19 and +1.06 (all within 2). On the dense scenes it adds 0.75 to 0.94 percent of the retired instructions (median delta +622391290 on `sand_avalanche`, +8411990805 on `water_oil_pool`, +11699410850 on `fire_oil_burn` at four workers), and every scene is resolved at both worker counts, every median delta exceeding its plain spread by more than a factor of five (5.4 to 9.5 at four workers, 11 to 21 at one). No scene exceeds 1 percent of its plain count, so the optimisation rule does not fire and the sink stays as it is. `fire_oil_burn` is the closest to the line at 0.94 percent; the counted section includes scene preparation, warm-up and rasterisation, which enlarges the denominator and biases the rule toward not optimising, so the share of the simulation ticks alone is somewhat higher than these figures, and no tick-only figure is claimed. Its wall-clock cost on the dense scenes stays unmeasured.

The one-worker allocations of the sink come from the burning cadence (`fireCadence`, the last played tick per 16x16 bucket). A `filter` that rebuilt the dictionary on every tenth tick allocated storage sized for the entries it kept, and the inserts of the following ticks then grew that storage again. The cadence and its prune scratch (`expiredFireBuckets`) are therefore reserved once, on the first material pass with a sink, to `MaterialContact.fireCadenceCapacity` = 320 entries: the prune at tick P keeps only the ticks P-9 to P, so at most 20 ticks of at most 16 burning events each are live just before it. The prune collects the expired buckets into the scratch and removes them in place, so neither storage is reallocated. Without a sink neither is reserved. With the reservation and the in-place prune, `SimBenchmark --allocations --audio-sink` minus `SimBenchmark --allocations` is 0.00 allocations per tick on all nine scenes at one worker (it was +0.01 to +0.06 on `fire_oil_burn`, `cave_run`, `cave_run_512x256`, `idle_cave_1024x512` and `cave_run_1024x512` before), and at four workers the deltas lie between -0.19 and +1.06 (all within 2). Local Mac allocation counts are not iPhone evidence.

### Serial share of a phased tick (local Mac, Apple M3, Darwin 27.3.0, measured 2026-12-28)

`SimBenchmark --tick-passes` times every pass of a phased tick on four workers, 600 measured ticks per scene. Commit 34cbcf0c5, Release, three whole runs one after the other, local Mac, not iPhone evidence. To reproduce, build the product first: a release test build leaves a testable binary at the same path, and that one executes 1 to 4 percent more instructions.

```sh
swift build -c release --product SimBenchmark
.build/release/SimBenchmark --tick-passes
```

The machine was very busy. The load averages (1, 5 and 15 minutes) were 151.09 / 105.82 / 60.73 before run 1, 241.17 / 232.71 / 165.66 after it and 176.91 / 188.31 / 182.71 before run 3; none were recorded right before run 2 or after run 3. The runs had default priority; the scheduler's priority value was not recorded. The microsecond figures are therefore inflated, and the shares below carry the verdict.

Measured with a counting audio sink attached. The tick compares with `--phased --audio-sink`, not with the default `--phased`. The sink only counts events, so the cost of the real audio player is not included.

Cells are P50 / P95 in µs, with the share of the tick in brackets; `-` means the scene has no cave run. A share is the row's P50 over the tick's P50 of the same run. Every figure is the median of the three runs, taken separately, so a share can differ slightly from the quotient of the printed times. Percentiles are per row and do not add up. README.md says what each pass covers.

| Pass | Kind | sand_avalanche | water_oil_pool | fire_oil_burn | idle_cave | cave_run_512x256 |
| --- | --- | --- | --- | --- | --- | --- |
| `prelude` | serial | 3.79 / 8.08 (0.0%) | 4.58 / 9.67 (0.0%) | 4.21 / 10.04 (0.0%) | 2.04 / 5.83 (0.3%) | 2.71 / 6.67 (0.2%) |
| `materialSetup` | serial | 228.58 / 2495.25 (1.8%) | 862.71 / 16788.04 (0.3%) | 629.75 / 7109.46 (0.3%) | 73.75 / 184.88 (9.5%) | 296.75 / 1339.00 (18.7%) |
| `materialWorkers` | parallel | 12465.04 / 97083.29 (91.0%) | 273747.67 / 398345.50 (97.4%) | 265428.67 / 420114.00 (98.8%) | 213.37 / 1224.29 (27.1%) | 575.54 / 16259.29 (35.3%) |
| `materialMerge` | serial | 215.79 / 3705.75 (1.6%) | 792.54 / 17815.25 (0.3%) | 442.46 / 8739.37 (0.2%) | 12.58 / 33.50 (1.6%) | 29.71 / 72.62 (1.8%) |
| `tableCommit` | serial | 27.33 / 76.00 (0.2%) | 41.42 / 602.88 (0.0%) | 8.54 / 120.00 (0.0%) | 101.17 / 261.04 (12.9%) | 181.79 / 471.58 (11.9%) |
| `flowAndContacts` | serial | 5.25 / 7.58 (0.0%) | 48.46 / 1383.50 (0.0%) | 13.21 / 31.00 (0.0%) | 2.62 / 7.62 (0.3%) | 5.62 / 11.88 (0.4%) |
| `explosions` | serial | 2.12 / 3.00 (0.0%) | 2.12 / 3.62 (0.0%) | 1.79 / 2.75 (0.0%) | 0.62 / 1.83 (0.1%) | 1.04 / 2.38 (0.1%) |
| `projectiles` | serial | 0.25 / 0.54 (0.0%) | 0.29 / 0.62 (0.0%) | 0.25 / 0.54 (0.0%) | 0.12 / 0.42 (0.0%) | 0.21 / 0.50 (0.0%) |
| `debris` | serial | 0.17 / 0.38 (0.0%) | 0.08 / 0.29 (0.0%) | 0.04 / 0.25 (0.0%) | 0.04 / 0.21 (0.0%) | 0.04 / 0.25 (0.0%) |
| `rigidBodies` | serial | 0.08 / 0.33 (0.0%) | 0.08 / 0.38 (0.0%) | 0.08 / 0.38 (0.0%) | 0.08 / 0.29 (0.0%) | 0.08 / 0.38 (0.0%) |
| `flashRetention` | serial | 0.04 / 0.67 (0.0%) | 0.04 / 0.62 (0.0%) | 0.04 / 0.62 (0.0%) | 0.04 / 0.54 (0.0%) | 0.04 / 0.58 (0.0%) |
| `chunkSleep` | serial | 3.08 / 5.08 (0.0%) | 4.62 / 8.42 (0.0%) | 4.42 / 7.50 (0.0%) | 0.38 / 1.00 (0.0%) | 0.92 / 2.21 (0.1%) |
| `snapshotAssembly` | serial | - | - | - | 4.79 / 11.58 (0.6%) | 20.21 / 42.75 (1.2%) |
| `runLogic` | serial | - | - | - | 315.21 / 839.67 (40.0%) | 325.62 / 1136.83 (20.5%) |
| `publication` | outside tick | 18.62 / 42.83 (0.1%) | 61.08 / 283.75 (0.0%) | 51.00 / 199.42 (0.0%) | 2.75 / 5.83 (0.3%) | 9.67 / 20.29 (0.6%) |
| serial total | serial | 539.75 / 8555.33 (4.0%) | 2427.92 / 34424.04 (0.9%) | 1305.33 / 19084.33 (0.5%) | 528.21 / 1413.17 (67.4%) | 918.29 / 8180.71 (57.5%) |
| tick total | all | 13692.75 / 109478.83 (100%) | 282018.42 / 406845.58 (100%) | 268525.96 / 429297.75 (100%) | 788.75 / 2768.75 (100%) | 1531.25 / 27117.25 (100%) |
| hook overhead (three runs) | ratio | 1.10 (1.03, 1.29, 1.10) | 0.99 (0.99, 0.92, 0.99) | 1.03 (1.03, 1.14, 0.72) | 1.06 (0.99, 1.09, 1.06) | 1.00 (0.83, 1.11, 1.00) |

Hook overhead is the hooked P50 tick over the unhooked one. Includes run-order and warm-up bias, because the unhooked run always goes first. It can be below 1 and is not a pure hook cost. All 15 scene runs end on the same digest with and without the hook.

**Verdict: two serial rows reach 15% of the P50 tick, both only on the cave scenes.** Their medians are 0.30 to 0.33 ms, so they are large shares of short ticks. On the dense scenes the workers take 91.0 to 98.8% of the tick and no serial row exceeds 1.8%.

- **`runLogic`: 40.0% on `idle_cave` (38.9 to 42.8% over the runs) and 20.5% on `cave_run_512x256` (19.4 to 22.1%).** This is everything `CaveRun.advance` does around the simulation tick: biome hazards, character movement, the witch rig, creatures, pickups and player vitals. The row is not split, so which of them costs the time is unknown. The creature pass is the part with a natural parallel form. Its input would be frozen after the material tick; fixed-size blocks of creatures, cut by index and never by worker count, would each compute movement and attacks from that frozen state into their own result slots, and the owner would apply damage, writes, spawns and deaths in creature order. The outcome then depends only on the block order, not on how many workers ran. It is a rule change where a creature today sees another one that already moved in the same tick, so replays would change. The owner ranks world size above exact replay (see the streamed save decision above); whether that covers this change is open. Follow-up: `cave-run-logic-cost`.
- **`materialSetup`: 18.7% on `cave_run_512x256` (17.9 to 19.6%; run 2 lies in the borderline band).** On `idle_cave` it is 9.5%. Before each of the four phases the owner lists the tiles with work, sorts them, adds every chunk they can reach and resolves the neighbourhoods; the first setup also gathers the source chunks. Adding a writable chunk makes its arrays unique, which copies any array a snapshot still shares. Tile lists could be built per fixed block of source chunks and joined in block order. The owner would then assign entry indices in that order, and the workers would make the arrays of separate entries unique, since no two entries share a chunk. Indices and unit order come from positions alone, so results stay equal at any worker count and to today's. Each phase needs the acting rows merged by the phase before, so the four setups cannot become one, and each would pay its own dispatch out of a setup of roughly 75 µs. Whether that gains anything is unmeasured. Follow-up: `phased-material-setup-cost`.

**Borderline (12 to 18%):** `tableCommit`, 12.9% on `idle_cave` (12.7 to 13.7%) and just below the band on `cave_run_512x256` with 11.9% (10.7 to 12.0%). It stays under 15% in every run and gets no follow-up. Divided by the quieter `idle_cave` tick used in the cross-check below (665 µs) it would be 15.2%, but that sets a loaded row against an unloaded tick and overstates it; measure it again on a quiet machine.

**Cross-check of the dense scenes.** The dense ticks here take about 2.4 times as long as in quieter runs (the cave ticks 1.1 to 1.2 times), and load most likely inflates the parallel row most, which understates the serial shares. Against the four-worker P50 tick of three quieter `--phased` runs of the merge base 9bb35e956 (load 7 to 32, no audio sink: 5586, 119289 and 109657 µs), the largest dense serial row is `materialSetup` on `sand_avalanche` with 4.1%, or 5.9% against the fastest of those runs. The whole serial total reaches 9.7% there, or 13.8%, and publication at most 0.5%. No dense serial pass would reach 15% on that basis.

**Not exercised:** `explosions`, `projectiles`, `debris` and `rigidBodies`. No published work seen in any scene and no flash published, so their rows show the cost of an idle pass and say nothing about a busy one. Work spawned and spent within one tick would not show up here.

**Bursts:** no row has a P50 near zero with a large P95. The longest serial tails are on the dense scenes, with a P95 of 11 to 22 times the P50 for `materialSetup` and `materialMerge`, 14 to 15 times for `tableCommit` on `water_oil_pool` and `fire_oil_burn`, and 29 times for `flowAndContacts` on `water_oil_pool`. At this load they cannot be told apart from preemption.

The passes after the material pass (`explosions` to `chunkSleep`) each take at most 0.1% of the P50 tick, so these scenes give no reason to parallelise them. All five scenes are small worlds; the cost in a streamed world is unmeasured.

### Material discovery scan (local Mac, Apple M3, Darwin 27.3.0, measured 2027-01-02)

`SimBenchmark --discovery-scan` runs the host's `MaterialDiscoveryScan` and the loop it replaced (`PreviousDiscoveryScan`, kept as the reference for tests and this benchmark) on the same snapshot of each of 600 ticks, and fails if they find different materials. One Release process, local Mac, not iPhone evidence. It reports the times of a pass without the allocation hook and the allocations of a second, hooked pass.

```sh
swift build -c release --product SimBenchmark
.build/release/SimBenchmark --discovery-scan
```

The machine was busy: load averages (1, 5 and 15 minutes) 24.05 / 27.90 / 42.43 at the end of the run. The streamed view was 427 cells wide. Each scan is one call for one frame.

| Scene | Chunks counted | Previous P50 / P95 | New P50 / P95 | New over previous (P50) | Previous allocations P50 / P95 | New allocations P50 / P95 |
| --- | --- | --- | --- | --- | --- | --- |
| cave run, every live chunk | 128 | 3314.2 / 31903.8 µs | 133.3 / 287.4 µs | 0.040 | 19 / 19 | 0 / 0 |
| streamed world, moving focus, the view | 49 | 2836.5 / 32658.3 µs | 56.2 / 126.7 µs | 0.020 | 17 / 17 | 0 / 0 |

Both scenes keep drawable materials absent (16 of 29 discovered in the cave, 3 in the streamed world), so every scan reads all counted chunks. The scan reads eight one-byte cells as a word and skips a word equal to the one before it. It does not skip a chunk whose buffer is unchanged since the previous scan: the medians are under 0.2 ms without that, and the skip would help a cave run little, because the simulation copies the buffers of the chunks around active ones while the host holds a snapshot, changed or not.

### Test tiers baseline (after `test-suite-speed`, measured 2026-11-18 on agent/test-suite-speed)

Default tier (`swift test --parallel`, NOIRPX_SLOW_TESTS unset):

| Metric | Value |
| --- | --- |
| Total wall time | 22 s |
| Slowest test | `CaveRunTests.testLiveReplay256x128_2` (2.80 s) |
| Tests > 3 s | 0 |
| Test count | 441 |

Slow tier (`NOIRPX_SLOW_TESTS=1 swift test --parallel`):

| Test | Time | Coverage |
| --- | --- | --- |
| `CaveSpawnReplayTests.testLiveReplayAllSeedsAndSizes` | 156 s | 64 seeds × 2 sizes |
| `CaveWorldGenTests.testDeterminismMatrix` | 43 s | 64 seeds × 2 sizes |
| `CaveWorldGenTests.testSpawnContractMatrix` | 21 s | 64 seeds × 2 sizes |
| `CaveWorldGenTests.testShaftContractMatrix` | 15 s | 64 seeds × 2 sizes |
| `CaveWorldGenTests.testFootprintContainmentMatrix` | 16 s | 64 seeds × 2 sizes |
| `CaveWorldGenTests.testNoNewExposureMatrix` | 16 s | 64 seeds × 2 sizes |
| `CaveWorldGenTests.testMatrixActuallyStamps` | 15 s | 64 seeds × 2 sizes |
| `CaveWorldGenTests.testShaftDescent32At256x128` | 15 s | 64 seeds × 1 size |
| `CaveRunTests.testDeterministicReplay` | 9.6 s | 2 seeds × 50 ticks + cross-seed |

Causes: Debug builds of a per-cell hot loop that dispatches through class
instances and builds arrays and closures per cell, dictionary-hashed chunks,
`CaveRun` setup that enqueues one command per cell, and exhaustive seed × size
matrices in the default suite. `scripts/checks.sh` additionally builds into a
fresh temporary directory every run, so each check starts cold.

### Lighting pass baseline (measured 2026-12-06 on agent/lighting-tile-light-culling)

Release, `NOIRPX_BENCHMARK=1 swift test -c release --filter LightingBenchmarkTests`
(CPU: 2 warm-ups, median of 10; tile-list build: 2 warm-ups, median of 30;
GPU: own command buffer per dispatch, 5 warm-ups, median and maximum of 30).
Both scenes use a 509 × 318 light map (1600 × 1000 drawable, 32 × 20 tiles) of
the cave at seed 0x123456789ABCDEF0. The cave scene has 17 lights. The lava
scene adds a 120 × 24 lava block, giving 2,897 lights (2,880 of them lava).

The three columns are three configurations measured in one session on the
same machine. "Tile lists" is the shipping lighting: 16 × 16 tile lists and
16 × 16 threadgroups. "All lights in every tile" is the same CPU code and the
same kernel with every light listed in every tile (a test seam, not
reachable from the app), so it isolates what the lists save. "No tile lists"
is the kernel that loops over every light, dispatched in 32 × 4 threadgroups,
measured with the same scenes and procedure at commit 578ad32d (1-minute load
6.95 before and 7.26 after that run). The tile-list figures come from the
third of three runs (1-minute load 5.61 to 6.59 during the run). The GPU runs
the shipping configuration twice: alone, as 30 consecutive dispatches right
after the CPU timings (the "No tile lists" procedure), and interleaved, round
by round, with the "All lights" kernel, both kernels with shadow rays
disabled ("no-ray": every light's occlusion flag cleared, lists unchanged),
and tile lists with 32 × 4 threadgroups. The consecutive measurement follows
the "No tile lists" procedure: 4.61 ms p50 against that column's 5.06 ms. The
interleaved cave measurement does not meet the check "tile lists <= no tile
lists + 0.1 ms": the shipping p50 is 6.00, 10.95, and 5.97 ms in the three
runs against 5.06 ms. Cave GPU samples appear bimodal in every ray variant,
including "All lights" and the 32 × 4 groups (p50 about 6 ms, maximum about
11 ms; the second run about 11 ms throughout); the consecutive run's maximum
is 11.09 ms, so its 4.61 ms p50 is the median of a mixture of states. The
cause is not established: a GPU clock or duty-cycle
effect is a hypothesis, and no clock was measured. The 32 × 4 groups are
slower than the 16 × h groups in every run, so the 16 × h dispatch is not the
cause. Consecutive and interleaved figures are not compared with each other.
Other worktrees' builds and tests kept the machine loaded (1-minute load 5–9),
so CPU times are upper bounds.

| Scene | Measurement | Tile lists (16 × 16, 16 × h groups) | All lights in every tile (same kernel) | No tile lists (all-lights loop, 32 × 4 groups) |
| --- | --- | --- | --- | --- |
| cave | GPU kernel p50 / max, consecutive | 4.61 / 11.09 ms | – | 5.06 / 5.22 ms |
| cave | GPU kernel p50 / max, interleaved | 5.97 / 11.20 ms | 6.07 / 11.31 ms | – |
| cave | GPU kernel p50, 32 × 4 groups, interleaved | 6.59 ms | – | – |
| cave | GPU no-ray p50, interleaved | 0.02 ms | 0.12 ms | – |
| cave | CPU light map p50, end to end | 337.6 ms | – | 326.0 ms |
| cave | CPU light map from packed lights p50 | 317.8 ms | 316.4 ms | – |
| cave | CPU attenuation mask p50 | 5.7 ms | – | 5.7 ms |
| cave | Tile-list build p50 | 0.01 ms | – | – |
| cave | List entries / bytes | 564 / 4,820 | 10,880 / 46,084 | – |
| lava | GPU kernel p50 / max, consecutive | 15.13 / 21.49 ms | – | 23.42 / 24.01 ms |
| lava | GPU kernel p50 / max, interleaved | 14.23 / 20.78 ms | 20.63 / 22.28 ms | – |
| lava | GPU kernel p50, 32 × 4 groups, interleaved | 15.43 ms | – | – |
| lava | GPU no-ray p50, interleaved | 0.24 ms | 8.32 ms | – |
| lava | CPU light map p50, end to end | 626.6 ms | – | 730.3 ms |
| lava | CPU light map from packed lights p50 | 688.2 ms | 746.9 ms | – |
| lava | CPU attenuation mask p50 | 5.7 ms | – | 7.1 ms |
| lava | Tile-list build p50 | 0.22 ms | – | – |
| lava | List entries / bytes | 19,338 / 79,916 | 1,854,080 / 7,418,884 | – |
| lava | GPU gain of tile lists | – | 31.0 % (interleaved, same run) | 35.4 % (consecutive) |

Across the three runs, the lava kernel over tile lists takes 0.675 to 0.690
of the "All lights" kernel's time in the same run (13.82 to 14.23 ms against
20.47 to 20.63 ms). In the lava scene the lists cut the light iterations the
kernel walks from 468.9 M (every light at every texel) to 4.9 M; 1.39 M of
those light–texel pairs pass the distance test. The 8.3 ms lighting target is
not met: the lava kernel still takes 13.8 to 15.1 ms, inside the 16.67 ms
frame budget but not half of it. The no-ray variants split the lava time
(estimates from differences of medians): shadow rays take about 14.0 ms
(14.23 − 0.24), the light loop and falloff about 0.24 ms, and the loop over
lights the distance test rejects, which the tile lists remove, costs about
8.1 ms when every light is listed (8.32 − 0.24). The rays of the roughly
1.4 M in-range lava light–texel pairs are the remaining cost and the subject
of the `lighting-lava-ray-cost` follow-up. In the cave the lists change
little, because the player light covers nearly every tile; the 32 × 4
threadgroups are slower than 16 × 16 in both scenes. In one of the three runs
the cave CPU times rose by 15–25 % in every column, the mask included; in
the other two the end-to-end light map is within 4 % of "No tile lists" and
the light map from tile lists within 0.5 % of "All lights".

### Lighting pass baseline — after `lighting-lava-ray-cost` (measured 2026-12-07)

Follow-up goal: `lighting-lava-ray-cost` tested two exact levers against the
shipping tile-list kernel (16 × 16 lists, 16 × h threadgroups) on the same
machine, same session:

- **Lever A: Early exit on zero transmission** — part of the shipping CPU ray
  walk (`LightingPass`) and Metal kernel (`LightingShaderSource`).
  Measures: A-only kernel (early exit + texture reads) vs shipping.
- **Lever B: Threadgroup-shared attenuation tile** — GPU-only, 1 KB shared
  memory, strided cooperative load + barrier + tile-origin bounds check with
  texture fallback for out-of-tile cells. Measures: A+B kernel vs A-only. Not
  adopted; the source has no such variant.

Benchmarks run with `NOIRPX_BENCHMARK=1` on 509 × 318 cave (17 lights) and
lava (2,897 lights, 2,880 lava) scenes, 16 × 16 threadgroups. Shipping
baseline from main; branch from agent/lighting-lava-ray-cost. Consecutive
runs test only the A+B configuration; interleaved runs compare all variants.

| Scene | Measurement | Shipping (main) | Branch A-only (interleaved) | Branch A+B (consecutive) | Lever B delta (A+B − A, interleaved) |
| --- | --- | --- | --- | --- | --- |
| cave | GPU kernel p50 | 3.02 ms | 3.55 ms (+18%) | 3.40 ms (+13%) | −0.54 ms |
| cave | GPU kernel max | 3.30 ms | 11.38 ms | 4.04 ms | — |
| lava | GPU kernel p50 | 13.96 ms | 14.11 ms (+1%) | 16.51 ms (+18%) | −2.01 ms |
| lava | GPU kernel max | 25.95 ms | 20.23 ms | 22.61 ms | — |

**Conclusion:** Neither lever delivers ≥15% GPU p50 reduction on lava.
- Lever A (early exit) is already shipped and provides ≤5% improvement.
- Lever B (shared attenuation tile) shows mixed results: in interleaved runs
  it is faster than A-only (−0.54 ms cave, −2.01 ms lava), but both A-only and
  A+B regress vs the shipping baseline (+13–18% p50). The strided load +
  barrier overhead likely exceeds texture cache savings for this access pattern
  (rays span many tiles; in-tile reads already cached). GPU clock-state
  bimodality in cave (p50 ~3–4 ms, max ~11–14 ms) adds variance.

Per goal brief, since exact levers fall short, measured levers are recorded
here and `emissive-light-merging` is the stated next step.

Parity verified: `testGoldenDigestCPU` pins SHA-256 digests of the
fixture/cave/lava/seeded CPU light maps, and `testUntintedSceneMatchesBaseDigest`
pins a scene without tinted materials. `testKernelMatchesCPU*` and
`testTintedSceneKernelMatchesCPU` (all lights, then the white light alone,
keeping the channel order behind water and lava) hold CPU and Metal within
2/255. `testMaskTextureKeepsChannelOrderInHalfPrecision`, `testEarlyExitParity`
(at maxEffectiveDepth ≈ 31.607), `testThreadgroupParity` (16×8 and 16×1),
`testCulledKernelMatchesUnculledKernel`, and `testCompositeHelperMatchesCPU`
cover the mask upload, early exit, dispatch, culling, and composite.

Memory: with `c_i` and `r_i` the tile columns and rows light `i`'s clamped
outer-radius box spans, the lists hold `E = sum(c_i * r_i)` entries, and
`E <= N * T` for `N` lights and `T = ceil(W / 16) * ceil(H / 16)` tiles (640
here, at most 729 for a 427-cell long edge). Lists take `4E + 4(T + 1)`
bytes on the CPU and the same again in two GPU buffers each frame, plus about
`16T` bytes of build scratch. A light of radius `r` spans at most
`(ceil((4r + 1) / 16) + 1)^2` tiles: 9 for the lava's radius 6. Entries are
`UInt32`, and the builder stops with a precondition failure above
`UInt32.max` entries (about 4.19 M lights at 1,024 tiles); the CPU fallback
could not light such a frame either, and dropping lights would break
exactness. The builder-only stress case of 2,048 lights with the diagonal
radius gives 1,310,720 entries (5,245,444 bytes) built in 16.3 to 19.3 ms.
GPU dispatches over such long lists are not tested, because a long kernel can
trip the GPU watchdog; lists of `N * T` entries cost the kernel the same
light loop as no tile lists, so they add no new GPU exposure. The GPU tests
cover lists of up to 19,338 entries (lava) and 200 seeded lights.

The sample count is chosen from the same scenes, measured without tile
lists, with a serial mask build and branching grid steps:

| Rays | Cave CPU light map | Cave GPU p50 / max | Lava CPU light map | Lava GPU p50 / max |
| --- | --- | --- | --- | --- |
| 8 | 726 ms | 11.23 / 13.07 ms | 1,696 ms | 43.48 / 46.73 ms |
| 6 | 514 ms | 8.26 / 9.35 ms | 1,150 ms | 34.11 / 36.69 ms |
| 4 | 299 ms | 5.29 / 5.63 ms | 736 ms | 23.87 / 25.06 ms |

A summed-area-table early-out for ray bundles that cross no attenuating cell
was evaluated without tile lists and not adopted. Only 2.06 % of light–texel
pairs (1.23 % of grid steps) in the cave scene, and 0.19 % (0.79 %) in the
lava scene, are fully clear. Without tile lists the GPU kernel takes 5.1 ms in
the cave, and the lava scene 11.0 ms with hard shadows and 23.3 ms with soft
shadows.

### Lighting pass baseline (material tint) (measured 2026-12-08 on agent/light-material-tint)

Release, `NOIRPX_BENCHMARK=1 swift test -c release --filter LightingBenchmarkTests`,
on a local Mac that was loaded with other work; nothing here is iPhone
evidence. Base is 6b64d6fd (`r32Float` depth mask) running the same benchmark
harness; the branch is the tinted lighting with one `rgba16Float` mask. Five
runs per side alternate, base first, on the 509 × 318 cave (17 lights) and
lava (2,897 lights) scenes above. Each run reports the p50 of 30 consecutive
GPU dispatches of the shipping kernel (the gated figure), the p50 of 30
interleaved dispatches, and CPU medians of 10. The limit is a 25 % rise in the
median of the five consecutive p50s; the lowest values decide instead when the
base runs spread by more than 25 % (here 14.0 % in the cave and 10.8 % in the
lava, so the median decides).

| Scene | Median of 5 runs | Base | Tinted | Change |
| --- | --- | --- | --- | --- |
| cave | GPU kernel p50, consecutive | 5.05 ms | 6.38 ms | +26.3 % |
| cave | GPU kernel, lowest consecutive p50 | 4.72 ms | 5.35 ms | +13.3 % |
| cave | GPU kernel p50, interleaved | 6.16 ms | 6.74 ms | +9.4 % |
| cave | CPU attenuation mask p50 | 8.74 ms | 7.86 ms | −10.1 % |
| cave | CPU light map p50 | 624.33 ms | 711.86 ms | +14.0 % |
| lava | GPU kernel p50, consecutive | 15.55 ms | 15.55 ms | +0.0 % |
| lava | GPU kernel, lowest consecutive p50 | 14.82 ms | 15.35 ms | +3.6 % |
| lava | GPU kernel p50, interleaved | 14.90 ms | 15.95 ms | +7.0 % |
| lava | CPU attenuation mask p50 | 9.61 ms | 10.51 ms | +9.4 % |
| lava | CPU light map p50 | 1149.11 ms | 1667.96 ms | +45.2 % |

The lava kernel meets the limit and takes 15.55 ms of the 16.67 ms frame
budget. **The cave exceeds the 25 % limit** (+26.3 % on the median). Its
lowest-to-lowest rise is +13.3 %, and the readings are noisy: the tinted runs
range from 5.35 to 12.36 ms against 4.72 to 5.38 ms for the base. The lava CPU
light map (headless captures, tests, and the Metal fallback) also varies
widely, 953.76 to 1928.04 ms tinted against 937.47 to 1189.40 ms.

| Run values (ms) | Side | 1 | 2 | 3 | 4 | 5 |
| --- | --- | --- | --- | --- | --- | --- |
| cave GPU consecutive | base | 4.72 | 5.16 | 5.38 | 4.77 | 5.05 |
| cave GPU consecutive | tinted | 6.38 | 12.36 | 8.70 | 5.35 | 6.08 |
| cave GPU interleaved | base | 7.32 | 6.00 | 6.02 | 6.20 | 6.16 |
| cave GPU interleaved | tinted | 5.38 | 12.34 | 9.69 | 6.29 | 6.74 |
| cave CPU mask | base | 7.47 | 7.11 | 9.57 | 8.74 | 9.29 |
| cave CPU mask | tinted | 12.90 | 4.47 | 7.86 | 11.11 | 7.57 |
| cave CPU light map | base | 611.87 | 568.17 | 624.33 | 685.48 | 1053.92 |
| cave CPU light map | tinted | 799.06 | 445.70 | 711.86 | 1201.09 | 660.11 |
| lava GPU consecutive | base | 15.15 | 16.28 | 14.82 | 16.42 | 15.55 |
| lava GPU consecutive | tinted | 15.37 | 15.57 | 15.35 | 16.32 | 15.55 |
| lava GPU interleaved | base | 14.90 | 14.41 | 15.01 | 14.36 | 18.61 |
| lava GPU interleaved | tinted | 16.06 | 15.41 | 19.99 | 15.95 | 15.56 |
| lava CPU mask | base | 17.25 | 6.67 | 9.61 | 11.15 | 5.15 |
| lava CPU mask | tinted | 10.51 | 18.63 | 9.11 | 6.80 | 10.78 |
| lava CPU light map | base | 1189.40 | 984.13 | 1167.90 | 937.47 | 1149.11 |
| lava CPU light map | tinted | 1808.47 | 1667.96 | 953.76 | 1928.04 | 1603.04 |

| 1-minute load, before → after | 1 | 2 | 3 | 4 | 5 |
| --- | --- | --- | --- | --- | --- |
| base | 12.34 → 11.62 | 11.60 → 12.21 | 10.36 → 10.10 | 13.09 → 11.70 | 15.49 → 18.77 |
| tinted | 11.62 → 11.60 | 12.21 → 10.36 | 10.10 → 13.09 | 11.70 → 15.49 | 18.77 → 42.45 |

The fifth tinted run was the most loaded (1-minute load 64.54 when its cave
scene started).

Two other GPU mask layouts were measured, each in its own session against the
same base, and rejected:

| GPU mask layout | Cave median / lowest | Lava median | Rejected on |
| --- | --- | --- | --- |
| one `rgba16Float` texture, 8 B/texel (shipping) | +26.3 % / +13.3 % | +0.0 % | shipping |
| one `rgba32Float` texture, 16 B/texel | +23.3 % / +29.8 % | +11.4 % | cave lowest-to-lowest, +29.8 % (base spread over 25 %) |
| `rg16Float` depth plane, `rgba16Float` tint plane read only in tinted cells | +17.8 % / +34.8 % | +34.9 % | cave lowest-to-lowest, +34.8 %, and lava median, +34.9 % |

### Lighting pass bimodality investigation (measured 2026-12-11 and 2026-12-13 on agent/lighting-cave-gpu-timing-bimodality)

Cave lighting GPU times can fall into a fast band (≤8 ms) and a slow band (≥10 ms).
The cause is not found: no variant removes or reproduces the bands on demand. The
2026-12-13 run of the current benchmark shows one cluster only, the fast one.

The 2026-12-13 runs are Release:
`NOIRPX_BENCHMARK=1 swift test -c release --filter LightingBenchmarkTests --scratch-path .build`.
The Swift build configuration of the 2026-12-11 run is not recorded in its log, so it may
differ between the two table columns. All use a 509x318 light map, 32x20 tiles, 17 lights,
GPU command buffer timestamps and 16x16
threadgroups except where noted. "Tile-list" is the shipping kernel. The historical
all-lights kernel was extracted from affd0f20 (same source as 578ad32d) with only the
binding index adapted and the interpolated constants written out; it does no tint work.
The tinted all-lights kernel is the shipping source with only the tile-list loop replaced
by a loop over every light. Before timing, the benchmark checks on the cave frame (200
tinted texels) that the tinted kernel writes the shipping bytes and that the historical
kernel matches the shipping kernel with tint cleared; both show no byte difference.
Every variant allocates its buffers per dispatch in the same way (the all-lights kernels
add one 4-byte count buffer), outside the timed GPU interval. Allocation therefore does not
differ between variants; its effect on the GPU clock between dispatches was not tested.
The GPU clock was not measured (no public API; `powermetrics` needs root).

The 2026-12-11 run, and a first 2026-12-13 run that stayed fast throughout, used an
earlier harness: the consecutive baseline ran after the interleaved loop, the tile-list
kernel was dispatched first in every pair, and E repeated B. The current harness runs the
baseline before the loop, swaps the first dispatch every round in B and E (C keeps
tile-list first), and gives E the tinted kernel.

Each cell is p50 in ms (the upper median of 30) and fast/slow/between sample counts.
The first three rows are interleaved in one loop with two no-ray variants.

| Variant | 2026-12-11 (earlier harness) | 2026-12-13 (current) |
| --- | --- | --- |
| tile-list (`culled`) | 12.293 (6/23/1) | 3.559 (30/0/0) |
| every light in every tile list (`unculled`) | 12.467 (7/23/0) | 3.634 (30/0/0) |
| tile-list, thread-width x 4 threadgroup (`culled_tew4`) | 13.311 (4/23/3) | 3.859 (30/0/0) |
| tile-list, consecutive baseline | 12.431 (0/30/0) | 3.174 (30/0/0) |
| A: tile-list, consecutive | 5.267 (30/0/0) | 4.580 (30/0/0) |
| B: tile-list, alternating with historical all-lights | 12.242 (9/20/1) | 4.298 (30/0/0) |
| B: historical all-lights | 11.501 (6/19/5) | 4.161 (30/0/0) |
| C: tile-list, alternating with historical all-lights at 32x4 | 12.464 (0/30/0) | 4.099 (30/0/0) |
| C: historical all-lights at 32x4 | 12.639 (0/30/0) | 4.194 (30/0/0) |
| D: tile-list, untimed no-ray dispatch after each | 12.513 (0/30/0) | 4.368 (30/0/0) |
| E: tile-list, alternating with all-lights | 8.629 (15/13/2) | 4.746 (30/0/0) |
| E: all-lights (historical, then tinted) | 7.393 (16/13/1) | 4.688 (30/0/0) |

**Tile-list against all-lights.** In the fast band, the cave tile-list kernel is not
measurably slower than an all-lights kernel doing the same work. In pattern E of the 2026-12-13 run,
over 30 fast-band pairs sharing a dispatch index, the median difference (tile-list minus
tinted all-lights) is -0.010 ms and the tile-list dispatch is the slower one in 12; the
p50s are 4.746 and 4.688 ms (+0.058 ms). That run has no slow-band pairs, so the slow
band has no same-work comparison.

A difference against the historical kernel also includes the tint work. Pattern B of the
same run: +0.172 ms over 30 fast pairs, tile-list slower in 21. The 2026-12-11 pattern E
(tile-list first in every pair): +0.289 ms over 14 fast pairs, +0.843 ms over 12 slow pairs.

**Hypotheses.** Only the 2026-12-11 run has both bands, so the results rest on it.

1. List length: `culled` and `unculled` both occur in both bands. It does not select the band.
2. Kernel source: tile-list and historical all-lights both occur in both bands (B, E). It
   does not select the band.
3. Threadgroup geometry: `culled_tew4` occurs in both bands. It does not select the band.
4. Dispatch pattern: not settled. The consecutive baseline is all slow, but it followed the
   interleaved loop; A (same shader, lists and geometry, its own pipeline and queue, after
   CPU-only work) is all fast. Alternating dispatch, tile-list first, occurs in both bands.
   The current harness runs the baseline first and it is fast, as is everything else in
   that run, so it does not test this.
5. Shadow rays: the slowdown also shows without them. In the interleaved loop all five
   variants climb in the first nine rounds and hold from index 9. Medians of indices 0-2 and
   9-29: `culled` 5.392 to 12.400 ms (2.30x), `unculled` 6.080 to 12.569 (2.07x),
   `culled_tew4` 6.604 to 13.363 (2.02x), tile-list no-ray 0.017 to 0.039 (2.29x),
   every-light no-ray 0.091 to 0.212 (2.33x).
6. Machine load: A (fast), C and D (slow) all record a 1-minute load of 9.26 at start and
   end, so the markers cannot separate the bands. The 2026-12-13 patterns, all fast,
   record 2.83.
7. GPU clock or power state: untested. A change of GPU rate over time would fit the common
   step in item 5, but nothing measures it. Pairing by band does not show that two
   dispatches ran at the same clock.

### Lighting pass baseline (water glint) (measured 2026-12-13 on agent/light-water-glint)

Release `LightingBenchmarkTests` on a loaded local Mac; nothing here is iPhone
evidence. Base is `main` without the glint. A round is three runs per side,
alternating, base first, on the 509 × 318 cave (17 lights) and lava (2,897
lights) scenes above; each run reports the p50 of 30 consecutive dispatches of
the shipping kernel (the gated figure). The limit is a 10 % rise in the cave.
A round whose GPU timings are bimodal is run again, so there are two rounds.

| Cave GPU consecutive p50 (ms) | Run 1 | Run 2 | Run 3 | Median |
| --- | --- | --- | --- | --- |
| first round, base | 5.11 | 3.22 | 3.20 | 3.22 |
| first round, glint | 5.06 | 5.21 | 3.40 | 5.06 |
| second round, base | 5.28 | 4.88 | 4.82 | 4.88 |
| second round, glint | 4.98 | 5.14 | 4.95 | 4.98 |

**The cave is within the limit: +2.0 % on the median of the runs in the second
round**, which has a single mode: all 180 of its cave samples lie between 4.49
and 6.18 ms, none at or below 4.2 ms. 1-minute load at the start of its cave
runs was 3.29, 7.01, and 9.05 (base) and 4.71, 10.72, and 9.21 (glint), and the
CPU mask p50 was 1.75, 0.81, and 0.80 ms (base) and 1.02, 0.90, and 1.17 ms
(glint).

The first round does not compare like with like and does not decide the limit.
Its medians differ by +57 % (+49 % on the pooled medians of 90 samples, 3.254 ms
base and 4.844 ms glint), but its dispatch times are bimodal on both sides, near
3.2 and 5.1 ms (see the bimodality investigation above), with the base alone
ranging from 3.20 to 5.11 ms, and the sides spend different shares of their
samples in each mode. Counting only its fast mode (samples at most 4.2 ms), the
median is 3.206 ms for the base (60 of 90 samples) and 3.35 ms with the glint
(26 of 90), about +4.5 %.

A one-off in-process A/B measurement, not part of the repository, ran the
shipping kernel and the same kernel with the glint removed on the same inputs,
200 iterations in alternating order. The per-iteration ratios (shipping over no
glint) were:

| Scene | Median ratio | Quartiles |
| --- | --- | --- |
| cave (no surface texel) | 1.027 | 1.006 to 1.052 |
| cave with a synthetic water surface row (507 texels) | 1.024 | 0.998 to 1.055 |
| lava | 1.002 | 0.934 to 1.078 |

The benchmark's cave view holds no surface texel (`glint_surface_texels` is 0 in
every cave glint run), so it measures what the glint costs where nothing
glints: the extra texel read and its branch. In the first round the CPU mask p50,
which includes the surface pass, has a median of 0.98 ms against 0.91 ms in
the cave; in the lava the GPU medians are 15.37 ms against 15.88 ms and the CPU
mask medians 0.92 ms against 0.97 ms. 1-minute load at the start of its cave
runs was 11.63, 9.69, and 7.45 (base) and 9.64, 7.85, and 10.85 (glint).

The golden CPU light map digests (`testGoldenDigestCPU`) of the fixture and
seeded scenes include the glint: fixture `9c616d47...` (`f358e462...` without
it) and seeded `fc471e96...` (`efb3b5e3...` without it). The cave, lava, and
untinted digests are the same as without it.

### Lighting pass baseline (emitter merging spike) (measured 2026-12-14 on agent/emissive-light-merging-spike)

`EmitterLightReduction` shrinks the emitter part of a light list before the
lighting pass. Only tests and the benchmark call it; the app and
`CaptureComparison` keep one light per emitting cell. Variants:

- An emitter is a light whose type, colour, radius, intensity, occlusion flag
  and shadow softness equal a `FixturePixels.emissiveLight` entry (matched by
  value). Every other light passes through unchanged, in order.
- `block2`, `block4`: emitters of one kind in one world-anchored k × k block
  become one light at their centroid, rounded per axis (halves up), with the
  radius widened by the distance to the farthest member and the intensities
  summed (preserved per kind to a relative 1e-5, not clamped to 1). Merging
  ignores walls.
- `rim-dark`: an emitter is dropped only when all four edge neighbours are
  same-kind emitters in the list. A neighbour outside the collected area is not
  in the list, so cells at the visible edge keep their lights.
- `rim-floor`: the `rim-dark` list, plus a 0.5 self-light floor on emitter
  texels of the light map (each channel at least 128), applied here as a
  separate pass over the finished map, so its cost is listed separately and its
  difference figures include the brightened emitter texels. The shipping light
  map has since taken the same floor from the snapshot (see "Lighting model"),
  so every variant of the current benchmark includes it and these figures are a
  record of the spike.

Procedure: three back-to-back release runs of

```
NOIRPX_BENCHMARK=1 swift test -c release --scratch-path .build --filter LightingBenchmarkTests/testEmitterMergeTimings
```

on a loaded shared Mac; 1-minute load before and after each was 5.53 and 6.29,
8.38 and 8.83, 13.99 and 13.19. GPU: 32 rounds in a balanced order (ABDC, BCAD,
CDBA, DACB over shipping, block2, block4, rim-dark) after 5 warm-up dispatches
each, one kernel dispatch per command buffer, upload and readback excluded; CPU
and Metal maps agree within 2/255. CPU pass: median of 5 of
`LightingPass.lightMap(packedLights:attenuationMask:glintMask:width:height:)`,
tile-list build included, packing and masks excluded. Merge, floor and list
build: median of 30. CPU times are upper bounds, and nothing here is iPhone
evidence.

In the tables, times are in ms and are the median of the three runs. GPU p50 is
the median of the run p50s with their range, GPU max the largest of the three,
and the ratio the median (Q1 to Q3) of the 96 per-round variant over shipping
ratios. Differences are light-map steps of 255 against the shipping list, over
all texels. The cave and lava "Lights" counts include the ambient entry, which
`LightingPass.packedLights` drops (hence 18 and 2,898 here against 17 and 2,897
in earlier subsections).

Cave (509 × 318):

| Variant | Lights | Merge | List build | CPU pass | GPU p50 | GPU max | Ratio to shipping | Diff max R/G/B | Diff mean R/G/B | Texels > 2 | Texels > 8 |
| --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |
| shipping | 18 | 0.000 | 0.00 | 50.86 | 3.62 (3.34 to 6.91) | 10.82 | 1.000 | 0/0/0 | 0/0/0 | 0 % | 0 % |
| block2 | 9 | 0.002 | 0.00 | 40.58 | 3.64 (3.29 to 6.03) | 10.38 | 0.984 (0.943 to 1.017) | 0/0/0 | 0/0/0 | 0 % | 0 % |
| block4 | 5 | 0.001 | 0.00 | 39.95 | 3.64 (3.33 to 6.83) | 10.28 | 1.001 (0.965 to 1.031) | 0/0/0 | 0/0/0 | 0 % | 0 % |
| rim-dark | 15 | 0.002 | 0.00 | 38.28 | 3.68 (3.33 to 6.88) | 9.87 | 1.002 (0.964 to 1.042) | 0/0/0 | 0/0/0 | 0 % | 0 % |
| rim-floor | 15 | 0.002, floor 0.010 | 0.00 | 38.28 | shared with rim-dark | shared | shared | 116/124/111 | 0.001/0.001/0.001 | < 0.01 % | < 0.01 % |

`block2`, `block4` and `rim-dark` leave the cave's light map byte-identical
because the only emitter that reaches the grid is one isolated magic liquid
cell, which they keep as it is, while the other 15 (a 5 × 3 patch) lie 45 to 47
cells below the grid with a reach of 12.

Lava (the same view with a 120 × 24 lava block):

| Variant | Lights | Merge | List build | CPU pass | GPU p50 | GPU max | Ratio to shipping | Diff max R/G/B | Diff mean R/G/B | Texels > 2 | Texels > 8 |
| --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |
| shipping | 2,898 | 0.000 | 0.10 | 79.40 | 15.72 (15.42 to 15.73) | 22.25 | 1.000 | 0/0/0 | 0/0/0 | 0 % | 0 % |
| block2 | 741 | 0.264 | 0.03 | 60.95 | 7.62 (7.46 to 7.69) | 10.11 | 0.488 (0.444 to 0.535) | 213/116/15 | 0.79/0.99/0.14 | 4.02 % | 3.33 % |
| block4 | 222 | 0.185 | 0.01 | 50.39 | 4.73 (4.71 to 4.83) | 6.08 | 0.305 (0.274 to 0.326) | 248/171/20 | 1.32/1.52/0.20 | 4.39 % | 3.97 % |
| rim-dark | 299 | 0.591 | 0.01 | 53.51 | 3.98 (3.87 to 4.03) | 4.47 | 0.255 (0.228 to 0.266) | 252/210/20 | 3.94/3.85/0.37 | 3.57 % | 3.35 % |
| rim-floor | 299 | 0.566, floor 0.028 | 0.01 | 53.51 | shared with rim-dark | shared | shared | 208/124/122 | 2.89/1.90/2.00 | 3.57 % | 3.35 % |

The shipping list's lava GPU p50 is 15.72 ms here, next to the recorded 13.96 ms
(before the material tint) and 15.55 ms (with it) above.

**Recommended for `emissive-light-merging`: `block2`.** The whole lava p50 range
of every merging variant is at or below 8.3 ms, and `block2` changes the fewest
lava texels by more than 8/255 (3.33 %, against 3.35 % for the rim variants and
3.97 % for `block4`) with the smallest mean difference. The lead in that share
over the rim variants is small, its p50 is only 0.7 ms under the target, and its
slowest dispatch (10.11 ms) is over it. Against `block2`: on lava it changes more
texels by more than 2/255 than the rim variants (4.02 % against 3.57 %); on the
30 × 20 pool below it changes more texels by more than 8/255 (18.26 % against
15.86 %); and in the stream and lone fire case it changes 5.65 % of texels by
more than 8/255, where `rim-dark` is identical to shipping. The case for `block2`
rests on the lava mean difference and on how the pictures look.

The share of changed texels hides where the variants differ, which a 30 × 20
lava pool in rock (600 shipping lights) shows:

| Variant | Lights | Diff mean R/G/B | Texels > 8 | What the picture shows |
| --- | --- | --- | --- | --- |
| block2 | 150 | 4.36/1.71/0.18 | 18.26 % | Close to shipping; a faint wider halo |
| block4 | 40 | 8.97/2.92/0.26 | 23.85 % | Close to shipping; a wider halo than `block2` |
| rim-dark | 96 | 16.78/10.95/1.05 | 15.86 % | Much darker, with a near-black hole in the middle |
| rim-floor | 96 | 13.92/4.20/7.43 | 15.86 % | No hole, but a flat dull red, dimmer and less orange |

The lava scene's pictures show the same pattern. In the lone fire cell and
one-cell lava stream case, the block variants (10 and 6 lights against 17)
widen the faint halo slightly, `rim-dark` is identical to shipping (every
emitter is a rim cell), and `rim-floor` visibly brightens the emitter cells. The
pictures come from

```
NOIRPX_LIGHT_MERGE_PICTURES=<dir> swift test -c release --scratch-path .build --filter LightingBenchmarkTests/testEmitterMergePictures
```

where `<dir>` is an absolute path (the test fails on a relative one).

A factor on the rim intensity that compensates the glow of the dropped interior
lights is not built or measured.

**Owner decision (2026-12-14): `emissive-light-merging` uses `block4`, for
now.** It looks acceptable to the owner and has more headroom under 8.3 ms than
`block2`, at a larger light-map difference. The pictures are compared in
`docs/comparisons/emissive-light-merging-spike/index.html`.

### Lighting pass baseline (self-light floor) (measured 2026-12-16 on agent/emissive-self-light-readability)

Release `LightingBenchmarkTests` on a loaded local Mac; nothing here is iPhone
evidence. Base is `main` without the floor. Three runs per side, alternating,
base first, on the 509 × 318 cave (17 lights, one magic-liquid texel floored)
and lava (2,897 lights, 2,880 lava texels floored) scenes; each run reports the
p50 of 30 consecutive dispatches of the shipping kernel. The limit is a 10 %
rise.

| GPU consecutive p50 (ms) | Run 1 | Run 2 | Run 3 | Median |
| --- | --- | --- | --- | --- |
| cave, base | 5.34 | 5.21 | 5.37 | 5.34 |
| cave, floor | 5.35 | 5.18 | 5.27 | 5.27 |
| lava, base | 15.93 | 15.51 | 15.30 | 15.51 |
| lava, floor | 15.84 | 16.53 | 16.15 | 16.15 |

**Both scenes are within the limit: cave 0.99 and lava 1.04 times the base on
the medians.** The non-consecutive GPU p50 medians are 7.51 against 7.18 ms
(cave) and 18.40 against 18.24 ms (lava). 1-minute load at the start of the
cave runs was 8.06, 10.86, and 12.67 (base) and 10.11, 13.56, and 16.38
(floor); at the start of the lava runs 10.06, 10.68, and 14.77 (base) and 9.46,
14.48, and 15.31 (floor). The cave samples sit in one mode (consecutive p50
5.18 to 5.37 ms on both sides).

The golden CPU light map digests of the cave and lava scenes carry the floor and
the wand light; `testGoldenDigestCPU` pins them (cave `83f9e270...`, lava
`9728bc73...`). They move with the generated cave as well as with the light
model. The fixture and seeded scenes hold no emitter and no wand light, so their
digests are the same without the floor.

## Architecture and invariants

### Simulation

- The authoritative world is a grid of material cells in fixed-size chunks
  (currently 64 × 64, row-major material identifiers, bounded integer world).
  Use explicit coordinates and correct floor division at negative boundaries.
- A tick advances the world at a fixed rate independent of display refresh.
  The core receives ordered, tick-indexed commands and a seeded random
  stream; it never reads real time or input devices.
- One simulation owner and a deterministic update order. Movement,
  collisions, and competing reactions are explicit, and a moved cell cannot
  advance twice in a tick.
- **Material pass schedule.** `advance` runs one material pass: four
  checkerboard phases of 32 × 32 tiles. Tiles of a phase are at least 32 cells
  apart and a cell reaches at most four cells, so the workers of a phase never
  touch the same cell; every other pass stays serial. Draws are keyed by the
  tick, the cell and the draw's index rather than by stream position, so
  digests are identical for every worker count. A single serial cell order was
  rejected because reproducing it bit for bit would serialize the pass, and
  there is one rule set so that a rule change is made once and every digest,
  replay and save checks it. `SimulationSchedule` sets only the worker count
  (1...64, `.phased(workers:)`): the core default, `.singleWorker`, runs on the
  calling thread; the app host runs the host worker count (2 on machines with
  2+ active cores, otherwise 1); `StreamedWorld` and `StreamedRun` take
  `workers:`. The schedule is not part of snapshots, digests or saves.
  `SaveCodec.rulesVersion` is 40; saves recorded under an earlier version are
  rejected. Contract:
  [core grid](docs/interfaces/core-grid-commands.md#material-pass-schedule).
- The simulation reproduces the same state for the same initial state, seed,
  tick-indexed inputs, and simulation version. Rule changes may change old
  replays; document them in the interface contract. Cross-device determinism is
  unverified and must not be relied on for saves or networking.
- World generation, entities, spells, and tools act on the world only through
  explicit simulation commands or documented core APIs. Prefer data
  definitions over renderer-specific material behavior.
- **Creature remains are cells; loot is session entities.** A death leaves
  its species' death fluid, `corpse` and `bone` as ordinary material cells
  (at most 24 per death), so remains settle, burn to `ash`, dissolve and
  explode through the existing material rules, persist in saves, and reach
  the digest with no corpse entity, body physics or remains budget of their
  own. Loot is rolled from a per-species table with a local seed (run seed,
  creature id, death tick), at most 4 drops per death and 24 live pickups
  (oldest evicted); pickups are `CaveRun` session state, outside the
  snapshot and digests, because loot is player-facing reward rather than world
  physics, and persisted in run saves so a resume keeps the reward. Remains are
  queued as tick+1 paint commands and share the 148-command per-tick cap: past
  it, spell commands are kept and plain paint commands, remains included, are
  cut from the tail, so on a mass-death tick the highest-id deaths lose remains
  first, deterministically, while their pickups and gold are unaffected.
  Contract:
  [Cave Run death outputs](docs/interfaces/cave-world-and-cave-run.md#creature-death-outputs),
  [remains materials](docs/interfaces/materials-reactions.md#remains-materials-18-20).
- **A creature wand lives in its `Creature`.** A caster species names a wand
  loadout, and each instance owns a `WandController` that the creature step
  ticks, so casting obeys the same mana, delay and cooldown rules as the
  player's wand and `CaveRun` holds no second copy to tick. The controller is
  digested but not saved: saving or restoring a living caster is refused, and
  natural spawning of casters waits until creature wand state is persisted.
- **Every creature kind has one joint tree.** `CreatureAnatomy` holds the joints,
  the ragdoll rig, the hit regions and the cost of a cut for all of them, so
  that posing, wounding and falling apart agree on the parts. Its rods are the
  parent and child pairs alone, which makes a cut take off exactly one branch;
  bracing rods were rejected because they would hold a cut part to the body.
  `CreatureMotion` derives the pose from the `Creature` on every call instead of
  keeping an animation state as the witch does, so creatures add nothing to
  saves or digests. The price is that a pose cannot blend from the one before.
  Every renderer draws the creature as a figure on these joints, so hits and
  the picture share one skeleton and there are no sprites to keep in step with it.
  Contract: [Anatomy](docs/interfaces/creatures.md#anatomy),
  [Pose](docs/interfaces/creatures.md#pose),
  [Figure](docs/interfaces/creatures.md#figure).
- **Wand parts roll from their own table and stream.** `WandPartDropTable` is an
  exhaustive switch over creature kinds, so a new kind has to decide what it
  drops, and `WandPartLoot` rolls from the death's loot seed under its own salt.
  The hexmage casts from a wand and drops no part.
  Parts follow gold and flask in the drop list and fill what is left of the four
  drops. Weighted entries in the existing `LootTable` were rejected: they change
  its totals and shift every gold and flask roll. Collected parts are `CaveRun`
  session state, and run saves keep them.
- **A sanctuary assembles carried parts into the active wand.** The new wand
  replaces `wands[0]` and uses up one core, grip and emitter. One pure planner
  serves the preview and the commit, composing with the sanctuary run's seed, so
  what the panel shows is what the player gets. Spells that would not fit the
  new capacity refuse the assembly rather than being dropped.
- **An assembled wand records which parts built it.** The record holds the
  three parts as raw save states and is part identity: the wand's own stats are
  what is saved and played, since leaving the sanctuary changes the run seed the
  composition used. `sessionDigest` folds the record only while a wand has one,
  so two runs that differ only in the parts used do not compare equal and runs
  without a record keep their digests. `digestVersion` does not move: it marks what
  `SimulationSnapshot.digest` hashes, and the record lies outside it.
  `rulesVersion` moves with the save block, so a save that lacks the parts is
  rejected rather than resumed without them. Contract:
  [wand parts block](docs/interfaces/save-format.md#wand-parts-block).
- **The material palette is run session state.** Cells collected with the flask
  also count into a `CaveRun` palette. It is player inventory like the flask, so
  it follows the character across levels, and it stays out of the digest and
  saves.
- **Blasts are round and shadowed.** A blast is a disk around its origin, its
  power falls to 50% at the rim, a surviving cell absorbs 50% of its hardness
  from the power behind it, an indestructible cell stops it, and rock that
  holds but receives half its hardness crumbles to sand, so walls give cover
  and the rock at a crater's rim turns to sand that falls into it. `bomb` and
  `gunpowder_blast` use radius 4 and power 140, `suicidegrub` radius 4 and
  power 130, strong enough to dig both sand and rock. A blast claims only the
  cells it destroys or crumbles, so overlapping blasts in one tick do not
  depend on queue order for a cell the first one merely reaches (open-rock
  craters stay symmetric). Accepted limits: the
  512-cell cap truncates a blast in y-then-x order, and a diagonal staircase
  wall may leak power between its cells. An explosive projectile that hits an indestructible
  cell blasts from the last free cell of its path
  (`ExplosionInput.blastOrigin`); the event center (damage, audio, flash,
  impulse) stays the impact cell. A blast damages a creature whose center is
  within Chebyshev 4 of the event center or inside the blast disk, so along an
  axis the reach is `explosionDamageReach(radius:)` = `max(radius, 4)`. Every
  explosion of a tick damages creatures and the player through that tick's
  `explosionDamageEvents`, in list order with the painted blast first. A
  creature killed by an earlier event takes no later one, so a creature in
  reach of an event dies from it when the blast power exceeds its health, and a
  later event reaches only the creatures the earlier ones did not kill. The
  render frame carries one explosion camera event on the tick a blast's flash is
  created.
  Contract:
  [explosions](docs/interfaces/materials-reactions.md#explosions).
- **Brush work is transient input.** The paint tool queues strokes and one
  blast per tick on the simulation outside the command list: large brushes
  would exceed the 148 spell command budget and cost a command per cell. The
  queues are not saved, digested or replayed, so a replay of a painted session
  does not reproduce it. The painted blast has the brush radius, power 280 +
  radius so rock gives way across most of it, and no 512-cell cap; chains keep
  the cap. It hurts like any explosion: a player body inside the disk loses
  min(45, 6 × radius) HP, so a painted blast takes at most 45 HP, and a
  creature takes its power within max(radius, 4) cells along an axis (the
  creature rule above). Contract:
  [brush work](docs/interfaces/core-grid-commands.md#brush-work).
- Hazard statuses accompany raw damage under the same gating (burning from
  fire and lava, poisoned from acid; fire immunity blocks all three); frozen
  needs wet plus ice in the support row (the row under the feet); a blast that
  reaches the body stuns; water in the body makes the player wet and puts
  burning out (the creature step); frozen stops the player's movement, wand and
  flask, stunned its movement (`StatusSlots.blocks(_:)`, shared with
  creatures).

### Heat

- **Heat is energy per cell.** Every non-empty cell has a temperature and,
  while it changes phase, latent heat; one conversion (`ThermalPhase`) turns
  energy into temperature, latent heat and phase changes. What one cell gives,
  another takes, so an amount of fire, lava or ice can only do as much as it
  holds.
- **Latent heat.** Melting, freezing, boiling, condensing and hardening cost or
  return energy before the material changes. Amounts therefore matter: one ice
  cell cannot harden a lava pool and a little ice cannot freeze much water.
- **Exchange between neighbours, with caps.** After the material pass each cell
  takes a turn every fourth tick: it trades energy with its cardinal neighbours
  by the smaller conductivity and leaks to the surroundings. A tile at rest is
  not visited, and a tile turn has fixed limits on exchanges and phase changes,
  so the cost of a tick is bounded; work past a limit happens later. The pass
  draws no random numbers, which keeps results identical for every worker
  count.
- **Contact reactions are paid for.** Lava boiling water or lighting fuel, and
  flames boiling water, run on the material turn so that they stay fast and
  ordered, and the giver loses the energy they cost. Combustion (burning fuel
  and flames, including the flame lava raises into open air) and explosions are
  sources, so that fire can spread.
- **Ambient temperature by level.** A biome states its temperature and each
  32 x 32 tile takes the value at its centre, so a cold level freezes pools
  that touch ice and a hot one melts ice. Empty cells are at this temperature,
  so snapshots carry it for the hover label. It follows from the level or seed,
  so it is neither saved nor hashed.
- **What is saved.** Temperature, latent heat and the cell's turn count are
  cell state: they are in snapshots, digests and saves, and a save stores a
  cell only when it differs from its start state in its tile. Saves from other
  rules versions are rejected.

Contract: [Heat](docs/interfaces/materials-reactions.md#heat).

### Rendering and scheduling

- The host schedules fixed ticks with a monotonic clock and an accumulator,
  caps catch-up at four ticks per display callback, slows simulation time
  rather than skipping ticks, and resets the baseline on suspend/resume.
- The core publishes immutable, revisioned state at completed tick
  boundaries. The renderer may reuse or interpolate presentation-only state
  and upload changed regions; it can never change the authoritative grid. The
  snapshot contract covers ownership through GPU completion, full sync, chunk
  removal, and skipped revisions.
- A render frame never causes a simulation update, and display frequency
  cannot change tick results.
- UI, lighting, effects, and audio consume game state; they are not sources
  of physics.
- **Entity interpolation:** creatures, projectiles and the witch are drawn
  between the two newest ticks with the frame pair and alpha the follow camera moved with
  (`CameraController.entityInterpolation(for:)`; alpha 0 is the previous tick,
  1 the current one). `RenderGraph.execute(previousFrame:interpolationAlpha:)`
  blends the projectiles once before the passes (`EntityInterpolation.blend`);
  `RenderFrame.drawnCreatures(previous:alpha:)` and `drawnWitch(previous:alpha:)`
  blend the joints of the figures. All are pure functions of the pair and
  alpha: no previous frame or an alpha of 1 draws the current
  frame byte for byte. A creature matches its previous self by id and kind, a
  projectile by id and blueprint; a spawned entity draws at its current
  position and a removed one is not drawn. A jump of more than
  `teleportCells` (32) on either axis between the paired ticks draws at the
  current position; ids restart with a new level, so a reused id of the same
  kind within that distance can glide for at most one tick interval. Offsets
  round half away from zero; projectiles blend in Q8 before `.cell()`, so they
  land on whole cells, while the joints of a figure keep their place within a
  cell. A frame older than the
  camera's current one and scenario playback draw at their own tick
  positions. The light at the tip of the witch's wand follows the drawn witch.
  Everything else in the frame (facing, animation, hit flash, the other
  lights, debris, blast flash) comes from the current tick. A figure is
  decided once for its whole body, never per joint, so no joint can blend while
  another snaps: a root jump past `teleportCells`, a changed discontinuity
  counter of the witch, or a turn of any creature but a worm draws every joint at
  the current tick. The witch's rig only follows
  the character, so it stays out of digests and saves: it can change without a
  save version or a change to recorded digests.
- **Lighting model:** light falls on the world rather than glowing in the air.
  The composite multiplies the scene by `clamp(ambient + light, 0, 1)`
  (ambient `RenderLightSource.defaultAmbientLevel`, 0.15, carried by the
  frame's ambient light source and read with `RenderFrame.ambientLevel`; a
  frame without one composites with ambient 0), so a full white light shows a
  material at its own base colour, coloured light tints by multiplication, and
  nothing is pushed past
  its base colour; the HUD is drawn unlit on top. The wand in the witch's hand
  casts a small, dim blue light from its tip (`RenderLightSource.wandLight(of:)`)
  beside the white light around her, so it reads as a tint near the tip. The
  exit boundary marker
  (`ExitBandMarker`) is drawn after lighting and under the HUD with a fixed
  colour, so it stays bright in the dark without adding a light source. On
  the Metal path the composite's alpha says how a pixel is lit: 255 lit, 0
  unlit (`ExitBandMarker.unlitAlpha`, the marker's dashes); the CPU composite
  lights the scene before drawing the marker and keeps alpha 255. Light
  enters materials, and
  translucent ones colour it. `MaterialOptics` holds every per-material optical
  value, declared per material in `MaterialPresentation` and all
  presentation-only: a penetration depth (rock and other dense
  solids 1 cell, loose powders 1.5 and ash 2, ice and crystal 3, liquids 4 to
  8; air, fire, and steam do not dim) and a per-cell RGB transmission `T`. `T`
  is hue only, with its largest channel exactly 1, so all dimming stays in the
  depth; air, fire, rock, sanctuary wall, gold, pitch, sand, gunpowder,
  corpse, bone, and ash have `T = (1, 1, 1)`, and every other material tints.
  A ray accumulates the
  effective depth `D = sum(path / depth)` and, per channel, the optical depth
  `τ = sum(path × σ)` with absorption `σ = -ln T`, over the cells it crosses
  (the lit cell included, the light's own cell not), and transmits
  `1 / (1 + D^2) × exp(-τ)`. All channels are cut to 0 when `1 / (1 + D^2)`
  falls below 0.001 (about 31.6 cells of rock), so a wall's face and first
  cells are lit and thick walls still shadow fully. Each light is a disc of
  radius `shadowSoftness` (1.5 cells for every built light); its transmission
  is the RGB average over a fixed 4-ray Vogel disc, so penumbrae widen with
  softness and with distance from the occluder, with no randomness. Ray work
  grows linearly with the sample count, which is 4; the measured cost of 8, 6,
  and 4 rays is in "Lighting pass baseline", and counts below 4 are
  unmeasured. Water also glints. On a surface texel, a water cell that shares
  an edge with a clear cell (air, fire, or steam), each light adds the light
  arriving there (colour, intensity, falloff, and shadow transmission) times
  `strength × R × tint`, where `R = r0 + (1 - r0)(1 - cos θ)^5` is Schlick
  reflectance, `r0` follows from the refractive index 1.33 (about 0.020), the
  tint is (0.3, 0.5, 1.0), the strength is `LightingPass.glintStrength` (1),
  and θ is the angle between the surface normal and the direction to the
  light; a light behind the surface adds nothing. The glint is therefore faint
  under an overhead light and grows toward grazing angles. The normal is the
  sum of the directions to the clear cells among the 8 neighbours (weight 2
  across an edge, 1 across a corner). A cell on the mask border, beside an
  unknown cell, or with a zero normal does not glint. `LightingPass.lightMasks`
  finds surfaces and normals on the CPU in the same pass as the attenuation
  mask and writes them to `LightGlintMask` as `(normal x, normal y, material,
  flags)`, all exact in half precision, which the kernel reads once per texel
  from a second `rgba16Float` texture. The surface rule thus exists once, in Swift,
  so the two paths cannot disagree on it. The kernel could not apply it from
  the attenuation mask alone, which does not tell clear cells from unknown
  ones and has no free channel for a material, and it would cost nine reads a
  texel instead of one. The Metal kernel and the CPU light map (headless
  captures, tests, and the Metal fallback) share the packed lights, both
  masks, the constants, and the light tile lists. The attenuation mask
  (`LightAttenuationMask`) holds `1 / depth` and `σ` for R, G, and B per
  light-map texel: `SIMD4<Float>` on the CPU, and one `rgba16Float` texture
  (8 bytes per texel) on the GPU, which the app and the parity test fill
  through the same upload and the kernel reads once per ray step. The only
  per-material values in the shader source are the glint's `r0` and tint, a
  table indexed by the material in the glint texel. Lights are culled
  per 16 × 16 texel tile: `LightTileLists`, built serially on the CPU each
  frame, lists in buffer order every light whose clamped outer-radius box
  (`floor(p - 2r)` to `ceil(p + 2r)`) overlaps the tile. The CPU light map and
  the kernel walk only their tile's list and keep the per-texel distance test,
  so culling changes no texel: tests compare the light map over tile lists
  with every light in every tile byte for byte, on the CPU and on the GPU.
  Glowing cells stay readable in the dark through a self-light floor: the
  texel of every emitting cell (`FixturePixels.emissiveLight` is non-nil: fire,
  lava, magic liquid, burning pitch and oil) is `max(clamp(light, 0, 1), 0.5)`
  per RGB channel, alpha 255, so at ambient 0.15 it composites to at least 65 %
  of its base colour and never above it. `LightingPass.selfLightFloor` (0.5,
  byte 128) is its only definition. The floor comes from the snapshot's cells,
  not from the light list, so merging or dropping emitter lights never removes
  it: `lightMasks` sets bit 1 of the glint texel's flags for every known
  emitting cell (bit 0 is the glint surface; border texels included, unknown
  cells excluded), and the CPU map and the kernel apply the floor after the
  light sum. Empty air, cold pitch and oil, debris, projectiles and the blast
  flash get no floor. In the figures of the witch and the creatures only the
  glowing pixels get it, when the figure is drawn over the lit cells. The
  kernel runs in threadgroups 16 texels wide whose height divides 16, so each
  threadgroup lies inside one tile and walks one list. Lists take
  `4E + 4(T + 1)` bytes for `E` entries and `T` tiles, with `E` at most lights
  × tiles; measured sizes are in "Lighting pass baseline". The Metal source
  (`LightingShaderSource`, with the constants interpolated from
  `LightingPass` and the tile size from `LightTileLists`) is compiled by the
  app and by the parity test, which runs that kernel against the CPU map.
- **Snapshot ownership (host-side):** The simulation worker thread owns the
  authoritative run and advances it at fixed ticks. Each tick produces
  an immutable `SnapshotBundle` (containing `SimulationSnapshot`,
  session-only state, and worker telemetry) published via a lock-protected
  double buffer (`DoubleBuffer<SnapshotBundle>`). `SnapshotPublisher`
  (`AppleHost/SnapshotPublisher.swift`) is the one place that builds and
  publishes these bundles, for a Cave Run, a streamed run and the sandbox. The
  worker calls it on its own thread; it takes the run by value, leaves it
  unchanged and keeps no copy of it. The main thread copies the
  front buffer under a briefly shared lock and never waits for a tick to
  complete; the renderer consumes that snapshot copy to drive `MetalRenderer`
  draw calls. **The renderer never mutates the authoritative grid** —
  `SimulationSnapshot` is a value type with `Sendable` chunks. Core simulation
  state (including creatures) is produced by the worker and shipped in the
  bundle; only presentation-only state (HUD, world map, particles) is derived
  on the main thread from the immutable snapshot. World-mutating commands
  flow from main to worker through a tick-indexed command queue
  (`InputSlot` / `TickCommandQueue`), applied in FIFO order before each
  `CaveRun.advance`. The main thread also supplies the viewport
  (`SimulationWorker.writeViewport`) which bounds `activeChunks` and thus
  determines which regions advance — this is a deliberate simulation input, not
  a renderer mutation. This ensures a single simulation owner, deterministic
  tick order, and that the renderer itself never mutates state.
- **Simulation copies are independent values:** A copy shares chunk storage
  and the snapshot cache until its first advance or cell write, when it takes
  its own chunk storage and an empty snapshot cache. Draining dirty or removed
  chunks changes only the value's own sets. Reading `snapshot` on an unmutated
  copy may refresh the shared cache; every build checks it against the live
  chunks, so this never changes what another copy publishes. A value and its
  unmutated copies must stay on one thread or isolation domain (`Simulation` is
  not `Sendable`). Why: a copied `CaveRun` must not change the other copy's
  results, and the tick must not pay for the copy. The first mutation replaces
  the whole chunk table (each chunk sharing its cell buffers until either side
  writes) rather than checking uniqueness per chunk, so writes inside
  `advance()` do no chunk-storage uniqueness checks. A host that holds its run
  in more than one place pays that copy on every tick: `storageCopyCount` makes
  it visible, and a value that is never copied keeps it at zero. The simulation
  worker therefore steps its run in place, so a Cave Run tick that throws keeps
  the effects already applied that tick, as the streamed step does
  (`Simulation.advance` throws only before it mutates). Copies of a streamed
  world also share its pregenerator, which affects timing only, never results.

### Camera clamp and safe area

A window's title bar, a notch and a home indicator cover part of the
drawable, and a camera clamped exactly to the world would leave the world's
top row, or an edge column, under that chrome. So the renderer's clamp lets
the view run past a world edge by the chrome's size, and the edge row can
scroll into the clear part of the screen.

- **The inset.** `FixtureViewport` takes `safeAreaInsets` in drawable pixels
  (top, left, bottom, right). Per edge, the inset counts only past the
  letterbox margin (the margin is already clear of the world), is converted to
  whole cells at the viewport's scale, and is rounded up, ignoring
  floating-point noise of 1e-6 cell. It is capped so at least one world row or
  column stays visible. The center range of the world-bounds clamp widens by
  that many cells on that edge (world y points up, so the top inset raises the
  upper center limit). Without world bounds, or on an axis where the world is
  smaller than the view and the center is pinned to the midpoint, insets do
  nothing.
- **Only the clamp changes.** The scale, the 427-cell long edge,
  `LightingPass`'s projection and the HUD layout do not depend on the inset,
  so lighting and the HUD frame the same cells as before; the band is extra
  rows or columns of the same view.
- **One viewport per frame.** The renderer builds the viewport once and hands
  the same one to input, so pointer mapping matches what is drawn. A pointer in
  the band, which lies outside the world bounds, maps to no cell.
- **Who passes an inset.** `MetalRenderer.worldViewport` passes the view's
  real safe area (points times the backing scale) for runs. Scenario playback
  passes zero so that the app matches the headless render and
  `CaptureComparison`: a scenario whose fixed camera is clamped at the world's
  top still sits under the title bar, deliberately. Every simulation-side
  caller (worker residency, the streamed run's focus, `GameModel`'s active
  chunks, `RenderFrameBuilder`, the streamed world map's reveal, benchmarks,
  capture tools) keeps the default zero inset, so simulation, replay and
  residency do not depend on the window's chrome.
- **The band.** It renders as the lit biome background (in a streamed run the
  top resident band's style, by the background's clamp outside the resident
  span), not as unloaded chunks:
  `UnloadedChunkFill.unloadedChunks(viewport:worldBounds:residentChunks:)`
  clips the unloaded-chunk fill to the world bounds, so the rows above a
  streamed world are never painted as unloaded.
- **Inset changes.** The camera moves by the change in whole rows or columns
  when the inset changes (full-screen toggle, rotation, the first frame with
  the real insets). The jump is accepted: it happens at a discrete window
  event, only while the view is at an edge.
- **Rejected: drawing the world inside the safe area.** Shrinking the drawn
  region would ripple through the scale, the rasterizer, the lighting
  projection, the HUD and input, and make the visible cell count depend on the
  window's chrome. Widening only the clamp keeps all of them as they are.

### Light tint perceptibility candidates

Submerged sand's light is bluer than the dry bed's by a factor of about 1.1,
which reads as darker olive-brown rather than blue. This section measures, in
the CPU composite, which candidate change raises the difference in colour
between dry and submerged sand, after matching their lightness, past a
just-noticeable threshold. Passing it does not mean the sand reads blue (see
the recommendation). None of them ships: each is modelled in
`Tests/SandboxScenariosTests/LightTintPerceptibilityTests.swift`
(`swift test -c release --filter LightTintPerceptibilityTests`).

**Method.** The CPU composite stands in for the app. The layouts are
`light-through-liquids` with sand or rock (`solid`) beds, the pool 5, 11 or 15
cells deep, run for 120 ticks; the patches are 8 cells of the dry bed (x 8 to
15) and of the submerged bed (x 64 to 71) on row 13. Patch values are the
composite bytes over 255. The dry patch is their linear-light mean. The
submerged patch is matched in lightness by finding the scale `s` with
`mean Y(decode(s × e)) = Y_dry` over its encoded pixels `e`, which inverts the
composite's multiply in encoded space, and then taking its linear mean. Both go
to sRGB D65 Lab and are compared with CIEDE2000. Scaling linear luminance
instead is rejected: because of the sRGB offset and linear toe it leaves a hue
residue in a patch the composite only darkened. On a sand patch darkened by
0.26 it scores 2.621, against 0.536 for the encoded-space match, which is byte
rounding (`LIGHT_TINT_METHOD_CHECK`). `da` and `db` are submerged minus dry
after matching: negative `db` is less yellow (bluer), negative `da` greener.
`gain` is the submerged over the dry blue/red light factor. Each row has a
control with the same setting and water `T = (1, 1, 1)` (depth dimming kept,
absorption removed), which measures the noise from byte rounding and from the
two beds' palette mix.

**Threshold.** A difference of 2.3. A setting reaches it when the sand bed under
11 cells has `dE00 >= 2.3` and `control dE00 <= 1.15`.

**Candidates.** Ambient is 0.15 except in (d); `F` is the light factor per
channel, `clamp(ambient × A + light, 0, 1)`, with `A = 1` except in (a).

- **(a) column:** `A` is the product of `T` over every cell above the sample up
  to the world top (water (0.981, 0.989, 1.000)). It is hue only, with no depth
  dimming.
- **(c) light-chroma gain:** with `m` the mean of the three `F`, each becomes
  `clamp(m + k × (F - m), 0, 1)`, for k of 2, 4 and 8. It is the identity for
  neutral light, so its control differs from the baseline control only by
  rounding.
- **(d) ambient level:** 0.25, 0.35 or 0.50.
- **(b) stronger water T:** `σR = -ln(r) / 15` and `σG` keeps the shipped ratio
  of green to red absorption (about 0.5766), `σB = 0`, so red over blue
  transmits `r` at 15 cells. r = 0.75 is the shipped water.

Each depth column holds `dE00 / da / db / gain / control dE00 / sat`, where
`sat` is 1 when a composite clamp binds at any sample. The last column says, by
construction, whether a scene without translucent material stays byte-identical.

| setting | receiver | depth 5 | depth 11 | depth 15 | identical without translucent |
|---|---|---|---|---|---|
| baseline ambient=0.15 | sand | 1.381 / -1.396 / -2.015 / 1.0743 / 0.178 / 0 | 1.815 / -1.799 / -2.673 / 1.0989 / 0.090 / 0 | 2.055 / -2.230 / -2.399 / 1.0950 / 0.192 / 0 | yes |
| baseline ambient=0.15 | rock | 1.203 / -0.019 / -1.555 / 1.0579 / 0.054 / 0 | 1.972 / +0.319 / -2.542 / 1.0860 / 0.180 / 0 | 2.005 / +0.370 / -2.569 / 1.0850 / 0.068 / 0 | yes |
| (a) column | sand | 2.510 / -2.666 / -3.025 / 1.1197 / 0.178 / 0 | 5.192 / -4.976 / -6.659 / 1.2656 / 0.090 / 0 | 6.906 / -6.371 / -8.662 / 1.3534 / 0.192 / 0 | yes |
| (a) column | rock | 2.228 / -0.030 / -2.950 / 1.1138 / 0.054 / 0 | 5.056 / +0.899 / -7.042 / 1.2648 / 0.180 / 0 | 6.512 / +1.443 / -9.352 / 1.3624 / 0.068 / 0 | yes |
| (c) k=2 | sand | 3.294 / -3.403 / -4.044 / 1.1610 / 0.178 / 0 | 4.267 / -4.057 / -5.840 / 1.2273 / 0.090 / 0 | 3.899 / -3.721 / -5.414 / 1.2075 / 0.192 / 0 | no |
| (c) k=2 | rock | 2.816 / +0.417 / -3.722 / 1.1315 / 0.054 / 0 | 3.896 / +0.778 / -5.222 / 1.1828 / 0.180 / 0 | 4.209 / +1.057 / -5.582 / 1.1889 / 0.068 / 0 | no |
| (c) k=4 | sand | 6.876 / -6.489 / -8.317 / 1.3439 / 0.178 / 0 | 9.743 / -8.358 / -12.045 / 1.5077 / 0.090 / 0 | 8.898 / -7.700 / -11.226 / 1.4658 / 0.192 / 0 | no |
| (c) k=4 | rock | 5.375 / +1.228 / -7.443 / 1.2700 / 0.054 / 0 | 7.412 / +1.834 / -10.869 / 1.4311 / 0.180 / 0 | 7.320 / +2.074 / -10.571 / 1.4000 / 0.068 / 0 | no |
| (c) k=8 | sand | 15.457 / -12.730 / -17.525 / 1.8316 / 0.178 / 0 | 21.064 / -15.442 / -25.823 / 2.3448 / 0.090 / 0 | 19.639 / -14.216 / -24.073 / 2.1892 / 0.192 / 0 | no |
| (c) k=8 | rock | 9.072 / +2.276 / -14.066 / 1.6287 / 0.054 / 0 | 11.976 / +4.591 / -20.349 / 2.0405 / 0.180 / 0 | 12.562 / +6.239 / -21.421 / 1.9718 / 0.068 / 0 | no |
| (d) ambient=0.25 | sand | 1.233 / -1.406 / -1.710 / 1.0581 / 0.210 / 0 | 1.689 / -1.943 / -2.208 / 1.0771 / 0.198 / 0 | 1.467 / -1.655 / -2.062 / 1.0698 / 0.152 / 0 | no |
| (d) ambient=0.25 | rock | 1.001 / -0.229 / -1.252 / 1.0464 / 0.246 / 0 | 1.335 / -0.228 / -1.727 / 1.0626 / 0.231 / 0 | 1.434 / +0.116 / -1.926 / 1.0587 / 0.278 / 0 | no |
| (d) ambient=0.35 | sand | 1.142 / -1.395 / -1.558 / 1.0486 / 0.024 / 0 | 1.103 / -1.216 / -1.947 / 1.0561 / 0.042 / 0 | 1.082 / -1.271 / -1.673 / 1.0504 / 0.100 / 0 | no |
| (d) ambient=0.35 | rock | 0.932 / -0.082 / -1.265 / 1.0377 / 0.118 / 0 | 1.097 / -0.060 / -1.504 / 1.0440 / 0.174 / 0 | 1.222 / +0.325 / -1.600 / 1.0372 / 0.332 / 0 | no |
| (d) ambient=0.50 | sand | 1.073 / -1.412 / -1.452 / 1.0401 / 0.024 / 0 | 1.049 / -1.341 / -1.614 / 1.0433 / 0.034 / 0 | 0.796 / -0.960 / -1.464 / 1.0373 / 0.051 / 0 | no |
| (d) ambient=0.50 | rock | 0.948 / +0.082 / -1.346 / 1.0310 / 0.180 / 0 | 1.137 / +0.164 / -1.607 / 1.0360 / 0.225 / 0 | 1.049 / +0.172 / -1.473 / 1.0323 / 0.289 / 0 | no |
| (b) RB15=0.75 | sand | 1.381 / -1.396 / -2.015 / 1.0743 / 0.178 / 0 | 1.815 / -1.799 / -2.673 / 1.0989 / 0.090 / 0 | 2.055 / -2.230 / -2.399 / 1.0950 / 0.192 / 0 | yes |
| (b) RB15=0.75 | rock | 1.203 / -0.019 / -1.555 / 1.0579 / 0.054 / 0 | 1.972 / +0.319 / -2.542 / 1.0860 / 0.180 / 0 | 2.005 / +0.370 / -2.569 / 1.0850 / 0.068 / 0 | yes |
| (b) RB15=0.60 | sand | 2.420 / -2.375 / -3.494 / 1.1307 / 0.178 / 0 | 3.020 / -2.747 / -4.713 / 1.1733 / 0.090 / 0 | 2.781 / -2.640 / -4.147 / 1.1542 / 0.192 / 0 | yes |
| (b) RB15=0.60 | rock | 2.255 / -0.104 / -2.980 / 1.1180 / 0.054 / 0 | 3.967 / +1.029 / -5.205 / 1.1719 / 0.180 / 0 | 3.446 / +0.737 / -4.540 / 1.1541 / 0.068 / 0 | yes |
| (b) RB15=0.45 | sand | 4.228 / -4.165 / -5.437 / 1.2143 / 0.178 / 0 | 4.869 / -4.287 / -7.199 / 1.2728 / 0.090 / 0 | 3.866 / -3.284 / -6.241 / 1.2280 / 0.192 / 0 | yes |
| (b) RB15=0.45 | rock | 3.804 / +0.530 / -5.168 / 1.1902 / 0.054 / 0 | 5.405 / +1.728 / -7.196 / 1.2347 / 0.180 / 0 | 4.888 / +1.525 / -6.425 / 1.2080 / 0.068 / 0 | yes |
| (b) RB15=0.30 | sand | 6.042 / -5.316 / -8.449 / 1.3289 / 0.178 / 0 | 5.859 / -4.203 / -9.939 / 1.3612 / 0.090 / 0 | 4.596 / -2.998 / -8.593 / 1.2985 / 0.192 / 0 | yes |
| (b) RB15=0.30 | rock | 5.560 / +1.093 / -7.818 / 1.2946 / 0.054 / 0 | 7.042 / +2.401 / -9.814 / 1.3383 / 0.180 / 0 | 6.352 / +2.306 / -8.523 / 1.2760 / 0.068 / 0 | yes |

| layout | water path (cells) | shadow | spill |
|---|---|---|---|
| sand, depth 5 | 6.60 | 0 | 0 |
| sand, depth 11 | 14.52 | 0 | 0 |
| sand, depth 15 | 19.79 | 0 | 0 |
| rock, depth 5 | 6.60 | 0 | 0 |
| rock, depth 11 | 14.52 | 0 | 0 |
| rock, depth 15 | 19.79 | 0 | 0 |

**Recommendation:** `baseline_dE00=1.815; recommend candidate=a setting=column`.
The baseline does not reach the threshold under 11 cells (`dE00` 1.815, `db`
-2.673). Tinting the ambient by the column above does (5.192, `db` -6.659,
`da` -4.976: bluer and greener than the dry bed), and it leaves scenes without
translucent material identical. How far up the column counts when something
opaque lies above the water is not measured: the pool has open air over it.
Judged by eye on the lightness-matched sand patches at 11 cells, (a) reads
olive and (c) at k=8 grey-green, and no option looks plainly blue, even where
`dE00` passes 2.3. At the composite's real brightness (a) is hard to tell from
shipping. (c) at k=4 and 8 also deepens the water's own blue and turns the wall
at the pool's right edge orange-brown.

**Limits of the measurement.**

- The CPU composite is a proxy, unverified in the app for any candidate: the
  app measures a gain of 1.064 where the CPU composite gives 1.099, and the
  drawable's colour space and display adaptation are not modelled.
- 2.3 is the just-noticeable difference of CIE76. CIEDE2000 values are often
  smaller for the same pair, so the threshold is on the strict side.
- Lightness matching removes the darkening on purpose. The submerged bed is far
  darker than the dry one (baseline L* 18.43 against 51.02 under 11 cells; 16.58
  with (a)), and how readable a hue is at that lightness is not measured.
- `dE00` has no direction; `da` and `db` carry it.
- Depth is vertical. The player's light crosses the pool diagonally, so the
  path through water is longer (table above).
- Under (b), (c) and (d), `dE00` does not always grow with depth. The likely
  cause, not measured, is that less of the player's light arrives, so the
  neutral ambient makes up more of what lights the bed.

### Platform and lifecycle

- Keyboard/mouse and touch map to shared gameplay commands. Design for safe
  areas, rotation, interruption, and varying display rates; do not require
  mouse precision on touch.
- Leaving active pauses a run on the playing screen: the app or its window
  ceasing to be the active one shows the pause menu, and coming back does not
  resume it. Every other screen stays as it is, the event saves nothing and no
  setting turns it off.
- Saves are versioned representations of authoritative state, seed, and
  progression, written atomically with explicit failure handling.
- **A Cave Run save ends in a checksum of its own bytes:** format 11 closes the
  file with FNV-1a 64 over every preceding byte, checked before any content is
  parsed, because the stored digest covers the simulation only and a damaged
  inventory, perk or pickup byte could otherwise load as a different run. It
  detects accidents, not forgery. Files of every other run format are refused,
  not migrated. See
  [save format](docs/interfaces/save-format.md#version-11-canonical-run-format).
- **Dying deletes the run's saves.** A run's identity (an optional UUID) lives
  only in the slot's JSON sidecar (`runIdentity`, omitted when nil), outside
  the NRSV/NRSW payload, so same-seed runs still encode byte-identically and
  the identity needs no save format of its own. The simulation worker mints a fresh identity on a
  new run, a daily run and a Cave restart, keeps it across saves, loads and
  level transitions (next level, sanctuary, shop and wand), and stamps it into
  each save's sidecar. At death the worker deletes every occupied slot whose
  sidecar identity equals the run's, plus the known corrupted slots of that
  run. A run without an identity (a save from before identities) is its own
  run: death deletes only the slots this session loaded or saved it to,
  because nil never matches nil, and unknown identity-less slots are never
  deleted. A failed delete shows on the
  title screen's and pause menu's status line (not the death screen), is not
  retried, and may leave the save loadable (when removing the data file
  fails). Loading alone and Save & Quit alone never delete anything.
- GamePresentation hosts `RunRequestGate`, `RunSavePreparation`,
  `RunLoadFailureKind`, `CorruptedSlotMarks`, `RunSaveLedger` and
  `RunSaveDeletion` (the host's save/load request and death-deletion flow)
  solely so that logic is reachable from `swift test`, not because it is
  HUD logic.
- Keep renderer resources, world memory, and background behavior bounded for
  iOS, and measure on physical devices before claiming device performance.
- **Headless mode is the real app without a screen.** Unattended agents need
  to drive the game and prove what it shows without taking the user's focus,
  input, or saves, and while the screen may be locked. `--headless` therefore
  hosts the real `HostView` in a window that is never ordered in, redirects the
  renderer's frame target to an offscreen texture, and hands synthesized events
  to the same view handlers and key monitor a player reaches, on an isolated
  model. A separate test harness or renderer would prove only itself, and
  desktop automation needs the screen. The price is a macOS-only surface that
  runs live (not tick-deterministic) and needs a logged-in GUI session.
  Contract: [host and input](docs/interfaces/host-and-input.md#headless-mode-macos).

### Sandbox scenarios

A seeded cave run rarely reaches the one interaction a change is about, so
visible changes are demonstrated with purpose-built, time-boxed showcase
scenarios instead.

- **Model.** The `SandboxScenarios` library depends only on `SimulationCore`
  (no Foundation, UI, Metal, audio, or clock). A `SandboxScenario` is data: id,
  caption title, one-line summary, `durationTicks` (1...18000, required by
  type, never clamped) with a one-line rationale beside it, world size, seed,
  an authored layout (material rectangles, player, creatures, wand spells and
  optional wand parts: a core, a grip and an emitter in that order, assembled
  over the spell wand; any other set fails validation with
  `SandboxError.invalidWandParts`), tick-indexed scripted inputs (move, jump,
  hold or release levitation, cast toward an aim cell, start the wand's cast
  sequence (`castWand`), paint a rectangle, place a painted blast), and a fixed
  camera. `SandboxCatalog.all` lists every scenario;
  each lives in its own file in `Sources/SandboxScenarios/Scenarios/`, so a
  new scenario is one file and one catalog line.
- **Run kinds.** A scenario has one of two run kinds, `SandboxRunKind`. A
  Cave Run scenario carries an authored world (size, layout, fixed camera). A
  streamed scenario carries a seed, a start (`.spawnPad`) and a camera size
  (`cameraLongEdgeCells`) instead: it plays on the generated streamed world,
  steered by `move`, `jump` and `levitate` inputs only, and its camera follows
  the character. `SandboxCatalog.appPlayable` is the catalog's Cave Run
  scenarios in catalog order; the app's sandbox list shows exactly those,
  because the app's worker plays Cave Runs only. Handing a streamed scenario to
  `SandboxRunner` (or a Cave Run to `StreamedSandboxRunner`) fails with
  `SandboxError.wrongRunKind`.
- **Two runners.** Decision: one runner type per run kind. The two runs share
  almost nothing (an authored fixed world stamped once versus a streamed world
  that installs chunks around a moving focus, a wand and spell commands versus
  character steering), so a single runner would be a switch over every member.
  `SandboxRunner` stays cave-only and byte-for-byte what the app plays;
  `StreamedSandboxRunner` is the streamed counterpart with the same
  `step()`/`isFinished` shape, used by the headless render only. Tradeoff: two
  runners to keep in the same stepping order; the shared surface
  (`SandboxScenario.endStateFingerprint(streamedResidency:)` and the render
  entry) is the one
  place that picks the runner by run kind.
- **Validation is fail-closed.** `validate()` reports the first violation in
  field order as a `SandboxError` (bad or duplicate id, empty or multi-line
  text, duration out of range, anything outside the world, unknown spell,
  input outside the time box, a tick painting more cells than the
  simulation's per-tick command budget, bad camera). The runner, the renderer,
  and `--list-scenarios` validate before doing anything.
- **Runner.** `SandboxRunner` plays a Cave Run scenario. It builds the world with `CaveRun.authored` (world
  x 0..<width, y 0..<height, stamped at tick 1, no generated content, and a
  one-cell indestructible `.sanctuaryWall` ring on the edge, so paint, digging
  and explosions cannot open the world edge) and steps one tick at a time: the
  tick's actions in declaration order (a `cast` or `castWand` is skipped while
  the player's attack is blocked, `CaveRun.playerAttackBlocked`: frozen),
  then the wand controller ticks and
  fires its `PendingCast`s as the game worker does (an idle wand fires none),
  then one `CaveRun.advance` over the whole world. It has no randomness of
  its own, so a scenario replays to the same digest on the same build; a test
  runs every catalog scenario twice and another asserts each scenario's
  advertised interaction inside its time box.
  `StreamedSandboxRunner` plays a streamed scenario: it builds a `StreamedRun`
  from the scenario's seed and start, and per tick applies the tick's `move`,
  `jump`, `levitate` and `cast` actions in declaration order (a cast fires a
  flying spell from the character's body center while it lives; any other
  action is `SandboxError.actionNotSupportedInStreamedRun`), then advances the
  streamed run once, which moves the character, ticks the world, streams the
  chunks its residency source ranks for the new focus and steps the creatures. The source is a
  `SimulationCore` `StreamedRunResidencySource` the caller passes in (the
  render, the fingerprint and the tests pass a fresh `StreamedRunCamera`, the
  app's residency), so the library streams by the camera's chunk priorities
  without importing `GamePresentation`.
  Its only randomness is the world generator's seed, so
  it too replays to the same state on the same build.
- **Headless render.** `CaptureComparison --scenario <id> --out <path.mp4>`
  renders the current build only (no `--ref`, no checkout): one frame per two
  ticks at 30 fps, the title as a caption band, creatures, projectiles, and
  debris drawn (a streamed scenario's frames are projected around the
  character, the camera following it, with chunks not yet resident filled as
  the app fills them, and the app's `HudBar` draws its readout, the biome name
  or `Sanctuary` above `Depth <n>`, under the caption through `HeadlessHUD`),
  frames streamed to ffmpeg one at a time and the output
  replaced only after a clean encode; `--frames <list>` also writes the chosen
  video frames as PNG files beside the MP4. A video is lit over ambient 0.5
  unless the scenario sets `videoAmbient: .game`, the game's own level
  (`RenderLightSource.defaultAmbientLevel`, 0.15). `scripts/showcase-videos.sh`
  renders the scenarios a commit range touched or whose fingerprint it moved, at
  most three.
  `NOIRPX_FFMPEG` is the render's test seam for ffmpeg; the script's tests stub
  `swift` and `ffmpeg` on `PATH`, and the script has no binary override.
- **End-state fingerprints.** `SandboxRunner.fingerprint` is 16 hex digits
  over `CaveRun.sessionDigest` plus the player, run counters, and projectiles;
  `StreamedSandboxRunner.fingerprint` is 16 hex digits over the last step's
  snapshot digest, the character position, the world tick, the health, and
  the outcome.
  `SandboxScenario.endStateFingerprint(streamedResidency:)` plays the scenario
  to the end of its
  time box on the runner of its run kind and returns that runner's value.
  `Tests/ScenarioFingerprints/<id>.txt` commits each scenario's value after its
  last tick, and a test fails when one is stale, so a diff of those files names
  the scenarios whose outcome a change moved without running the old version.
  Only then is the old version built and rendered, for a before/after video.
  One file per scenario keeps goals that move different scenarios from
  conflicting. Tradeoff: only the end state is compared, so a change that
  affects intermediate ticks or drawing alone moves no fingerprint.
- **In-app player.** The title screen's Sandbox button opens a scenario list
  (`SandboxCatalog.appPlayable`, entry `i` plays list index `i`, paged to the
  canvas: Prev/Next and a page label appear only when one page does not fit
  the catalog). A scenario plays from tick 0 at the same 60 Hz tick rate as a
  run, framed by the scenario's own camera (center and `longEdgeCells`), with
  an opaque black control panel in the top-left corner of the safe area
  holding the title, Restart, Title, and the runner error if there is one.
  Decision: the panel is only as large as its rows plus padding (one row of
  fitted title, Restart, Title, and "Finished" when they fit; at most 45% of
  a landscape canvas's width), not a full-width band, so the world keeps the
  headless render's framing and no scenario content sits under the panel (a
  test checks every app-playable scenario at 2556x1456 and 1280x720). It is opaque
  so its text stays legible over whatever the scenario shows beneath it. A
  scenario script ends, so playback HOLDS on the
  final tick once `durationTicks` have run: the panel shows "Finished" and
  the world stays on screen until Restart (button or `R`) replays it from tick
  0. Title (button) or `Esc` returns to the title screen; `Esc` on the list
  does the same. The macOS `R` key restarts the scenario on playback and does
  nothing on the list; iOS has the two buttons only.
- **Worker sandbox mode.** `SimulationWorker` takes `.startSandbox(scenario)`
  and `.endSandbox` commands. While a scenario is installed the worker is in
  sandbox mode, exclusive with cave-run and streamed-run modes (`caveRun`,
  `streamedRun`, and the wand controller are nil, and any run start, accepted
  load, or `.endSandbox` drops the runner; a refused load leaves it
  installed). Only `SandboxRunner.step()` advances it, at most one step per
  elapsed tick and never past `durationTicks`, and publishes a bundle after
  each. Input commands, the viewport, and active chunks never reach it, so the
  run's digest after N ticks equals the headless runner's after N ticks; a
  test compares both for every app-playable scenario. A runner that fails to build
  publishes an empty bundle, and one whose step throws holds its last tick;
  both report through `onSandboxFailed` and the playback panel shows the error.
  Details are in [host-and-input](docs/interfaces/host-and-input.md).
- **Isolation.** Scenario play is a side room, not a run: it has no save slots
  (save, load, and Continue are untouched), no daily best, session best, or
  material discovery, no world map, no pause, and no change to the title seed
  or the pending run modifiers (opening the list only closes an open seed
  entry). Pointer and keyboard
  gameplay input (paint, cast, move, flasks, wand, crafting) is ignored on the
  sandbox screens, and a sandbox scenario cannot die into a death summary.
  The cave run that was in progress when the player left it for the title
  screen is gone (as it already is after Quit to Menu), but the run session's
  seed is kept, so New Run and Restart behave as before.
- **Rendering.** The renderer frames playback from the scenario camera
  (`MetalRenderer.worldViewport`, the same `FixtureViewport` the headless
  render builds), with no follow, shake, or zoom, and never reports that
  viewport to the model or worker. It keeps one chunk atlas for the whole
  generation and, as sandbox ticks arrive, re-rasterizes every visible chunk
  (no incremental snapshot is used, because bundles the renderer skips carry
  dirty chunks it would never see); a held tick leaves the atlas alone.
- **Decision: hold, not loop.** Playback stops on the final tick instead of
  restarting by itself. A loop would hide the scenario's end (the state the
  scenario was written to reach), make restart implicit, and replay a scripted
  run indefinitely; holding costs an explicit Restart to see it again, which
  the player controls. **Decision: worker mode, not a second worker or
  main-thread stepping.** Reusing `SimulationWorker` keeps one thread that
  owns simulation state and one double buffer for the renderer, and the
  existing pause and command machinery; a second worker would duplicate
  the thread, buffer, and ownership rules, and stepping on the main thread
  would put scenario ticks on the frame path (and fall back to the same
  catch-up issues). The cost is that the worker has two exclusive modes and
  the leave and start sequences (`.endSandbox` before leaving, a run start
  dropping the runner) must keep them from overlapping.
- **Rule for goal passes.** AGENTS.md requires a showcase scenario for visible
  or behavioral changes, with the rendered MP4 in the QA evidence.
- **One scenario model.** `SandboxScenario` is the only scenario abstraction:
  scenarios are data, so they can be validated, listed and time-boxed.

### Toolchain

Xcode 27.2, Swift 6.4.2 (tools 6.2 manifest), macOS 15+ and iOS 18+; the app
uses Swift 5 language mode. A local Swift package supplies `SimulationCore`
and `GamePresentation`; a shared multiplatform Xcode app target hosts them. No
external dependencies. Add a dependency, platform requirement, or generated
asset only for a demonstrated need, and record the decision here.

Every Swift warning is an error: `treatAllWarnings(as: .error)` on every
package target (the reason for the 6.2 manifest) and project-level
`SWIFT_TREAT_WARNINGS_AS_ERRORS` in Debug and Release. An incremental build
repeats a warning only for the files it recompiles, so a warning that is not
fatal scrolls past once and is lost; as an error it stops every build until it
is fixed, checks' incremental builds included, with no cold rebuild needed to
see it. Linker and build-tool warnings are not fatal: `scripts/checks.sh`
checks them in its build logs against `Tests/WarningBaseline.txt` (README.md,
"Build and test"). Making linker warnings fatal (`-Xlinker -fatal_warnings`)
is a follow-up.

Debug builds compile the app and its test target, `SimulationCore`, and
`GamePresentation` with `-O -assert-config Debug` (project-level
`SWIFT_OPTIMIZATION_LEVEL` and `OTHER_SWIFT_FLAGS`, and a Debug-only
`unsafeFlags` setting in `Package.swift`, which limits the package to root or
local use). At `-Onone` the per-cell simulation loops, snapshot publishing,
and CPU rasterization are dominated by unspecialized generics,
protocol-witness iteration, per-cell closure thunks, and retain/release: a
Debug cave run measured 1.3 FPS, against 35-60 FPS with `-O` and about 53 FPS
in Release (seed 4, M3, machine shared with other builds, so runs vary with
load). `-assert-config Debug` keeps `assert` and `assertionFailure` active,
which plain `-O` compiles out; Debug also keeps testability and debug info.
The cost is less precise stepping and variable inspection in these modules;
to debug one at `-Onone`, drop its `optimizedInDebug` setting locally. Debug
still leaves whole-module and cross-module optimization off, to keep
incremental builds fast. The app's Debug configuration also defines the `DEBUG`
compilation condition, so `#if DEBUG` code (the `[Debug] ` window-title prefix,
audio error logging) is active in Debug builds only.

## Milestones

Milestones group goals; the `Goals/` tree is the executable queue.

- **M0–M2 Foundation, deterministic prototype, renderable hosts — done
  locally.** Package, hosts, contracts, deterministic core with tests, Metal
  renderer, fixed-tick scheduler, macOS/iOS input. Still open: independent
  core/renderer contract review and physical-iPhone lifecycle/touch
  verification.
- **M3 Performance foundation — in progress.** Fast test tiers, Release
  benchmark harness, allocation-free tick, dirty rectangles, incremental
  snapshots and uploads. Exit: budgets above met locally in Release for the
  benchmark scenes, with numbers recorded here; device runs remain a release
  gate. Incremental snapshots and atlas uploads are live. Dirty-tracking
  precision (spurious dirty chunks ≤ 10% of comparable dirty chunks per scene;
  sand_avalanche max 2.09% across seeds 1001, 42, 123, 999; no ratchet needed)
  and digest invariance are gated in `IncrementalSnapshotTests`. The default tier
  covers cave_run, a reduced sand_avalanche (128-row column, 100 ticks, precision
  only) and the digest workload; the slow tier runs the full 1000-tick
  sand_avalanche and cave_run with digest checks. The dirty/active-chunk ratio
  (P95 ≤ 5%) is reported and asserted only as a tripwire. It is non-binding in
  cave_run, because the padded active region holds at least 200 chunk slots
  against at most 8 live chunks. In sand_avalanche it is binding (27 live
  chunks against 250 slots, gateBinding true, every live chunk dirty each tick
  while the column collapses) and measures P95 10.8%, so the 5% target is not
  met there; the slow tier holds a baseline ratchet of 15% because marking
  alone cannot reach 5% in sand_avalanche (snapshot-dirty-precision). Publish
  and renderer-draw timings are reported only, as proxies (`SimBenchmark
  --incremental`); the 2 ms publish and draw budgets are not verified by them.
- **M4 Noita-like core loop.** Explosions, reactions, projectiles, health and
  status, levitation, creatures, pixel look. Exit: a Cave Run where the player
  fights creatures with projectile spells, can die to fire, acid, explosions,
  or enemies, and the world visibly reacts.
- **M5 Run structure.** Biome descent, sanctuary with shop and wand editing,
  gold, perks, run summary, flasks, lighting. Exit: a full multi-level run
  from spawn to death or a final level, with distinct biomes.
- **M6 Scale and hardening.** Multithreaded chunks, streamed tall world, saves
  of runs, audio, accessibility, settings, physical-device performance
  validation on Mac and iPhone.

## Collaboration

Use the branch/worktree process in [AGENTS.md](AGENTS.md): one owner per goal
branch and worktree under `/Users/nora/Noirpx-worktrees`, a single integrator
for `main` at a time, and agreed interfaces before dependent branches start.
A goal in `Goals/` does not start while a running goal shares an `areas` value
with it; goals with disjoint areas may run in parallel. A pass may take up to 4
related goals along on its branch, clashing areas or not, because it already
knows the code; conflicts are resolved by whichever branch merges second. A goal
is done when its checks pass, its documentation and contracts are updated, and
it is merged into `main`; delivery moves its file to
`Goals/Merged/<version>.<id>.md` with a `## Result`.

## Consequential decisions

- **Movement input boundary:** `InputAdapters` depends on `SimulationCore`
  (Package.swift), so a core signature taking `InputSnapshot` would be a
  dependency cycle and would bind the core to host input types. The core takes
  its own `CharacterInput` (`CaveRun.advance(input:activeChunks:)`, and
  `StreamedRun.advance(input:residency:)` with a like forwarder) and
  `InputSnapshot.characterInput` bridges to it. The
  `advance(horizontal:jump:heldJump:activeChunks:)` forwarder stays instead of
  migrating about 575 call sites, and gives identical state. Way back: migrate
  the call sites and delete the forwarder in one later goal. See
  [character input](docs/interfaces/cave-world-and-cave-run.md#character-input).
- **Jump input buffer:** the simulation owns the jump buffer
  (`JumpInputBuffer`, held by `FixtureCharacter`), so a replay logs raw input
  and needs no host state. A press stays available for 5 character ticks (its
  own tick and the 4 after it), the oldest pending press fires first, and the
  buffer is not persisted: a restored run starts empty, and every level or
  world change and every movement-blocking status clears it. Way back: delete
  the field, restore `jump && grounded` in `FixtureCharacter.advance`, remove
  the `CaveRun` clear and the copy in `StreamedRunSaveLimits.validateCharacter`.
  Compatibility: the same seed, commands and region jump on a press up to 4
  ticks before landing (a rules-version bump); saves and replays recorded
  before it are rejected (`SaveError.unsupportedRulesVersion`) and are not
  replayed bit-identically.
- **Keyboard and mouse adapter:** AppKit lives inside the `InputAdapters`
  target behind `#if os(macOS)`, not in a separate target: one adapter and one
  small `NSEvent` bridge do not justify manifest and Xcode project edits. The
  `keyboard` bindings are the only key table: an empty section means every
  action is unbound, with no second hardcoded table to drift from the file.
  Command, Control and Option block every key-down, so a system shortcut never
  triggers a game action. Way back: move the AppKit files into their own target
  that depends on `InputAdapters`. See
  [input snapshot contract](docs/interfaces/host-and-input.md#input-snapshot-contract-carried-by-inputslot).
- **Touch adapter:** the whole adapter is platform-free and builds and tests on
  macOS; only the `UITouch` bridge (`TouchAdapterUIKit.swift`) is iOS-only, so
  the control logic is tested without a device. Firing is a held button, not a
  gesture on the world. The aim is a screen point resolved on each tick, so it
  follows the camera. The control rules are fixed, not bindings; the `touch`
  section stays in the bindings file, so a touch binding vocabulary can fill it
  later. Paint is a mode, and paint strokes have one path, the host's queue.
  The world-to-cell mapping is a `cellResolver` property, as in
  `KeyboardMouseAdapter`, not the init closure the goal text named, because the
  protocol's initializer is fixed to `init(bindings:)`. The bridge has no
  runtime test, because a `UITouch` cannot be constructed; the iOS simulator
  build is its only check. The adapter is registered but not yet wired into the
  host: that is the follow-up goal `touch-adapter-host-wiring`. See
  [touch adapter](docs/interfaces/host-and-input.md#input-snapshot-contract-carried-by-inputslot).
- **Creature pathfinding grid:** A* runs on 8-cell tiles, and a tile is a wall
  below 24 open cells, so a stray rock cell does not close it and a 5-cell
  tunnel stays open. Tile classes are cached for 64 to 127 ticks (1 to 2 s),
  spread by tile index, instead of being re-read every tick or invalidated by a
  terrain change feed that does not exist: world reads through `Simulation`
  (about 36 ns per cell) dominate the cost, and this lifetime cuts them from
  about 13,700 to 2,300 cells per tick after warm-up; a follower must therefore
  check the cells ahead and fall back to stepping, for new walls and new
  hazards alike. The start and goal tiles are admitted
  even when they read as walls, so a target standing on a thick floor is
  reachable. The default node cap is 250, not 2000, because the slowest ticks
  are those that classify tiles for the first time, at a cost that grows with
  the cap and does not depend on the lifetime: with 50 requesters on the
  1024 x 512 cave, p95 measures 640-806 us at load averages 10-32 and 823-908 us
  at 30-39 on a Mac (not iPhone evidence), against 745-910 us at cap 300 and
  about 1.3 ms at cap 1024. The cap can rise once a first read is cheaper (a
  faster cell read or a per-tile read contract) or counts against the step's
  budget. At that cap 8 ticks give 2000 nodes, fewer than the 8192 tiles of a
  1024 x 512 cave, so a long or unreachable search at the head of the queue
  whose goal tile changes every 8 ticks can hold back the requesters behind it,
  and 42 of 50 requesters find a path within 200 ticks. See
  [creature pathfinding](docs/interfaces/cave-world-and-cave-run.md#creature-pathfinding).
- **Chase paths are advice, and session-only:** in a Cave Run, chasing ground
  walkers follow a found path and fall back to their stepper whenever it offers
  no legal move, instead of replacing the steppers. A path move adds only a hop
  of one row, so higher climbs and shafts still stall (a jump and fall model is
  the way to lift that). Path state and the pathfinder are not saved: saving
  search queues and tile caches would tie the save layout to the search's
  internals for a state that rebuilds within seconds, so a restore starts cold
  and matches a run that reset its pathing at the save tick. Because creature
  movement changed, the save rules version moved with it. Rollback: leave
  `CaveRun.creaturePathing` nil; no save data depends on it. See
  [chase pathing](docs/interfaces/cave-world-and-cave-run.md#chase-pathing-in-a-cave-run).
- **Creature relations and packs:** who fights whom is a pure function of
  species data (`CreatureRelations`), not run state, so every run resolves a
  pair the same way and no RNG is involved. Each species names a faction,
  `cavern` or `brood`; equal factions are allied, the one listed pair
  (`cavern` against `brood`) is hostile and a species without a faction is
  hostile to every other kind. Only melee biters pick a creature target, and
  they bite it through the same damage path as the player's hits. A target
  lock wins over the player until the lock dies or the holder goes idle, so a
  fight does not flip between targets each tick. The brood parents are
  rostered, `splitwing` on levels 3 and 7 and `broodmaw` on level 6, so those
  levels and their streamed bands mix the factions and the two sides fight
  each other as well as the player. Tradeoff: every split species can be met
  in play and a level holds fights the player can use or walk into, but those
  fights can thin a level before the player arrives, their splits count
  against the live-creature cap, and a streamed save drops split children while
  it keeps the gold already dropped. Way back:
  delete the three appended roster entries; `broodmite` and `splitling` are
  never rostered and reach a run only by splitting. The skitter
  is the neutral species: it leaves the player alone until the player hurts
  it, because the cavern needs one harmless creature that shows a
  creature-versus-creature rule without a player check, and it keeps the
  cavern's relations with every other species. Creature shots and blasts hurt
  only creatures hostile to their shooter; `creatureFriendlyFire` (default
  off, internal to the run) lifts that gate. A creature with a pack id that is
  hurt alerts living pack mates within 32 cells (Chebyshev, center to center):
  mates lock on a creature attacker, or turn on the player when a neutral mate
  is alerted by the player's hit. An alert lands at the end of the hit tick, so
  a mate acts on it one tick later, and it is never relayed. A pack id
  is the id of the pack's lead creature, set by the spawn plan or by
  authoring, and is not hashed. Saves carry
  the relation state (`provoked`, the lock and the pack id) in a flagged
  block (`0x0008`) of the run payload, so runs without any of it keep the old
  layout; the relations are rules version 30. Morale beyond the existing flee threshold (enraging on an
  ally's death) is deferred: the flee rule reads only the species' threshold,
  and a fight's target choice is left to relations. Residual:
  a healer restores any living creature within 8 cells, hostile ones included,
  so a healer beside two warring factions heals both. See
  [creature relations](docs/interfaces/cave-world-and-cave-run.md#creature-relations-and-pack-alerts)
  and [the relations block](docs/interfaces/save-format.md).
- **Territorial patrol and defense are steering, not path search:** streamed
  runs step no pathfinder, so territorial patrol and defense never contend
  with Cave Run's per-tick node cap (`Pathfinder.defaultMaxSearchNodesPerTick`
  = 250). A member whose way is blocked skips to the next waypoint instead of
  searching around the obstacle. See
  [territories](docs/interfaces/world-streaming.md#territories).
- **Explosion camera shake radius is half the larger side of the blast flash:**
  the radius is half the larger side of the flash's bounding box, at least 1.0
  cell, with no additional scale factor. The raw radius goes to
  `CameraController`, which applies its own trauma formula. If the radius
  formula changes, update `RenderFrameBuilder.computeExplosionCameraEvent` and
  re-verify with `CameraInterpolationTests.testExplosionTraumaFalloff`.
- **Streamed world bands and pocket palette:** the streamed world stacks one
  band per `CaveBiomeRoster` biome, in roster order, with blend zones at the
  boundaries and seams of rock between materials. Each band's two pocket
  materials come from a rule over the roster's placement data, not from a
  hand-written list, so terrain follows the roster and the pocket threshold is
  the only per-band knob. It is bounded on both sides: from above by the views along each
  gallery, most of which must show the band's pockets, and from below by the acting-cell
  budget. Rejected: every material scoring at least 3/4 of the top one (a
  cutoff that flips on small data changes and varies the palette size) and
  every placed material (bands stop being distinct). Tradeoff: the lava-primary
  bands 1 and 6 are charged reaction factors of 6 and 5, the growth of their
  densest regions, although they measure 3 and 2 on the camera path and 2 each
  held still, so their pockets are sparser than a typical view requires. See
  [world streaming](docs/interfaces/world-streaming.md#generator).
- **Streamed band boundaries blend over 128 rows:** each boundary is the middle
  of a zone 128 rows tall (64 above to 63 below) in which pocket ownership
  passes from the shallower band to the deeper one. A mixed cell's owner is
  picked by a noise layer (salt 26) against a threshold that rises with depth,
  so the edge follows noise instead of a straight line, and an owner seam of
  rock (2,048 of 65,535 on each side of the threshold) between the two owners
  keeps their pockets apart: between 8-adjacent cells the noise moves at most
  2,304 and the threshold at most 1,280, so cells of different owners would
  need noises more than 2 * 2,048 - 1,280 = 2,816 apart, which exceeds 2,304.
  The owner uses its own `pocketAbove` and palette, so the acting-cell budget
  is that of the owner band. The creature roster mixes the same way, by bits
  16 to 23 of the anchor draw (a byte no other part of the plan reads) against
  the same weight. Carved paths, caverns and rooms stay on the hard band;
  the terrain version (8) marks the layout, and the codec rejects saves of any
  other version. Scope: streamed runs only; Cave Run's `transitionRows` (1 or 2 rows) is
  untouched (structure and hazard blending there belongs to
  `cave-run-biome-blend-structures`). Not blended, and still hard at the
  boundary: the background tint (`world-background-biome-blend`), the ambient
  light and colour (`streamed-biome-ambient-light`) and any transition motif
  (`streamed-biome-transition-motifs`).
  A sanctuary room stands at every boundary and keeps pockets out of its
  surroundings, so a zone's pockets lie to both sides of the room. See
  [blend zones](docs/interfaces/world-streaming.md#generator).
- **Ranged creatures are rostered from level 3:** spitling joins the rosters
  of levels 3 to 8, burstback those of levels 4 to 8 and turretmoth those of
  levels 5 to 8, so generated Cave Runs meet them from level 3 and streamed
  bands from band 2 (spitling), 3 (burstback) and 4 (turretmoth); levels 1 and
  2 and bands 0 and 1 hold none. Each entry has count budget 2, depth scaling
  1.0 and is appended after the level's existing entries: a streamed roll takes
  the first entry whose cumulative weight exceeds it, so appending keeps every
  existing kind's roll range and the new kinds only take rolls that were empty,
  where inserting would reshuffle every band from level 3. Budget 2 because
  Cave Run's effective budget is round(budget × depthScaling × average band
  weight × budget scale), the band weights are at least 0.6 and the scale is
  0.75 at levels 3 and 4: budget 1 rounds to 0 there (0.45), budget 2 to at
  least 1 (0.9). Spitling and burstback use `validFloor` and `air`, like
  emberwing's flyer body but without `nearLava`: lava and gunpowder lie only in
  pockets of bands 1 and 6, so `nearLava` yields few streamed placements in
  bands 1 and 6 and none in band 2. Turretmoth is a ground turret and uses `validFloor` alone.
  `creatureSafeDistance` is 50, the largest rostered detection radius
  (turretmoth); the old margin of 8 is dropped because a body gap above D puts
  the two centres at least D + 3 apart, so no planned creature starts within
  its detection radius of the player at a start. Territory notice, which
  reaches any distance inside a territory, is not bounded by D. Rejected: 58
  (the old margin on the new radius), which removes the planned subjects of
  `streamed-creature-encounter` and `streamed-territory-aggro`. The constant
  also drives the start exclusion and the sanctuary clearance, so bodies at a
  gap of 49 or 50 from a start or sanctuary leave the plan in every band,
  bands 0 and 1 included; that is the only change those bands see. Versions:
  the rosters move none of `terrainVersion`, `rulesVersion` and `digestVersion`
  (no generated cell and no rule changes; the biome structure rooms and the
  streamed blend are the precedents). The digest version marks what
  `SimulationSnapshot.digest` hashes, generated chunk content included,
  creatures lie outside it, and rosters and the spawn plan change no cell. A
  level 3+ Cave Run save or a streamed save resumed on this build meets the new
  rosters; nothing has shipped and resume is promised for the same build only. A
  digest bump for a roster would move every digest through the version word and
  hide whether a level 1 or 2 golden moved. See [world streaming](docs/interfaces/world-streaming.md#creatures)
  and [save format](docs/interfaces/save-format.md). Way back: delete the
  appended roster entries and restore the safe distance 48.
- **Protected areas are safer, not absolutely safe (project owner):** sanctuaries,
  biome structure rooms, vaults, the spawn and the way down are generated without
  danger in or next to them, but nothing makes them immune afterwards. Acid, lava,
  fire, creatures, shots and blasts that find a way in act and hurt there as
  anywhere else, as in Noita, where the Holy Mountain can be breached. So
  generation passes such as `AcidContainment` lower the chance and need no proof
  that it is zero, a rare leak is not a bug to file, and no rule switches harm off
  because of where the player stands. A sanctuary's shell stays indestructible;
  its openings let things in. Cave Run's sanctuary is a paused menu over a room,
  so nothing acts there until `sanctuary-gameplay-space` makes it walkable.
- **No light, no visibility (project owner):** a creature in the dark may go
  unseen. That is wanted, not a bug to file. Figures take their brightness from
  the light map, and no light rim, lighter tone or marker sets them off from a dark
  background. A part that glows shows in the dark: a flame, a spark, a glowing eye,
  the wind-up outline. So a kind that should be seen there gets a glowing part. How
  the witch herself stands out is a separate choice (`witch-silhouette-spike`).
- **A cave exit may rarely be blocked (project owner):** in rare cases a Cave Run
  level has no open way from the spawn to the exit band, and the witch has to be
  creative: dig, blast or otherwise make her own way. So `openShaftExit` makes an
  open way likely and needs no proof that it holds for every seed, no fallback
  carver forces one, and a single world without a route is not a bug to file. Many
  worlds without one are: `CaveExitRouteTests` watches the daily worlds for that.
- **Streamed sanctuaries are terrain:** a streamed run's sanctuary at each band
  boundary is a generator layer, a pure function of the seed, with an
  indestructible shell that the guide corridor enters from above and leaves from
  below, so the run stays one world with one tick sequence: no level swap, no
  second run state and no generation step at the boundary. The run adds only
  what a room cannot express as cells: no fall damage while the camera center is
  inside, and one heal per room, saved as one byte of used rooms. Tradeoff: the
  room costs seven fixed rectangles of pocket and creature clearance, and the
  shell removes the choice to dig around it. Shop and perks in these rooms are
  separate goals. See
  [sanctuary rooms](docs/interfaces/world-streaming.md#sanctuary-rooms).
- **World background is one pure fill:** `BackgroundPattern.fill` paints the
  background on every composition path (the CPU material pass, the chunk
  rasterizer and the GPU path), in place of the flat prefill. Its source is
  `.none` (byte-identical to the flat colour), `.uniform(style:)` (Cave Run,
  one style for the level) or `.columns` (streamed runs, one style per band).
  Only empty cells show it; layer 1 stays opaque, so terrain, liquids and
  creatures cover it exactly as before. Each biome has one of eight motifs,
  locked to world cells, so it scrolls 1:1 with the camera. Fire and steam
  cells keep the flat colour until `world-background-biome-blend`. Band edges
  are hard: `depth >= boundary` is the new band. A column outside the resident
  span clamps to the edge column. There is no atlas reset key: layer 1
  overwrites every atlas pixel in the viewport, a cave biome change coincides
  with a level change or sanctuary restart, and a streamed chunk's pixels are a
  pure function of its cells and the generator. Hosted GPU-versus-CPU
  comparisons use full ambient lighting because the CPU light layer has no
  residency mask (`Sources/GamePresentation/LightingPass.swift:37-41`), so a
  whole-viewport lit parity over a streamed viewport is not covered. Sky,
  parallax and the surface region are separate goals:
  `world-background-biome-blend`, `world-surface-opening` and
  `world-sky-parallax-stack`. Cost (local Mac under background-priority load,
  noisy, no iPhone numbers): `rasterizeChunk` median per chunk 6.4 to 6.9 µs
  with `.none`, 6.6 to 6.9 µs with `.uniform`, 13.3 to 14.1 µs with `.columns`
  (2.04 to 2.08 times, only for a streamed view that spans a band boundary);
  the 509 × 318 `MaterialPassCPU` median 591 to 629 µs with `.none`, 556 to
  584 µs with `.uniform`, 783 to 821 µs with `.columns` (1.3 times); building
  the `.columns` source for 80 chunks 31 to 36 µs per published bundle;
  `SimBenchmark --incremental` drawProxy (cave background style) p50 for
  `sand_avalanche` 152/154/158 µs against 161/218/231 µs before, and for
  `cave_run` 66/66/66 µs against 74/90/86 µs before. Tradeoff: a per-chunk
  background cache would remove the boundary-view cost and is not added;
  revisit if iPhone measurements need it.
- **Replay recording:** the worker records the input snapshot each tick
  consumes (not `GameModel.update`, which runs at display rate), numbered by a
  worker-owned consumed-input counter instead of `totalSteps`, which restarts at
  a run install and skips throwing and dead steps. One file per installed level
  world, each header describing its own world, because a file that spans levels
  would need level-boundary markers and a header that changes: that is format
  version 2. Lines are written unbuffered, one `write(2)` each, instead of
  through a flush interval and a termination hook, so a crash loses nothing
  already recorded and no lifecycle code is needed; the cost is one syscall per
  tick on the worker thread. The switch is the `--record-replay` launch
  argument, not a debug menu entry, so it needs no settings key or screen and
  is set before the first run. Nil
  fields are left out instead of written as `null`. Each window has its own
  recorder, so windows never share a file. Commands are not recorded, so a file
  alone does not reproduce a hosted run (see replay playback). Way
  back: remove the `HostView` argument, or revert the recorder and worker
  files. See
  [replay recording](docs/interfaces/host-and-input.md#replay-recording).
- **Replay playback:** `ReplayPlayer` (`InputAdapters`) reads a version-1 file into its header and snapshots, lazily, failing closed at the first bad or out-of-order line, because a replay that silently skips a tick diverges without a trace. `InputSnapshot` decoding defaults missing keys and ignores unknown ones, so a field change needs no format version; a changed line shape does. It is not wired into the host: a hosted replay needs the snapshot to be authoritative for one-shots (`worker-snapshot-one-shots`) or the commands recorded (`replay-record-commands`); `replay-host-playback` follows whichever lands. Way back: delete `ReplayPlayer.swift` and the decoder. See [replay playback](docs/interfaces/host-and-input.md#replay-playback).
- **Wand part flags live on the wand value:** `WandComposer.composeWand` puts the
  union of the parts' flags on `Wand`, so every copy of a wand carries them and
  `WandController` needs no access to parts. Tradeoffs: neither save codec holds
  `Wand.flags` (the run save keeps each installed part's flags, but restore does
  not rebuild the wand's union), so a restored wand has none; HUD and panel
  readouts show composed values and do not reflect the flags. See
  [wand part flags](docs/interfaces/spells-crafting.md#wand-part-flags).
- **A sanctuary save is a header flag, not a format version:** flag bit 0 says a
  sanctuary block (next level, entry tick, the open shop's offers) follows the
  pickup block. An older build rejects a flagged file as `unsupportedFlags`,
  which the load flow reports as not content, instead of misreading it, and an
  unflagged save carries nothing for it, so no migration or version bump is
  needed. The world is regenerated from the seed, as for a level, and the shop
  offer ids are derived rather than stored. Tradeoff: a run restored from a
  sanctuary save starts with an empty material palette, because it is not
  persisted (`flask-only-liquid-inventory` owns it). See
  [sanctuary block](docs/interfaces/save-format.md#sanctuary-block).
- **Each sanctuary offers one free perk out of three:** the visit is the
  struct payload `SanctuaryVisit` (level, shop, entry tick and `perkChoice`)
  instead of loose associated values, so the next visit field is one property.
  The choice is generated from the run seed, the level and the perks already
  held (never one the run has), and one take per visit applies it through
  `selectPerk`. The take is the direct `SimulationCommand.takeSanctuaryPerk`,
  not a `RunControlRequest`: that type is the Codable input-adapter contract
  and no adapter emits perk picks. It does have a
  `purchaseSanctuaryOffer(offerId:)` case, which no adapter emits either: the
  shop panel's buy goes through `GameModel` straight to the worker. A take does not
  rotate the replay recording, as a purchase does not, and the replay that
  starts at the exit does not carry the active perks. The perk choice is a
  flag: header flag bit 1 (`0x0002`, written with bit 0) says the sanctuary block
  ends with the perk offers and the taken perk, and a block without it
  regenerates its choice from the seed, level and active perks, so no version
  bump or migration is needed. The saved wands carry the
  perk-free mana regen while the faster-mana-regen perk is active (the one
  perk that edits it), and a restore sets the wands before it reapplies the
  perks, so the perk is never applied twice. The wand perks that act on casting
  (`quickHands`, `spellEfficiency`) are set on the `WandController` in
  `SimulationWorker.applyNewRun`, for every run start, load and take. The choice
  is its own panel (`SanctuaryPerkPanelComponent`), not a section of the shop:
  in Noita's Holy Mountain the perk altar stands apart from the wand and spell
  shop, taking a perk does not touch the shop, and the shop never moves for it.
  An in-panel section would also push the shop off-screen on phones (on an
  852x393 iPhone the shop fallback would sit at y = -62). The panel sits under
  the wand slot strip, takes the strip's place where it does not fit, and only
  on screens with room for neither does the shop show the perks in place of its
  offers. Way back: remove the component from `GameUI.standard`; the shop is
  unaffected. See
  [sanctuary perk](docs/interfaces/cave-world-and-cave-run.md) and
  [perk panel](docs/interfaces/hud.md).
- **The sanctuary shop is one typed offer list:** a visit sells spells, wands,
  flask fills and perks, each offer an id, a price and a `SanctuaryShopItem`
  payload, because one enum lets a new kind add a case that every switch
  (purchase, save, panel) must handle, where optional per-kind fields let a
  kind be forgotten silently. Each kind draws from its own salted stream of the
  per-level seed, so adding or resizing a kind never moves another kind's
  draws; the spell draw is pinned by a test. The shop's perks and the free
  choice never overlap: the free choice is drawn first, and the shop draws
  from the perks that are neither held, nor in that choice, nor
  `craftAnywhere` (which no perk draw offers, as in `PerkGenerator`). The list
  is a flag: header flag bit 2 (`0x0004`,
  written with bits 0 and 1) says the shop is the typed list, and a block
  without it is read in the spell-and-wand layout and mapped to the list, not
  refused. Way back: set
  the wand, flask fill or perk count in `SanctuaryShopGenerator` to zero. See
  [sanctuary shop](docs/interfaces/cave-world-and-cave-run.md) and
  [sanctuary block](docs/interfaces/save-format.md#sanctuary-block).
- **One shop reroll per visit is a header flag:** the shop's unsold offers can
  be replaced once per visit for 10 gold (`SanctuaryVisit.rerollPrice`): a shop
  that rolled nothing useful for the build becomes a decision (spend 10 gold
  for a second look or keep it for the next sanctuary), not a slot machine. The visit stores a `rerollIndex` (0, or 1 once used,
  `maximumRerollIndex`), and a reroll draws each kind's candidates from the
  same salted streams moved by a reroll salt, at the kind's maximum length, then
  keeps a prefix of the offers still unsold per kind. Prefixes keep the kinds'
  draws independent of one another, so a purchase never changes what a reroll
  produces for another kind and the counts per kind never change. The costs,
  accepted: wand and flask-fill ids renumber from 0, so the id of a sold offer
  can return as a new offer (a buy tapped in the one frame before the
  post-reroll snapshot arrives buys the new offer under that id, the same class
  as a reused spell or perk id); rerolled perk offers depend on the perks held
  at the reroll; a reroll of a sold-out shop still charges the price and stays
  empty. There is no `RunControlRequest` case: as for the take and the buy, no
  input adapter emits it, so it is the direct `SimulationCommand
  .rerollSanctuaryShop`, applied only on a successful reroll. The reroll is
  saved as a flag: header flag bit 4 (`0x0010`, valid only with bits 0 to 2) says one
  reroll-index byte ends the sanctuary block, written only once the reroll is
  used, so unused saves carry nothing for it and a missing flag reads as
  unused. An older build refuses a flagged file as `unsupportedFlags`.
  The Reroll button is on every screen: in the shop panel's header row where the
  panel with that 44 px row clears the player, otherwise among the Assemble
  Wand, Edit Wand and Continue buttons, sharing a tighter row where it can. If
  a row of its own would push the panel over the player, the offer rows and then
  that row shrink to the 44 pt touch target. Way back: set
  `SanctuaryVisit.maximumRerollIndex` to 0 and drop the button; saves with bit 4
  then fail closed (`.invalidGameplayField(.sanctuaryRerollIndex)`). See
  [reroll](docs/interfaces/cave-world-and-cave-run.md),
  [sanctuary block](docs/interfaces/save-format.md#sanctuary-block) and
  [sanctuary panel](docs/interfaces/hud.md#sanctuary-panel).
- **The shop panel grows columns, not off the screen:** one
  `DisplayActionTag.buySanctuaryOffer(index)` buys any offer, and the panel
  groups the rows by kind. Its bottom-centre fallback takes the fewest columns
  that keep its top inside the safe area (13 offers: 3 or 4 on a landscape
  phone, 2 in portrait), and when none does it holds its top at the safe top.
  Only a panel that overlaps the wand slot strip or the top-left touch buttons
  takes more columns, with readable titles that stay distinct, or offer rows
  at the 44 pt touch target, and only where that clears them.
  The accepted trade-off: on a landscape phone with touch controls (852x393,
  667x375, the mini's 1170x540) a shop of 9 or more offers can cover the
  inventory and palette touch row and the HUD bar until purchases shrink it;
  the pause and map buttons stay reachable and crafting stays reachable
  through `toggleCrafting`. The alternative, a paged or scrolling shop, adds
  state to a panel that is otherwise a pure function of the visit. See
  [sanctuary panel](docs/interfaces/hud.md#sanctuary-panel).
- **Audio occlusion world:** the audio engine's occlusion world is the
  published snapshot, at most one tick stale, installed by the simulation
  worker per Cave Run pump through the `AudioOcclusionWorldSink` seam; there is
  no live chunk reader. Tradeoff: same-tick changes are not heard. Rejected
  `Simulation: WorldProvider`: `Simulation` is a non-Sendable struct, its
  `Material` does not match the provider's `Material?`, the core must not
  depend on the host protocol, and a per-tick copy is expensive: the first
  change to that copy, or to the original while the copy lives, replaces the
  whole chunk table, and each cell buffer is then copied on its first write.
  Way back: remove the `setAudioOcclusionSink` line in `GameModel`. See
  [occlusion](docs/interfaces/host-and-input.md#listener-relative-spatial-audio-this-increment).
- **The chunk flow field is saved and hashed, and feeds no material rule:** each
  completed advance records, per chunk, the mean displacement of the liquid
  cells that moved into it (Q8 cells per tick, `Simulation.chunkFlows`). It
  never feeds back into material rules (its one consumer is the character's
  liquid current push, see "Character liquid coupling"), so recording it does
  not move `rulesVersion`, but it is hashed (since digest version 21) and saved in
  Cave Run v3, run v11 and NRSW v12, so a restored session reports the
  same field until its first advance and the digests of a resumed run match an
  uninterrupted one unless the character was saved mid-push (see "Character
  liquid coupling"). The
  steam swap fallback, explosions, debris, rigid bodies and command writes are
  not recorded. Tradeoff: every digest and save changed once, and an older
  digest-version file is rejected rather than migrated. Way back: drop the flow
  block and the digest suffix and restore digest version 20. See
  [liquid flow velocity](docs/interfaces/liquid-flow-velocity.md).
- **Character liquid coupling:** while the character is airborne and its
  body-centre cell holds a liquid, a quarter of that chunk's flow
  (`SimulationSnapshot.liquidVelocity(at:)`) pushes it, at most 1 cell per tick
  per axis. The push is remainder-only: the character has no horizontal
  velocity and the push never writes `verticalVelocity`, so it moves the
  position through Q8 carries (`liquidRemainderXQ8` whole cells without
  step-up, `liquidRemainderYQ8` whole quarter-cells into `verticalRemainder`).
  Q8 keeps the carry fractional, because a liquid moves at most one cell per
  tick and a truncating quarter-cell clamp would fire only when every move in
  the chunk went one way. One sample at the centre costs one lookup per
  airborne tick, where sampling every body cell would cost 112 for the same
  chunk-resolution answer. The carry is not saved (the jump-buffer precedent):
  a restored run differs from the never-saved run by under 1 cell horizontally
  and under 1 quarter-cell vertically, and `StreamedRunSaveLimits.validateCharacter`
  compares without it. Impact velocity is unchanged; the fall distance counts
  the cells the push moved. Tradeoffs: the sample is one 64 x 64 chunk, so the
  push is blocky in narrow channels, and `StreamedRun` advances the character
  before the world tick, so its push lags the flow by one tick. Compatibility:
  `SaveCodec.rulesVersion` is 40 and the canonical save formats accept only
  that exact version, so a save recorded under an earlier one is rejected. Way
  back: revert the push and bump `rulesVersion` again. See
  [liquid flow velocity](docs/interfaces/liquid-flow-velocity.md#48-character-coupling)
  and [character](docs/interfaces/character.md).
- **Slot reads off the main thread:** `GameModel.loadRun(slot:)` opens the slot
  with `SaveStore.openPayload(slot:)` on the main thread and hands the open
  `SlotPayload` to the worker (`.loadRunFromSlot(payload:request:)`), which
  reads the bytes with `readBytes()` and decodes them. A streamed slot can be
  316,483,041 bytes, so reading it on the main thread stalls the frame and
  copying it there costs a payload-sized allocation; opening on the main thread
  keeps every synchronous error mapping (invalid slot, empty, corrupted) as it
  was, and the open descriptor pins the inode, so a save replacing the slot
  after open cannot change what is read. Tradeoff: `CorruptedSlotMarks` compare
  slot-file identity (device, inode, size, modification and status-change
  time), never bytes, so a byte-identical rewrite, chmod or touch of a marked
  damaged slot drops its mark and the slot is offered as loadable again; a read
  that sees the file change is "could not read" and is never marked. Evidence:
  the env-gated benchmark `StreamedSaveHeavyDigBenchmark` measured a
  1,536-dug-chunk save at 6,333,937 bytes (about 2.3% of the cap), read in
  about 0.7 ms and decoded in about 30 ms on an Apple silicon development
  machine; this is not iPhone evidence. See
  [save format](docs/interfaces/save-format.md#measured-size).
- **Generated places have room for the character by construction:** the
  Cave Run layout is shaped by a 9 x 18 rectangle (a 7 x 16 body, 1 cell of
  side room, 2 of headroom). The cavern layout is opened with that
  rectangle and joined until it can step to every position at which it fits;
  a check after the fact would find narrow places without a rule for mending
  them. Material pockets, vaults, structures and the arena may intrude on it,
  so one pass on the finished cave opens a way out of the spawn shaft by the
  fewest carved positions, and the boss arena keeps off those cells. A streamed
  sanctuary's undercroft has the same 18 rows. Tradeoffs: caverns are coarser
  and ledges rarer than a smaller rectangle would leave, the smallest world with a spawn
  pad is 34 x 63, and pockets can still narrow a gallery away from the shaft.
  Authored tiles with matching edges would give the width too, but they are a
  second generator to maintain beside the noise layout. See
  [base cavern layout](docs/interfaces/cave-world-and-cave-run.md).
- **Lava containment runs after all carving:** carving, support removal
  and the boss arena can each open the side or floor of a placed pool, and a
  pool can sit beside loose material that runs away, so walling at placement or
  in `sealHazards` cannot keep it in. One pass over the finished grid, after the
  arena, turns every leaking neighbour of lava into rock (or the lava itself
  beside a cell that must stay open), with a whole-world fallback that turns the
  leaking lava to rock when the walls would close a route. It bumps no rules or
  digest version: only generated cells change. Tradeoff: a contained pool still
  burns its surface, so fire can reach burnables above or diagonal to it.
- **Biome structure rooms are a late stamping pass:** each roster biome stamps
  one sealed room (a patterned interior inside a one-cell solid ring, in
  `solid` rock only) through `StructureGenerator`, after `sealHazards` and
  before `enforceBorders`. A late pass leaves the rest of the world alone: it
  writes only the non-solid interior cells and, in a band with no free rock, rock
  in place of the hazards under and beside the room; a pass that carved or shaped
  terrain earlier would move every later pass's input. Materials: no timber,
  glass, basalt, mycelium or vine
  material exists, so the eight motifs use `solid`, `crystal`, `ice` and
  `pitch`; the kinds name the motif and a later material addition changes only
  the templates. Rooms are sealed and need digging; open-access variants (a
  doorway, a ruined wall) are a follow-up goal. The footprint keeps 6
  Chebyshev cells from the final spawn and goal, the same clearance the pad
  purge uses, where the vaults keep 16: a room is static rock, not a reward
  that must be hard to reach, and a wider clearance leaves the search fewer
  fitting centers.
  The footprint grown by one cell holds none of `CaveWorldGenerator.dangerous`
  (lava, acid, gunpowder, magic liquid, fire), because acid dissolves rock,
  magic liquid transmutes it, gunpowder blasts break it and fire and lava ignite
  pitch and melt ice. A margin alone is not enough, since acid flows past any
  fixed distance, so `AcidContainment` turns the acid bodies it finds able to eat
  their way to a room into rock. Its estimate misses a rare case, a body of which
  one cell opens column-gated rock and another flows in from the side; that is
  accepted (see "Protected areas are safer, not absolutely safe"). A wider margin
  was rejected because acid flows past it, and an acid-proof ring because it
  changes how rooms look and dig.
  Tradeoff: a world with a room can hold less acid. Like lava containment, it
  bumps no rules or digest version: only generated cells change. The tests check
  the rooms on the daily seeds at every roster level.
  The rooms are generated content, not a material
  behavior or rule, so they count toward the digest version, which every digest
  hashes as a word, and not toward `rulesVersion`. Way back: drop the pass and
  the `structureKind` fields and bump the digest version. See
  [cave world](docs/interfaces/cave-world-and-cave-run.md#biome-structures) and
  [snapshots and digest](docs/interfaces/snapshots-digest.md#digest-version-23-debris-lives-until-deposited).
- **The boss is a separate session value, not a `Creature.Kind`:** the Facet
  Regent is `CaveRun.boss` (`BossEncounter`, a pure value with no RNG) with its
  own hit test, save block, digest block and render data. A species has one
  attack mode and no phases, statuses could stun-lock it, and a new kind touches
  about 20 consumers and the palette-lineup fingerprint. Its attacks are danger
  rects, not projectiles, because projectiles in flight are not saved. Its adds
  are ordinary bounders that give no loot or kill credit, since it summons
  without end. It has no contact damage, and its damage counts as a creature
  shot: a new damage cause is a saved enum value and would force a rules bump.
  Way back: delete the value, its blocks and the arena pass.
- **Level 8 (Crystal Lab) holds a sealed boss arena that gates the exit:** a
  fixed template of indestructible wall goes into the finished cave at a hashed
  column (authored rooms stamped into generated rock, rather than noise-shaped
  ones), and the placer carves a connector when the spawn cannot reach the
  door. The level completes only once the boss is defeated. Levels without an
  arena (other levels, `.pacifist`, worlds under 1024 x 512, streamed runs)
  generate and play as if the feature did not exist. A save without a boss
  block restores without boss or arena and with an open exit, so the boss
  needs no `rulesVersion` bump. See
  [boss arena and encounter](docs/interfaces/cave-world-and-cave-run.md#boss-arena-and-encounter).
- **Debris lives until its material rests in an empty cell:** a debris particle
  is a cell a blast or a material throw lifted, so it is never dropped at the end of its flight, by
  a cap, or because liquid, powder or a frozen chunk is in the way. Matter that
  comes down in a liquid or under powder waits and searches for the nearest
  empty cell beside its connected liquid, powder, gas and fire, and surfaces
  there in one tick; matter sealed in by solids stays a visible particle until a
  way opens. Particles are part of the state: the run digests fold them and both
  run save formats carry them. Rejected: a local walk with a remembered heading
  (it needs saved state to leave dead ends and can circle an island forever), a
  search radius (matter deep in a pool would never surface), retrying less often
  by tick or id (the same peak cost, and no 152-tick bound), charging failed
  searches to the budget (long ways out would never be found without a saved
  resume point), remembering a sealed region across ticks (moving liquid makes
  it wrong), and a cell-by-cell flood (512 sealed particles in 9 x 9 flooded
  chunks took 38 ms per tick, so `DebrisSurfaceSearch` fills whole row pieces on
  64-bit masks and remembers sealed regions within the tick only).
  Bounds: a blast with no older debris around has put back every particle that
  can reach an empty cell within 152 ticks, held time not counted; one pass over
  9 x 9 fully flooded chunks enters at most 32,512 row pieces. Measured in a
  local Release build on a loaded development Mac with 512 waiting particles, in
  ms per tick:

  | Case | ms per tick |
  | --- | --- |
  | Open pool | 0.42 |
  | Sealed, 9 x 9 chunks flooded | 0.55 |
  | Pocket sealed by the player's body | 0.98 |
  | Opening at one corner | 0.87 |
  | Flooded maze of one-cell shafts, open | 2.02 |
  | Flooded maze of one-cell shafts, sealed | 3.13 |
  | 1024 x 1024 world (Cave Run), flooded and sealed | 1.34 |

  These figures are no gate and no iPhone evidence. Staying under 4 ms is not
  guaranteed for the maze and the 1024 x 1024 (Cave Run) cases. Tradeoffs: the
  rise through a liquid is not seen, rock comes to rest on a liquid's surface,
  and while sealed or held explosion particles fill their cap of 512, blasts
  throw no debris. Way back: end particles with their flight again, drop the
  debris block and the digest fold, and bump all four versions. See
  [debris particles](docs/interfaces/debris-particles.md) and
  [save format](docs/interfaces/save-format.md#debris-block).
- **A body splash moves real cells through one material-throw primitive:** a fast
  entry into water or oil and a hard landing on sand queue up to four
  `MaterialThrow` values. The next tick lifts loose surface cells of their
  rectangles as debris particles, so matter is conserved and the flight, rest,
  saving and drawing of debris serve both sources. Thrown particles have their own cap
  of 64 beside the 512 of explosions, so splashes never cost a blast its debris
  and a full cap leaves the cells in the grid. The splash triggers live in
  `BodySplash`, a pure function of one character move, and the primitive knows
  nothing of characters, so another source needs only a rectangle, an impulse and
  a cell limit. Cave Run and streamed runs use it.
  Rejected: erase and paint commands (they do not conserve matter and spend the
  148-command budget of the player's spells), applying the throw in the step that
  causes it (a streamed run knows only after its world tick whether the landing
  was fatal, and the throw would need a second grid write after the snapshot is
  published), a second particle type (it would repeat flight, rest, holding and
  saving), and impact speed as the sand trigger (a flat jump lands at terminal
  speed too, so every jump would throw sand). Tradeoffs: the splash appears one
  tick after the contact, and a throw queued on the tick before a level change is
  dropped with the old world. `rulesVersion` 34, run format 10 and NRSW version 8
  mark the change; `digestVersion` stays 23, because the snapshot digest covers
  neither debris nor the queue, so its words and their meaning are the same, and
  only the run digests hold the origin and the queued throws. Way back: remove
  the three places that queue a splash (two in `CaveRun`, one in `StreamedRun`)
  and bump `rulesVersion`, or revert the whole change. See
  [body splash](docs/interfaces/character.md#body-splash) and
  [material throws](docs/interfaces/debris-particles.md#material-throws).
- **Summon cadence and minion lifetime are derived from `Creature.phase`:** a
  summoner calls when `phase` is a multiple of its interval, a creature dies of
  age when `phase` reaches `CreatureSpecies.lifetimeTicks`, and `phase` also
  drives movement cadence, so changing how `phase` advances changes all three.
  Nothing new is saved for the lifetime. `SaveCodec.rulesVersion` and the run
  format version stay as they are because no roster places a summoner, so no
  shipped run holds a minion.
- **Dead minion records accumulate:** a Cave Run keeps dead creatures listed
  until the level changes (boss adds aside), so an undisturbed summoner adds
  about 4 records per 720 ticks, each counting toward
  `SaveCodec.maximumCreatureCount` (2048). Pruning them is required before
  summoners are placed in rosters.

## Open decisions and risks

- Physical device access, signing, and display settings for the selected
  M4 MacBook Air and iPhone 16 Pro remain to be confirmed.
- Only creatures, projectiles and the witch with her wand light are drawn
  between ticks. Terrain,
  debris, particles, the hazard marks on the player's box, the projectile spawn
  point, and emitter lights (emberwings, magic, explosions) stay at the current
  tick, so what is drawn between ticks moves relative to them by up to one tick
  of travel while the camera lags; interpolating them is a follow-up.
- Chunk size, cell layout and snapshot buffering still need measurement in
  the app; full snapshots and per-frame texture rebuilds will not scale to a
  Noita-sized world. Streaming is measured by `SimBenchmark --streaming` and
  `--streaming-priority` and in the headless app (local Mac, not device).
  Every published tick is timed on all three paths (Cave Run, streamed run,
  sandbox) with one injectable microsecond clock. `SimulationWorker` times the
  tick (the advance; for a streamed run with the camera step) and
  `SnapshotPublisher` times the publish (bundle build and double-buffer write).
  The publisher records one sample of each per tick in a bounded store
  (`AppleHost/WorkerTimingLog.swift`, 600 of each, oldest overwritten). The
  sandbox reset bundle is a publish sample without a tick; run-start baselines
  and `.empty` writes are not timed, and each run generation drops the
  samples not yet drained. `GameModel` drains the store every frame into its
  tick and publish windows, a 0 µs measurement included, so K ticks between
  two frames add K samples; neither the debug panel nor any other screen
  shows them.
  The streamed world's tick cost
  is held only by its acting-cell budget: content that adds acting cells
  (biome materials, creatures) must stay within it.
- Streamed chunks are pre-generated on 2 background workers into a cache of at
  most 64 chunks (5.25 MiB); the tick takes a cached chunk or generates it
  itself and never waits, so results do not depend on the workers
  ([design](docs/interfaces/world-streaming.md#background-pre-generation)).
  Installs, simulation and plans stay on the tick. Risks: the workers compete
  for cores with the tick and the 2 material workers (they run at utility
  quality of service); a step after a jump, a new direction or a reversal
  still generates on the tick, so generation on the tick must keep fitting the
  tick budget without them; and `SimBenchmark --streaming-priority` does not
  pace its ticks, so its hit rate is expected to understate a paced host's.
- Dirty tracking over-reports in the full sand_avalanche scene: up to 2.1% of
  comparable dirty chunks are spurious (max 291 of 13895, seed 1001) after
  separating wake from publish (`snapshot-dirty-precision`). The slow tier gates
  sand_avalanche at ≤ 10% spurious with no ratchet needed, and cave_run on the
  daily seeds at the same limit. The
  dirty/active-chunk ratio measures P95 10.8% against the 5% target in
  sand_avalanche (binding; every live chunk is dirty each tick while the column
  collapses). The slow tier holds a baseline ratchet of 15%
  for dirty/active because marking alone cannot reach 5%
  (snapshot-dirty-precision).
- cave_run is driven by one repeating 600-tick input script for every seed, so on
  some seeds the character dies within the incremental measurement (1000 ticks at
  256x128, single-worker schedule). The benchmark keeps seed 42, which survives,
  and treats an early end as an error; the precision tests run on the daily seeds
  and measure each run up to the tick its character dies.
- Fixed-tick scheduling alone does not ensure determinism; rule ordering, RNG
  consumption, numeric behavior, and inputs all matter. The phased schedule
  keys its draws by cell and merges chunk metadata serially so thread timing
  cannot reach results. Worker-count independence is checked only on test
  scenes: `PhasedScheduleTests` compare digests after every tick and
  `SimBenchmark --phased` compares final digests.
- Thermal throttling, touch ergonomics, and suspension can change
  feasibility on iPhone. iOS currently lacks wand casting in Cave Run.
- Creature remains have no budget of their own: corpse cells last until
  burned, dissolved or blasted, and a mass-death tick (about six full 24-cell
  deaths, fewer alongside worm excavation or spell paint) loses the highest-id
  deaths' remains to the 148-command cap. This is accepted until corpse decay
  or a remains cell budget is needed.
- **iOS audio session category:** `.ambient` with `.mixWithOthers`: the game
  plays alongside the player's own music or podcast and the silent switch
  mutes it.
- **Generated sound effects:** Stable Audio 3 Medium (Stability AI, run
  locally; `docs/sfx-plan.md`), 1-6 takes per sound, committed as AAC `.m4a`
  in Git LFS under `Assets/audio/sfx/<category>/` with `manifest.json`. Licence:
  Stability AI Community License, free below USD 1 M annual revenue (above
  that an Enterprise licence); commercial use needs the owner's free
  registration, and the settings screen shows "Sound effects powered by
  Stability AI". AudioGen output is excluded: its weights are CC-BY-NC.
  Provenance and release checklist: `docs/audio-licences.md`. Chosen over
  AudioGen, Stable Audio Open, MOSS-SoundEffect and Stable Audio 3 Small-SFX
  (noise at fractional lengths, more hiss).
- **Sound playback:** the wired takes ship unchanged and a version 3
  `AudioManifest.json` holds each key's takes, gain and retrigger window
  (`docs/interfaces/host-and-input.md`, "Sound effects"). Every take is decoded
  once off the tick thread into mono PCM, so `play()` does no file I/O and
  creature kinds, spells and material pairs resolve through tables built at
  init. A seeded picker varies the takes without touching simulation
  randomness, and each biome's ambience bed (about 60 s) is streamed.
  Sustained fire plays one looping crackle (`material/fire` take 1), and the
  ignite one-shot plays only for the contact that starts it. The one
  procedural sound is the soft material contact click. Open: memory and CPU
  of the decoded takes on iPhone are not measured.
- **Music:** the ACE-Step tracks (`docs/music-bgm-plan.md`) ship as the AAC
  `.m4a` files at 192 kbps unchanged, streamed from disk with `scheduleSegment`
  loops, at most four files open. The host owns the choice of track (screen and
  accepted run frame; the simulation core has no part in it) and picks a
  biome's variant with a hash of seed and level that is stable across
  processes. The bundled `.m4a`
  tracks total about 105 MB. One-shot stingers (`AudioEngine.playStinger`)
  play once on a player of their own, through a stinger mixer into the master
  mixer, at the music volume, so the music crossfade and its eviction never
  touch them, and count toward the four open files. The stinger mixer is
  connected before the engine starts: runtime connections only go into a mixer
  no other bus depends on, and nothing connects into the running master
  mixer (a pooled voice then fails to start with "player started when in a
  disconnected state"). `GameModel` plays them at five run moments
  through the pure `MusicMomentDetector`, and streamed runs and the sandbox
  play none; `sting/new_best` cannot play in the app until the session-best
  death latch is fixed (goal `session-best-death-latch`). When a stinger
  needs the slot of the outgoing crossfade track, that track is cut without a
  fade.
- **Stereo output:** the four bus mixers, the master mixer and its connection
  to the main mixer are stereo (44.1 kHz float32). Voices enter their bus mono
  and are panned at the bus mixer input, so the listener-relative pan is
  audible; music files play through the stereo master and the ambience bed
  player connects at the file's processing format into the stereo
  `ambientMixer`, so a stereo bed stays stereo through the master path.
  `.deterministic` stays a mono buffer, which keeps its golden hashes.
  Rejected: a stereo `bufferFormat` (breaks that contract), a stereo music bus
  only (pan stays dead) and music routed around the master mixer (bypasses
  master volume and ducking). No gain compensation: a voice panned hard to one
  side carries twice the energy (+3 dB) on that channel of the same voice
  centred, and a one-sided music file plays at full level on its side.
- **Bus ducking:** loud explosions duck the music, ambient and voice buses
  (`docs/interfaces/host-and-input.md`, "Bus ducking") with an integer-depth
  stepped ducker (`BusDucker`) driven by one 1/60 s step ticker shared with the
  music crossfade; the bus mixers' `outputVolume` carries only the duck gain.
  A playing stinger holds the music duck for its file's length, counted in
  steps, without ducking ambient or voice. Chosen over a Float ramp with snapping, which breaks the per-step attack
  bound when a retrigger lands mid-release, and over side-chain level analysis,
  which is nondeterministic and costs an audio tap. Open: the zipper noise
  from the 3-step music attack and the audible dip and recovery have not been
  heard on a device.
- **Music intensity:** drained combat sounds (`SoundID.musicIntensityContribution`)
  raise an integer-unit `MusicIntensity` stepped by the same shared ticker; it
  scales each biome track's `layer1` (`docs/interfaces/host-and-input.md`,
  "Music intensity"). It is raised only while a layered track is live, so other
  music leaves the ticker idle. Chosen over a Float ramp for exact endpoints and
  over a separate timer for one ticker chain. Open: the audibility and mix
  balance of the layer and zipper noise from its steps have not been heard on a
  device.
- **Listener smoothing:** the audio listener follows the body center through a per-tick exponential filter with a 6-tick half-life (`AudioEngine.updateListener(target:tick:)`), and its velocity, the last tick's smoothed displacement, drives listener Doppler (`docs/interfaces/host-and-input.md`, "Listener position"). Chosen over the raw body center, whose per-frame jumps pop, and over a closed-form catch-up, which is not bit-equal across frame rates. Tradeoff: at a constant v cells per tick the listener trails by about 8.2 v cells (8 walking, about 24 falling). While the player moves, her own sounds, which carry the body center, pan about a third toward the direction of travel, lose about 13 % of their gain walking and 40 % falling, play 1.7 % (walking) to 5 % (falling) sharp, and can be occluded by terrain between the trail and the body. Way back: shorten the half-life, or mix events near the raw target from the raw target (`audio-listener-own-event-lag`). Open: neither the pop removal nor the own-event lag has been heard on a device.
- Scope can grow without bound. Each goal must be the smallest coherent,
  mergeable step; protect a playable, stable build on `main`.
