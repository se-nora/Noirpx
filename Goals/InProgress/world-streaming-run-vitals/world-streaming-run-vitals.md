---
id: world-streaming-run-vitals
title: Player health, hazards and death in the streamed run
status: inprogress
priority: 17
complexity: 2
track: noita
depends: [streamed-showcase-capture, streamed-run-vitals-core, streamed-run-vitals-host]
blocked-by: []
areas: [player, sim-rules, host, streaming]
group: world-streaming-run-vitals
runner: claude
---

## Why
A streamed run has no stakes: the character has no health, takes no fall,
fire, lava or acid damage and cannot die, and the HUD shows a neutral health
value. PLAN.md names vitals as a gap between the streamed world and a playable
run, and `world-continuous-descent` needs them before the streamed world can
carry a whole run. Serves PLAN.md pillar 5 (Player survival kit).

## Scope
Parent of three sub-goals; this file is the closing check, not an
implementation pass.

- `streamed-showcase-capture`: the scenario and capture tools can run a
  `StreamedRun`, so streamed goals can ship showcase videos.
- `streamed-run-vitals-core`: health, damage and death in `StreamedRun`, from
  player-vitals rules shared with `CaveRun`.
- `streamed-run-vitals-host`: the app publishes and shows them, stops at death
  and restarts.
- Non-goals: creatures and creature damage (`world-streaming-creatures`),
  typed damage and status effects (`health-damage-system`,
  `player-typed-damage`), perks, gold and flask in the streamed run
  (`world-continuous-descent`).

## Acceptance
- All three sub-goals are merged.
- PLAN.md's streamed-world state and `docs/interfaces/world-streaming.md` no
  longer list health, hazard damage or death as missing from the streamed run.
- `swift test -c release` and `scripts/replay-gate.sh` pass.
- Showcase scenario: covered by `streamed-run-vitals-host`; this closing pass
  adds none.
