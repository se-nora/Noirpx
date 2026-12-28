---
id: streamed-save-decode-mutation-test
title: Mutation-test the streamed-run save decoder
status: inprogress
priority: 30
complexity: 4
track: noita
depends: [streamed-world-save-codec]
blocked-by: []
areas: [persistence-core]
runner: claude
---

## Why

The streamed-run decoder (`Sources/SimulationCore/Persistence/StreamedRunCodec.swift`,
format "NRSW" version 1) is fail-closed by targeted tests and review only; no
random damaged input has been run through it. A payload that is damaged yet
passes the header and range checks must fail with an error, not trap or load a
run that traps on a later tick. A whole-file checksum (`save-payload-checksum`)
does not cover this: a file with a valid checksum can still be inconsistent.

## Scope

- A test under `Tests/SimulationCoreTests/`: seeded mutations (byte flips,
  truncations, extensions, length and count fields set to boundary values) of
  reference streamed saves, each decoded and, when accepted, advanced for a
  bounded number of ticks.
- Fixes in the decoder for any trap, unbounded allocation or hang it finds.
- Non-goals: a checksum, a format change, the Cave Run codec.

## Acceptance

- A fixed seed and mutation count run in the quick test suite without a trap;
  every rejected input gives a `StreamedRunSaveError`, and every accepted one
  advances without trapping. The counts of rejected and accepted inputs are
  quoted in the Result.
- Each defect found has a regression test with its exact input.
- `scripts/merge-goal.sh --checks full` passes.

## Result

`StreamedRunDecodeMutationTests` (19 tests, helpers in
`StreamedRunMutationSupport.swift`) runs in the quick suite: seed
`0x4E5253574D555401`, 1,089 mutations of streamed saves (format version 8, not
1 as above), each decoded and, when accepted, advanced 8 ticks. No defect was
found for this seed and these cases, so no production code changed. That is not
a proof that the decoder is safe.

Rejected / accepted (872 / 217 in total; a second, decode-only pass matched):

| Section | Rejected | Accepted |
|---|---|---|
| header | 60 | 0 |
| run | 56 | 45 |
| character | 69 | 27 |
| vitals | 52 | 8 |
| wand | 67 | 19 |
| commands | 72 | 5 |
| brush | 91 | 10 |
| resident | 75 | 22 |
| store | 87 | 25 |
| flows | 77 | 3 |
| debris | 98 | 21 |
| gold | 68 | 32 |

Every rejection was a `StreamedRunSaveError`. Count and length fields with
boundary cases: `wand.capacity`, `wand.slotCount`, `wand.slot.idLength`,
`commands.count`, `brush.count`, `resident.count`,
`resident.content.thermalCount`, `resident.content.motionCount`, `store.bound`,
`store.count`, `flows.count`, `debris.count`, `debris.throwCount`, `gold.count`,
`store.content.thermalCount`, `store.content.motionCount`. Separate tests drive
the tick, reverted count, next debris id, next pickup id and gold total from
their largest accepted value to the add site.

Behaviour to know:

- Cases 246 and 292 load at the last tick and stop with
  `SimulationError.tickOverflow` on the first step.
- A save holding only the window throws `activeRegionNotResident` on its second
  step and runs on only after a recenter.
- A re-saved accepted mutant may differ from its input in one way: an unflagged
  resident chunk equal to generated terrain is written without content.
- After a debris or pickup id wraps, the run cannot be saved while that state
  holds (encode throws). Only a damaged or crafted save gets there.

Replay a case with `NOIRPX_STREAMED_MUTATION_CASE=<index>` set for the suite;
a replay run reports failure by design. After a trap, the journal whose path the
sweep prints names the running and previous case of each of 4 lanes: replay the
running ones.

Cost: 21.5 s in Release on this Mac (tests one at a time, sweep on 4 threads).
No showcase scenario or launch check: tests only.

Not verified: allocation bounds were checked by reading only; there is no
per-case hang timeout; the sweep does not check which `StreamedRunSaveError` is
thrown (not confirmed that other tests pin the debris and gold count errors);
blast radius and throw cell limit are only damaged at random; the trap replay
demonstration and the cross-process count comparison used an earlier 1,088-case
plan; no separate TSan run of the new suite; no iPhone run.

Follow-ups: `Goals/Planning/cave-run-last-tick-overflow.md` (found by reading,
not reproduced). `streamed-save-checksum` must reseal this test's mutated files,
or nearly every case stops at the checksum; its version numbers are out of
date. `streamed-creature-pathing` would make the Cave Run path timers reachable
from streamed saves.
