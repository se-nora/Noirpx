---
id: sandbox-showcase-mode
title: Add a sandbox mode with time-boxed showcase scenarios, delivered as a Telegram video on merge
status: inprogress
priority: 4
complexity: 8
track: feature
runner: claude
depends: []
blocked-by: []
areas: [app-host, ui, tooling]
---

## Why

Nora wants every visible change to come with a short, purpose-built demo
instead of a generic before/after run. Today the only post-merge evidence is
`noirpx-notify`'s side-by-side `CaptureComparison` video of a seeded
Beacon/Cave run, which rarely shows the thing that changed (a new material
reaction, a spell modifier, a creature behavior) because the random run never
reaches it.

A sandbox mode fixes that at the root: a predefined, deterministic scenario
places exactly the materials, spells, and creatures needed to show an
interaction, runs for a fixed time, and can be played in the app or rendered
headlessly. Once it exists, each goal pass that changes behavior adds a
showcase scenario for its change, and the merge notification sends that
scenario's video to Nora on Telegram.

## Scope

### 1. Scenario model (simulation side, UI-free)

- A `SandboxScenario` definition in a module the simulation core can use
  without UI, Metal, audio, or wall-clock dependencies: id, title, one-line
  description, world size, seed, an initial layout (material regions/shapes,
  creatures, player position and wand/spells), scripted inputs per tick
  (move, aim, cast, paint), camera framing, and a **time box**.
- Time box: every scenario declares `durationTicks`, validated to be at least
  1 and at most 18000 ticks (5 min at the fixed 60 Hz tick). A scenario without
  it, or over the cap, is rejected with an explicit error (fail-closed), not
  clamped. The duration is chosen per scenario to fit what it shows: long
  enough for the interaction to play out and settle (a quick reaction may
  need seconds, a spreading fire or a creature behavior longer), with no idle
  tail. Each scenario carries a one-line rationale for its duration next to
  `durationTicks`, and review checks that the length is justified.
- Scenarios are registered in one catalog; adding a scenario is one new file
  plus one catalog line (or one data file). Ids are unique and validated.
- Running a scenario is deterministic: same scenario, same build, same final
  world digest.
- Reuse what exists: `Sources/TestAnimationRenderer/Scenario.swift` already
  models seed, initial commands, auto policy, and viewport. Extend or move
  that abstraction rather than creating a parallel one, and record the choice
  in PLAN.md.

### 2. In-app sandbox mode

- The title screen gets a "Sandbox" entry that lists the catalog and starts
  the chosen scenario in the normal game view (macOS and iOS; touch selection
  must work on iOS even if only checked by build).
- In sandbox mode the scenario's scripted inputs play to the end of the time
  box, then the scenario holds or restarts (implementer's choice, stated in the
  docs); the player can restart it and return to the title. Sandbox runs do
  not touch save data, run stats, or daily seeds.
- Rendering only consumes published simulation state, as for a normal run.

### 3. Headless showcase render

- `CaptureComparison` (or a sibling product sharing its capture path) accepts
  `--scenario <id>` and renders exactly that scenario for its time box to
  MP4 via the existing ffmpeg path, with the scenario title as a caption.
  `--list-scenarios` prints the catalog ids.
- An unknown id exits non-zero with a clear message.

### 4. Initial showcase scenarios

At least these, each time-boxed and visually self-explanatory:

- Material interactions: e.g. water meets lava (steam/stone), fire spreading
  through oil and wood, acid dissolving terrain.
- Spell interactions: a wand casting into materials (e.g. a firebolt igniting
  oil, an explosion breaking terrain).
- Creatures: a few creature archetypes reacting to the player or to
  materials.

### 5. Merge video to Telegram

- `~/.config/opencode/skills/noirpx-notify/scripts/notify-merged-goal.sh`
  detects scenarios added or changed in the merged range (via the catalog
  diff or a file convention), renders each with `--scenario` at the merge
  commit, and sends the video through `telegram-bot/scripts/tg.sh send-video`
  with the goal id and scenario title in the caption. When the range adds or
  changes no scenario, the existing before/after video behavior is unchanged.
- At most a small fixed number of scenario videos per merge (document the
  cap); a render failure sends a short text saying why, as today.
- The skill change is committed in the `~/.config/opencode` repository and its
  SKILL.md describes the new behavior.

### 6. Make showcases part of every goal pass

- Add a "Showcase scenario" rule to the repo `AGENTS.md` (project-specific
  section) and to `noirpx-loop-v2`'s pass protocol (SKILL.md, near the visual
  check): a goal pass whose change is visible or behavioral (simulation rules,
  materials, spells, creatures, gameplay, rendering, UI) must consider adding
  or updating a time-boxed showcase scenario for it, and either add one or
  state in `## Result` why none fits. Planning, refinement, docs-only,
  tests-only, tooling, and pure refactor/perf passes are exempt.
