---
id: capture-comparison-ref-mode
title: Retire CaptureComparison's legacy --ref capture path
status: inprogress
priority: 60
track: infra
depends: [showcase-legacy-scenario-merge]
blocked-by: []
areas: [capture-tools]
runner: claude
complexity: 4
---

## Why

`CaptureComparison` has two paths. `--scenario <id>` and `--list-scenarios`
render a catalog scenario and are what the loop, `scripts/showcase-videos.sh`
and AGENTS.md use. The legacy path (`--ref <git-ref> [--worktree <dir>]`, in
`Sources/CaptureComparison/main.swift`) runs `git checkout -q <ref>` in the
given directory, by default the current one, and then renders with the code
compiled into the running binary. The ref therefore does not select what is
rendered; only the HUD version label read from the checked-out tree follows
it. The checkout switches the branch of the worktree the tool is started in,
which breaks the one-branch-per-worktree rule and can move a goal's worktree
off its branch. The path's subprocess helper also waits for exit before
reading the pipe, so a large output blocks it. Nothing calls the path: the
real app is recorded with `Noirpx --headless`, and a scenario at another ref is
rendered by building that ref in its own worktree.

Decision taken here: retire the path instead of repairing it. A correct
`--ref` would have to build another checkout, which is what a worktree plus
`--scenario` already does. If the project owner wants the mode kept, the
alternative is a repair goal that builds the ref in a temporary worktree; this
goal is then dropped.

## Scope

- `Sources/CaptureComparison/main.swift`: remove the legacy path with its
  options (`--ref`, `--worktree`, `--world-type` and the other legacy-only
  options), the git checkout, the legacy capture drivers and frame emitters,
  and every helper only they use. Keep what `ScenarioCommand.swift` and
  `ScenarioRender.swift` use from this file (`upscaleNearest`,
  `findExecutable`). Running the tool without `--scenario` or
  `--list-scenarios` prints usage and exits non-zero.
- `Sources/CaptureComparison/ScenarioCommand.swift`: the parse result no longer
  has a "not a scenario command" outcome and the scenario-with-ref error goes
  away; an unknown option such as `--ref` is an explicit error.
- `Tests/SandboxScenariosTests/ScenarioCaptureTests.swift`: the legacy-parse
  and scenario-with-ref cases are replaced by a case pinning that `--ref` is
  rejected.
- `Package.swift`: drop target dependencies only the legacy path needed.
- Docs: README.md (CaptureComparison section), PLAN.md (the two
  CaptureComparison mentions) and `docs/interfaces/hud.md` describe the tool
  as scenario-only. Cutover grep per the hard-cutover rule for `--ref`,
  `--worktree`, `--world-type` and every removed symbol across Sources, Tests,
  scripts, docs and Goals (Merged goals are history).

Non-goals: `--scenario` output, encoding and options; `Noirpx --headless`;
`HUDRender`; `scripts/showcase-videos.sh`.

Showcase: exempt (tooling only; scenario renders are unchanged).

## Acceptance

- `.build/release/CaptureComparison --ref main --out x.mp4` exits non-zero with
  a usage message and leaves `git status` and the current branch unchanged.
- `.build/release/CaptureComparison --list-scenarios` prints the same list as
  before; `--scenario <id> --out .goal/showcase/<id>.mp4` for one catalog
  scenario produces a video with the same frame count and resolution as
  before the change.
- `sh scripts/test-showcase-videos.sh` passes.
- `grep -rn "runGit\|--worktree\|--world-type" Sources Tests scripts README.md PLAN.md docs`
  returns no hit that refers to CaptureComparison.
- `main.swift` contains no `Process` launch of `git`.

## Result

Written at delivery.
