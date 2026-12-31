---
id: streamed-run-player-statuses
title: Player statuses in the streamed run
status: todo
priority: 32
complexity: 6
epic: player
depends: [player-status-effects, streamed-run-harm-rules, run-casts-held-input]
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

- `player-harm-step` put the status rules, their order and the statuses
  themselves into `PlayerVitals`, which both runs call. Delete the switch that
  keeps a streamed run from gaining statuses. Write no status rule here.
- Streamed sources: fire or damaging lava gives burning
  (`materialBurningTicks`); damaging acid gives poisoned (`acidPoisonTicks`);
  water touching the body gives wet (`StatusSlots.applyWaterContact()`); wet
  while standing on ice gives frozen (`iceFrozenTicks`); any blast that reaches
  the body, her own included, gives stunned (`blastStunTicks`).
- Order in `StreamedRun.advance`: read "movement blocked" once at the start of
  the tick and, when blocked, zero horizontal, jump and held jump and clear the
  jump buffer, as Cave Run does. The rest of the order belongs to the shared
  steps.
- Add `.poison` to `StreamedRun.damageCauses` so a poison death can be saved and
  named.
- Entering a sanctuary room clears every status, on each visit, as entering Cave
  Run's sanctuary does. It clears on entry only: what gets into the room can
  give her a status there as anywhere else (`streamed-run-harm-rules`). The heal
  stays once per room.
- If `streamed-perks-core` has landed, Fire Immunity prevents burning as in Cave
  Run.
- If `cloudburst-perk` has landed, add the test that a streamed burst puts her
  out and leaves her wet, and remove the note in `PLAN.md` that it does not.

Host:

- `StatusSlots.blocks` stays the gate: frozen blocks movement and attack,
  stunned blocks movement only.
- The run's step already casts and reads the attack block, through the code both
  runs share (`run-casts-held-input`). Give a streamed run its real attack block
  there. Only starting a cast is blocked. The worker needs no change for this.
- The streamed builder in `AppleHost/SnapshotPublisher.swift` passes the real
  slots instead of `StatusSlots()`. The HUD rows and the witch's status visuals
  already read `bundle.playerStatuses`.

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

Non-goals: falling ice, the flask, new statuses or durations, body
temperature.

## Acceptance

- One test per source (fire or lava, acid, water, wet on ice, creature blast, own blast)
  shows a streamed run gaining the status with Cave Run's duration.
- Burning and poison keep hurting after contact ends, and a death from each
  reports the right cause.
- A frozen witch neither moves nor starts a cast. A stunned witch does not move
  but can cast. A jump pressed while blocked does not fire afterwards.
- Water also puts out burning. Burning and poison damage health as in Cave Run
  and can kill.
- Entering an unused sanctuary room restores health and clears every status; an
  already used one clears the statuses and heals nothing. A frozen witch who
  falls into a room can move there. Fire touched inside a room sets her burning.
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
