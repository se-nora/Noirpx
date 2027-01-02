# Noirpx

Noirpx is an early-stage original 2D pixel-simulation roguelite for macOS and
iOS, aiming to become Noita-like: every pixel is a simulated material. It is
not yet a complete game. The app currently offers **Cave Run**, a seeded cave
descent rendered with Metal and advanced at a fixed 60 ticks per second.

- [Development plan](PLAN.md): vision, current state, gap analysis,
  performance budgets and baselines, architecture invariants.
- [Goal queue](Goals/): the prioritized, dependency-annotated work queue, one
  file per goal (the folder is the status). [GOALS.md](GOALS.md) is a pointer.
- [Interface contracts](INTERFACES.md): simulation, material, save, spell,
  and host contracts.
- [Agent instructions](AGENTS.md): collaboration, worktrees, integration.

## Playing Cave Run

Cave Run generates a 1024 × 512-cell cave from a seed, with a spawn pad at the
top and a shaft leading down. The camera follows the character with 427 cells
along the window's long edge (`FixtureViewport.longEdgeCells`). Falling too far ends the run; restart rebuilds
the same seed, New Run advances the seed deterministically.

**macOS**

| Input | Action |
| --- | --- |
| A / D or ← / → | Move |
| W, Space, or ↑ | Jump |
| Left mouse (click, drag, or hold) | Paint the selected material; holding paints every tick |
| Right mouse (hold) | Cast the wand toward the cursor (mana and cooldown apply) |
| 1–9, 0 | Select one of the first ten discovered materials |
| F | Cycle the selected material |
| [ / ] | Cycle wand slot |
| C | Toggle the spell crafting grid (in a sanctuary, or during play with the craft-anywhere perk) |
| Return / E / P / G H J K L U | Sanctuary panel: Continue / Edit Wand / Assemble Wand (Escape closes it) / buy offer rows 1-6 |
| M | Toggle the explored-world map overlay |
| R / N | Restart (same seed) / New Run |
| Tab | Open or close the inventory (closes the map first) |
| Q | Open or close the material picker (click a swatch to select a material or Explosion) |
| ^ (key left of 1) | Open or close the debug panel |
| - / = | Shrink / grow the brush, in steps from radius 1 to 128 |

The health bar always shows while playing; each panel opens on its own key.

With Explosion picked, the brush sets off blasts of its own radius instead of
painting: one per press, and while held another after the cursor has moved that
radius or a quarter second has passed. Picking a material goes back to painting.
The picker's header names the current brush and radius. An outline at the mouse
pointer shows the cells the brush covers (on iOS, only while a paint is held).

**iOS:** on-screen left, right, jump, cycle-material, map, pause, inventory
(`INV`), and material picker (`PAL`) buttons; drag to paint. Wand casting and crafting are not yet available on
iOS.

The whole screen, HUD included, is drawn by the Metal renderer. Selectable
materials are the ones discovered in the current session (present, during a
cave run, anywhere in the cave, on screen or not, and during a streamed run, in
the 427-cell view around the focus). Hovering a cell shows its material name
and temperature at the bottom left of the screen; an empty cell shows its
biome's temperature.

Materials: rock, sand, water, fire, pitch, lamp oil, steam, lava, acid, blood,
slime, ice, gunpowder, gold, and magic liquid. Powders fall and pile, liquids
flow and settle by density (water sinks through oil, sand through both),
steam rises, fire heats neighbors and ignites pitch and oil, and water
quenches hot or burning fuel. See [INTERFACES.md](INTERFACES.md) for exact
rules and ordering. Many of the newer materials do not yet react with each
other; see the [goal queue](Goals/).

**Sandbox.** The title screen's Sandbox button opens a list of showcase
scenarios (paged when the screen is small); the list holds the Cave Run
scenarios only, not the streamed ones that exist only as showcase videos.
Choosing one plays it from tick 0
with its own fixed camera; your input does not affect it. When its time box
runs out the scene holds on the last frame and the control panel in the
top-left corner shows "Finished" instead of looping. On macOS press R to
restart the scenario and Esc to go
back to the title screen (Esc on the list does the same); the Restart and
Title buttons do the same on any platform. Scenario play touches no saves,
bests, or discovered materials. See PLAN.md "Sandbox scenarios".

### Other core content

`SimulationCore` also contains the headless fixture
(`HeadlessFixture.make(seed:)`), which only tests use, and the versioned save
codec (`SaveCodec`, see [Save format](docs/interfaces/save-format.md)), which
writes the app's run saves.

## Build and test

The game's audio is stored in Git LFS, so run `git lfs install && git lfs pull`
before building.

From the repository root with Xcode selected by `xcode-select`:

```sh
swift build --target SimulationCore
python3 scripts/run-unit-tests.py
xcodebuild -project Noirpx.xcodeproj -scheme Noirpx -configuration Debug \
  -destination 'platform=macOS,arch=arm64' \
  -derivedDataPath DerivedData/mac CODE_SIGNING_ALLOWED=NO build
scripts/open-app.sh DerivedData/mac/Build/Products/Debug/Noirpx.app
```

`scripts/checks.sh` builds into the same `DerivedData` directories; see below
before running both in one worktree.

`scripts/open-app.sh` launches the app like `open -n`, but first refuses if a
framework the binary links is missing from the bundle (a half-built Debug app
otherwise dies at launch with "Noirpx cannot be opened because of a problem";
dyld: Library not loaded). Extra arguments go to the app.

The window title names the instance: `Noirapixel — <label>`, prefixed with
`[Debug] ` in Debug builds. By default the label is the git branch the app was
built from (the "Stamp Git Branch" build phase writes it into the built
Info.plist; `agent/` is dropped, so goal branches show the goal name). Override it per launch with
`--instance-label <text>` (or `NOIRPX_INSTANCE_LABEL=<text>`); an empty value
shows the bare app name:

```sh
scripts/open-app.sh DerivedData/mac/Build/Products/Debug/Noirpx.app --instance-label profiler-A
```

Agents launch the app muted with `--muted` (or `NOIRPX_MUTED=1`) and use
`--sound` (or `NOIRPX_MUTED=0`) only to test audio. Either applies to that
launch alone and leaves the saved mute setting as it is; the in-game Mute button
still works. An argument beats the variable, `--muted` beats `--sound`, and any
other variable value mutes with a warning on stderr. With neither, the saved
setting applies. Through `scripts/open-app.sh`, pass the argument rather than the
variable:

```sh
scripts/open-app.sh DerivedData/mac/Build/Products/Debug/Noirpx.app --muted
```

Crafting: click a grid cell to place one unit of the selected material (click a
filled cell to clear it), then click the green result slot. A recipe matches its
exact shape at any offset in the 3×3; the spell goes into the first empty wand
slot, else replaces the selected one. Descending to the cave's exit reaches the
sanctuary; to craft outside it, `--craft-anywhere` grants every run of that
launch the perk:

```sh
scripts/open-app.sh DerivedData/mac/Build/Products/Debug/Noirpx.app --craft-anywhere
```

