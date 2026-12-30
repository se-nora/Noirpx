---
id: player-breath-and-drowning
title: Give the player limited breath under liquid
status: todo
priority: 44
track: noita
complexity: 6
depends: [character-liquid-buoyancy, player-harm-step, streamed-run-harm-rules, larger-witch-body]
blocked-by: []
areas: [sim-rules, player, character, streaming, persistence-core, app-host, hud]
runner: claude
refinement-costs: 5.45
refinement-costs-architect: 2.54
refinement-costs-manager: 2.91
---

## Why

Liquid is a large part of the world (flooded biomes, lava and acid pools), and
once the player can sink and swim, staying under costs nothing. An air supply
makes water a hazard to plan around, as in the genre.

## Scope

Head under liquid:

- The head is under when more than half of the cells in a head band are a
  material with `isLiquid`. Solid, unreadable and non-resident cells are not
  liquid.
- The head band is the rows her head fills, as named constants beside
  `FixtureCharacter.width/height` (rows 10-13 from the soles, 28 cells, in the
  planned 7x16 body). The top two rows of that body are only her hat, and
  "every cell" would fail on the gaps drained liquid leaves.
- Reuse the cell-counting helper that `character-liquid-buoyancy` adds.

Breath rule:

- `PlayerVitals` holds an integer breath value and a drowning damage timer and
  applies the rule in the "what she stands in" step from `player-harm-step`, so
  both runs share it. Order: contact, statuses, status countdown, drowning,
  fall.
- First values as named constants, not playtested: 600 ticks of breath; -1 per
  tick under; at zero breath the timer counts to 30 and then deals 5 health;
  any tick with the head out clears the timer and adds 10 breath, up to 600.
- Own damage cause `drowning` (display name "drowning", physical type, its own
  save code), at the normal damage scale, so glass cannon takes 7.5 per hit.
  No other perk or immunity affects it.
- Sanctuary: entering the Cave Run sanctuary gives full breath. In a streamed
  sanctuary room the head counts as out of liquid (breath refills, no damage);
  if `streamed-run-harm-rules` skips the whole step there, the refill still
  runs. A new level starts with full breath.
- Death by drowning uses the existing death screen and run end.

HUD:

- While breath is not full, a fifth bar "BR" under the four existing bars, which
  do not move. It is published through the snapshot bundle for both runs, on
  macOS and iOS. Its height counts in the HUD cluster height, so the wand strip
  and sanctuary panel move down with it. Add a `hud-breath` `UICatalog` entry.

Saves:

- Breath and timer are saved in both run save formats; take the next free format
  version of each and bump `SaveCodec.rulesVersion`. Add the cause to
  `StreamedRun.damageCauses` and update the streamed maximum save size wherever
  it is pinned. Old saves are refused by the existing version errors; no
  migration.
- Validation: breath 0...600, timer 0...29, timer above 0 only at breath 0.
- Session and state digests fold both values only while breath is not full.

Showcase:

- A new scenario: the player sinks into a deep pool, the meter runs out, she
  takes damage, swims up and the meter refills. Add an optional starting breath
  to `SandboxScenario` to keep the time box short.
- The capture cannot draw the meter today: pass breath through the HUD state in
  `Sources/CaptureComparison/ScenarioRender.swift` for both run kinds.

Docs: `docs/interfaces/save-format.md`, `hud.md`, `world-streaming.md` and
`cave-world-and-cave-run.md` describe breath.

Out of scope: creatures drowning, suffocation in gas or buried in solids, perks
or items against drowning, new sounds or poses, any change to liquid movement or
contact damage, showing the meter in in-app scenario playback.

## Acceptance

- [ ] With the head under for 600 ticks, breath is 0 and health is unchanged.
      Health then drops by 5 on ticks 630 and 660, and a 100 health player dies
      on tick 1,200 with cause "drowning".
- [ ] With exactly half of the head band liquid breath does not drain; with one
      cell more it does. A test ties the band to the `WitchRig` head joint and
      keeps it below the hat tip.
- [ ] Liquid up to the chest, or covering only the hat rows, does not drain
      breath.
- [ ] A loop over `Material.allCases` shows that exactly the `isLiquid`
      materials drain. Non-resident cells do not.
- [ ] One tick with the head out clears the damage timer and adds 10 breath.
      From 0, breath is full after 60 ticks.
- [ ] In a deep pool, a player without levitation energy who holds jump reaches
      the surface from below, and from then on breath does not drain for 300
      ticks.
- [ ] In each run a test drains breath, takes drowning damage and dies of it.
      Glass cannon takes 7.5 health per hit.
- [ ] Entering the Cave Run sanctuary or a new level gives full breath. In a
      streamed sanctuary room under liquid, breath refills and health does not
      drop.
- [ ] In both runs, a save made with breath partly used, and one made mid-timer
      at breath 0, resume with the same next damage tick and digest as the run
      that was not saved. A run dead by drowning round-trips.
- [ ] Older save versions and out-of-range breath or timer values are refused
      with typed errors.
- [ ] A run whose head never goes under keeps its digest. Every re-recorded
      golden and fingerprint is named in `## Result`.
- [ ] The breath bar shows only while breath is not full, in both runs (host
      test on the bundle). It overlaps neither the wand strip nor the boss bar
      at the catalog's macOS and iPhone sizes, and `hud-breath` exists in the
      catalog.
- [ ] A test shows drain, first damage, surfacing and full refill inside the
      showcase time box. The MP4 shows the health caption and the breath bar.
