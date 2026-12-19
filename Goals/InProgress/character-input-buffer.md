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

## Result

The jump buffer is simulation-owned (`FixtureCharacter`, `Sources/SimulationCore/Entities/JumpInputBuffer.swift`) rather than host-side as the goal text proposed: all hosts and headless runners share `FixtureCharacter.advance` and the replay log records the raw per-tick jump, so a host-side effective jump would diverge from replay.

A press stays eligible for 5 character ticks: presses at E-4..E jump at E (E = the first grounded jump-check tick), a press at E-5 does not. The oldest pending press fires first, one press per jump; `heldJump` never buffers; movement-blocking statuses clear it (`CaveRun`). It is part of `FixtureCharacter` equality but not of the snapshot, the digest, `RunSaveState` or the streamed save, and every lifecycle transition (new run, restart, nextLevel, sanctuary enter and exit, restore) starts empty. `StreamedRunSaveLimits.validateCharacter` compares against a copy with the buffer cleared (otherwise every streamed save with a buffered press would throw).

`SaveCodec.rulesVersion` went 27 -> 28 because character behavior changes for identical inputs: saves and replays recorded under 27 are rejected. The Sanctuary save fixture hash was re-recorded (only the 2 header bytes differ). BeaconRun shares `FixtureCharacter` and changes under the same version.

Showcase scenario `jump-buffer-landing` (`Sources/SandboxScenarios/Scenarios/JumpBufferLanding.swift`): the press is at tick 7 = E-4, measured L=10, E=11, apex at tick 22, `durationTicks` 24. Fingerprint `d5a56ce2a20e1efb`; no existing fingerprint moved. The MP4 is at `.goal/showcase/jump-buffer-landing.mp4` (pruned with the worktree). The `AppleHostTests/GameModelSandboxTests` catalog-order test got the new id.

Docs: `character.md`, `cave-world-and-cave-run.md`, `save-format.md`, `liquid-flow-velocity.md`, `snapshots-digest.md` and the PLAN.md "Jump input buffer" decision (with the way back). The ceiling oldest-first test uses presses at E-4 and E (not E-4/E-1) because the ceiling at y=9 makes the reland check E+4; a control assertion pins `relandCheck == E + windowTicks - 1`.

Evidence: opus review CHANGES REQUIRED (rules version not bumped), then APPROVE at 29a24bc9fa73. Tester PASS: focused 21-suite filter 1450 xctest passed, 0 failed, 8 skipped. `NOIRPX_WARNING_GATE=1 scripts/checks.sh --quick` exit 0 (3746 passed, 0 failed, 47 skipped, only baselined warnings). `scripts/replay-gate.sh` 8/8. simcore-layout PASS. QA ACCEPT WITH LIMITS; PO ACCEPT. Visual check not required (areas [character], no app-host paths). QA skipped: no (QA ran). Showcase: jump-buffer-landing.

Unverified:

- Window focus loss does not clear a pending press. The host resets controls and the sim keeps ticking with jump=false, so a buffered press expires within at most 4 character ticks; a worker-side clear would break replay. The goal's focus-loss clearing criterion is therefore only argued; follow-up `character-input-buffer-focus-clear`.
- The showcase MP4 was never opened or watched, only its file header was checked.
- The macOS app was not launched: game feel, keyboard timing and iOS touch ergonomics were not observed, and there is no iPhone evidence.
- AppleHostTests were not run in this pass (the catalog-order edit is argued); `--full` runs in `merge-goal.sh`.
- BeaconRun changes with the shared character; no host check.
- No real older save or replay file was exercised against the rejection.
- A save and restore taken while a press is buffered drops that press (documented); no gate covers a resumed vs uninterrupted run with a pending press.

Leftover: the blank untracked scratch file `Tests/SandboxScenariosTests/TmpMeasure.swift` could not be deleted in the unattended session (rm denied). It is excluded from the delivery commit if possible, otherwise harmless (0 bytes); `docs-jump-buffer-consistency` deletes it.

Follow-ups: `Goals/Planning/character-input-buffer-focus-clear.md`, `Goals/Planning/character-coyote-time.md`, `Goals/Planning/docs-jump-buffer-consistency.md`.