---
id: resumed-run-keeps-jump-press
title: A resumed run keeps the waiting jump and the levitation left
status: todo
priority: 60
complexity: 4
epic: saves
depends: [larger-witch-body]
blocked-by: []
areas: [character, persistence-core, streaming]
group: resumed-run-keeps-creature-paths
runner: claude
---

## Why

PLAN.md: fixed ticks and seeded reproducibility. A jump press that still waits for the ground is not saved, so the
resumed witch does not jump when the run played on does. A resumed walk differed in 2 of 40 worlds of 1024 x 512 (0 of
40 before the caves got more room) and in 1 of 60 of 512 x 256 (1 of 60 before). A loaded Cave Run also refills the
levitation energy, so saving and loading in mid-air gives a full bar; the streamed save already keeps it.

Decided: both saves keep the jump press, and the Cave Run save keeps the levitation energy.

## Scope

- Save the jump buffer (`FixtureCharacter.jumpBuffer`, one byte) in the Cave Run (NRSV) and streamed (NRSW) formats.
- Save `levitationEnergy` in the Cave Run format. Restore stops refilling it. Level transitions and sanctuary entry and
  exit keep refilling it.
- If `character-coyote-time` has merged, save its window the same way, in both formats.
- Take the next free NRSV and NRSW versions. Older saves are refused as incompatible, without marking the slot damaged.
  `rulesVersion` and `digestVersion` do not change; pinned save bytes and sizes are recorded again.
- A movement-blocking status still clears the buffer (`clearJumpBuffer()` stays).
- Change the tests that pin or assume the old rule, as read on 2026-12-31: `CaveRunJumpBufferTests` (restored buffer
  empty), `SaveResumeTests` (`clearJumpBuffer()` on the control), `StreamedRunSaveResumeTests` and `DebrisSaveTests`
  (empty buffer as a precondition), and the restore case of
  `PerkExpansionTests.testEveryLevelTransitionAndRestoreStartsWithFullLevitation`.
- Update `docs/interfaces/save-format.md`, `character.md` and `cave-world-and-cave-run.md`.
- No showcase scenario: a scenario cannot show a save and reload.
- Out of scope: creature paths (`resumed-run-keeps-creature-paths`), shots and rigid bodies in flight
  (`resumed-run-keeps-shots-in-flight`), the kick timer and the liquid remainder. `character_position` is not part of
  `sessionDigest`, so tests must compare character state.

## Acceptance

- [ ] In a Cave Run and in a streamed run, a save made on each tick a press can wait resumes so that the witch jumps on
      the same tick as in the run played on, with equal character state on every tick after.
- [ ] A Cave Run saved in mid-air with part of the levitation spent resumes with the same energy and the same positions
      while the jump is held.
- [ ] A jump value or a levitation value out of range, and an older save version, are each refused with a named error.
- [ ] `SaveResumeTests` passes without clearing the control's jump buffer.
- [ ] `save-format.md` no longer lists the jump buffer as unsaved.
- [ ] `## Result` states the growth of each save format in bytes.

## Result

Written at delivery.
