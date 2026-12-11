---
id: player-status-hazard-mapping
title: Player material contact applies status effects
status: inprogress
priority: 26
complexity: 4
track: noita
depends: [player-status-effect-slots]
blocked-by: []
areas: [sim-rules, character]
runner: claude
group: player-status-effects
---

## Why

Player material contact deals HP damage on every tick (per touching cell for lava and acid, a flat 0.033 HP for fire, held in thousandths) with no status effects. Fire should apply burning, acid should apply poisoned, ice should apply frozen, and explosion should apply stunned. This makes material interactions *feel* distinct and creates the "everything is dangerous" loop from PLAN.md pillar 5. Depends on `player-status-effect-slots` for the slot and tick infrastructure.

## Scope

- In `CaveRun.advance` material damage section (after `advanceCreatures`, before fall damage), map hazardous material contact to status applications:
  - Fire/lava contact → apply `burning` (3s = 180 ticks, potency 5 DPS for fire; lava contact also applies burning per creature table conventions)
  - Acid contact → apply `poisoned` (4s = 240 ticks, potency 3 DPS)
  - Ice contact while wet → apply `frozen` (2s = 120 ticks, potency 0; movement/attack block comes from the tick pipeline)
  - Explosion damage → apply `stunned` (1s = 60 ticks, potency 0)
- Status application uses the refresh rule (`max` on remainingTicks/potency) so re-exposure extends rather than stacking
- Existing raw HP damage from materials continues to apply (statuses are additive, not a replacement)
- Fire immunity perk (`perkFireImmunity`) blocks fire/lava/acid damage and status application, consistent with current behavior
- Explosion immunity perk (`perkExplosionImmunity`) blocks explosion status

Out of scope:
- Spread of burning to adjacent flammable cells — follow-up goal
- Shatter on hit while frozen — follow-up goal
- Wet status from water contact — follow-up goal (frozen requires wet as a precondition)
- Creature status mapping (already implemented)

## Acceptance

- [ ] Standing in fire for ≥1 tick applies `burning` (180 ticks, potency 5)
- [ ] Standing in acid for ≥1 tick applies `poisoned` (240 ticks, potency 3)
- [ ] Standing on ice while wet applies `frozen` (120 ticks)
- [ ] Point-blank explosion applies `stunned` (60 ticks)
- [ ] Re-exposure to the same hazard refreshes duration via `max` rule (does not stack)
- [ ] Fire immunity perk blocks fire/lava/acid status application
- [ ] Explosion immunity perk blocks explosion `stunned`
- [ ] Raw HP damage from materials still applies alongside statuses

## Result

Player material contact now applies statuses next to the unchanged raw damage, through `CaveRun.applyPlayerStatus`:
- fire cell (1 cell) -> burning 180/5 (`.materialFire`); lava or acid from the 2-cell damaging minimum -> burning 180/5 (`.materialLava`) / poisoned 240/3 (`.materialAcid`); fire immunity blocks all three.
- wet plus any `.ice` cell in the support row (the row under the feet) -> frozen 120/0 (`.materialIce`), wet kept; fire immunity does not block it.
- a blast that reaches the body (including radius 0) -> stunned 60/0 (`.explosion`), applied after the shot damage; explosion immunity blocks it.
- no status is applied once the run is no longer playing; a lethal raw lava/acid tick keeps `.lava`/`.acid`, a death on the status step is attributed `.fire`/`.poison`.
Existing tests whose numbers move were re-derived and edited with comments (fire is now 116/tick, lava +83, acid +50; `fireThroughPlayer` gets fire immunity). New `PlayerHazardStatusTests` (30 tests). Docs (`docs/interfaces/cave-world-and-cave-run.md`) and a PLAN.md bullet updated.
Showcase: new scenario `player-hazard-statuses` (acid poison outlasts contact; contact ticks 1-12, out at 13, last drop 251, 266 ticks); `hazard-damage-ticks` re-timed (death tick 47 -> 45, 65 ticks, final blow still `.lava`). Only those two fingerprints moved; goldens did not move. MP4: `.goal/showcase/player-hazard-statuses.mp4` (shows the HP caption only).
Checks: SimulationCoreTests+SandboxScenariosTests 1738 passed / 0 failed; `scripts/checks.sh --quick` with the warning gate PASS. Code review APPROVE; QA skipped: sim-only goal (areas sim-rules, character), no host/render/HUD paths touched, review and test give evidence for every criterion; visual check not required.
Unverified / limits: frozen cannot occur in real play until water makes the player wet, and stunned/frozen have no movement or casting effect and no HUD indicator yet; all of that is the open parent goal `player-status-effects` (wet, blocking, HUD), so no new follow-up goals were created. Digest values move for runs where the player touches fire/lava/acid or a blast reaches the body; no golden covers such a run. The showcase MP4 content was not viewed by any stage. Four review nits left unfixed to keep the approval valid: stale comment at `PlayerDamageModelTests.swift:573`, a missing test for blast-survived-then-lethal-shot, a missing space at `SandboxShowcaseTests.swift:769`, and step-7 wording in the doc.
