---
id: audio-spatial-fix-listener-lock
title: Fix AudioEngine.play() listenerLock data race
status: inprogress
priority: 10
track: noita
depends: [audio-spatial]
blocked-by: []
areas: [audio, host]
group: audio
---

## Why

Review found a data race in `AudioEngine.play()`: it reads `_listenerPosition` directly (line 214) while `GameModel.update(at:)` writes via the locked `listenerPosition` setter on the main thread. `CellPosition?` is a 24-byte optional struct, so unsynchronized access can produce torn reads. The comment on line 209 claims computation happens "under listenerLock" but the code bypasses it.

## Scope

- Change `let listenerPos = _listenerPosition ?? eventPos` to `let listenerPos = listenerPosition ?? eventPos` in `AudioEngine.play()`.
- Verify with Thread Sanitizer (`-sanitize=thread` or Xcode scheme Diagnostics → Thread Sanitizer).
- No functional change; fix is purely synchronization.

## Acceptance

- Thread Sanitizer reports no data race on `AudioEngine.listenerPosition` / `_listenerPosition`.
- Existing tests still pass.
- No behavior change in pan/gain computation.

## Non-Goals

- Refactor lock granularity (NSLock is fine for this single ivar).
- Add spatial tests (separate goal).

## Result