To walk the 16,384 × 32,768-cell streamed world instead of Cave Run (the
character and the planned creatures near it; creature, contact and fall
damage apply, the HUD shows the health, and a death opens the death screen
with the depth, the gold and the cause (its summary shows Level 1 and Kills 0,
which streamed runs do not track; a sanctuary room at each of the seven band
boundaries restores full health once, with no shop or perks); gold cells within
reach and the drops of killed creatures are collected, with nowhere to spend
them; Save &
Quit saves the run, its health and its gold to a slot, without its living
creatures or explored map (killed creatures stay dead), and refuses once the
character is dead), choose **Streamed Run**
on the title screen; it starts on the spawn pad. The HUD shows the biome name
(`Sanctuary` inside a room) above `Depth <n>`, the
cells below the world's top, and `Gold <n>`, and **M** (MAP on touch) opens a map of the
explored world with the start and the character marked; the map is cleared on
every run start. This path is experimental. To start elsewhere, launch
with the `noirpx.settings.debug.streamedRun` key set to `spawn`,
`corridor:<depth>` (80...32000) or `gallery:<band>` (0...7), which makes New Run
and Streamed Run use that start.
See [world streaming](docs/interfaces/world-streaming.md#streamed-run-in-the-app):

```sh
scripts/open-app.sh DerivedData/mac/Build/Products/Debug/Noirpx.app -noirpx.settings.debug.streamedRun spawn
```

### Test tiers

The test suite has two tiers to keep the development loop fast while preserving
exhaustive coverage:

**Default tier** — runs on every loop stage (`python3 scripts/run-unit-tests.py`):
- Completes in ≤ 22 s wall time (warm build, development Mac)
- No single test exceeds 3 s
- Covers a small representative subset of seed/size combinations
- Sufficient to catch regressions in core simulation logic

**Slow tier** — runs before delivering sim-rules, sim-engine, or worldgen goals:
```sh
NOIRPX_SLOW_TESTS=1 python3 scripts/run-unit-tests.py
```
- Runs the world sweeps (five daily seeds at each size or level for cave
  generation) and the longer replays and measurements
- Completes in several minutes

**Daily seeds**: every test that generates a world starts from the same seed,
the one of the current UTC day (`DailyWorld.seed`). A test of several worlds uses
`DailyWorld.seeds`: that seed and four drawn from it. A streamed test that needs
creatures near the start uses `DailyWorld.seedsThroughStartCreatures`, as many of
those worlds as it takes to reach one that plans some. The log and every XCTest
failure in a process with daily worlds name the starting seed. A failure is a
defect, in the game or in what the test assumes, and not a reason to choose
another seed. Two kinds of test keep their own seeds: comparisons with a stored
result (recorded digests, saves and world fingerprints, benchmark scenes) and the
showcase scenarios behind the comparison videos. To run the worlds of another
day again:
```sh
NOIRPX_WORLD_SEED=<starting seed> NOIRPX_SLOW_TESTS=1 python3 scripts/run-unit-tests.py
```
`xcodebuild` hands a variable to the hosted tests only with the prefix
`TEST_RUNNER_`: set `TEST_RUNNER_NOIRPX_WORLD_SEED` there.

The `scripts/test-timings.sh` script prints a per-test timing table and total
wall time for either tier:

```sh
./scripts/test-timings.sh           # default tier
./scripts/test-timings.sh --slow    # slow tier
```

`scripts/checks.sh <worktree> --quick|--full|--merge|--affected|--rerun|--scripts|--ios`
runs the same checks for a
goal worktree, reusing that worktree's `.build` directory (SwiftPM's default
scratch path), `DerivedData/mac` (the Debug macOS app build above),
`DerivedData/ios-simulator` (the iOS Simulator app, `--full` and `--ios` only)
and, for `--full`, `--merge`, `--affected` and `--rerun`, `DerivedData/mac-release-testable`
(the testable Release build the host tests run against) and
`DerivedData/mac-release` (the plain Release app the headless smoke test
drives), so a second run with no
source change is incremental. Each step prints its start time and elapsed
seconds. Concurrent runs in one worktree are not supported (they would
share the `.build` lock); different worktrees build independently. Checks
build the macOS app with `build-for-testing` (adding `AppleHostTests`) into
the directory the day-to-day `build` above uses: never run a day-to-day build
in a worktree while its checks run (the two contend for the build database and
one fails), and relaunch an app running from `DerivedData/mac` after checks,
whose build replaces its bundle. The first
checks in a new worktree build from scratch: SwiftPM and Xcode key their build
state on the worktree's real absolute path, so a `.build` or `DerivedData`
copied or symlinked from another worktree is rebuilt in full. The full
suite currently takes several minutes, dominated by a few exhaustive seed/size
matrices; see PLAN.md "Performance" for the measured baseline and the
`test-suite-speed` goal.

The package and Xcode project settings make every Swift warning an error, so
it fails every build, day-to-day ones included. Each checks build writes
`.build/checks-logs/<build>.log`, and right after it builds, in every mode,
`python3 scripts/warning-gate.py --logs <log>` checks that log for other
warnings (linker, build tools). The builds are the package with its tests
(`swift test list`, in release, in debug for `--ios`), the macOS app with
`AppleHostTests` and the iOS Simulator app. `--quick` builds the macOS app only
with `NOIRPX_WARNING_GATE=1`, which delivery sets for a branch that changes
code; only `--full` and `--ios` build the iOS app. The gate fails on a warning
missing from `Tests/WarningBaseline.txt`
(file and message, with a count, so moving lines changes nothing); a baselined
one absent from the log passes. Such a warning prints only when the step that
emits it runs, so read the output of day-to-day builds too. The checks build
whose log held an unbaselined warning leaves
`.build/checks-logs/<build>.gate-failed` and is rebuilt cold on the next run
until its log is clean: its package configuration directory is removed, or
`xcodebuild clean` runs on its `DerivedData` directory. A baseline that is
grown, malformed or missing fails the gate without that marker, and the log is
still judged: against the entries that both the file and the branch's fork point
on `main` list, or against whichever of the two can be read when the other
cannot (none when neither can). Each of these builds is stopped, with its whole
process tree and a `timeout` error, after 3600 seconds
(`NOIRPX_CHECKS_BUILD_LIMIT` overrides it; time queued for a build slot does not
count); the replay steps, the `xcodebuild clean` of a cold rebuild and
`--full`'s two Release app builds run under the same limit. On a machine with
the loop installed, `checks.sh` and a standalone `run-unit-tests.py` re-execute
themselves under its `with-slot.sh heavy 2`, whoever started them, holding one
of the machine's heavy slots before any timer or limit starts
(`NOIRPX_SLOT_WRAPPER` names another wrapper; set to nothing, the run does not
queue). A new warning must be fixed. After fixing a baselined one, delete its
line from the file; never add one: a branch whose file has entries `main` lacks
fails. Only the project owner re-records a larger file, for example after a
toolchain update: `WARNING_GATE_ALLOW_GROWTH=1`, with `--print` giving the new
content.

Agent editing conventions (mandatory for all goal passes) are documented in
`docs/agent-editing-conventions.md` and enforced as a `scripts/checks.sh`
step (`edit-convention`). The pre-flight checklist is in the global
`~/.config/opencode/AGENTS.md` ("File editing"); AGENTS.md "File Editing
Conventions" adds the Noirpx goal-pass rules.

`scripts/legacy-input-check.sh` (step `legacy-input` in every
`scripts/checks.sh` mode, self-test `scripts/test-legacy-input-check.sh`) keeps
the legacy input path (`GameplayInput`, `GameplayInputResult`,
`GameplayControls`, `GameplayControl`, `HeldInput`, `ShimInputAdapter`) from
spreading until `remove-legacy-gameplay-input` deletes it: a Swift file under
`Sources/`, `AppleHost/`, `Tests/` or `AppleHostTests/` that names them on more
lines than `Tests/LegacyInputBaseline.txt` allows fails, and a comment naming
one counts as a line. When a change removes uses, moves or renames a file, or
after updating from `main` leaves the baseline in conflict, regenerate it with
`sh scripts/legacy-input-check.sh --print > Tests/LegacyInputBaseline.txt`;
never hand-merge it. Raising an entry is an owner decision.

The package unit tests run in **Release** configuration by default:
`scripts/checks.sh` and `scripts/test-timings.sh` both run them through
`scripts/run-unit-tests.py` (`-c release` unless given `-c debug`). It builds
and lists the tests with `swift test list`, packs each bundle's XCTest cases
into batches of about 3 s of recorded run time (a test that takes longer runs
alone), and runs the batches longest first on one `xctest` process per CPU
core. A test whose last outcome was skipped is marked `skipped` in the timings
file and runs alone, before all other batches, because the time a skip took says
nothing about the test's own run time.
Swift Testing tests run in one in-process `swift test --disable-xctest`
pass. Batching matters because `swift test --parallel` starts a process for
every test, and loading the test bundle costs about 0.1 s of CPU each time:
across ~1600 tests that is about a third of the suite's CPU time. Per-test
durations are recorded in `.build/noirpx-test-timings.tsv`; a test with no
record is scheduled as 0.5 s. The runner fails on any failed test, on a test
process that crashes (the batch's unstarted tests run again in a new
process), on a test that never reports, on a test process that exits nonzero
without a failed test, and on a Swift Testing pass that does not report every
listed test. A test in a nested XCTestCase class cannot be selected by
`xctest -XCTest` and fails as never reporting, so test classes stay
top-level. The slowest single test still bounds the wall time. `scripts/test-run-unit-tests.sh` checks these failure paths against a
throwaway package.

