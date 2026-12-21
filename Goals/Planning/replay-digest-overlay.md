---
id: replay-digest-overlay
title: Show the recorded and replayed digest during hosted playback
status: planning
priority: 40
complexity: 3
track: infra
depends: [replay-host-playback]
blocked-by: []
areas: [app-host, hud]
runner: claude
group: input-controls-core
---

## Why

The manual verification of replay (docs/manual-verification-report.md, row R7)
found no digest overlay in the host. Once a replay plays in a hosted run
(replay-host-playback), a tester has no way to see whether the replayed
`SimulationSnapshot.digest` matches the recorded one tick by tick.

## Scope

- While a hosted replay plays, show the current tick, the digest recorded in the
  file for that tick, the digest of the live snapshot, and a match or mismatch
  flag. Show the tick of the first mismatch once one occurs and keep it visible.
- Show it only during hosted playback; a live run shows no overlay.
- Add the overlay's states (match, mismatch) to the UI catalog
  (`Sources/HUDRender/UICatalog.swift`) and a headless route if a screen changes.
- Out of scope: playing the file back (replay-host-playback) and streamed runs
  (replay-streamed-run-playback).

## Acceptance

- Hosted test: playing a recorded cave run shows equal recorded and replayed
  digests on every tick and no mismatch flag; playing the same file with one
  changed recorded digest shows the mismatch flag on exactly that tick.
- A live run, and a run after playback ended, show no overlay.
- UI catalog pictures show the match and the mismatch states.
- Manual: a capture of the overlay during a replay playback is named in Result.
- Zero new warnings; replay-gate digests unchanged.
