---
id: caverun-advance-signature
title: Change CaveRun.advance signature to take InputSnapshot
status: inprogress
priority: 44
complexity: 4
track: core
depends: [input-snapshot-contract]
blocked-by: []
areas: [simulation-core, sim-engine]
runner: claude
group: input-controls-core
---

## Why

`CaveRun.advance` currently takes `(horizontal: Int, jump: Bool, heldJump: Bool, activeChunks:)`. It must be changed to take `InputSnapshot` to match the unified input contract. This is a breaking change for the simulation API.

## Scope

Modify `Sources/SimulationCore/Session/CaveRun.swift`:

1. **Change `advance` signature**:
   ```swift
   public mutating func advance(
       input: InputSnapshot,
       activeChunks: ChunkRegion? = nil
   ) throws
   ```

2. **Unpack snapshot inside**:
   ```swift
   let horizontal = Int(input.horizontal)  // −1, 0, 1
   let jump = input.jump
   let heldJump = input.heldJump
   // Pass to FixtureCharacter.advance unchanged
   try character.advance(
       snapshot: simulation.snapshot,
       horizontal: horizontal,
       jump: jump,
       heldJump: heldJump
   )
   ```

3. **Update all call sites** (only `SimulationWorker.advanceRun` after previous slice):
   - Already handled by `simulation-worker-input` slice

4. **Document replay compatibility**:
   - Add comment: "InputSnapshot-based advance; replays from prior format incompatible."
   - No automatic migration; documented in CHANGELOG.md

## Acceptance

- `CaveRun.advance` compiles with new signature taking `InputSnapshot`
- `FixtureCharacter.advance` still called with `horizontal: Int, jump: Bool, heldJump: Bool`
- `input.horizontal: Int8` correctly maps to `horizontal: Int` (−1, 0, 1)
- `input.jump` used for jump edge, `input.heldJump` for held jump (levitation)
- All existing `CaveRunTests` pass with updated calls
- Unit test: `testCharacterAdvance` with various `horizontal` values from snapshot
- Replay compatibility note documented in `INTERFACES.md`

## Result

Added a core-side movement input type, `CharacterInput`, in `Sources/SimulationCore/Entities/CharacterInput.swift`. It is immutable, clamps `horizontal` to -1...1, and carries `jump` and `heldJump`. `CaveRun.advance(input:activeChunks:)` is now the only implementation; `advance(horizontal:jump:heldJump:activeChunks:)` stays as a one-line forwarder, so the roughly 575 existing call sites compile unchanged. `InputSnapshot.characterInput` in `Sources/InputAdapters/InputSnapshot.swift` bridges the snapshot to the core type.

Deviation from the goal text: the signature takes `CharacterInput`, not the literal `InputSnapshot`. `InputAdapters` depends on `SimulationCore`, so the literal signature would be a dependency cycle and would bind the core to host input types. PLAN.md ("Movement input boundary" under Consequential decisions) records this; `docs/interfaces/cave-world-and-cave-run.md` ("Character input", tick order, replay notes) and `docs/interfaces/host-and-input.md` ("Movement bridge") document it. The replay note says replays and saves stay valid, not incompatible as the goal text assumed. There is no CHANGELOG because merge-goal.sh rejects new top-level files.

Behaviour is unchanged: the character reads only the sign of `horizontal`, a tick-for-tick equivalence test compares the two entry points' snapshot digest, session digest, character state and outcome, and digest pins and scenario fingerprints did not move. `Goals/Todo/simulation-worker-input.md` now says the worker forwards `snapshot.characterInput`. Follow-up goals: `streamedrun-advance-input`, `beaconrun-advance-input` (planning), `callsite-migrate-to-core-input`.

Showcase scenario: none, plumbing only with no visible change. QA skipped: no AppleHost, Xcode project, GamePresentation or Metal file changed, and reviewer APPROVE plus tester PASS cover every criterion. Visual check not required. Evidence: focused suites 101 passed / 13 skipped, slow replay tier 26 passed, ScenarioFingerprintTests 5 passed, `NOIRPX_WARNING_GATE=1 scripts/checks.sh --quick` exit 0 (xctest 3172 passed, 45 skipped).

Unverified: `--full` checks (delivery runs them); no app launch, since nothing in the app reads `characterInput` until `simulation-worker-input` lands; the equivalence test uses one seed.