A hung test stops the run: the runner kills every test process it started,
including the ones SwiftPM puts in their own process groups, prints `TIMEOUT`
with the test (or batch, or build) that was running, and exits 124. The kill
reads the process table for at most 15 s; if `ps` hangs or fails, it kills the
processes already stopped and each child's process group, and a failed CPU
sample leaves only the wall-clock limit until a sample succeeds. The main
limit is CPU time one test has used (`--test-cpu-limit`, 900 s), because load
from parallel builds stretches wall time several times over but CPU time far
less: with 48 of the heaviest tests on 8 cores at once, the slowest one took
147 CPU seconds (84 alone) and 554 s of wall time (131 s alone). A test that
waits without using CPU is caught by a loose wall-clock backstop
(`--test-wall-limit`, 3600 s); the build and listing step has its own limit
(`--build-limit`, 3600 s). Both test limits restart at each XCTest case.
A timeout is a bug to find, not a run to repeat unchanged. For focused runs use
`python3 scripts/run-unit-tests.py --filter <regex over Module.Class/test>`,
which carries the same limits; a bare `swift test` has none.

`swift build --build-tests` does not build this package's tests (it fails to
resolve `GamePersistence` for `GamePersistenceTests`); build them through
`swift test` or `swift test list`, which the runner uses.

The app host tests (`AppleHostTests`, which import the app target) run through
the `Noirpx` scheme's Test action:

```sh
xcodebuild test -scheme Noirpx -destination 'platform=macOS'
```

While they run, the test host's window shows the current test's name and the
game it drives (`AppleHost/TestWatch.swift`; no lighting or HUD). The window
does not take the focus and the host has no Dock icon. Set
`TEST_RUNNER_NOIRPX_TEST_WATCH=0` to turn the drawing off. To watch one test class,
run `sh scripts/watch-tests.sh AppleHostTests/<Class>`.

Generating a cave run is most of what a host test costs, so host tests can share
starting runs. `hostTestStartingRunCache`
(`AppleHostTests/StartingRunCacheHostTests.swift`) holds the last ten for the
test process. A test opts in by passing it as `startingRunCache:` to `GameModel`
or `SimulationWorker` and gets its own copy, equal to a generated run. A test
must pass nil, with a one-line reason, when it builds the same inputs twice to
compare the two runs (both would be copies of one generation) or when it watches
a build in flight on a running simulation thread (a stored run is there at once).
The game and the package tests use no cache.

`scripts/checks.sh <worktree> --full` runs every
automated test: the warning gate, the test inventory, the declared reads check,
the unit tests with the slow tier and the env-gated tests (`NOIRPX_SLOW_TESTS`,
`NOIRPX_BENCHMARK` and `NOIRPX_BENCHMARK_GATE` are set by the step; the last
cuts the lighting benchmarks to minimal samples and changes no assertion), the
script self-tests,
all of `AppleHostTests`, the audio origin check of the Release bundle, the
replay cross-check, the phased replay gate under ThreadSanitizer, the headless
smoke test and the repository gates. The ThreadSanitizer replay is built in a
step of its own, in `.build/tsan`. After the memory headroom gate three lanes
run side by side: the hosted tests and then the ThreadSanitizer replay, the
`run-unit-tests.py` self-test, and the other script self-tests. Each lane's
output is printed whole, not interleaved, and a failing lane stops the others.
It ends with the executed and skipped counts. The host tests run against a
Release build (`ENABLE_TESTABILITY=YES`, into
`DerivedData/mac-release-testable`): the app's Metal shaders compile only at run
time, and a Release-only break is the one a Debug run misses. The headless smoke
test drives a plain Release build in `DerivedData/mac-release`; the two have
separate folders because a build of one kind leaves modules the other cannot
reuse. `iOSDeviceTests` (physical iPhone) is the only suite outside it.

`--merge` is the merge gate: `--full` without the iOS Simulator build and without
the ThreadSanitizer build and replay, which it names as skipped. The loop's
periodic full check of `main` runs `--full`, so code that does not compile for
iOS, or a data race in the phased schedule, can be on `main` until that check
finds it. `--ios` builds the iOS Simulator app by hand. The replay costs a build
of its own and a slow run, and only a change to code that several threads share
can make it fail; run it by hand for such a change
(`docs/interfaces/core-grid-commands.md`).

`--affected` is `--merge` without the tests that nothing changed since the
branch left `main` can reach: whole unit test targets, the hosted tests with the
memory headroom gate, the snapshot churn guard, the headless smoke test and
script self-tests. Each is named as skipped with its reason, and every build
stays. `merge-goal.sh` runs it instead of `--merge` when
`scripts/affected-checks.py gate <worktree>` says `affected`, which takes at
least one unit test target or long step that can be left out. It asks the copy
of the script on `main`, and a goal that repairs a red `main` gets `--full`.
`--full` on `main` still runs everything.

The selection comes from `scripts/affected-checks.py list <worktree>`. Targets
and their dependencies come from `swift package dump-package`, the app's
libraries from the Xcode project, and the repository files that tests and
self-tests read from a table in the script. `affected-checks.py reads <root>`,
the `declared reads` step of every checks mode but `--ios` and part of its
self-test `scripts/test-affected-checks.sh`, fails on a test source that reads a
file the table does not declare; it cannot see paths built without an anchor or
taken from an environment variable, reads inside library code or spawned tools,
or git-ignored files. Any doubt runs everything: a change to `SimulationCore`,
`GamePersistence`, `Package.swift`, the project (other than the version number)
or a script that the checks run on, a path no rule knows, or a list that fails
or is incomplete. `NOIRPX_AFFECTED_CHECKS=0` turns the selection off.

`--quick` is the faster check for work in progress; `merge-goal.sh` runs
`--affected` or `--merge` for `--checks quick` and `--checks full` alike
(`--checks none` is for docs-only deliveries), and `--scripts` for a branch that
changes only scripts. `--quick` runs the static checks (`simcore-layout`,
`edit-convention`, `legacy-input`), the test inventory and the declared reads
check first. It runs only the unit test targets and script self-tests that the
selection reaches. Its `hosted-test-watchdog` and `footprint-run` self-tests,
with or without a
selection, run only when `scripts/` differs from where the branch left `main`
(committed, uncommitted or untracked) or git cannot tell. It prints a `skipped`
line for each one left out.

`--rerun` is the short gate for a branch that passed a merge gate before `main`
moved. It runs the static checks, the test inventory, the declared reads check,
every build `--merge` does (the hosted test bundle included, not run) with the
warning gate, and the unit tests that the selection reaches, with the slow tier
and the env-gated tests. It
runs no hosted tests, ThreadSanitizer replay, script self-tests or other
`--full` step, so it is not the merge gate on its own.

`--scripts` is the merge gate for a branch that changes only files directly in
`scripts/` (and docs or goal files): no build and no Swift test reads those. A
change in a subfolder gets `--affected` or `--merge`, because the hosted tests
drive `scripts/headless-states/`. It runs the static checks, the test inventory,
the declared reads check and every script self-test, and does not queue for a
heavy slot. It builds this
package only when `showcase-videos.sh` or its self-test changed, which needs
`CaptureComparison`. A script without a self-test, for example `replay-gate.sh`,
`phased-replay-gate.sh` or `headless-smoke.sh`, first runs in the later `--full`
check of `main`.

The gate fails closed (`scripts/check-test-inventory.py`, self-test
`scripts/test-check-test-inventory.sh`): a test file that belongs to no target
(a `Tests/` directory missing from `Package.swift`, an `AppleHostTests` file
missing from `Noirpx.xcodeproj`), a test or gate script in `scripts/` that the
`--full` case of `checks.sh` never calls, and a skip point (`XCTSkip`,
`XCTSkipIf`, `XCTSkipUnless`, `.disabled(`, `.enabled(if:`) that
`Tests/skip-list.tsv` does not list with its reason all fail the run. Adding a
test that can skip means adding its line to that file.

