---
id: explosion-propagation
title: Explosions that read as shockwaves (round, shadowed, felt)
status: inprogress
priority: 18
complexity: 3
track: noita
depends: [explosion-blast-shape, explosion-damage-events, explosion-camera-shake, explosion-cap-claims, explosion-power-tuning]
blocked-by: []
areas: [sim-engine, sim-rules, entities, rendering]
group: explosion-propagation
runner: claude
---

## Why

Explosions are the main world-shaping tool of the genre (PLAN.md pillar 1). The basics exist: queued explosions with chain reactions, blast flash, debris particles, rigid-body impulses, an audio event and creature and player damage (merged as `explosions`, `projectile-entities`, `explosion-impact-feedback`, `particles-debris`, `explosion-bugfix`). Three things still make a blast read as a rule-table edit instead of a shockwave: the crater is a square with no falloff and ignores walls, only the last explosion of a tick deals damage, and the camera does not react although the trauma consumer exists. Each gap is its own sub-goal; this parent closes the group.

## Scope

Parent of three sub-goals in `Goals/Todo/explosion-propagation/`:

1. `explosion-blast-shape`: round blast with distance falloff, wall shadowing and a crumbled rim.
2. `explosion-damage-events`: every explosion of a tick damages creatures and the player.
3. `explosion-camera-shake`: the render frame carries an explosion camera event.

The parent itself, after the three merge:
- One showcase scenario that shows all three in a single time box: a blast next to a wall (shadow visible), a chained second blast in the same tick window, a creature in range, and visible camera shake.
- The PLAN.md gap table and pillar text describe explosions as they are.

Non-goals for the whole group: new debris kinds (gold nuggets, flask debris), knockback (owned by `health-damage-system`), heat pulses beyond the existing fire and steam conversion, environmental explosion sources (the `world-dynamic-events` group), audio changes, a per-tick breadth-first pressure solver.

## Acceptance

- [ ] The three sub-goals are in `Goals/Merged/`.
- [ ] The combined scenario is in `SandboxCatalog.all`, its test asserts within the time box: cells behind the wall survive, both explosions damage the creature, and the frame of the blast tick carries an explosion camera event.
- [ ] The MP4 from `.build/release/CaptureComparison --scenario <id> --out .goal/showcase/<id>.mp4` is named with its absolute path in the QA evidence.
- [ ] PLAN.md no longer lists explosions as missing.

## Result

Added the showcase scenario `explosion-propagation` (54 ticks, last entry of `SandboxCatalog.all`;
files: `Sources/SandboxScenarios/Scenarios/ExplosionPropagation.swift`,
`Tests/SandboxScenariosTests/ExplosionPropagationTests.swift`, fingerprint
`Tests/ScenarioFingerprints/explosion-propagation.txt`, the pinned Cave Run list in
`AppleHostTests/GameModelSandboxTests.swift`). A painted blast at tick 10 and a chained gunpowder
blast both fire on tick 11. A crystal wall shadows the rock behind it (checked every tick), the
open-side probe is inside the blast's flash cells, the player keeps full health, and the frame of
tick 11 carries exactly one `.explosion` camera event (none on any other tick). PLAN.md now lists
explosions, debris and rigid bodies as Have; Missing keeps only `material-reaction-graph` and
`rigid-body-buoyancy`, and the explosion decision text states the per-tick event order.
MP4: `/Users/nora/Noirpx-worktrees/explosion-propagation/.goal/showcase/explosion-propagation.mp4`
(27 frames at 30 fps, rendered by `scripts/showcase-videos.sh`).

Deviation from the acceptance wording "both explosions damage the creature": one creature cannot
take two events and survive the first. The weakest explosion event has power 100, the largest
creature health is 60, and armor halves damage to 50, which still exceeds the 8 HP of armored
species, so a creature in reach of an event dies from it, and a creature killed by an earlier event
takes no later one. The scenario uses two crawlers, each reachable by exactly one of the two events
of the same tick; both die on tick 11 with `lastDamageSource == .explosion` (a last-event-only rule
would have left one alive). The test comments and PLAN.md record this.

Camera shake is asserted as a render-frame event, not seen in the MP4: `CaptureComparison` does not
run `CameraController`. The existing Todo goal `camera-shake-visible` covers making shake visible.

Follow-ups (not done here): a creature whose floor is blown out or whose body is filled by landing
debris dies from the movement death rule before explosion damage applies, so its kill source stays
empty; `creature-spawner-nests-destruction` still names `Simulation.lastExplosionDamage`, which is
now `explosionDamageEvents`; the "16 materials" figure in PLAN.md is probably stale (21 enum cases).

Unverified: the Release app capture reopens the sandbox at tick 54 (headless cannot restart or
seek), so there is no pre-blast app capture, and the app's end-state creature bodies render
grey-white where the MP4 shows dark red (cause not explained); visual check recorded UNVERIFIED.
`AppleHostTests` (the pinned list edit) runs only under `--full`, so it was checked by reading
only. No iPhone evidence.
