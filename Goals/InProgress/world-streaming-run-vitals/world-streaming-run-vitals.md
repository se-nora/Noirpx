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

## Result

Closing check. All three sub-goals are merged (streamed-showcase-capture 0.295.0, streamed-run-vitals-core 0.322.0, streamed-run-vitals-host 0.331.0): a streamed run takes creature, contact and fall damage, shows its health in the HUD and opens the death screen with depth and cause. PLAN.md no longer lists streamed health and death as missing, and its Survival kit row now matches what play can reach (Cave Run has health, burning and poison, a stun with no effect yet, levitation and a flask; the streamed run has health, levitation and the death screen but no statuses or flask). world-streaming.md, host-and-input.md and README already matched the code and are unchanged. Follow-up filed: `session-best-death-latch`.

Evidence: focused core and scenario suites for streamed vitals and death, 44 tests passed; `scripts/replay-gate.sh` 8 of 8; `scripts/checks.sh --quick` 3172 XCTest passed, 45 skipped, 31 Swift Testing passed. Release headless captures, recorded with `goalq.py visual` PASS: `build/launch/streamed-hurt-run/streamed-hurt.png` (streamed HUD with the Depth line, health 78) and `build/launch/streamed-died-run/streamed-died.png` (death screen, Depth 2217, cause fall). The full release suite and all AppleHostTests run in the delivery gate (`merge-goal.sh --checks full`), which refuses the merge on failure.

No showcase: docs-only closing pass; `streamed-fall-then-hazard` (from streamed-run-vitals-host) covers the behaviour.

`streamed-sandbox-playback` in this group is not part of this parent and stays open.

Unverified: physical device; a separate focused run of the streamed host tests (no build slot); New Run or Return to Title clicked after a streamed death; creature and contact damage seen in the running app (both captures are fall damage); the routes streamed-run, streamed-gallery and explosion-brush use random seeds, but no capture is known to have died (not filed).
