---
id: character-kick-input
title: Kick with a key on macOS
status: todo
priority: 45
complexity: 5
epic: controls
depends: [character-kick, rigid-body-blast-impulse-scale]
blocked-by: []
areas: [app-host, simulation-worker, input-adapters]
runner: claude
refinement-costs: 1.83
refinement-costs-general-purpose: 1.35
refinement-costs-manager: 0.48
---

## Why
PLAN.md pillar 5 (responsive input, player survival kit). The player cannot kick: `CaveRun.kick(facing:)` has no input.

## Scope
- Press `Z` (physical key code 6) to kick. `Z` is bound to nothing and the sanctuary panel does not claim it. One press, one kick; key repeat does nothing. A key with Command, Control or Option passes through.
- The kick goes the way the witch faces: the last non-zero horizontal input, right at the start of a run. The pointer does not aim it.
- The input travels in `InputSnapshot` as a one-shot `kickFacing` (-1, 0 or 1; 0 is no kick), so recordings carry it. It decodes as 0 when missing. `AppleHost/InputSlot.swift` keeps the newest non-zero value and clears it with the other one-shots.
- `AppleHost/SimulationWorker.swift` calls `CaveRun.kick(facing:)` from the consumed snapshot before the tick advances. The core's cooldown stays.
- A press while paused, or pending at focus loss or restart, is dropped.
- Add `InputAction.kick` with the keyboard default `key:6` in `Sources/InputAdapters/BindingStore.swift`. If `keyboard-mouse-host-wiring` has landed, wire it through that path; do not add a `GameplayControl`.
- Add `z` to the key list in `AppleHost/Headless/HeadlessCommand.swift`.
- Showcase: a scenario that kicks a rigid body. Add `SandboxAction.kick(facing:)` and a way for a Cave Run scenario to start with rigid bodies (today only the test hook `testInsertRigidBody` adds one), with validation; a streamed scenario rejects both. `player-kick` relies on this scenario.
- No new simulation rule, so no rules version bump.
- Update `docs/interfaces/host-and-input.md` and the controls in `README.md`.
- Out of scope: touch (`character-dig-kick-touch`), gamepad, the streamed run, sound (`player/kick` in `docs/sfx-plan.md` needs its own audio hook), creature knockback, loose material (`character-kick-material-impulse`), status gates (`player-kick`).

## Acceptance
- [ ] A headless test pressing `Z` beside a rigid body gives it horizontal velocity in the facing direction, after moving left as after moving right.
- [ ] A second press within the core cooldown does nothing; a held key kicks once.
- [ ] A press during pause does not kick on resume.
- [ ] A snapshot with `kickFacing` round-trips, and one without it decodes as 0.
- [ ] Feeding the same recorded snapshots twice gives the same digest, at different worker counts.
- [ ] A scenario test shows the body moves within the time box; its fingerprint is committed and the MP4 path is in the QA evidence.

## Result

Written at delivery.