- QA/PO evidence for such a goal includes the rendered scenario video path.
- Note the rule in `Goals/README.md` so refinement passes write showcase
  expectations into new goal acceptance criteria where they apply.

Non-goals: a free-form level editor or in-game scenario authoring UI;
sharing scenarios between players; changing the existing seeded run modes.

## Acceptance

- [ ] A `SandboxScenario` catalog exists in UI-free code; scenarios without a `durationTicks` or with more than 18000 ticks (5 min) are rejected by a focused test (fail-closed, not clamped); every catalog scenario states a rationale for its duration
- [ ] A determinism test runs every catalog scenario twice and gets identical world digests
- [ ] The title screen has a Sandbox entry; in a Release macOS build, selecting a scenario plays it in the game view, restart and return-to-title work, and `screenctl` before/after captures show it
- [ ] Sandbox runs leave save data and run stats unchanged (test)
- [ ] `CaptureComparison --scenario <id> --out x.mp4` renders the scenario for exactly its time box; `--list-scenarios` lists ids; an unknown id exits non-zero
- [ ] At least one material, one spell, and one creature showcase scenario exist, each with a rendered MP4 attached to the QA evidence
- [ ] `notify-merged-goal.sh --no-send` on a range that adds a scenario produces that scenario's video; on a range that adds none, output matches the current behavior; the skill change is committed in `~/.config/opencode`
- [ ] The merge of this goal itself sends at least one showcase video to Nora on Telegram
- [ ] `AGENTS.md`, `noirpx-loop-v2` SKILL.md, and `Goals/README.md` carry the showcase-scenario rule with its exemptions; PLAN.md records the scenario architecture decision
- [ ] iOS build compiles; macOS Debug build, `scripts/checks.sh --quick`, and existing tests pass

## Result

Delivers slice 1 only: UI-free time-boxed sandbox scenarios and headless MP4
rendering. The in-app Sandbox entry and the "sandbox runs leave save data and
run stats unchanged" test move to `sandbox-in-app-mode`; the
`notify-merged-goal.sh` integration, the SKILL.md showcase rule and the
Telegram video on merge move to `showcase-merge-video` (Planning; needs Nora
to grant write access to the config repo), so no video reaches Telegram from
this merge.

- New `SandboxScenarios` library (imports only `SimulationCore`): scenario
  model, fail-closed validation (`SandboxError`, durations 1...18000), steppable
  `SandboxRunner`, catalog of three scenarios, one file each: lava-meets-water
  (600 ticks), firebolt-oil-pool (240), creatures-lava-trench (105, crawler and
  scuttler); each rationale names the measured last event, 30-36 tick tail.
- Additive `CaveRun.authored(...)` in SimulationCore (digestVersion, save codec
  and existing bodies unchanged).
- `CaptureComparison --list-scenarios` and `--scenario <id> --out x.mp4`
  (30 fps, one frame per 2 ticks, caption burned in, frames streamed, temp file
  renamed on success); `--ref` runs unchanged (276480 bytes for 30 ticks at
  64x36, beacon and cave).
- `scripts/showcase-videos.sh <worktree> <base-ref> <out-dir>` (cap 3,
  `SHOWCASE_VIDEO_CAP`). AGENTS.md showcase rule, Goals/README.md, PLAN.md,
  README.md, INTERFACES.md updated.
- Deviation: the sandbox border ring is `.solid`, not `.sanctuaryWall`, because
  the headless rasterizer traps on material 16 (follow-up
  `sandbox-border-sanctuary-wall`).
- Evidence: SandboxScenariosTests 49/0, CaveRunAuthoredTests 7/0,
  `scripts/checks.sh --quick` exit 0, real CLI runs, 300/120/53 frames at 30 fps
  from the MP4 container, Debug and Release xcodebuild succeeded. Review
  APPROVE, test PASS, QA ACCEPT WITH LIMITS, PO ACCEPT.

Unverified:
- Release launch has no screenshot: the app launched, ran 23 s and was closed
  and verified gone, but `screenctl` capture failed with ScreenCaptureKit error
  -3811. No app sources changed.
- `SandboxScenarios` is not compiled for iOS on its own; the iOS Simulator app
  build does not link it yet (added to `sandbox-in-app-mode` acceptance).
- The MP4s were not watched end to end; evidence is three extracted frames per
  video plus the container parse.
- The ffmpeg failure path is untested, and showcase-videos.sh creates the
  out-dir before validating the base ref (follow-up
  `showcase-render-failure-paths`).
- Materials with raw value 16 and up would trap the headless render (follow-up
  `sandbox-border-sanctuary-wall`).
- Render times are local Mac results only; nothing about iPhone performance.
- The showcase tests pin exact measured positions (scuttler x=46, crawler x=78,
  +4-tick ignition window); a creature or fire rule change fails them by
  design and the scenario must be retuned.
