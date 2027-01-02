---
id: affected-tests-merge-gate
title: Let the merge gate leave out tests that a change cannot affect
status: inprogress
priority: 6
epic: tooling
depends: [test-suite-profile-and-prune, merge-gate-without-tsan-replay]
areas: [tests-infra, tooling]
runner: claude
complexity: 7
---

## Why

Every first merge gate runs every test, also for a change that only touches, say, the presentation library or a
document. The project owner approved an exception on 2026-12-30: the gate may leave out tests that nothing in the
change can reach. When there is any doubt it runs everything, and the periodic full check of `main` stays.

The project owner also decided on 2026-12-30 that the ThreadSanitizer replay leaves the merge gate and runs only in the
periodic full check of `main`. The goal `merge-gate-without-tsan-replay` builds that as `checks.sh --merge`: `--full`
without the ThreadSanitizer build and replay. The iOS Simulator build is left out of `--merge` in the same way. Do not
start this goal before that one has merged: both edit the same part of `checks.sh`, and `--affected` builds on
`--merge`. Below, "the whole gate" is `--merge`.

Estimated saving, from the changed files of 261 merges since 2026-12-10 and the step times of the laned `checks.sh` of
`test-suite-profile-and-prune` (whole gate about 70 minutes of summed step time). It is a calculation, not a measured
run:

| | Merges that leave something out | Mean saving in those | Mean over all 242 merges with app or test changes |
|---|---|---|---|
| Test targets as they are | 89 | 32 min | 11.6 min |
| `SimulationCoreTests` split in two (part 4) | 123 | 33 min | 16.7 min |

The figures still count the iOS Simulator build and the ThreadSanitizer replay as part of the gate, so what this goal
saves on top of `--merge` is smaller. 110 of the 242 change the simulation core and save nothing. Lanes run side by side, so the saving on the clock is
smaller than the sums above.

## The merge script's side

`merge-goal.sh` of the noirpx-loop-v2 skill asks for the shorter gate by itself once this goal has landed. Its contract:

- It copies `scripts/affected-checks.py` **from `main`** to a temporary file and runs
  `python3 <copy> gate <worktree>`. The script therefore cannot find anything through its own path, and must not import
  other repo files. Exactly `affected` on stdout with exit 0 means the shorter gate; anything else means the whole gate.
- A `main-red-*` goal, which repairs `main`, always gets `--full`. The merge script sees to that.
- The shorter gate is `scripts/checks.sh <worktree> --affected`. The merge script looks for a
  `case` label `--affected)` in the branch's `checks.sh` (`checks_take` in `merge-goal.sh`), so keep one there.
- A pass of it never marks the code green, so `main-check.py` still runs `--full` on `main` before publishing it.
- `NOIRPX_AFFECTED_CHECKS=0` turns it off. Do not edit the skill in this goal.

## Scope

### 1. `scripts/affected-checks.py` with a self-test

- `gate <worktree>` prints `affected` when at least one test target or long step of `--merge` can be left out, else `full`.
- A second command lists what to run and what to leave out, with the reason, for `checks.sh`.
- Changed paths: committed since the merge base with `main`, uncommitted and untracked. A rename counts as both paths.
- Targets and dependencies come from the package itself (`swift package dump-package` or an equally exact source), never
  from a hand-kept copy. The app's libraries come from the Xcode project. A test target is affected when its own files,
  or any target it depends on directly or not, changed. Hosted tests and headless smoke are treated the same
  way, from what they really link and import.
- Unsure means everything: an unknown path, `Package.swift`, `checks.sh`, this script, a build or test runner script,
  a failing git or package command, or a project-file change other than the version number.
- The delivery commit is on the branch when the gate runs: a `MARKETING_VERSION` change alone and files in `Goals/`
  affect nothing.

### 2. Tests that read repo files

Some tests read files by path, which the package graph does not show. Declare those reads in one table and fail a
self-test when a test source reads repo files and is not in it. Known on 2026-12-30, to be verified and completed:

