# Agent instructions

## Project direction

- Read [PLAN.md](PLAN.md) before choosing or changing architecture, and pick
  work from the [Goals/](Goals/) tree (one file per goal; the folder is the
  status). [GOALS.md](GOALS.md) is a pointer only. Do not claim unimplemented
  features or commands exist.
- Claim a goal before starting it with
  `python3 ~/.config/opencode/skills/noirpx-loop-v2/scripts/goalq.py claim <id>`
  and do not start a goal that is already claimed. Goals sharing an `areas`
  value must not run concurrently. Delivery moves the goal file to
  `Goals/Merged/<version>.<id>.md`; `merge-goal.sh` does that in the delivery
  commit it adds to the branch, so do not move, rename, or change the status
  of goal files yourself.
- Target macOS and iOS from the start. Keep the Swift simulation core independent
  of UI, Metal, audio, platform input, and wall-clock timing. Rendering consumes
  published simulation state and must not mutate the world.
- Preserve fixed-tick simulation semantics and seeded reproducibility. Treat
  platform portability as an architectural boundary, not a promise that an
  Apple-only host will run elsewhere.
- Use original assets, names, and code. Take inspiration from genre mechanics,
  not copied assets or content.

## Collaboration and Git

- `main` is the stable integration branch. Do not develop directly on it.
- Before starting, inspect the current repository, working tree, and applicable
  instructions. Do not overwrite or reset another contributor's changes.
- Work in a task-specific branch, preferably in a separate Git worktree. Assign
  one owner per branch/worktree and communicate the scope, dependencies,
  interfaces, and intended files before parallel work begins.
- All Noirpx worktrees live under `/Users/nora/Noirpx-worktrees`. Do not
  create worktrees under `~/Desktop` or any other location.
- Example, from the integration worktree after confirming the branch name is
  unused:

  ```sh
  git worktree add -b agent/my-task /Users/nora/Noirpx-worktrees/my-task main
  ```

- Do not check out `main` in multiple worktrees. Coordinate integration: only one
  integrator updates or merges into `main` at a time. This is a local convention,
  not automatic branch protection.
- Keep changes cohesive. Before integration, review the diff, update the branch
  with current `main` without rewriting shared history, resolve conflicts, and
  run all applicable checks. Report commands and results, including any skipped
  checks. The integrator merges from the clean `main` worktree, reruns affected
  checks, and stops integration if validation fails. Never force-push, reset, or
  discard someone else's work.
- Document interface or ownership changes and coordinate them with dependent
  tasks; do not silently make incompatible assumptions across branches.

## Implementation and verification

- Follow the repository's existing patterns and the milestone acceptance
  criteria. Prefer small, testable changes and add focused tests for behavior,
  boundaries, deterministic replay, and regressions as relevant.
- `MARKETING_VERSION` changes only at integration, when a change merges into
  `main`: `merge-goal.sh` sets it once per merge, a minor bump (patch reset to
  zero) when the change touched app sources and a patch bump for
  documentation, refactoring, internal cleanups, and tests-only changes. It
  does so in one delivery commit on the branch, on top of the newest `main`,
  together with the goal file's move to `Goals/Merged/`; the merge into `main`
  carries both. When that merge is not clean, it drops the delivery commit,
  merges `main` into the branch again, and rebuilds the commit with a fresh
  version. Do not bump the version yourself; hand bumps only cause collisions
  when several goals merge. Keep `MARKETING_VERSION` consistent
  across the app's Debug and Release build configurations.
- For now, run applicable automated checks locally, build the macOS app, and
  launch it locally after each implementation iteration. Report the results and
  any blocker. Do not build, install, or launch on a physical iPhone as part of
  routine validation unless the project owner explicitly requests it.
- After validation, close only game instances started by the agent for that
  task, verify they exited, and leave unrelated or user-owned instances alone.
- Treat local performance measurements as local results, not evidence of
  iPhone performance. Preserve simulation correctness and snapshot ownership
  when changing threading.
