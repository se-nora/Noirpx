---
id: character-input-buffer
title: Character input buffer (jump)
status: inprogress
priority: 50
complexity: 4
track: noita
depends: [character-dig]
blocked-by: []
areas: [character]
runner: claude
group: character-controller
---

## Why

Noita buffers jump input for ~5 frames so that pressing jump slightly before landing still jumps. Current implementation only checks `jump` on the exact tick; this adds a ring buffer for jump presses.

## Scope

Add a 5-frame jump input buffer to `CaveRun` / `FixtureCharacter`:

- **Buffer**: Ring buffer of 5 `Bool` (jump pressed this frame)
- **Write**: Host writes `jumpPressed` each frame into buffer at `frameIndex % 5`
- **Consume**: On `FixtureCharacter.advance`, if `grounded` and any of the last 5 frames had `jumpPressed == true`, consume one buffered press (act as if `jump == true` this tick) and clear that slot
- **Integration**: `CaveRun.advance(horizontal:jump:heldJump:)` signature unchanged; host computes effective `jump` from buffer and passes it
- **Determinism**: Buffer state is part of `CaveRun` session state (not in snapshot/digest); same seed + same host input frames = identical trajectory

## Acceptance

- Jump buffered 5 frames; pressing jump 1-5 frames before landing triggers jump on landing tick
- Deterministic replay test passes with buffered vs non-buffered inputs
- No presentation-layer mutation; buffer managed by host, consumed by simulation
- Buffer clears on lifecycle changes (new run, sanctuary enter/exit, window focus loss)