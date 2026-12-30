---
id: character-input-buffer-focus-clear
title: Forget a buffered jump when the app loses focus
status: todo
priority: 45
complexity: 4
epic: controls
depends: [character-input-buffer]
blocked-by: []
areas: [character, app-host, simulation-worker, input-adapters]
runner: claude
refinement-costs: 1.83
refinement-costs-general-purpose: 1.35
refinement-costs-manager: 0.48
---

## Why
PLAN.md pillar 5 (responsive input). Controls reset on focus loss, but a jump already buffered in the simulation survives and can fire on the next landing without a new press.

## Scope
- The clear travels in the recorded input, so replays match: a one-shot `inputReset` in `InputSnapshot` (`Sources/InputAdapters/InputSnapshot.swift`), off when missing.
- `GameModel.resetInput` (`AppleHost/GameModel.swift`) sets it. That covers macOS window focus loss and iOS scene phase changes, which already reach `resetClock`. A reset also drops an unconsumed jump press still waiting in `AppleHost/InputSlot.swift`.
- The worker clears the jump buffer before it applies that tick's jump, so a press made after the return still counts. `CaveRun` and `StreamedRun` each get the call, on top of `FixtureCharacter.clearJumpBuffer()`.
- Pause does not clear the buffer (it is frozen while paused, `docs/interfaces/character.md`). A single cancelled touch does not either.
- No rules version bump: the same inputs without the flag behave as before. Older recordings lack it.
- Update `docs/interfaces/character.md` and `docs/interfaces/host-and-input.md`.
- Out of scope: the buffer length, coyote time (`character-coyote-time` has no press to clear), other buffers.

No showcase scenario fits: scenarios have no focus. Say so in `## Result`.

## Acceptance
- [ ] A test presses jump 3 ticks before landing, resets 2 ticks before, and no jump happens on landing; the same run without the reset jumps.
- [ ] A press made after the reset still jumps, also when both arrive in one snapshot.
- [ ] The test holds for Cave Run and the streamed run.
- [ ] A host test shows focus loss and a scene phase change set the flag once and drop a pending jump press; pause does neither.
- [ ] A recording containing the reset replays to the same digest.
- [ ] Nothing in rendering or presentation changes the run.

## Result

Written at delivery.