- Keep build/test instructions current when tooling is introduced or changes.
- Do not add a dependency, platform requirement, generated asset, or new
  architecture solely on speculation; record consequential decisions and
  tradeoffs in the plan.

## Showcase scenarios

A goal pass whose change is visible or behavioral (simulation rules,
materials, spells, creatures, gameplay, rendering, UI) adds or updates one
time-boxed showcase scenario that shows the change:

- One file in `Sources/SandboxScenarios/Scenarios/` declaring
  `extension SandboxScenario { static let ... }`, plus one line in
  `SandboxCatalog.all`. Write the duration rationale next to `durationTicks`,
  naming the measured events that need that length, with no idle tail; add a
  test that the advertised interaction happens within the time box.
- Render it with
  `.build/release/CaptureComparison --scenario <id> --out .goal/showcase/<id>.mp4`
  and put the absolute MP4 path in the QA evidence.
- When no scenario fits the change, say why in the goal's `## Result`.

Planning, refinement, docs-only, tests-only, tooling, and pure refactor or
performance passes are exempt.

## File Editing Conventions (mandatory for all passes)

Every read/write/edit/glob/grep call in a goal pass MUST follow this pre-flight
checklist. Violations cause tool failures that stall the pass and burn pass time.

### Before ANY edit/write/read call:

1. **PRE-READ the target file** (or its parent directory for glob) to get current
   content.
   - Never assume file content matches the spec, brief, or a previous read.
   - If the file might not exist, glob/read the parent directory first.

2. **For `write`: ALWAYS include `path` key.**
   - `path` is required; `content` alone is invalid.
   - Path must be absolute or relative to the current worktree root.

3. **For `edit`: oldString must be an EXACT, UNIQUE match.**
   - Copy oldString directly from the pre-read output (including exact
     whitespace, indentation, line endings).
   - oldString must match exactly ONE occurrence. If multiple, extend context or
     use `replaceAll: true`.
   - Verify newString is NOT already present in the file (search pre-read
     output).
   - If oldString == newString, the edit is a no-op — do not call edit.

4. **Target the CORRECT worktree.**
   - Goal passes run in `/Users/nora/Noirpx-worktrees/<goal-id>/`.
   - Never read/write `/Users/nora/Noirpx-worktrees/integration-main/...` or
     `~/.config/opencode/skills/noirpx-loop-v2/state/...` from a goal pass.
   - Use relative paths from the worktree root or the absolute goal-worktree
     path.

5. **After a failed edit: RE-READ the file before retrying.**
   - The file may have changed (edit partially applied, concurrent change, or
     error was "already applied").
   - Do not retry with the same oldString without a fresh read.

### Quick Reference Card

| Tool | Must Do | Must Not Do |
|---|---|---|
| `read` | Read parent dir first if file may not exist | Assume path exists; read stale cached content |
| `write` | Provide `path` + `content` | Omit `path`; write to state/ or integration-main |
| `edit` | Pre-read → exact unique oldString → verify newString absent | Use spec/brief text as oldString; retry same oldString on failure |
| `glob` | Use specific pattern under worktree root | `**/*` from `/Users/nora` (times out) |

This file (`AGENTS.md` in the repository) is the single authoritative source
for these conventions. `/Users/nora/Noirpx-worktrees` holds worktrees only: all
work for a goal, including specs, briefs, QA reports, and handoff notes, stays
inside that goal's worktree. Never write files in the worktrees root itself.
Put that scratch work in `.goal/` at the worktree root: it is gitignored, so it
never reaches `main`. `HANDOFF.md` at the worktree root is the note a pass
leaves for the next agent that picks up the same goal (state, what is left,
what is unverified); it is gitignored too, so it stays with that worktree.
Read it first when resuming a worktree that has one. Committed docs are only
the canonical ones (`AGENTS.md`, `PLAN.md`, `README.md`, `GOALS.md`,
`INTERFACES.md`, `docs/`); `merge-goal.sh` refuses a branch that adds any
other file at the top level, scratch scripts and sources included (a new
top-level directory is allowed).
