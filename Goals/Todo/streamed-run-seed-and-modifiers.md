---
id: streamed-run-seed-and-modifiers
title: Seed entry and run modifiers in the streamed run
status: todo
priority: 26
complexity: 6
track: noita
depends: [world-continuous-descent]
blocked-by: []
areas: [sim-rules, streaming, persistence-core, simulation-worker, app-host, hud]
runner: claude
refinement-costs: 6.18
refinement-costs-architect: 2.82
refinement-costs-manager: 3.36
---

## Why
New Run offers seed entry and run modifiers. The Streamed Run button always picks
a random seed and runs with `.none` modifiers, so the continuous world cannot
replace New Run without losing both (`continuous-world-default-run`). PLAN.md
pillar 4 (descent and run structure).

## Scope

An entered seed already builds a streamed world (`AppleHost/GameModel.swift`,
`newRun`, used by `--streamed-run`). Modifiers are dropped on that path and
forced to `.none` in the worker, the published snapshot and the replay header.
No terrain or generation change.

Entry:
- The Streamed Run title button opens the existing seed screen with a streamed
  start pending, so it takes two presses (Random, Start) like New Run. Start goes
  through the same `startTitleRun` path, which passes seed and modifiers.
- The seed screen names the run kind it will start. Every way out of the screen
  (Escape, the sandbox list) clears the pending start.
- A `UICatalog` entry `seed-entry-streamed`, matching accessibility hints, and a
  headless route that starts a streamed run on an entered seed, listed in
  `docs/game-states.md`.

Rules (`StreamedRun` takes immutable `modifiers`, default `.none`; they stay out
of the state digest), following Cave Run:
- Hardcore: the run starts at 1 health, a sanctuary heals to full as in Cave Run,
  and the run is never saved. Correct the comment in `Session/RunModifiers.swift`
  that says the sanctuary is skipped.
- No Sanctuary: the rooms stay as terrain (they are the way through each band
  boundary) but give no heal and never set the used bit. No fall damage inside
  them, the returned hat and the place name stay.
- Pacifist: no creatures, as `testDisableCreatures` does it today; terrain and
  spawn plan are untouched. Any later creature source in the streamed run stays
  empty too.

Lifecycle and save:
- Restart (both forms) and load keep the modifiers; the death summary and replay
  header show them.
- `Persistence/StreamedRunCodec.swift` stores them under the next free
  `formatVersion` and refuses older saves; the maximum save size is recomputed
  (`GamePersistence/SaveStore.swift`). Unknown bits, the hardcore bit, and No
  Sanctuary together with a used-sanctuary bit are refused with typed errors, and
  the hardcore bit is checked before vitals. The worker refuses to save a
  hardcore run before it checks for death, as Cave Run does.

Docs: `README.md`, `PLAN.md`, `docs/game-states.md`, and under
`docs/interfaces/`: `host-and-input.md`, `hud.md`, `world-streaming.md`,
`save-format.md`.

Sanctuary shop, perks, the guard room and the resume record each carry their own
line for these modifiers. For any of them already merged when this goal is
built, this goal applies that line to it.

Non-goals: making the continuous world the default or changing the title
buttons; New Run from the death screen or the pause menu; Daily Run; new
modifiers or modifiers in save-slot rows; any Cave Run rule.

## Acceptance
- From the title, Streamed Run, an entered seed, a chosen modifier and Start give
  a streamed run with exactly that seed and modifier. Random also works.
- Leaving that screen by Escape or by the sandbox list, then pressing New Run and
  Start, gives a Cave Run.
- The same seed, modifiers and inputs give equal digests on one and on several
  workers. Existing `.none` digests and scenario fingerprints do not change.
- A hardcore run starts at 1 health and its first sanctuary heals it to full.
  Save is greyed, the worker refuses with `.hardcore` even when the run is dead,
  and the slot file is unchanged.
- With No Sanctuary, crossing a room leaves health unchanged and the used bit
  clear, and landing inside it does no fall damage. With Hardcore as well, health
  is still 1 afterwards.
- With Pacifist, chunks where a `.none` run of the same seed has creatures have
  none, kills stay 0, and the generated terrain is identical.
- Every saveable modifier set survives save and load. A save of the previous
  format version is refused as another game version; unknown bits, the hardcore
  bit, and No Sanctuary with a used bit are each refused, leaving the current run
  untouched.
- Restart, Restart with a new seed, and Restart after a load keep the modifiers.
- The death summary and the replay header show the run's modifiers.
- The seed screen names the run kind it starts; a headless screenshot and the
  `seed-entry-streamed` catalog picture show it, with matching accessibility
  text. The Cave Run seed screen still starts a Cave Run.
- A time-boxed streamed showcase scenario shows one modifier taking effect (for
  example Hardcore healing to full in the first sanctuary), a test asserts it
  within the time box, and its fingerprint is recorded. The sandbox runner gets
  what it needs to set modifiers.
- The macOS app builds and launches muted, the iOS build passes, with no new
  warnings.

## Result

Written at delivery.
