# Goal Brief: creature-mobility-archetypes (First Slice)

## GOAL
Add movement mode infrastructure and deliver **hopper** and **flyer** modes with species, steppers, per-mode death rules, mixed-mode spawns, deterministic replay tests, and capture proof. Defer swimmer, climber, and burrower to follow-up goals.

## WHY
Current Noirpx creatures are ground-bound and die when unsupported (`canStand` death). Noita-like caves demand creatures that hop across gaps, fly through shafts, swim in liquids, climb walls, and burrow. This first slice introduces the catalog plumbing and two new modes (hopper, flyer) that immediately change how caves and hazards are read, while keeping scope mergeable.

## SCOPE
### In this slice
1. **MovementMode type** — Replace `movementMode: String` in `CreatureSpecies` with a `MovementMode` enum (`ground`, `hopper`, `flyer`) and a protocol/struct bundle that encodes per-mode rules: gravity, support check, terrain blocking, death condition, drowning behavior, and stepper factory.
2. **Ground walker** — Keep existing `Crawler.advance` logic as the `ground` reference implementation; no behavior change.
3. **Hopper mode** — Jump arcs: on each move tick, if front cell is blocked or front-below is empty, attempt an upward arc (configurable max height, horizontal distance). Ledge traversal: if a one-cell step-up is solid on top, step up. Death when unsupported *and* not mid-jump (airborne grace ticks configurable).
4. **Flyer mode** — No gravity, hovers at target height, obstacle avoidance (ray-cast forward/up/down, steer around solid cells), never dies from lack of support. Death only from health depletion.
5. **Species catalog updates** — Add 3 original species: one hopper (e.g., `springer`), one flyer (e.g., `driftwing`), one ground variant (e.g., `skulker` with different stats). All with unique ids, sizes, palettes, spawn tags matching their mode.
6. **Spawn system** — `generateCreatureSpawns` reads `movementMode` from species and validates candidates per mode:
   - ground: solid floor under full width (existing)
   - hopper: solid floor OR landing cell within jump range
   - flyer: empty volume at spawn height, no floor required
   Returns mixed-mode list (3–5 total) under fixed seed.
7. **Creature.advance dispatch** — `Creature.advance` (new method on `Creature`) switches on `species.movementMode` and delegates to the mode's stepper. `Crawler.advance` becomes `GroundStepper.step`; `HopperStepper` and `FlyerStepper` are new files.
8. **Tests** — Per-mode tests for support, gravity, terrain blocking, death rules:
   - Hopper: jumps a 2-cell gap, steps up a 1-cell ledge, dies after airborne grace expires over void.
   - Flyer: hovers without falling, steers around a solid column, never dies from void.
   - Ground: existing `CrawlerTests` unchanged (byte-identical replay).
   - Mixed-mode spawn test: fixed seed produces at least one of each mode on valid terrain.
   - Deterministic replay: same seed + inputs replays identically for each mode (cross-seed matrix in slow tier).
9. **Capture proof** — Headless `CaptureComparison` run (240 ticks, fixed seed) shows at least hopper and flyer (plus ground) moving in generated caves.

### Out of scope (follow-up goals)
- **Swimmer mode** — moves only in liquid cells (water, oil, lava, acid, blood, slime, magicLiquid), flounders on land (slow horizontal, no jump), drowns in air after grace ticks.
- **Climber mode** — traverses vertical walls and ceilings (solid cells with `blocksCharacter`), gravity only when detached, dies if detached over void.
- **Burrower mode** — moves through soft materials (sand, slime, blood, gold, gunpowder), treats solid rock as wall, dies in empty air.
- Additional species for deferred modes.
- Pathfinding integration (that is `creature-ai-pathfinding`).

## NON-GOALS
- No AI/pathfinding changes; hoppers and flyers reuse the existing `idle→wander→chase→attack` state machine (direction decisions only).
- No new material reactions, fluids, or rendering changes beyond palette keys.
- No save-codec changes (creature state remains session-scoped, not in `SimulationSnapshot.digest`).
- No iOS-specific work; macOS validation only.

## ACCEPTANCE
1. **Catalog & types** — `CreatureSpecies.movementMode` is a `MovementMode` enum; `speciesCatalog` has 6 entries (3 original ground + 1 hopper + 1 flyer + 1 ground variant), all fields valid, unique ids.
2. **Steppers** — `GroundStepper`, `HopperStepper`, `FlyerStepper` each in their own file; `Creature.advance` dispatches by mode; `Crawler.advance` removed (replaced by `GroundStepper` call).
3. **Per-mode death/support** — Hopper has airborne grace (default 12 ticks); flyer never falls; ground dies immediately when unsupported (existing behavior preserved).
4. **Spawns** — `generateCreatureSpawns` produces 3–5 creatures of mixed modes on valid terrain for a fixed seed; each spawn's mode validates against its own rules.
5. **Tests pass** — New test files `HopperTests.swift`, `FlyerTests.swift`, `CreatureMobilityTests.swift` (mixed spawn + replay) in default tier (< 3 s each). Existing `CrawlerTests` (15 tests) and `CreatureSpeciesTests` (6 tests) pass unchanged.
6. **Replay determinism** — Slow-tier matrix (64 seeds × 2 sizes) shows zero divergence for each mode.
7. **Capture** — `CaptureComparison --ticks 1800 --seed <fixed>` renders frames showing ground, hopper, and flyer creatures moving distinctly in the same cave.

