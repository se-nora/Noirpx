---
id: daily-best-depth-recorded
title: Record and show the daily run's best depth
status: inprogress
priority: 20
complexity: 3
track: feature
depends: []
blocked-by: []
areas: [app-host, ui]
---

## Why

The daily run gives everyone the same seed for one UTC day, and its point is
comparing how deep you got today. `GameModel.recordDailyBest(depth:)` and
`GameModel.dailyBestDepth(dateHash:)` in `AppleHost/GameModel.swift` store and
read that value under `noirpx.dailyBest.<date>`, but nothing in the app calls
either: a daily run ends without a record, and the title screen shows no daily
best. The feature exists only in tests.

## Scope

Files: `AppleHost/GameModel.swift`, `Sources/GamePresentation/HUDLayout.swift`
(`titleScreen(width:height:state:)` and the title state it reads),
`Sources/HUDRender/UICatalog.swift` (title entry), `AppleHostTests/DailyRunTests.swift`,
`Tests/GamePresentationTests/`, `docs/interfaces/hud.md` if it lists title
elements.

1. **Daily identity.** `GameModel` remembers that the current run was started by
   `dailyRun()` together with the date hash of that start. Any other run start
   (new run, seeded run, load, sandbox) clears it.
2. **Recording.** When a daily run ends by death, and when the player leaves it
   for the title screen, the deepest depth the run reached is passed to
   `recordDailyBest`. Depth is the value the death summary's depth line shows,
   tracked as the deepest value the run reached. The record keeps the maximum
   per day, as `recordDailyBest` does.
3. **Date.** The record goes under the date hash of the run's start, taken from
   `dailyDateProvider`, not under `Date()` at the moment of recording. A run
   started before UTC midnight and finished after it counts for its own day.
   `recordDailyBest` takes the date hash as a parameter; the `Date()` call
   inside it is removed.
4. **Title.** The title screen shows "Daily best: <depth>" next to the Daily Run
   button when today's stored value is greater than zero, and nothing
   otherwise.
5. **Catalog.** `UICatalog` gains a title entry with a daily best shown.

Non-goals:
- A history of past days, a leaderboard, sharing.
- A daily result for a daily run that was saved and continued through a save
  slot: a loaded run is not a daily attempt (the save does not carry the daily
  mark).
- Score other than depth.

Assumptions:
- The moment of recording is "death or return to title, deepest depth of the
  run". It needs no new persistence and cannot lose a result by quitting to the
  title.
- Quitting the app mid-run without returning to the title records nothing.

## Acceptance

- `swift test` and the AppleHost test target are green; the sandbox
  save-isolation test in `AppleHostTests/GameModelSandboxTests.swift` passes
  unmodified apart from the `recordDailyBest` signature.
- AppleHostTests: start `dailyRun()` with an injected `dailyDateProvider`, drive
  the model to a death bundle at depth D; `dailyBestDepth(dateHash:)` for the
  injected date equals D.
- AppleHostTests: a second daily run the same day ending shallower leaves the
  value at D; a deeper one raises it.
- AppleHostTests: a daily run left through return to title records its deepest
  depth, not the depth at the moment of leaving.
- AppleHostTests named for intent: a normal new run, a seeded run with the
  daily seed typed by hand, and a loaded run record nothing.
- AppleHostTests: with the date provider advanced past UTC midnight before the
  death, the record is stored under the start date and the new day has none.
- GamePresentation test: the title layout contains the "Daily best" text with
  the value when the state carries one greater than zero, and no such element
  at zero; no title element overlaps another at the catalog size.
- `HUDRender --catalog <dir>` writes the title picture with the daily best; path
  in the QA evidence.
- macOS app builds and launches.
- Showcase scenario: exempt in practice, the change is on the title screen and
  in settings storage, which no sandbox scenario shows; `## Result` says so.

## Result