The step runs in two parts: `build-for-testing` builds the app and the test
bundle, then `test-without-building` runs the tests under
`scripts/hosted-test-watchdog.py`, so the watchdog's clock never covers
compilation. The watchdog passes xcodebuild's output and exit code through
unchanged, and its first-test bound ends at the first `Test Suite '…' started at`
or `Test Case '…' started.` line. Time the command is queued for a loop slot (the
slot shim touches `NOIRPX_SLOT_WAIT_MARK`) restarts the bound. When no test has
started within 1200 s
(`FIRST_TEST_BOUND_SECONDS`: five times the slowest measured healthy start,
22 s, raised to a 1200 s floor), it records the test host's state, sends
xcodebuild SIGINT so it can finish its result bundle, kills xcodebuild's
process tree 15 s later together with the test host (found by its executable
path in this worktree's `DerivedData/mac-release-testable`, because
testmanagerd, not xcodebuild, launches it), and exits 124 with a message that
starts:

```text
error: test host never connected: no test started within 1200s (elapsed <seconds>s); stopped xcodebuild and its test host
  last output: <last non-empty output line>
  host: pid <pid> stat <state> etime <elapsed>
  session: console user <user>, watchdog user <user>
  result bundle: <path to the .xcresult>
```

The `host:` line reads `no host process launched` when no test host process
was found, and a probe that fails reads `unavailable (<reason>)`. Without the
watchdog this hang ("The test runner hung before establishing connection")
ends after about 350 s with xcodebuild's exit 65; with it, a hang costs about
1226 s when `ps` answers promptly (the 1200 s bound, up to 6 s of probes, the
15 s grace and 5 s for the kill), and longer when it does not: killing the
process tree up to 15 s (all its `ps` reads together), the host lookup up to
7 s (a 2 s attempt, then a 5 s retry), and draining xcodebuild's output up to
5 s more.

The likely cause, not proven, is a modal macOS privacy (TCC) prompt that
blocks the test host at launch because app code touches a protected folder
(Documents, Desktop, Downloads) on start. That is why Mac saves live in
Application Support and the scheme's Test action sets `NOIRPX_SAVE_DIR`;
whether that variable reaches the test host is unverified (goal
`save-store-test-folder`). A missing or locked GUI login session is suspected,
not confirmed. There is no session preflight: no session-state cause is
established, which is not proof that one is ruled out.

After exit 124, look on the console for a pending privacy prompt, compare the
console user and watchdog user in the `session:` line, and open the result
bundle. Exit 124 is a bug to find, not a run to repeat unchanged.

For the whole run the watchdog also holds the test host under a memory ceiling,
so a leak cannot take the machine down. About every 2 s it reads the host's
physical footprint (which includes compressed and swapped memory, unlike
resident size). Past 6 GiB (`MEMORY_LIMIT_MB`) it kills the host, stops the run
without a grace period and exits 125 with an
`error: test host memory limit exceeded` message that names the footprint, the
limit, the host pid, the last output line and the last test started. A probe
that fails never stops a run; when no footprint can be read at all, one
`warning:` line says the ceiling is not enforced. `--report FILE` records the
highest footprint seen as `peak_footprint_bytes`. Exit 125 is a leak to find,
not a limit to raise.

The hosted step of `--full` also passes `--memory-report`, which writes the
host's footprint per test to `.build/checks-logs/hosted-memory.tsv`: one row per
started test in log order, with the columns `test`, `start_bytes`, `end_bytes`
and `peak_bytes`. `start_bytes` and `end_bytes` are read when the test's start
and finish line reach the watchdog, and `peak_bytes` is the highest reading
while the test was running, the 2 s ones included. A reading is the largest
single host process, as for the ceiling; a missing one is `-`, for instance
before the host is first listed or after it died mid-test. At exit the step log
gets up to 12 lines: the overall peak and its test, the five largest growths
(end minus start) and the five highest peaks, plus a `warning:` line if the
table could not be written or a line could not be recorded. None of this changes
the exit code. Per-test attribution is approximate for very short tests:
readings are taken when a line reaches the watchdog, and whether xcodebuild
batches its lines is not verified.

With `--memory-report`, the watchdog also prints a post-mortem to stderr, after
that summary, when the command ends on its own with a non-zero code or by a
signal, a started test has no finish line and no listed test host still runs.
Grep the step log for `hosted post-mortem:`. The block gives the exit code or
signal, the last test started, up to 5 other tests without a finish line (each
unfinished test with its peak footprint) and the `JetsamEvent-*.ips` reports
modified since the run started: their total and the 5 newest, from
`/Library/Logs/DiagnosticReports` or the folder given with `--jetsam-dir DIR`,
which has no effect without `--memory-report`. It does not change the exit code.
Its limits: it claims no cause (a host that crashed by itself looks the same,
and a listed report may concern another process); the footprint is the highest
reading from that test's start line until the next test's start line, not the
value at death, and can include a replacement host's readings; a report written
after the run ends is missed, and the directory may be unreadable; a relaunched
host still alive at exit suppresses the block; and a `failed` line for the killed
test would hide it (unverified).

`scripts/test-hosted-test-watchdog.sh` (a step of `--full`, and of `--quick`
when `scripts/` differs from `main`)
drives the watchdog with a fake `xcodebuild` (passing, late, failing and
never-connecting runs, a SIGTERM, a closed stdout, a host over and one under
the memory ceiling, one that cannot be measured), calls `kill_trees` directly
(not through the fake `xcodebuild`) on a process tree whose `ps` is slow, answers
once and then never, or is missing from `PATH`, and calls the host probes (`host_table`,
`host_processes`, `probe_output`, `gather_evidence`) against a `ps`, `stat` and
`id` whose child holds the output pipe, and checks that every hosted
`xcodebuild test` in `scripts/checks.sh` runs under it with `--memory-report`.
For that report it feeds test lines to the watchdog's line scanner with stubbed
probes, and runs a fake host that grows during one test of more than 800, is
killed mid-test, passes the ceiling, or is running when the watchdog gets a
SIGTERM, plus a table path that cannot be written. For the post-mortem it kills
the fake host during the last test and before a test that a new host finishes,
and checks the runs that must print no block and a report folder that cannot be
read.

Between the hosted build and the hosted tests, `--full` runs
`scripts/memory-headroom-gate.py`, so a hosted run does not start while another
build holds most of the memory. It reads `hw.memsize`,
`kern.memorystatus_level` and `vm.swapusage` with `sysctl` and prints one line
per probe with total memory, free memory, swap used and swap total, and the
amount needed. Swap is information only. Free memory is the availability
percentage (`kern.memorystatus_level`) applied to total memory, and the gate
passes once it reaches 2190 MB: the measured peak of the hosted tests, 1052 MB,
plus a 1138 MB margin. The peak is the higher of two runs of 1154 tests, 953 and
1052 MB (goal `starting-run-cache-hosted`, `## Result`). While memory is short it
probes again about every 10 s, up to 600 s, holding the heavy slot meanwhile.

The gate exits:

- 0 when free memory is enough.
- 75 when it is still short at the bound, with
  `error: not enough free memory to start the hosted tests: free X MB, need Y MB`.
- 70 when the probe fails, hangs for 30 s or prints something the gate cannot
  read, with `error: memory probe failed: <reason>`.
- 2 on a usage error.

No switch skips the gate. After exit 75, let the other build finish, then run
the checks again. Its limit: memory free at the start does not predict memory in
the middle of the run, so the gate lowers the odds of a low-memory kill and
guarantees nothing. `scripts/test-memory-headroom-gate.sh` (a step of `--full`,
and of `--quick` when `scripts/` differs from `main`) tests the gate with fake
probes only.

### Save folder

The macOS app saves to `~/Library/Application Support/Noirpx/saves`; the iOS
app saves to `Documents/noirpx/saves` inside its container. Set
`NOIRPX_SAVE_DIR` to an absolute path to use another folder (an empty or
relative value stops the app at the first save access). The `Noirpx` scheme's
Test action sets it to `.build/test-saves`. For a visual check or a throwaway
run, launch the built app's executable with it:

```sh
NOIRPX_SAVE_DIR="$PWD/.goal/saves" <path to Noirpx.app>/Contents/MacOS/Noirpx
```

The full check of `main` builds the iOS Simulator app; no merge check does. To
build it by hand, for work on the iOS app itself:

```sh
xcodebuild -project Noirpx.xcodeproj -scheme Noirpx -configuration Debug \
  -destination 'generic/platform=iOS Simulator' \
  -derivedDataPath DerivedData/ios-simulator CODE_SIGNING_ALLOWED=NO build
```

Physical iPhone builds are not part of routine validation. Local results do
not establish physical-device behavior or performance.

### Headless frame capture