## EVIDENCE REQUIRED
- Diff showing `CreatureSpecies.swift` (enum, 6 species), new `MovementMode.swift`, `HopperStepper.swift`, `FlyerStepper.swift`, updated `Creature.swift` (dispatch), updated `CreatureSpawn.swift`.
- Test output: `swift test --parallel -c release` passes (default tier ≤ 22 s, no test > 3 s).
- Slow-tier excerpt: `NOIRPX_SLOW_TESTS=1 swift test --parallel -c release --filter CreatureMobilityTests` shows zero replay divergence.
- Capture frames written to `frames.rgba` (or equivalent) with visible three-mode movement.
- Version bump: minor marketing version increment (e.g., 0.69.1 → 0.70.0) before build.

## RISKS
| Risk | Likelihood | Impact | Mitigation |
|------|------------|--------|------------|
| Hopper jump arc couples to material `blocksCharacter` in a way that breaks determinism across seeds | Medium | High | Stepper uses only `materialAt` lookups from completed tick; no RNG in movement. Unit tests lock arc geometry. |
| Flyer obstacle avoidance oscillates or gets stuck in narrow shafts | Medium | Medium | Simple deterministic rule: ray-cast 3 cells forward; if blocked, try up then down; else hold. No stateful pathfinding. |
| Mixed-mode spawn validation becomes O(n²) with per-mode checks | Low | Low | World is 256×128; candidate scan is already O(wh). Per-mode check is O(width×height) per candidate, same as ground. |
| Replay divergence from mode dispatch order | Low | High | `Creature.advance` iterates `creatures.indices` in array order (spawn order), same as today. Mode is data, not code path variance. |
| Capture tool fails in worktree (git checkout) | Low | Medium | Use scratch worktree per README; capture runs in CI-equivalent environment. |

## BLOCKED ITEMS
None. Dependency `creature-species-framework` is `done` (merged at main HEAD f65123a). The catalog, `Creature.Kind`, `CaveRun` creature array, and spawn pipeline exist and are stable.

---

### Follow-up goal entries (to append to GOALS.md after this slice lands)

```markdown
### creature-mobility-swimmer: Swimmers in liquids, flounder on land
- status: todo
- priority: 34.1
- track: noita
- depends: creature-mobility-archetypes
- areas: entities
- why: Liquids are a major biome feature. Creatures that live in water, oil, lava, or slime and cannot survive on land add a new hazard axis and make liquid pools meaningful.
- scope: Add `swimmer` MovementMode with liquid-only movement, flounder-on-land behavior, air-drowning grace ticks, and per-liquid-type speed modifiers. Add 2 original swimmer species (e.g., `gillworm`, `lavaeel`). Update spawn validation to require liquid volume. Tests: swimmer traverses water pool, dies in air after grace, ignores solid floor. Mixed-mode spawn includes swimmers. Replay determinism. Capture shows swimmer in liquid.
- acceptance:
  - Swimmer moves in water/oil/lava/slime/blood/magicLiquid, not in empty/air.
  - On land: 1/4 speed, no jump, dies after 30 ticks without liquid contact.
  - Spawn validation requires ≥ 6 liquid cells in body bounding box.
  - Mixed-mode level spawns swimmers in liquid pockets under fixed seed.
  - Same seed replays identically.
  - Capture proof shows swimmer in a liquid biome.

### creature-mobility-climber: Wall and ceiling climbers
- status: todo
- priority: 34.2
- track: noita
- depends: creature-mobility-archetypes
- areas: entities
- why: Vertical shafts and overhangs are unreadable if nothing uses them. Climbers turn ceilings into threat surfaces.
- scope: Add `climber` MovementMode: attaches to solid `blocksCharacter` cells on any side (floor, wall, ceiling), moves along attached surface, detaches only to jump to another surface or fall. Gravity applies only when detached. Death when detached over void. Add 2 original climber species (e.g., `wallhugger`, `ceilingskitter`). Spawn validation requires adjacent solid surface. Tests: climber traverses vertical wall, crosses ceiling, falls and dies when detached over void. Mixed-mode spawn includes climbers. Replay determinism. Capture shows climber on wall/ceiling.
- acceptance:
  - Climber moves along floor, wall, and ceiling contiguous solid cells.
  - Detaches only to reach another solid surface within 3 cells.
  - Dies if detached with no solid surface below within 10 cells.
  - Spawn validation requires solid cell adjacent to spawn box.
  - Mixed-mode level spawns climbers on walls/ceilings under fixed seed.
  - Same seed replays identically.
  - Capture proof shows climber on vertical surface.

### creature-mobility-burrower: Soft-terrain burrowers
- status: todo
- priority: 34.3
- track: noita
- depends: creature-mobility-archetypes
- areas: entities
- why: Tunneling creatures change how players read soft-material pockets (sand, slime, gold). Burrowers create dynamic paths and ambush from within terrain.
- scope: Add `burrower` MovementMode: moves through soft materials (sand, slime, blood, gold, gunpowder), treats hard solids (solid, pitch, ice, sanctuaryWall) as walls, does not require floor, dies in empty air after grace ticks. Leaves empty cells behind (tunnel). Add 2 original burrower species (e.g., `sandmole`, `slimeworm`). Spawn validation requires soft-material volume. Tests: burrower tunnels through sand, stops at rock, dies in air pocket. Mixed-mode spawn includes burrowers. Replay determinism. Capture shows burrower tunneling.
- acceptance:
  - Burrower moves through sand/slime/blood/gold/gunpowder at full speed.
  - Hard solids block movement; burrower pathfinds around or waits.
  - In empty air: survives 20 ticks, then dies.
  - Leaves empty cells (tunnel) in wake.
  - Spawn validation requires ≥ 8 soft-material cells in bounding box.
  - Mixed-mode level spawns burrowers in soft-material pockets under fixed seed.
  - Same seed replays identically.
  - Capture proof shows burrower tunneling.
```