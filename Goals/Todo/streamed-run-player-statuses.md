---
id: streamed-run-player-statuses
title: Player statuses in the streamed run
status: todo
priority: 32
complexity: 7
track: noita
depends: [player-status-effects]
blocked-by: []
areas: [sim-rules, persistence-core, streaming, simulation-worker, app-host, hud]
runner: claude
refinement-costs: 1.93
refinement-costs-architect: 0.69
refinement-costs-manager: 0.98
refinement-costs-po: 0.26
---

## Why

Burning, poisoned, wet, frozen and stunned exist only in Cave Run. In the
streamed run, leaving lava or acid ends the harm at once, ice and water have no
effect on the witch, and the HUD status rows stay empty. PLAN.md "Survival kit".

## Scope

Rules:

- Move Cave Run's status rules out of `CaveRun.advance` into one shared, UI-free
  function or type in `Sources/SimulationCore/Session/`, used by `CaveRun` and
  `StreamedRun`. Cave Run's results stay identical. No second table of durations
  or damage.
- Streamed sources: fire or damaging lava gives burning
  (`materialBurningTicks`); damaging acid gives poisoned (`acidPoisonTicks`);
  water touching the body gives wet (`StatusSlots.applyWaterContact()`); wet
  while standing on ice gives frozen (`iceFrozenTicks`); a creature blast that
  reaches the body (`StreamedCreatures.Damage.blast > 0`) gives stunned
  (`blastStunTicks`).
- Order in `StreamedRun.advance`: read "movement blocked" once at the start of
  the tick and, when blocked, zero horizontal, jump and held jump and clear the
  jump buffer, as Cave Run does; apply stun with the blast damage; after
  material contact apply contact, water and ice statuses, then tick durations
  and deal burning and poison damage; fall damage stays last.
- Add `.poison` to `StreamedRun.damageCauses` so a poison death can be saved and
  named.
- The one-time sanctuary room heal also clears statuses. Statuses otherwise tick
  normally in rooms.
- If `streamed-perks-core` has landed, Fire Immunity prevents burning as in Cave
  Run.

Host:

- `StatusSlots.blocks` stays the gate: frozen blocks movement and attack,
  stunned blocks movement only.
- `advanceStreamedRun()` in `AppleHost/SimulationWorker.swift` passes
  `attackBlocked` to `HeldCastRule.shouldAttempt`, as the Cave Run path does.
  Only starting a cast is blocked.
- `SnapshotBundle.from(streamed:)` passes the real slots instead of
  `StatusSlots()`. The HUD rows and the witch's status visuals already read
  `bundle.playerStatuses`.

Save and determinism:

- The NRSW save gains the status entries, checked with `isValidPlayerStatus`.
  Take the next free `StreamedRunCodec.formatVersion`, refuse older saves (no
  migration) and recompute the maximum encoded size in the codec, `SaveStore`
  and the tests that pin it.
- Statuses enter `StreamedRun.stateDigest` through `CreatureTick.appendStatuses`
  only while one is present, so a run without statuses keeps its digest. No
  random numbers.
- Streamed goldens and fingerprints that touch fire, lava, acid, water or ice may
  move: re-record them and name each in `## Result`. Cave Run goldens must not
  move. Follow the documented `rulesVersion` policy.

Docs: `docs/interfaces/hud.md` ("The streamed run publishes no statuses"),
`docs/interfaces/world-streaming.md` (what the streamed run lacks),
`docs/interfaces/save-format.md`, `PLAN.md` ("Survival kit" row and the decision
"Vitals after the world tick").

`player-knockback` edits the same `advance` and save version; take the version
after whatever `main` holds.

Non-goals: falling ice, the flask, new statuses or durations, stun from the
player's own blasts (they do not hurt the witch in a streamed run), body
temperature.

## Acceptance

- One test per source (fire or lava, acid, water, wet on ice, creature blast)
  shows a streamed run gaining the status with Cave Run's duration.
- Burning and poison keep hurting after contact ends, and a death from each
  reports the right cause.
- A frozen witch neither moves nor starts a cast. A stunned witch does not move
  but can cast. A jump pressed while blocked does not fire afterwards.
- Water also puts out burning. Burning and poison damage health as in Cave Run
  and can kill.
- The sanctuary room heal that restores health also clears every status; an
  already used sanctuary does neither.
- A run saved with active statuses loads with equal slots and reaches the same
  digest as the unsaved run. An older version, an unknown status and an
  out-of-range duration are each refused with a typed error.
- The digest is equal on one and on several workers with statuses active.
- Existing Cave Run status tests and goldens pass unmodified.
- A host test shows the bundle of a streamed run carrying its statuses.
- A new streamed showcase scenario gives the witch at least one contact status
  within its time box; a test asserts it, the fingerprint is recorded, and its
  status caption works for streamed scenarios (`ScenarioRender.caveStatusState`
  covers Cave Run today).
- Visual check: a frame of that scenario shows the status on the witch, and a
  headless capture of a streamed run shows the HUD status row. Both PNGs are
  opened and described.
