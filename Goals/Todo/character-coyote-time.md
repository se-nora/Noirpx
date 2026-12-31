---
id: character-coyote-time
title: Allow a jump just after walking off a ledge
status: todo
priority: 50
complexity: 4
epic: player
depends: [character-input-buffer]
blocked-by: []
areas: [character]
group: character-controller
runner: claude
refinement-costs: 1.83
refinement-costs-general-purpose: 1.35
refinement-costs-manager: 0.48
---

## Why
PLAN.md pillar 5 (responsive input). A jump pressed a few ticks after the witch leaves a ledge does nothing, which feels like a dropped press.

## Scope
- A jump pressed in the first 5 ticks after the character stops being grounded counts as a grounded jump. 5 matches the jump buffer (`JumpInputBuffer.windowTicks`).
- The window opens only when the character leaves the ground without moving upward: walking off, or the ground being dug or falling away. It does not open after a jump, or a push or launch upward.
- One jump per window: jumping closes it. It composes with the jump buffer in `FixtureCharacter.advance`.
- A movement-blocking status closes the window, as it clears the buffer. Lifecycle changes and a loaded save start with it closed. It does not count down while the run is paused.
- State lives in `FixtureCharacter` and is part of its equality, not of the snapshot, digest, `RunSaveState` or the streamed save, like the buffer. `StreamedRunSaveLimits.validateCharacter` accepts a character saved inside the window.
- If `resumed-run-keeps-jump-press` has merged, the jump buffer is saved: then save the window the same way in both formats, and a save made inside it resumes with the coyote jump (this replaces "a loaded save starts with it closed" and the matching acceptance line).
- Bump `SaveCodec.rulesVersion` to the next value; re-record the save fixtures and scenario fingerprints that move.
- Record the rule in `docs/interfaces/character.md` and beside "Jump input buffer" in PLAN.md.
- Add a scenario: walk off a ledge, press jump a few ticks later, reach the far side.
- Out of scope: wall jumps, changing jump strength, levitation or the buffer length.

## Acceptance
- [ ] A press on the 5th airborne tick jumps; on the 6th it does not.
- [ ] A jump followed by another press in the air does not jump twice.
- [ ] No coyote jump after an upward push, or after a movement-blocking status.
- [ ] Ground removed under a standing character opens the window.
- [ ] A save made inside the window loads, and the loaded run has no coyote jump.
- [ ] Replay gate (`scripts/replay-gate.sh`) passes with the same digest at different worker counts.
- [ ] A scenario test shows the late jump lands on the far side within the time box; the MP4 path is in the QA evidence.

## Result

Written at delivery.
