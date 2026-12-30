---
id: headless-settings-seed
title: Show a chosen daily best on the headless title
status: todo
priority: 30
complexity: 3
epic: tooling
depends: []
blocked-by: []
areas: [app-host, tooling]
runner: claude
refinement-costs: 4.85
refinement-costs-architect: 1.36
refinement-costs-manager: 3.49
---

## Why

A headless session starts with empty in-memory settings, so the title with a Daily Run best above 0
("Daily best: N" in the Daily Run button, PLAN pillar 4) cannot be seen in the running app, only in
the `title-daily-best` catalog render. `daily-best-depth-recorded` shipped with that gap, and a later
change to the title or the daily best has no live check.

## Scope

- A `--daily-best <1-1000000>` option of `Noirpx --headless`, parsed as strictly as `--scale`
  (missing, repeated, non-integer or out-of-range values are usage errors). Omitting it is the only
  way to say "none"; 0 is rejected.
  - `AppleHost/Headless/HeadlessOptions.swift`: the value, its range, the parse case, the usage text.
  - `AppleHost/Headless/HeadlessHost.swift`: after building `GameModel`, pin `dailyDateProvider` to
    one launch instant and call `recordDailyBest(depth:dateHash:)` for that instant's day, so the
    label cannot vanish at UTC midnight. A Daily Run in a seeded session uses the pinned day too;
    unseeded sessions keep the live clock. `GameModel.swift` and the settings key stay as they are.
- `scripts/noirpx-headless`: `--daily-best` on `start` and `goto`, passed through to the app, and in
  its docstring.
- Tests: strict parsing in `AppleHostTests/HeadlessCommandTests.swift`, and a seeded title case in
  `AppleHostTests/HeadlessHostTests.swift`.
- Docs: `docs/game-states.md`, "Headless mode" in `docs/interfaces/host-and-input.md`, and the README
  headless section.

Non-goals: a general `key=value` or settings-file seed (the other stored settings that captures
need are already reachable through the Settings screen or `--streamed-run`); a new route or route
`# args:` parsing; a launch setting that starts a run; any change visible to players.

## Acceptance

- `scripts/noirpx-headless goto title --daily-best 1234 --out .goal/seeded` exits 0 with `appScreen`
  `title`, and the opened `title.png` shows "Daily best: 1234" in the Daily Run button. A following
  `send --out .goal/seeded state` still reports the title, with no run started.
- `scripts/noirpx-headless goto title --out .goal/plain` shows no "Daily best" text, and
  `scripts/headless-states/title.script` is unchanged.
- `scripts/noirpx-headless start --out .goal/bad --daily-best <v>` exits 64 and leaves no session for
  `0`, `-1`, `abc` and `1000001`. The app's parser rejects a missing and a repeated value
  (`HeadlessCommandTests`).
- A hosted test starts a seeded host and checks: screen is title, `dailyBestDepth` is 1234, and the
  title layout contains "Daily best: 1234"; an unseeded host reports 0. `HeadlessStateRouteTests`
  passes unmodified.
- `docs/game-states.md` names the option with the first command above; the interface doc and README
  list it with its range and the pinned day.
- No showcase scenario or UI catalog entry (tooling; `title-daily-best` exists); `## Result` says so.

## Result
