---
id: audio-material-contact
title: Hook material reactions → audio events
status: planning
priority: 24
complexity: 1
track: noita
depends: [audio-core, material-reactions]
blocked-by: []
areas: [audio, sim-rules]
group: audio
---

## Why

Material interactions (water splashing, fire crackling, acid hissing, etc.) need to emit audio events. This depends on the `material-reactions` goal which will define the reaction system.

## Scope

- In `material-reactions` implementation (future goal), call `simulation.audioPlayback?.play(.materialContact(...))` when a reaction occurs
- Event payload: material type, position, intensity (0-255 based on reaction magnitude), tick
- No asset loading here; assets in `audio-assets`

## Acceptance

- When `material-reactions` is implemented, material contact sounds play at correct position with intensity scaling
- No audio events emitted before `material-reactions` exists

## Non-Goals

- Defining the material reaction system itself (see `material-reactions`)

## Re-validate

Moved back to Planning because the goal file is out of date with the code.
The refinement pass must re-validate it against current `main` before it
returns to Todo: check whether the work is already delivered, rewrite Scope
and Acceptance to what is actually left, and set `complexity` again. If
nothing is left, drop it (`Goals/Dropped/<yyyy-MM-dd>.<id>.md` with a
`## Drop reason`) and remove it from its parent's `depends` in the same merge.

Found during the 2026-12-04 queue review:
- `Simulation.swift` already emits `.materialContact` audio events and `AudioRouter` handles them; `material-reactions` merged in 0.52.0. Likely delivered.

Found while refining `audio-assets-creature-vocals` (2026-12-05), to check:
- `AudioManifest.json` maps `impact-*` keys but no `impact-*.caf` file is in
  `AppleHost/Resources/Audio`, so a resolved impact asset loads nothing and does
  not fall back to `material-contact`.
- No call site of `emitMaterialContactAudio` was seen in that review (the hook
  in `Simulation.swift` is still marked as a placeholder), which would
  contradict the note above.

## Result