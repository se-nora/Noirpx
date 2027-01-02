# Agent instructions

## Project direction

- Read [PLAN.md](PLAN.md) before choosing or changing architecture. Pick work
  from [Goals/](Goals/) (one file per goal; the folder is the status;
  [GOALS.md](GOALS.md) is only a pointer). Never claim unimplemented features
  or commands exist.
- Use the terms in [docs/GLOSSARY.md](docs/GLOSSARY.md) as it defines them.
- Claim a goal first:
  `python3 ~/.config/opencode/skills/noirpx-loop-v2/scripts/goalq.py claim <id>`.
  Never start a goal another pass has claimed, or one that shares an `areas`
  value with a running goal. The exception is taking related goals along: until
  its merge starts, a pass may claim up to 4 with `claim <id> --with <its goal>`,
  clashing areas or not, and deliver them on its own branch (rules: "Related
  goals in one delivery" in the skill's `SKILL.md`). Whichever branch merges
  second resolves the conflicts.
- Never move, rename, or change the status of goal files: `merge-goal.sh` moves
  them to `Goals/Merged/<version>.<id>.md` in its delivery commit.
- Target macOS and iOS from the start. The Swift simulation core stays
  independent of UI, Metal, audio, platform input, and wall-clock time.
  Rendering reads published simulation state and never mutates the world.
- Preserve fixed-tick semantics and seeded reproducibility. Portability is an
  architectural boundary, not a promise that Apple-only hosts run elsewhere.
- Original assets, names, and code only; borrow genre mechanics, not content.

## Git and worktrees

- `main` is the integration branch: never develop on it, never check it out in
  more than one worktree, and only one integrator merges into it at a time
  (local convention, not branch protection).
- Inspect the repo, working tree, and instructions before starting. Never
  overwrite, reset, force-push, or discard another contributor's work.
- One task = one branch in its own worktree with one owner. Before parallel
  work, state scope, dependencies, interfaces, and intended files. Document and
  coordinate interface or ownership changes with dependent tasks.
- Worktrees live only under `/Users/nora/Noirpx-worktrees`. From the
  integration worktree, after confirming the branch name is unused:
  `git worktree add -b agent/my-task /Users/nora/Noirpx-worktrees/my-task main`
- Before integration: review the diff, update from current `main` without
  rewriting shared history, resolve conflicts, run all applicable checks, and
  report commands and results including skipped checks. The integrator merges
  from the clean `main` worktree, reruns affected checks, and stops on failure.

## Implementation and verification

- Follow existing patterns and milestone acceptance criteria. Prefer small,
  testable changes with focused tests (behavior, boundaries, deterministic
  replay, regressions).
- Nothing generates worlds from more than the five daily seeds
  (`DailyWorld.seeds`): no committed test, and no temporary test, sweep or
  measurement while developing or reviewing a goal. Generating worlds is slow,
  and a wider run is not worth its compute. Where a goal still asks for one,
  this rule wins. A daily seed that fails shows a bug, in the game or in what the
  test assumes: fix it, never pin or swap the seed. The one exception: a test that
  compares a world with stored output (digest, fingerprint, save bytes) may keep
  the seeds that output was recorded with, at most five.
- Never bump `MARKETING_VERSION` yourself. `merge-goal.sh` sets it once per
  merge (minor bump with patch reset when app sources changed; patch bump for
  docs, refactors, cleanups, tests-only) in one delivery commit on top of the
  newest `main`, together with the goal file move; on an unclean merge it
  rebuilds that commit with a fresh version. Debug and Release configurations
  keep the same value.
- After each implementation iteration: run applicable automated checks, build
  the macOS app, launch it locally, and report results and blockers. No
  physical-iPhone build/install/launch unless the project owner asks.
- Launch the app muted (`--muted`); use `--sound` only for audio testing.
- Afterward, close only the game instances you started, verify they exited,
  and leave all others alone.
- Local performance numbers are not iPhone evidence. When changing threading,
  preserve simulation correctness and snapshot ownership.
- Keep build/test instructions current as tooling changes.
- No dependency, platform requirement, generated asset, or new architecture on
  speculation; record consequential decisions and tradeoffs in PLAN.md.

## Knowing what is on screen

Before launching, capturing or judging the app, read
[docs/game-states.md](docs/game-states.md). Reach a state with
`scripts/noirpx-headless goto <state> --out <new dir>` (`states` lists them),
open the PNG, and say what it shows before using it as evidence. The app opens
on the title screen; no launch setting starts a run. A new screen or mode adds
a route in `scripts/headless-states/` and a line in that document.

## Build warnings

Warnings stay at zero: never add one. The package and Xcode project settings
make every Swift warning an error, so it fails every build. In every
`scripts/checks.sh` mode, `scripts/warning-gate.py` checks each build's log for
other warnings (linker, build tools) and fails on one missing from
`Tests/WarningBaseline.txt`, which lists the ones still to be removed.
`--quick` builds the macOS app only with `NOIRPX_WARNING_GATE=1` (delivery sets
it): a loop pass limited to `--quick` leaves that build to `merge-goal.sh`. Any
other session that changes app sources runs `NOIRPX_WARNING_GATE=1
scripts/checks.sh <worktree> --quick` once itself before reporting Swift
changes done. The iOS Simulator app is built only by `--full`, which `main` gets
periodically, and by `--ios`, run by hand: no goal needs it unless the iOS app
is its subject. A linker or tool warning prints only when its step runs, so read
your day-to-day build output too; the checks build whose log held an
unbaselined warning is rebuilt cold on the next run until it passes. Checks
share `DerivedData/mac` and `DerivedData/ios-simulator` with day-to-day builds:
never run one in a worktree while its checks run. After fixing a baselined
warning, delete its line and commit the file. Never add entries; the gate
refuses a branch that does (a renamed file with warnings: fix them). After
updating from `main`, resolve a conflict there by taking `main`'s file and
deleting this branch's fixed lines again.

## Which checks run

`merge-goal.sh` runs `scripts/checks.sh <worktree> --affected` when
`scripts/affected-checks.py gate <worktree>` (the copy on `main`) says
`affected`, and `--merge` otherwise (`--scripts` for a branch that changes only
scripts, `--rerun` after `main` moved). A `main-red-*` goal gets `--full` where
another goal would get `--affected` or `--merge`; `--scripts` and `--rerun`
apply to it as to any other. `--merge` is `--full` without the iOS Simulator
build and the ThreadSanitizer replay. `--affected` is `--merge` minus the unit
test targets, hosted tests with the memory headroom gate, snapshot churn guard,
headless smoke test and script self-tests that nothing in the change reaches.
Every build stays, and the output names each step left out with its reason.
`--rerun` narrows its unit tests and `--quick` its unit tests and script
self-tests the same way. Any doubt runs everything, and the periodic `--full`
check of `main` always runs everything. `NOIRPX_AFFECTED_CHECKS=0` turns the
selection off.

A test or script self-test that reads a new repository file declares it in
`scripts/affected-checks.py` (`READ_ROWS` for test sources, `SELF_TEST_PATHS`
for self-tests), or a change to that file can leave the test out.
`python3 scripts/affected-checks.py reads .` fails on an undeclared read in a
test source that it can see; every `checks.sh` mode but `--ios` runs it.

## Showcase scenarios

A pass with a visible or behavioral change (simulation rules, materials,
spells, creatures, gameplay, rendering, UI) adds or updates one time-boxed
showcase scenario. Planning, refinement, docs-only, tests-only, tooling, and
pure refactor/performance passes are exempt.

- One file in `Sources/SandboxScenarios/Scenarios/` declaring
  `extension SandboxScenario { static let ... }` + one line in
  `SandboxCatalog.all`. Next to `durationTicks`, justify the length by the
  measured events it needs (no idle tail); test that the advertised
  interaction happens within the time box.
- Render with
  `.build/release/CaptureComparison --scenario <id> --out .goal/showcase/<id>.mp4`
  and put the absolute MP4 path in the QA evidence.
- To look at single frames, add `--frames 0,15,30-32` to that command: it
  writes those zero-based video frames (one per two ticks) as
  `<id>.frame-<NN>.png` beside the MP4, to open with Read.
- `Tests/ScenarioFingerprints/<id>.txt` holds each scenario's end-state
  fingerprint, and a test fails when it is stale. When the move is intended,
  record with
  `swift run -c release CaptureComparison --record-fingerprints Tests/ScenarioFingerprints`
  and commit the files; the merge report then compares before and after. After
  updating from `main`, record again if the fingerprint test fails or these
  files conflict; never pick a side.
- If no scenario fits, say why in the goal's `## Result`.

## Spike comparison pages

A spike that ends in a choice for the project owner ships an interactive
comparison page in its own delivery, at
`docs/comparisons/<goal-id>/index.html`. Without it the owner cannot decide,
and anything left only in `.goal/` is pruned with the worktree.

- Self-contained: opens from `file://`, its media beside it at relative paths,
  lossless images, no build step.
- Every option against the shipping behaviour. Visual options: swipe A/B,
  blink, all options together, synced zoom and pan, brightness boost and
  amplified difference images. Motion that matters to the choice: synced
  video. Non-visual options: the measured tables or charts side by side.
- States the measured figures, the recommendation and what was not verified.
- `overview*.png` beside the page: labelled stills of every option side by
  side, readable on a phone. The merge report sends them over Telegram with the
  question.
- `## Result` names the page's path and ends with the question as its own last
  paragraph, listing the choices.
- The same delivery adds the goal that waits for the answer, because a delivered
  spike leaves the owner's dashboard: `Goals/Planning/<id>.md` with the spike in
  `depends:`, `blocked-by: [nora-decision-<what>]`, and the question with its
  choices in a `## Blocked` section. The merge is refused without it.

Start from `docs/comparisons/emissive-light-merging-spike/index.html`.

## UI screen catalog

A new HUD/menu screen or state adds an entry in
`Sources/HUDRender/UICatalog.swift`; merge reports compare those pictures
(`HUDRender --catalog <dir>`).

## File Editing Conventions (mandatory for all passes)

The file-tool rules (pre-read, exact unique `oldString`, re-read after a
failure, narrow searches) are in the global `~/.config/opencode/AGENTS.md`,
section "File editing", which every opencode and Claude Code session loads;
`docs/agent-editing-conventions.md` expands them with examples. In a goal pass,
work only in `/Users/nora/Noirpx-worktrees/<goal-id>/`; never touch
`integration-main/`, nor anything under
`~/.config/opencode/skills/noirpx-loop-v2/state/` except the files the pass
prompt names.

## Files and scratch work

`/Users/nora/Noirpx-worktrees` holds worktrees only; never write in that root.
All goal work (specs, briefs, QA reports) stays in the goal's worktree:
scratch in `.goal/` (gitignored). `HANDOFF.md` at the worktree root
(gitignored) is the note for the next agent on the same goal (state, what is
left, what is unverified); read it first when resuming. Committed docs are only
`AGENTS.md`, `PLAN.md`, `README.md`, `GOALS.md`, `INTERFACES.md`, `docs/`;
`merge-goal.sh` rejects any other new top-level file, scratch scripts and
sources included (new top-level directories are allowed).