`CaptureComparison` renders frames without a window and writes raw RGBA
frames to standard output; the merge report uses it for before/after videos. It
renders with the code compiled into the binary, so build it at the commit you
want to see. The capture tool hardcodes `longEdgeCells: 200`, so its viewport is
200 cells on the long edge (200 × 113 for a 16:9 output at 800×450).

`--ref <git-ref>` selects this mode and has no other effect: the tool runs no
git command. It is kept because the merge report passes it (that report checks
out and builds each commit itself). `--worktree <dir>` (default: the current
directory) only names the checkout whose `Noirpx.xcodeproj` supplies the `--hud`
version. `--fps` is accepted and ignored. `--info` prints `WIDTH=`, `HEIGHT=`
and `BYTES_PER_FRAME=` and exits. `--seed` takes a `UInt64`, `--ticks`,
`--width` and `--height` an integer above 0, and `--world-type` only `cave`. An
unknown option, including `--out`, a missing value or a bad value prints the
error and usage and exits 1.

```sh
swift build -c release --product CaptureComparison
.build/release/CaptureComparison --ref HEAD --world-type cave --hud \
  --ticks 1800 --width 640 --height 360 > frames.rgba
```

Showcase scenarios (`SandboxCatalog` in `Sources/SandboxScenarios`, see
PLAN.md "Sandbox scenarios") render from the current build and take no `--ref`.
`--list-scenarios` prints one `id<TAB>title<TAB>source file` line per scenario.
`--scenario` plays the scenario for exactly its time box and encodes an MP4
through `ffmpeg` (on `PATH`, with libx264): one frame per two ticks at 30 fps,
the title burned in as a caption, 800×450 unless `--width`/`--height` (positive,
even) say otherwise. An unknown id, a missing id, or `--scenario` with `--ref`
exits non-zero without writing a file. `--frames <list>` (for example
`0,15,30-32`, zero-based video frames) also writes those frames as
`<out stem>.frame-<NN>.png` beside the MP4, the pixels the encoder received;
an index past the last frame is an error after the render, with the MP4 kept
and no PNG left. A video is lit over ambient 0.5 unless the scenario sets
`videoAmbient: .game`, the game's own level
(`RenderLightSource.defaultAmbientLevel`, 0.15).

A scenario has one of two run kinds. A Cave Run plays on an authored cave
with a fixed camera. A streamed run plays on the generated streamed world, one
tick at a time with the chunks around the character loaded as it moves, and its
video renders with the camera following the character and the HUD's
readout under the caption (the biome name, or `Sanctuary` inside a sanctuary,
above `Depth <n>` and `Gold <n>`); the camera size comes from the scenario. For example `--scenario guide-corridor-descent` follows the
character down a guide corridor to depth 600. The app's sandbox list plays Cave
Runs only.

`NOIRPX_FFMPEG=<path>` picks the ffmpeg executable for `--scenario` and wins
over `PATH`; an empty value counts as unset. A set but missing or non-executable
path is an error, with no fallback to `PATH`. If ffmpeg exits non-zero for any
reason, the tool prints `Error: ffmpeg failed (status N): <ffmpeg's stderr>`,
removes the partial output and the ffmpeg log, and exits 1.

```sh
swift build -c release --product CaptureComparison
.build/release/CaptureComparison --list-scenarios
.build/release/CaptureComparison --scenario lava-meets-water --out .goal/showcase/lava-meets-water.mp4
```

`Tests/ScenarioFingerprints/<id>.txt` holds the fingerprint of each
scenario's end state; the unit tests fail when one is stale. Record them after
an intended change:

```sh
swift run -c release CaptureComparison --record-fingerprints Tests/ScenarioFingerprints
```

`scripts/showcase-videos.sh <worktree> <base-ref> <out-dir>` renders, between
the merge base of `<base-ref>` and `HEAD`, the scenarios whose files were added
or modified and those whose fingerprint was modified, in catalog order, and
prints `id<TAB>title<TAB>path<TAB>kind` per video once all renders succeed
(`kind` is `state-changed` or `source`). It renders at most three
(`SHOWCASE_VIDEO_CAP` overrides) and names skipped ids on standard error. A
range that selects no scenario exits 0 with empty output and builds nothing,
but still creates `<out-dir>`. It checks every argument before its first
write: a rejected call (bad argument count or cap, a missing directory or one
that is not a git worktree, an unknown base ref, a base with no history shared
with `HEAD`, an out-dir that is a file) exits 2 and creates no `<out-dir>`.
With `SHOWCASE_CAPTURE_COMPARISON` set and not empty, it renders with that file
and runs no `swift` command; a value that is not an absolute path to an
executable file is rejected the same way. The caller answers for that binary
matching the checkout, which the script cannot check.
Its renders inherit the environment, so `NOIRPX_FFMPEG` applies to them.
`sh scripts/test-showcase-videos.sh [<CaptureComparison>]` tests these paths
against a throwaway repository with stub `swift` and `ffmpeg` on `PATH`;
`scripts/checks.sh --quick` runs it when `scripts/` or a target that
`CaptureComparison` is built from differs from `main`.

### Headless mode

The macOS app can run the real game with no window on screen, take input
commands, and save screenshots and video, so an unattended agent can drive it
and keep visual proof. It uses in-memory settings, plays no audio, and saves
under `<out>/saves`; your saves and preferences are not touched. Build the
Release app first (`-configuration Release -derivedDataPath
DerivedData/mac-release`; `scripts/checks.sh <worktree> --full` also builds this
plain app there, so do not build it while `--full` runs in that worktree), then
either run a command file or keep a session:

```sh
APP=DerivedData/mac-release/Build/Products/Release/Noirpx.app/Contents/MacOS/Noirpx
$APP --headless --out .goal/run1 --script commands.txt

scripts/noirpx-headless start --out .goal/run2
scripts/noirpx-headless send --out .goal/run2 click-tag titleNewRun
scripts/noirpx-headless send --out .goal/run2 ui
scripts/noirpx-headless send --out .goal/run2 capture seed-entry
scripts/noirpx-headless stop --out .goal/run2
```

`--size WxH` (points, default 1343x767) and `--scale` (default 2) set the
capture size. `--streamed-run spawn|corridor:<depth>|gallery:<band>` makes
every run start that streamed run; the app still opens on the title screen, so
start one (`click-tag titleStreamedRun`, `until loaded`).

`scripts/noirpx-headless states` lists the game states and `goto <state> --out
<dir>` drives the menus to one and captures it; see
[docs/game-states.md](docs/game-states.md).
Commands, one per line (`#` starts a comment line):

```text
size W H | frames N | wait MS | until screen=<name>|loaded|hurt|sanctuary|boss-windup|depth=N [timeout=MS]
move X Y | click X Y [right] | down X Y [right] | up X Y [right]
drag X1 Y1 X2 Y2 MS [right] | key NAME [hold=MS] | keydown NAME | keyup NAME
type TEXT | ui | click-tag TAG | state | dig-to-exit | boss-arena SEED
capture NAME | record start NAME | record stop | quit
```

`until` without `timeout=` waits up to 600 s, a hang guard that returns as soon
as its condition holds; `dig-to-exit` uses the shared 600 s hang limit and
fails at once while a boss seals the exit. `boss-arena SEED` starts a run on
the boss level with the character in the arena.

