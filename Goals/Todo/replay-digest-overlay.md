---
id: replay-digest-overlay
title: Show the recorded and replayed digest during hosted playback
status: todo
priority: 40
complexity: 3
track: infra
depends: [replay-host-playback]
blocked-by: []
areas: [app-host, hud]
runner: claude
group: input-controls-core
refinement-costs: 1.79
refinement-costs-architect: 0.90
refinement-costs-manager: 0.89
---

## Why

When a replay diverges from its recording, the first differing tick is the
useful fact, and it is not on screen: the host has no digest overlay
(docs/manual-verification-report.md, row R7). Serves seeded reproducibility
(PLAN.md decisions "Replay playback" and "Replay claim is narrow") and pillar 6,
readable presentation.

## Scope

- A small HUD component of its own, shown only while the host publishes a
  playback status (replay-host-playback). It works with the debug panel closed.
- It shows the current tick, the recorded digest, the live digest and a match
  or mismatch flag. Once a mismatch occurs, the first mismatching tick stays on
  screen.
- On a tick without a recorded digest it shows the last compared tick.
- It reads the published status and never computes a digest itself.
- Add `replay-digest-match` and `replay-digest-mismatch` to
  `Sources/HUDRender/UICatalog.swift`.
- Non-goals: worker or file format changes, playback controls, streamed runs.

## Acceptance

- Component tests cover match, mismatch, a tick without a digest, and ended.
- Hosted test: playing a file with one changed recorded digest flags exactly
  that tick, and the first-mismatch line stays while later ticks match.
- The overlay is absent in a live run and after playback has stopped.
- UI catalog pictures show the match and the mismatch states.
- A headless capture of each state during a playback is opened, described and
  named in `## Result`; report row R7 is updated.
- `## Result` says why there is no showcase scenario.
- Zero new warnings; replay-gate digests unchanged.