- `GamePresentationTests/DisplayListTests`: `Sources/GamePresentation/*`, `Sources/HUDRender/main.swift`
- `SimulationCoreTests/CreatureDocumentationTests`: `docs/interfaces/creatures.md`
- `SimulationCoreTests`: `InitialThermalStateTests`, `WitchMotionAllocationTests`, `CreatureMotionAllocationTests` read
  `Sources/SimulationCore`; `BiomeRegistryTests` uses the `.build/release` build
- `InputAdaptersTests/PlatformBoundaryTests`: `Sources/InputAdapters`, `Sources/SimulationCore`
- `SandboxScenariosTests`: `SandboxValidationTests` reads `Sources/SandboxScenarios`, `ScenarioFingerprintTests` reads
  `Tests/ScenarioFingerprints`
- `AppleHostTests`: `HeadlessStateRouteTests` and `HeadlessHostTests` read `scripts/headless-states/`
- `MusicAssetTests`, `SaveFolderIsolationTests`: find out what they read

### 3. `checks.sh --affected`

- `--merge` minus the steps and test targets that the script leaves out, each named in the output through `skip_note`
  with its reason. Its builds all stay, so everything still compiles. The cheap whole-repo checks stay too.
- The ThreadSanitizer build and replay never run in it, whatever changed. That alone is no reason to print `affected`.
- Script self-tests are left out too when neither `scripts/` nor any other file they read changed (declared in the table
  of part 2). They alone never make the answer `affected`: a change that reaches every test target and long step gets
  the whole gate. Beside the hosted tests they cost the clock almost nothing (`docs/test-suite-audit.md`, option f), and
  the merge script records a whole-gate pass as such, which an `--affected` pass is not. They matter once the hosted
  tests are left out.
- `--rerun` narrows its unit tests by the same selection.
- `--full` always runs everything, the ThreadSanitizer replay included, and `main-check.py` keeps using it.
- `check-test-inventory.py` keeps failing for a test that `--full` does not run. The new self-test joins `--full` and
  `--scripts`.

### 4. Split the core tests

Move the `SimulationCoreTests` files that import neither `GamePresentation`, `InputAdapters` nor `SimBenchmark` to a
test target that depends only on `SimulationCore` and `GamePersistence`. No test is changed, dropped or renamed. This can be
a second delivery if part 1 to 3 are ready first.

### 5. `checks.sh --quick`

The quick check of work in progress uses the same selection: only the unit test targets that the change can reach, and
no script self-test whose files did not change. Today only two of its self-tests are left out that way. In 25 quick runs
of the 8 days before 2026-12-30 the median was 1334 s, 576 s of it unit tests (figures from another session's log
analysis, not rechecked). When the script is unsure, `--quick` runs what it runs today.

## Acceptance

- Self-tests cover: a change in each library, a test-only change, a document, a document that a test reads, a scenario,
  a shader, a version-only project change, another project change, an unknown path, `Package.swift`, the script itself, an
  untracked file, a rename out of a library, and a failing git and package command.
- For the last 30 merges on `main`, a table of what the script would have left out, checked by hand against the diffs.
- A deliberate break in each library makes a test fail that `--affected` runs. State which break and which test.
- One `--affected` run on a presentation-only change with its time, beside a `--merge` run on the same tree and load.
- A core change gets `full` from `gate`, also when no script changed.
- `--quick` on a presentation-only change: its time and test targets beside today's `--quick` on the same tree and load.
- The number of tests run by `--full`, and by `--merge`, is the same before and after.
- The merge script's `checks_take affected` finds the new mode: show it.
- Docs that describe the gate (`AGENTS.md`, `README.md`, `docs/`) name the new mode.

## Out of scope

- Choosing single tests inside a target, or by past failures or coverage.
- A shorter gate for changes to the simulation core.
- The `--merge` mode itself: `merge-gate-without-tsan-replay` adds it.
- Splitting the app or the core library into more libraries.