`until hurt` waits for a run on screen whose health is below its maximum,
`until sanctuary` for one whose character is in a sanctuary of the streamed
world, `until boss-windup` for one whose boss is winding up an attack, and
`until depth=N` for one whose character is at HUD depth N or deeper.
`state` also replies with `health` (a run's health, else null), and
`footprintBytes` and `footprintPeakBytes`, the app
process's physical memory footprint now and at its highest.
`state` also replies with `workerTiming`: `tickP50Us`, `tickP95Us`,
`publishP50Us` and `publishP95Us` (microseconds, from the worker's tick and
publish samples) with `tickWindowSamples` and `publishWindowSamples` (the
samples they cover, capped at 600). The percentiles refresh every 30 playing
frames, so they lag by up to 29 frames; on the title and sandbox screens they
are zero or stale, and a clock reset clears them.
`python3 scripts/footprint-run.py cave-run|streamed-run --out <new dir>` drives
one of those states for `--seconds` (default 420), painting water or sand on
the left and right of the screen (a spawn showing neither is first painted with
sand, the default brush), and samples the footprint every `--interval`
seconds (default and maximum 30) into `footprint.jsonl` and
`footprint-summary.json`, against a 2 GB limit that is reported, not enforced.
It fails if the app leaves the run, stops ticking or answering, or changes seed;
a streamed run fails when its character dies, because the death screen replaces
`playing`.
To protect the machine, a sample above 16 GB (`--ceiling-bytes`) stops the run
as failed. `--app` picks another binary.

Each run needs a new `--out` folder and writes `NAME.png`, `NAME.mp4`,
`trace.jsonl` and `manifest.json` there. `scripts/headless-smoke.sh` captures
the main screens and checks them; `--wait-for-lock` waits until you lock the
screen and requires every capture to be taken locked.

Limits: runs are not tick-deterministic (the game runs live); the app needs the
logged-in user's GUI session; there is no scroll or gamepad input because the
game has none; and the seed entry takes digits only from its on-screen keypad
(`click-tag titleSeedDigit:4`). Full contract:
[host and input](docs/interfaces/host-and-input.md#headless-mode-macos).

### Benchmarks

`SimBenchmark` runs seeded Release scenes for 600 measured ticks each and
prints one line per scene with p50/p95/max tick time plus snapshot-publish
and rasterization microseconds. Pass `--digest` to also print each scene's
final snapshot digest as 16 hex characters. `--motion-10k` runs the warmed
10,000-cell material-motion workload and reports active/allocated chunks and
motion-storage bytes:

```sh
swift build -c release --product SimBenchmark
.build/release/SimBenchmark
.build/release/SimBenchmark --digest
.build/release/SimBenchmark --motion-10k
.build/release/SimBenchmark --audio-sink
```

`--audio-sink` attaches a counting audio sink to each scene before it is
prepared and appends `AUDIO_EVENTS=<count>` (the events the scene played over
warm-up and measured ticks) to its `SCENE` line, so the cost of material
contact detection shows in the tick percentiles. It combines with `--digest`
and `--motion-10k` in scene mode, or with `--phased` or `--allocations` alone;
with `--incremental`, `--streaming` or `--streaming-priority` it prints a
message and the usage and exits 1.

`--incremental` is an exclusive mode: combined with another flag it prints
usage and exits 1. It runs `sand_avalanche` and `cave_run` for 1000 measured
ticks each, publishing and draining the incremental snapshot every tick (the
app publishes without draining), and prints one single-line JSON object
per scene with sorted keys. Ratios are fractions in [0, 1] over three
denominators:

- `dirtyChunkRatioP50`/`P95`: published dirty chunks per active chunk slot
  passed to the tick. `IncrementalSnapshotTests` asserts P95 ≤ 0.05 for
  cave_run; sand_avalanche holds a 0.15 baseline ratchet, because every live
  chunk is dirty while its column collapses; reduced scenes report only.
  `activeChunksMin` and `liveChunksMax` show whether the live chunks could
  reach the limit.
- `dirtyLiveRatioP50`/`P95`: published dirty chunks per live chunk
  (`allKeys`). Reported, not asserted.
- `spuriousDirtyFraction`: Σ`spuriousDirtyCount` / Σ`comparableDirtyCount`.
  A published dirty chunk is spurious when the previous tick's published
  chunk at its position exists and is equal; without a previous chunk it is
  non-comparable and excluded from both counts. Gated per scene in
  `IncrementalSnapshotTests` at ≤ 0.10; the full sand_avalanche holds a 0.20
  baseline ratchet.

Times are integer microseconds and are proxies, not app measurements.
`publishTimeP50`/`P95` time `snapshot`, `incrementalSnapshot` and the
dirty/removed drain in `SimulationCore`, without `SnapshotBundle` or render
frame construction. `rendererDrawTimeP50`/`P95` time CPU rasterization of the
dirty chunks and the shimmer re-rasterization of the renderer's incremental
path, without texture uploads, compositing, overlays or GPU work.
`digestMatch` is true only when, on every tick, the full-copy digest, the
same-tick cache-path digest and the digest reconstructed from the previous
tick's chunks plus the incremental payload are equal and the reconstructed key
set equals `allKeys`; a mismatch exits 1 after printing both lines:

```sh
.build/release/SimBenchmark --incremental
```

`--incremental` runs `cave_run` on its default seed, 42, whose character stays
alive for all 1000 ticks; a run that ends early is an error. The precision tests
run `cave_run` on the daily seeds and measure each for as long as its character
lives.

`--phased` combines only with `--audio-sink`. It runs the three dense scenes
(sand_avalanche, water_oil_pool, fire_oil_burn) and the sparse idle_cave and
cave_run_512x256 with their usual seeds, geometry and 600 measured ticks, then
two scenes of resting hot and cold material: thermal_stress (one-cell lava and
rock columns, a sealed steam block, ice and water bays; 1,000 measured ticks,
which end before the steam condenses) and lava_band (a lava pool in rock
across eight chunks; 600 measured ticks). Each scene runs on one, two and four
workers and prints one line per run and one per scene:

```text
SCENE=<name> MODE=phased WORKERS=1|2|4 TICKS=<n> AVG_TICK_US=<us> P50_TICK_US=<us> P95_TICK_US=<us> MAX_TICK_US=<us> ACTING_CELLS=<n> DIGEST=<16 hex> INSTRUCTIONS=<n> COUNTS=<material:count,...>
SCENE=<name> SPEEDUP_P1_OVER_P2=<ratio> SPEEDUP_P1_OVER_P4=<ratio> PHASED_DIGEST_MATCH=yes|no
```

`ACTING_CELLS` is the number of acting cells in the scene's active region at
the last tick, the input of the streamed world's acting-cell budget. The ratios
divide P50 tick times with two decimals. All runs of a scene must end on the
same digest as its one-worker run; a `no` exits 1 after every line has printed.
With `--audio-sink` every run line ends with `AUDIO_EVENTS=<n>`, counted over
warm-up and measured ticks; the count is the same on one, two and four workers,
and the digests are the same as without the sink. The speedup is a local
measurement, not an iPhone result:

```sh
.build/release/SimBenchmark --phased
.build/release/SimBenchmark --phased --audio-sink
```

`INSTRUCTIONS` is the number of instructions the whole process retired, all
threads included, between two `proc_pid_rusage` reads (`RUSAGE_INFO_V6`,
`ri_instructions`) around the run: scene preparation, warm-up, the measured
ticks with their rasterisation and the final checks. Scene construction is
outside it. Unlike tick times it does not depend on machine load. A failed
read, a zero delta or a counter that went backwards fails the benchmark with
exit 1 and `no instructions-retired count for SCENE=<name> schedule <label>:
<reason>` (`<label>` is `phased-<workers>`); there is no wall-clock
fallback. The figure was measured on an Apple silicon (arm64) Mac only; no
other hardware is claimed.

`scripts/measure-audio-sink-cost.py` turns the figure into the audio sink's
cost per dense scene. `instructions-pair` runs `--phased` and
`--phased --audio-sink` once each, in alternating order, and appends the
instructions of sand_avalanche, water_oil_pool and fire_oil_burn at four and
one workers to `instructions-ledger.tsv` in its `--out` directory; it checks
that the digests with and without the sink are equal and that every
`INSTRUCTIONS` is above zero. It has no load gate: it neither waits for an
idle machine nor checks the process priority. `instructions-summary` prints one
table per worker count, four workers required and one worker supplementary,
and ends with
`RESULT workers=4 resolved=<k>/3 optimize=<scenes|none> anomalous=<scenes|none>`:

```sh
python3 scripts/measure-audio-sink-cost.py instructions-pair --out .goal/instructions
python3 scripts/measure-audio-sink-cost.py instructions-summary --out .goal/instructions
```

A scene's delta of a pair is the sink count minus the plain count of the same
pair index; its plain spread is the largest minus the smallest plain count
over the pairs. With at least three pairs the scene is resolved when the
absolute median delta exceeds the plain spread; fewer pairs, or a median delta
within the spread (a spread and a delta of 0 included), leave it unresolved. A
negative median delta that exceeds the spread is reported as resolved and
anomalous (sink below plain) and never calls for optimisation. The scene is
marked for optimisation only when it is resolved, the median delta is positive
and exceeds 1% of the median plain count. The summary exits 0 when all three
dense scenes are resolved at four workers, 3 when any is not and 1 on bad
input; the one-worker table never changes the exit code. The counted section
includes preparation, warm-up and rasterisation, which enlarges the 1%
denominator and biases the rule toward not optimising. The figures are for an
arm64 Mac and say nothing about wall-clock time or an iPhone. The load-gated
`pair` and `timing-summary` commands stay the wall-clock measurement.

`--tick-passes` is exclusive of every other flag. It runs the five `--phased`
scenes on four workers for 600 measured ticks and splits each tick into its
passes:

```sh
.build/release/SimBenchmark --tick-passes
```

Each scene runs twice from a fresh instance, first without the core's pass hook
and then with it. The hooked run's rows are printed: the 14 passes, always all
of them in the order of the table below, publication, the totals and the work
ticks:

```text
SCENE=<name> MODE=tick-passes WORKERS=4 PASS=<pass> KIND=serial|parallel|mixed P50_US=<us> P95_US=<us> SHARE_P50=<percent>%
SCENE=<name> MODE=tick-passes WORKERS=4 PASS=publication KIND=outside P50_US=<us> P95_US=<us> SHARE_P50=<percent>%
SCENE=<name> MODE=tick-passes WORKERS=4 TICKS=<n> P50_TICK_US=<us> P95_TICK_US=<us> P50_SERIAL_US=<us> P95_SERIAL_US=<us> SERIAL_SHARE_P50=<percent>% UNHOOKED_P50_TICK_US=<us> HOOK_OVERHEAD=<ratio> AUDIO_EVENTS=<n> DIGEST=<16 hex> DIGEST_MATCH=yes|no
SCENE=<name> MODE=tick-passes WORK_TICKS FLASH=<n> PROJECTILES=<n> DEBRIS=<n> RIGID_BODIES=<n> FLASH_SOURCE=none|explosions|undistinguished
```

| `PASS` | Time it covers |
| --- | --- |
| `prelude` | From the start of the simulation tick to the material pass |
| `materialSetup` | Source chunks and their sorting, chunk table, unit lists and neighbourhoods |
| `materialWorkers` | The worker run of the phases, waiting for the last worker included; the only wholly parallel row |
| `materialMerge` | Merging the workers' results after each phase |
| `tableCommit` | Writing the changed chunks back to the world |
| `flowAndContacts` | Flow bookkeeping, supported splashes and contact sounds |
| `thermalExchange` | The heat exchange pass: its scan and merge run on the owner, its units on the workers (`KIND=mixed`, counted in `SERIAL`) |
| `explosions`, `projectiles`, `debris`, `rigidBodies` | The pass of that name |
| `flashRetention` | Keeping or replacing the published blast flash |
| `chunkSleep` | Putting untouched chunks to sleep |
| `snapshotAssembly` | The snapshot a cave run builds inside its tick; zero in the dense scenes |
| `runLogic` | The rest of a cave run's tick; zero in the dense scenes |
| `publication` | Reading the snapshot after the tick, outside the tick time |

Within one tick the pass times add up exactly to the tick time; the printed
percentiles are taken per row and do not add up. `SERIAL` is the tick without
`materialWorkers`, and every share divides a P50 by the hooked P50 tick time.
`HOOK_OVERHEAD` is the hooked P50 tick time over the unhooked one. Includes
run-order and warm-up bias, because the unhooked run always goes first. It can
be below 1 and is not a pure hook cost.

Measured with a counting audio sink attached. The tick compares with
`--phased --audio-sink`, not with the default `--phased`. The sink only counts
events, so the cost of the real audio player is not included.

`WORK_TICKS` counts the measured ticks that published a new flash, or any
projectile, debris or rigid body; zero means no published work seen (work
spawned and spent within one tick is not published). `FLASH_SOURCE=none` means
no flash published. `undistinguished` means a flash was seen while projectiles
or rigid bodies were also published during the run, so its source is not
distinguished. `explosions` means neither was published; it is not proof of the
source.

The two runs of a scene must end on the same digest; a `DIGEST_MATCH=no` exits
1 after every line has printed. The times are local Mac figures, not iPhone
evidence.

`--held-brush` is exclusive of every other flag. It measures what a held
material brush adds to a Cave Run tick:

```sh
.build/release/SimBenchmark --held-brush
```

Each of four arms runs `cave_run_512x256` (seed 42) on four workers for 600
ticks with a counting audio sink:

| `ARM` | Brush |
| --- | --- |
| `none` | No brush |
| `sand_r1` | Held sand, radius 1 |
| `sand_r16` | Held sand, radius 16 |
| `water_r16` | Held water, radius 16 |

A painting arm queues one held stroke before every tick. The cursor follows the
character's camera centre: at tick `t` it is `30 + 3w` cells to the right, where
`w` is a triangle wave 0..8..0 with period 16 (30 to 54 cells), and
`(t / 16) % 5 - 2` rows off the centre (-2 to 2).

An arm is judged by the instructions the process retired inside the tick's
advance, against a bound of 79,200,000: 8 ms at 9,900 instructions per CPU
microsecond. Queuing the stroke and counting its cells happen outside the
measured window. Each arm runs twice, first without the core's pass hook, which
gives the arm's line, and then with it, which gives one line per pass:

```text
SCENE=cave_run_512x256 MODE=held-brush ARM=<arm> WORKERS=4 TICKS=600 P50_INSTRUCTIONS=<n> P95_INSTRUCTIONS=<n> BOUND_INSTRUCTIONS=79200000 WITHIN_BOUND=yes|no P50_TICK_US=<us> P95_TICK_US=<us> PAINTED_CELLS=<n> DIGEST=<16 hex> DIGEST_MATCH=yes|no
SCENE=cave_run_512x256 MODE=held-brush ARM=<arm> WORKERS=4 PASS=<pass> KIND=serial|parallel P50_INSTRUCTIONS=<n> P95_INSTRUCTIONS=<n>
```

`PAINTED_CELLS` is the number of cells the strokes changed over the run. An arm
whose run throws prints only
`SCENE=cave_run_512x256 MODE=held-brush ARM=<arm> FAILED=<reason>`, and the
later arms still run. The mode exits 0 when every arm was measured, whatever
`WITHIN_BOUND` says: `WITHIN_BOUND=no` still exits 0. It exits 1, naming each
failure on standard error, when the instruction counter cannot be read, goes
backwards or counts 0 (the figures then read `unavailable`), when a painting arm
paints no cell, when a run stops playing or completes the level, when the hooked
and unhooked runs of an arm end on different digests, or on any other error.

- The pass lines include the cost of reading the counter at every boundary. They
  are for attribution and are not judged.
- The simulated region and stroke clip are built as the app builds them: a
  300-cell long edge, clamped to the world. The 300 is a copy of the app host's
  constant and must change with it. `--tick-passes` uses the scene's own
  200-cell unclamped view, so its regions differ.
- The figures are local Mac evidence, not iPhone evidence.

`--discovery-scan` is exclusive of every other flag. It compares the host's
material discovery scan with the loop it replaced:

```sh
.build/release/SimBenchmark --discovery-scan
```

Both scans read the same snapshot of each of 600 ticks of a walking cave run
and of a streamed world whose focus moves along a gallery, with the materials
discovered up to that tick. Times come from a pass without the allocation hook,
allocations from a second pass over the same ticks. The mode exits non-zero
when the two scans find different materials, or when a scene discovers every
drawable material (its later scans would stop early).

```text
DISCOVERY_SCAN SCENE=cave|streamed SCANS=600 CHUNKS=<n> DISCOVERED=<n>/<drawable> PREVIOUS_P50_US=<us> PREVIOUS_P95_US=<us> NEW_P50_US=<us> NEW_P95_US=<us> RATIO_P50=<new/previous> PREVIOUS_ALLOCATIONS_P50=<n> PREVIOUS_ALLOCATIONS_P95=<n> NEW_ALLOCATIONS_P50=<n> NEW_ALLOCATIONS_P95=<n>
DISCOVERY_SCAN VIEW_CELLS=<n> LOAD_1M_5M_15M=<a,b,c> CORES=<n>
```

Every regular scene line ends with `ACTING_CELLS=<n>`: the cells in the
scene's active region whose material acts every tick, the input of the
streamed world's acting-cell budget.

`--allocations` combines only with `--audio-sink` (each line then ends with
`AUDIO_EVENTS=<n>`); with any other flag, `--screenshots` included, it prints
usage and exits 1. It counts heap allocations per simulation tick for the
nine regular scenes, in `--digest` order, each on one and four workers, with
the same seeds, scripts, warm-up and 600 scripted ticks as the timed run. It
prints 18 lines after the last run:

```text
SCENE=<name> MODE=phased WORKERS=1|4 UNCOUNTED_TICKS=<n> TICKS=<n> ALLOCS_PER_TICK_MEAN=<2 decimals> ALLOCS_PER_TICK_MAX=<n> DIGEST=<16 hex>[ AUDIO_EVENTS=<n>]
```

With `--audio-sink` each run gets its own counting audio sink, attached before
the scene is prepared, so the counts include the simulation's audio contact
sink; the sink itself allocates nothing per event. Each line then ends with
`AUDIO_EVENTS=<n>`, the events the run played over warm-up and scripted ticks.
The digests equal the sink-off run's, and phased-1 and phased-4 must play the
same events.

For the run it installs a hook in libmalloc's `malloc_logger` slot and counts
every malloc, calloc and realloc (a realloc counts once) made on any thread,
the phased workers included, while `advanceTick` runs; frees are not counted.
Viewport creation, snapshot publish and rasterization run outside the count.
The warm-up and the first 60 scripted ticks advance uncounted, so
`UNCOUNTED_TICKS` is the warm-up plus 60 and `TICKS=540`. The meter checks a
fixed calibration workload when it installs and after the last run. `DIGEST`
is the run's final digest: it matches the scene's `--digest` value (and, for
the scenes `--phased` runs, the `--phased` value), and the one- and four-worker
runs must agree.

The mode exits 1 with `Error: ...` on stderr and nothing on stdout when the
meter cannot be installed or misses its calibration, when any scene leaves
`.playing`, and on any other error. It exits 1 after printing every line when
a scene's phased-1 and phased-4 results disagree (different digests or, with
`--audio-sink`, different event counts), and with the usage text when combined
with a flag other than `--audio-sink`.

Use a Release build (`swift build -c release`). A Debug build compiles with
different optimization settings, and `-Onone` code can add allocations of its
own, so Debug counts are not comparable with the Release baseline. The counts
are a local measurement, not iPhone evidence:

```sh
.build/release/SimBenchmark --allocations
.build/release/SimBenchmark --allocations --audio-sink
```

`--snapshot-churn` is exclusive as well. It counts the chunk cell, thermal and
velocity array allocations made per tick while published snapshots are held, on
a walled water basin in a cave run and in a streamed run, and prints one
`snapshot-churn <cave|streamed> retention=<app|stress> ...` line per scene and
retention model. It exits 1 when a `retention=app` line is over its budgets
(`Sources/SimBenchmark/SnapshotChurnBenchmark.swift`), or when the run cannot
be trusted; `retention=stress` lines are information only. The `app` budgets are
the chunk array allocations and bytes per dirty chunk, and the total heap bytes
per tick on any thread (`allBytesPerTick`, printed with `allBytesBudget=<n>`
before the verdict; `-` on `stress` lines): 142,452 for the cave run and 50,463
for the streamed run, each 110% of a measured figure. The snapshot cache keeps a
ring of up to three chunk tables that no snapshot reader ever sees written, so
the streamed run copies no chunk table per tick. The total covers all of
`Simulation.advance` and the run wrapper, so it is a ceiling for regressions on
the publish path, not a measure of the snapshot alone. `--full` runs it as the
snapshot churn guard:

```sh
.build/release/SimBenchmark --snapshot-churn
```

`--snapshot-attribution` is exclusive and informational: it runs the same two
scenes under app retention and prints, for each window of the publish path
(cave: advance, snapshot, incrementalSnapshot, drain, retention; streamed:
advance, incrementalSnapshot, retention; the drain is the benchmark's own, the
app does not drain), the heap allocations and bytes per
tick, the allocations made on other threads, and the window's share of the
total bytes (`snapshot-attribution <scene> phase=<p> ...`), the scene total, one
extra probe build (allocations, bytes, chunk count, dirty count), and the
allocation sizes of the last counted tick per window. It exits 0 unless a run
check fails and is not part of `scripts/checks.sh`:

```sh
.build/release/SimBenchmark --snapshot-attribution
```

`--thermal-idle` is exclusive as well. It lets a streamed run stand still for
600 ticks on the spawn pad and in the guide corridor of the Frozen Vault (band
4) and prints two lines per spot. The first has the phase changes the
simulation applied, the peak number of acting cells in the simulated region
against the acting-cell budget, and the size of the encoded save. The second
has the work of the heat exchange pass over those ticks. It exits 1 after all lines when a peak is over the budget:

```text
THERMAL_IDLE SPOT=spawn_pad|corridor_band4 BAND=<n> TICKS=600 PHASE_CHANGES=melted:<n>,frozen:<n>,boiled:<n>,condensed:<n>,hardened:<n>,quenched:<n> ACTING_CELLS_PEAK=<n>/3328 SAVE_BYTES=<n> DIGEST=<16 hex> VERDICT=pass|fail
THERMAL_EXCHANGE SPOT=spawn_pad|corridor_band4 TILES_SCANNED=<n> TILES_VISITED=<n> EXCHANGES=<n> AMBIENT_EXCHANGES=<n> PHASE_CHANGES=<n> EXCHANGE_CAP_HITS=<n> PHASE_CHANGE_CAP_HITS=<n>
```

```sh
.build/release/SimBenchmark --thermal-idle
```

`--streaming` is exclusive too. It drives the 16,384 × 32,768-cell streamed
world (`StreamedWorld`) along a full descent of the guide corridor and a
full-width traverse at the declared camera speed, stepping the planned
creatures of the simulated region inside each timed tick as the streamed run
does, and prints its tick, tick-work, publish proxy, generation, residency-peak,
acting-cell, creature, memory, load and per-band reaction-growth lines, then
holds the focus still for 3,600 ticks in each band on a fresh world and prints
its dwell growth, and a `STREAMING_RESULT PASS|FAIL` line; it exits 1 when the
run misses its tick-work budget (instructions retired per tick, release builds
only) or a ceiling, meets no live creature, leaves a band's growth or dwell
unmeasured, has a dwell peak above the acting-cell budget, or has no usable
instruction counter.
`--screenshots <dir>` (only with `--streaming`) also writes ten PNG views of
the live resident snapshot into the directory. The line format and the failure
reasons are in
[docs/interfaces/world-streaming.md](docs/interfaces/world-streaming.md):

```sh
.build/release/SimBenchmark --streaming
.build/release/SimBenchmark --streaming --screenshots .goal/screenshots/world-streaming
```

`--streaming-priority` is exclusive of every other mode, `--screenshots`
included. It drives the same world down the same 4,096-tick descent with
priority-driven residency: a 427 × 240-cell camera gives the visible chunk
range and the `ViewportTracker` priority map, and `StreamedWorld` installs and
evicts by them instead of by distance from the focus; the planned creatures
step inside each timed tick. It runs the descent twice, with background chunk
pre-generation on and then off, and each run prints its tick, tick-work, generation
(chunks generated on the tick, their time re-timed after each tick on the tick
thread as an estimate, and the cache hit rate), camera-step, residency,
ceiling, creature, visibility, memory and load lines and a
`STREAMING_PRIORITY_RESULT PASS|FAIL` line. Only the first run's memory growth
is independent, because peak RSS never decreases. It exits 1 when either run
misses its budget, a ceiling, visibility of the visible or simulated chunks,
meets no live creature, or when residency grows. The line format and the failure reasons are in
[docs/interfaces/world-streaming.md](docs/interfaces/world-streaming.md):

```sh
.build/release/SimBenchmark --streaming-priority
```

## Toolchain and targets

Xcode 27.2 (27B52), Swift 6.4.2, macOS 15+ and iOS 18+. The package uses Swift
tools version 6.0; the app uses Swift 5 language mode. No external
dependencies. The core is plain Swift with no UI, Metal, input-device, or
clock imports. Representative targets are an M4 MacBook Air and an iPhone 16
Pro; development measurements so far are from an Apple M3 Mac.

Swift sources use four-space indentation and standard Swift naming. The Xcode
project uses Xcode's tab-indented format. No formatter or CI is configured.
