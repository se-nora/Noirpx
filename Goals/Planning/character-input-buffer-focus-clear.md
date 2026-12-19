---
id: character-input-buffer-focus-clear
title: Clear the jump buffer on window focus loss, replay-safe
status: planning
priority: 45
complexity: 4
track: noita
depends: [character-input-buffer]
blocked-by: []
areas: [character, app-host, simulation-worker]
runner: claude
---

## Why

`character-input-buffer` added a simulation-owned jump buffer (a press stays eligible for 5 character ticks) but could not meet its criterion that window focus loss clears it. On focus loss the host resets its controls and the simulation keeps ticking with `jump = false`, so a pending press expires within at most 4 character ticks instead of being cleared at once. A worker-side clear that bypasses the recorded input would break replay: the replay log records the raw per-tick jump, so the clear has to be visible in the recorded input.

## Scope

- Make focus loss reach the simulation through the recorded per-tick input (a clear-input event recorded once per tick, or the existing control reset carried in the recorded input), so a replay of the same log is bit-identical to the live run.
- `FixtureCharacter` / `CaveRun` clear the jump buffer when that recorded event arrives; the clear is not new simulation state outside the input and stays out of snapshot, digest and save.
- Wire it for macOS focus loss; check whether iOS (app backgrounding, touch cancel) needs the same event and cover it if the path is shared.
- If the recorded input changes what a replay does, bump `SaveCodec.rulesVersion` and say so in `docs/interfaces/save-format.md`; if it only adds a field that is absent in old logs with identical behavior, justify why no bump is needed.
- Out of scope: coyote time (`character-coyote-time`), other input buffers, changing the 5-tick window.

## Acceptance

- After focus loss, a press buffered before it never fires on the next landing.
- `scripts/replay-gate.sh` passes, and a replay containing a focus-loss clear mid-window reproduces the live run bit for bit.
- A test covers focus loss in the middle of the window (press at E-3, clear at E-2, no jump at E) and a negative control without the clear (jump at E).
- No presentation-layer mutation; the buffer is still consumed by the simulation only.
