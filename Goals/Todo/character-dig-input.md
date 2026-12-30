---
id: character-dig-input
title: Dig with a key on macOS
status: todo
priority: 45
complexity: 4
epic: controls
depends: [character-dig, hand-dig-rules]
blocked-by: []
areas: [app-host, simulation-worker, input-adapters]
runner: claude
refinement-costs: 1.83
refinement-costs-general-purpose: 1.35
refinement-costs-manager: 0.48
---

## Why
PLAN.md pillar 5 (responsive input, player survival kit). The player cannot dig: `CaveRun.dig(at:)` has no input.

## Scope
- Hold `S` (physical key code 1) to dig at the pointer cell. `S` is bound to nothing and the sanctuary panel does not claim it. Both mouse buttons stay paint and cast. A key with Command, Control or Option passes through.
- The aim is the pointer cell the flask actions use (hover, else the last hover). The core decides what is in reach and what digs; a cell it refuses does nothing. No pointer yet: nothing.
- One cell per tick while held. A press shorter than one tick still digs once.
- The input travels in `InputSnapshot` (`Sources/InputAdapters/InputSnapshot.swift`): `digHeld`, `digPressed` (one-shot) and `digCell`. They decode as off when missing, so recordings and replays carry them. `AppleHost/InputSlot.swift` merges and clears them like the cast fields.
- `AppleHost/SimulationWorker.swift` calls `CaveRun.dig(at:)` from the consumed snapshot before the tick advances. Catch-up ticks repeat the held dig and not the press.
- Add `InputAction.dig` with the keyboard default `key:1` in `Sources/InputAdapters/BindingStore.swift`. If `keyboard-mouse-host-wiring` has landed, wire it through that path; do not add a `GameplayControl`.
- Focus loss, pause and run restart release the held dig and drop a pending press.
- Add `s` to the key list in `AppleHost/Headless/HeadlessCommand.swift`.
- Update `docs/interfaces/host-and-input.md` and the controls in `README.md`.
- Out of scope: touch (`character-dig-kick-touch`), gamepad, the streamed run (it has no dig), dig rules (`hand-dig-rules`), sound.

No new scenario: scenarios drive the core directly, and `hand-dig-rules` already shows the dig. Say so in `## Result`.

## Acceptance
- [ ] A headless macOS run that holds `S` over a rock cell in reach removes it; out of reach, the sanctuary wall and the witch's own cells do nothing. Before and after captures are in the QA evidence.
- [ ] A host test shows held, short press, release, pause, focus loss and restart behave as above.
- [ ] A worker test shows several catch-up ticks from one press dig once, and a held key digs on each tick.
- [ ] A snapshot with the dig fields round-trips, and one without them decodes with dig off.
- [ ] Feeding the same recorded snapshots twice gives the same digest, at different worker counts.
- [ ] A dig on a dead or completed run changes nothing.

## Result

Written at delivery.
