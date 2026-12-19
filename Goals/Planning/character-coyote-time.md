---
id: character-coyote-time
title: Character coyote time (jump shortly after leaving a ledge)
status: planning
priority: 50
complexity: 4
track: noita
depends: [character-input-buffer]
blocked-by: []
areas: [character]
runner: claude
group: character-controller
---

## Why

The jump buffer (`character-input-buffer`) forgives a press made slightly before landing. Its counterpart is coyote time: a jump pressed a few ticks after walking off a ledge still jumps, so a late press does not feel dropped. It is a separate behavior change on `FixtureCharacter` and changes character results for identical inputs, so it needs its own `SaveCodec.rulesVersion` bump (28 to the next value) and must not be folded into the buffer goal.

## Scope

- `FixtureCharacter` allows a jump for N character ticks after the character stops being grounded by walking off a ledge (not after jumping, not after being launched or after a movement-blocking status). Choose N with the same measure-then-justify approach the buffer used and record it in `docs/interfaces/character.md` and the PLAN.md decision.
- A coyote jump consumes the allowance; it composes with the jump buffer (a buffered press that lands inside the window still fires once, never twice).
- Coyote state is simulation-owned like the buffer: in `FixtureCharacter` equality, not in snapshot, digest, `RunSaveState` or the streamed save; every lifecycle transition starts it empty, and `StreamedRunSaveLimits.validateCharacter` must keep accepting a save taken mid-window.
- Bump `SaveCodec.rulesVersion`, re-record the Sanctuary save fixture and say in `docs/interfaces/save-format.md` that older saves and replays are rejected.
- One showcase scenario in `Sources/SandboxScenarios/Scenarios/` (AGENTS.md "Showcase scenarios"): the character walks off a ledge, presses jump N-1 ticks later and jumps in the air; `durationTicks` justified by the measured ticks, with a test that the jump happens inside the time box.
- Out of scope: variable jump height, wall jumps, any change to the buffer window.

## Acceptance

- A jump pressed within N ticks after walking off a ledge fires; at N+1 ticks it does not.
- A jump from the ground, a jump just taken, and a launched character do not get a second jump from coyote time.
- Buffer and coyote together produce exactly one jump per press.
- `scripts/replay-gate.sh` passes; the rules version is bumped and saves from the previous version are rejected.
- The showcase scenario's test shows the late jump within its time box, and its rendered MP4 path is part of the QA evidence.
