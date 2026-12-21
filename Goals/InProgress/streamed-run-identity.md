---
id: streamed-run-identity
title: Run identity for Streamed Runs
status: inprogress
priority: 30
complexity: 3
track: noita
depends: [run-save-permadeath]
blocked-by: []
areas: [app-host, persistence-io]
---

## Why

PLAN pillar 4: dying deletes the run's saves. Streamed Runs carry no run
identity, so death deletes only the slots the current session loaded or saved;
a Streamed Run saved in an earlier session and reloaded from another slot keeps
that other slot after death. Cave Runs already mint and carry an identity
(`run-save-permadeath`); a Streamed Run should die the same way.

## Scope

One goal; about six production lines in `AppleHost/SimulationWorker.swift`
plus tests and one PLAN.md paragraph.

- `installStreamedRun(_:camera:wandController:)` gains an `identity: UUID?`
  parameter and sets `runSaveLedger = RunSaveLedger(identity: identity)`
  instead of the hard-coded nil (the ledger reset stays tied to the install).
- `applyStreamedRunControl` passes a fresh `UUID()` at its install call, which
  runs only after `StreamedRun(...)` built successfully. That covers
  `.newStreamedRun` and the streamed `.restart`; a failed build leaves the
  previous run's ledger untouched, as today.
- The streamed branch of `applyLoad` passes its `runIdentity` (the sidecar's,
  from `.loadRun` / `.loadRunFromSlot`) through to the install. A sidecar with
  no identity stays nil: a legacy streamed load mints nothing (minting would
  stop death from deleting the loaded slot, because an identity match is
  required once an identity is set).
- The streamed save already stamps `runSaveLedger.identity` into the sidecar;
  no change there. `deleteRunSavesIfDead`, `RunSaveDeletion`, the sandbox start
  (keeps nil) and `GameModel` need no change.
- Rewrite the stale doc comments at `applyLoad` ("A streamed run has no
  identity") and `installStreamedRun`, and the PLAN.md "Dying deletes the run's
  saves" paragraph ("or any Streamed Run" is no longer an identity-less run).
- Hosted tests (mirror `RunSavePermadeathHostTests` for streamed runs), in
  `AppleHostTests/StreamedRunSaveSlotHostTests.swift` or a new file beside it:
  1. two slots saved by one streamed run, a second `GameModel` on the same
     store loads slot 1 and dies: slots 1 and 2 empty, another run's slot 3
     untouched;
  2. a streamed restart mints a new identity and the old save stays;
  3. a legacy identity-less streamed save deletes only its own slot (nil never
     matches nil);
  4. a failed streamed decode keeps the previous run's ledger.
- Run the new tests once with `-only-testing` (`scripts/checks.sh --quick` does
  not run hosted tests; `--full` does, through `-only-testing:AppleHostTests`).

## Non-goals

NRSW codec, `StreamedRun`, `SimulationCore`, save format version or payload
bytes (same-seed runs stay byte-identical); death summary, autosave, slot-picker
UI. A dead streamed save written by an older build is not deleted at load (the
streamed load path never calls `deleteRunSavesIfDead`); out of scope. No
showcase scenario: persistence plumbing with nothing new on screen (say so in
`## Result`). Never touch `MARKETING_VERSION`.

## Acceptance

- Save a Streamed Run to slots 1 and 2, return to title, load slot 1, die:
  both slots are empty; another run's slot 3 is untouched (hosted test).
- A streamed restart after a save mints a new identity: when the restarted run
  dies, the slot saved before the restart is not deleted (hosted test).
- Identity-less streamed saves keep the nil-never-matches-nil rule: loading one
  and dying deletes only the slots this session loaded or saved (hosted test).
- A failed streamed decode leaves the previous ledger (hosted test).
- The slot sidecar of a streamed save written by a new run carries
  `runIdentity`; the NRSW payload bytes of a same-seed run are unchanged
  (existing codec and replay tests stay green unmodified).
- `scripts/checks.sh <worktree> --quick` passes and no build warning is added.
