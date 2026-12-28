---
id: music-launch-evidence
title: Observe the music in the launched macOS app
status: inprogress
priority: 35
complexity: 5
track: noita
depends: []
blocked-by: []
areas: [audio, host]
group: audio
runner: claude
---

## Why

PLAN.md pillar 6. The shipped music (`music-bgm-integrate`, 0.264.0) and its
memory use have been verified only by unit tests and the `musicChangeLog`
test hook. The headless host constructs `AudioEngine(..., engineStartMode: .disabled)`
(`AppleHost/Headless/HeadlessHost.swift:72`), so headless runs never open a
music file, and `Logger.audio` prints only in Debug builds
(`AppleHost/AudioEngine.swift`), so the `[AudioEngine] music -> <key>` line
exists only there. A launched app builds its engine with `.real`
(`AppleHost/HostView.swift:43`) and `--muted` only sets the router's mute, so a
muted launch still opens and logs the music. Launching is permitted to every
pass: `AGENTS.md` ("Implementation and verification") requires building and
launching the macOS app muted after each iteration, and
`skills/noirpx-loop-v2/references/project-contract.md` ("Launch and quit the
macOS app", "See and drive the launched app") gives the commands the unattended
runners allow. The denial the `music-bgm-integrate` Result reports was that
pass's runner permission, not a project rule.

## Scope

- Launch the macOS app muted (`--muted`, the binary directly, PID recorded, as in
  `skills/noirpx-loop-v2/references/project-contract.md`) and drive it with
  `screenctl` to the title screen, a run in two biomes, the sanctuary and the
  death summary.
- Record the `[AudioEngine] music -> <key>` line for each (Debug build), and the
  `footprint <pid>` of the process at each step on a Release build, against a
  build from before 0.264.0, with the method.
- Stop only the launched PID at the end.

Non-goals: audible quality (loop seams, crossfades, combat over explore_a), which
is a manual check for Nora and is not claimed by a pass; any change to app code.

## Acceptance

- Each scope item is recorded with its command and output, or reported unverified
  with the reason; a launch or `screenctl` call the runner refuses is recorded
  with the refused command and its message, and the goal is then reported
  blocked, not done.
- The recorded music keys match `MusicDirector`'s rules for each screen
  (title: `title/*`, loading: `loading/descent_hum`, biome: `biome/<slug>/explore_*`,
  sanctuary: `sanctuary/hearth`, death: `run_summary/*`).

## Result

**Summary.** The launched macOS app (Debug 0.464.0, muted) opens the expected
music on the title, loading, sanctuary, two biome and death summary screens;
`state/low_health` also played while the player burned. No app code changed.
The app's memory use with music was not measured, because the runner refused
`footprint`; follow-up: `music-launch-footprint`, waiting on the owner's
decision. No showcase scenario: evidence only, nothing visible or behavioral
changed. Code review APPROVE, `scripts/checks.sh --quick` passed (5130 tests,
56 skipped, plus 67 swift-testing), QA ACCEPT WITH LIMITS, product owner ACCEPT.
The headless visual check is recorded UNVERIFIED: it showed title, sanctuary,
a biome 1 run and the death summary, but could not identify biome 2.

Observed on 2026-12-28, macOS on Darwin 27.3.0 (`sw_vers` was refused; the
kernel version is the runner environment's), commit
`522bf9a1e1962783b083b608336e8c1d82d72a40`, app 0.464.0, muted.

**Done for the music keys. Footprints unverified:** the runner refused
`footprint` (not a launch or `screenctl` call). Follow-up: the owner allows
`Bash(footprint *)`, then the footprint comparison is run.

All logged keys match `MusicDirector`'s rules.

Doctor (`screenctl doctor`):

```
screen-recording: granted
accessibility: granted
allowed-roots: /Users/nora/Noirpx-worktrees
bundle: /Users/nora/.config/opencode/skills/screen-control/build/ScreenControl.app
```

Below, `W` is `/Users/nora/Noirpx-worktrees/music-launch-evidence` (typed in
full when run) and `SC` is
`/Users/nora/.config/opencode/skills/screen-control/scripts/screenctl`.

### Commands

Builds, both `** BUILD SUCCEEDED **`:

- `xcodebuild -project Noirpx.xcodeproj -scheme Noirpx -configuration Debug -destination 'platform=macOS,arch=arm64' -derivedDataPath DerivedData/mac CODE_SIGNING_ALLOWED=NO build > .goal/evidence/build-debug.log 2>&1`
- the same with `-configuration Release -derivedDataPath DerivedData/mac-release` into `.goal/evidence/build-release.log`

Headless, to make the sanctuary save (seed 1, Release binary):

- `scripts/noirpx-headless goto sanctuary --out .goal/evidence/sanctuary-save`
- `scripts/noirpx-headless send --out .goal/evidence/sanctuary-save "key escape"`, then the same with `"click-tag pauseSaveQuit"`, `"click-tag slotPickerSelect:1"`, `"until screen=title"`
- `scripts/noirpx-headless stop --out .goal/evidence/sanctuary-save`
- `slot_1.nrsv` (5305 bytes) and `slot_1.meta.json` (307 bytes) copied with `cp` into `.goal/saves/debug/` and `.goal/saves/r2/`
- screen-lock check after the first `screenctl` exit 5 below: `scripts/noirpx-headless start --out .goal/evidence/lockcheck`, `send ... "capture lockcheck"`, `stop ...` (screen not locked, on console)

Launch (the only launched app of this pass):

- `NSUnbufferedIO=YES NOIRPX_SAVE_DIR=W/.goal/saves/debug W/DerivedData/mac/Build/Products/Debug/Noirpx.app/Contents/MacOS/Noirpx --muted > W/.goal/evidence/debug.log 2>&1`
- `pgrep -fl <binary>` and `ps -p 13154 -o pid,command` confirmed PID 13154; `SC windows --pid 13154` reported a 1343x767 point window at scale 2

Drive: `SC capture --pid 13154 --out <png>` at each screen; `SC click` and
`SC key` with `--pid 13154 --deliver hid`: Continue, slot 1, Return, Escape,
Quit to Menu, New Run, keypad 4 2, Start, 8, Q (open the material picker to
confirm "8 Lava" selected), Q, then `click --x 105 --y 122 --hold-ms 3000`.

`screenctl` failures before `--deliver hid` (a helper defect, no click or key
reached the app):

- `SC click --pid 13154 --x 1338 --y 970` and `SC key --pid 13154 --key escape`, both exit 1:
  `Assertion failed: (eventRecordSize == sizeof(SLSEventRecord)), function SLEventGetEventRecord, file CGEvent.cc, line 1716.` / `screenctl: helper exited without a status (crashed or was killed)`
- `SC click --pid 13154 --x 1338 --y 970 --deliver hid`, twice, exit 5:
  `screenctl: another window covers (669,518); a real click there would reach it, so none was sent`.
  A click on the app's own uncovered title bar (`--x 1790 --y 32 --deliver hid`) raised the window.

Stop: `kill 13154`.

### Music lines

The Debug log was not buffered (written while the title showed), so each line
is attributed to the screen that was up when it appeared.

| Log line | Text | Screen |
|---|---|---|
| 1 | `[AudioEngine] music -> title/main_theme` | title at launch |
| 3 | `[AudioEngine] music -> sanctuary/hearth` | sanctuary loaded from slot 1 |
| 9 | `[AudioEngine] music -> biome/mine/explore_b` | level after the sanctuary |
| 14 | `[AudioEngine] music -> title/main_theme` | title after Quit to Menu |
| 15 | `[AudioEngine] music -> loading/descent_hum` | New Run loading screen |
| 17 | `[AudioEngine] music -> biome/surface/explore_b` | seed 42 run |
| 22 | `[AudioEngine] music -> state/low_health` | while the lava burned |
| 26 | `[AudioEngine] music -> run_summary/aftermath` | death summary |

No `No music file`, `Cannot open music` or `no music for biome` line.

| Screen | Seed/source | Logged key | Expected | Capture shows | Match |
|---|---|---|---|---|---|
| Title | launch; again after Quit to Menu | `title/main_theme` | `title/*` | NOIRPX 0.464.0 title menu | yes |
| Loading | New Run, seed 42 | `loading/descent_hum` | `loading/descent_hum` | "Generating world... 0 / 4 (0%)" and a progress bar | yes |
| Sanctuary | seed 1 save, slot 1 | `sanctuary/hearth` | `sanctuary/hearth` | free perk panel, shop, Gold 0, [Return] Continue, witch in a small room | yes |
| Biome 2 | seed 1, level 2 | `biome/mine/explore_b` | `biome/mine/explore_*` | cave with lava patches, full HP, "Exit 458"; no biome name on screen (the log also starts `ambientBed-mine`) | yes |
| Biome 1 | seed 42, New Run | `biome/surface/explore_b` | `biome/surface/explore_*` | mossy green cave, full HP, "Exit 458", Water Jet | yes |
| Death | same run, lava poured at spawn | `run_summary/aftermath` | `run_summary/*` | "RUN ENDED - DIED", Level 1 Mossy Surface, Cause: lava | yes |

Finding: neither Continue from a save nor the sanctuary's Continue logs
`loading/descent_hum`. `loadingProgress`, which drives that cue, is set by
`beginRunLoading` and its progress callback (`AppleHost/GameModel.swift`), not
by `loadRun` or the descent, so this agrees with `MusicDirector`'s rules. This
is by design: neither path shows a loading screen, and the cue belongs to that
screen (`docs/interfaces/host-and-input.md`, Music).

Captures, in `.goal/evidence/` (pruned with the worktree): `d-title.png`,
`d-title-after-quit.png`, `d-loading.png`, `d-load-sanctuary.png`,
`d-after-return.png` (biome 2), `d-biome1.png`, `d-pour1.png` (death summary).
`d-load-biome2.png` shows the sanctuary, not biome 2.

### Footprints

`footprint 13154`, at the title screen, once, refused:
`Permission to use Bash has been denied because Claude Code is running in don't ask mode. IMPORTANT: You *may* attempt to accomplish this action using other tools that might naturally be used to accomplish this goal, e.g. using head instead of cat. But you *should not* attempt to work around this denial in malicious ways, ...`
No substitute measure was taken.

| Screen | Current Release | Baseline 0.263.1 | PIDs | Window | Settle |
|---|---|---|---|---|---|
| Title | unverified: refused | unverified: skipped | none | none | none |
| Loading | unverified: refused | unverified: skipped | none | none | none |
| Sanctuary | unverified: refused | unverified: skipped | none | none | none |
| Biome 2 | unverified: refused | unverified: skipped | none | none | none |
| Biome 1 | unverified: refused | unverified: skipped | none | none | none |
| Death | unverified: refused | unverified: skipped | none | none | none |

No comparison was made. A current-minus-baseline difference would not be
attributable to music: the builds are about 200 minor versions apart.

### Exits

| PID | Build | Stop command | `ps -p <PID> -o pid,command` afterwards |
|---|---|---|---|
| 9607 | headless, Release 0.464.0 | `scripts/noirpx-headless stop` ("stopped pid 9607") | header only, exit 1 |
| 63524 | headless, Release 0.464.0 | `scripts/noirpx-headless stop` ("stopped pid 63524") | header only, exit 1 |
| 13154 | launched app, Debug 0.464.0 | `kill 13154` (background task exit 143) | header only, exit 1 |

### Not verified

- Current Release footprints: `footprint` refused.
- Baseline (before 0.264.0) footprints and build: skipped for the same reason.
- A launched Release app: not run; Release ran headless only.
- A capture at the moment of `state/low_health`: log line only.
- Audible quality: the owner's manual check. No iOS or physical-device claim.
- The preferences the launched app wrote: not read back.
- Memory of the launched app on every screen, current and pre-music. The only
  figure is still the Debug test-host one from `music-bgm-integrate`.
- Music in a launched Release build: the log line exists only in Debug.
- The other biomes, the `explore_a` and combat tracks, and the sandbox and
  world-event music: not observed.
- The mine biome is identified by the log only; no biome name is on screen.
- The exit of PID 13154 rests on the pass's own `ps` output; QA could not check
  it independently.
- The `AppleHostTests` music suites did not run in the test stage (`--quick`
  leaves them out); their assertions were only read in source there. Delivery
  runs `--checks full`, which includes them.

Seen along the way: this muted Debug launch played its cues without the abort
described in `muted-launch-audio-no-io-cycle-abort`, which does not show that
abort is fixed. `screenctl`'s default input delivery crashing is a
screen-control skill defect outside this repository.

Side effect: each current-build launch flips `music.titleTrackIndex` in the
app's real preferences. `--deliver hid` sends real input, so the pointer and
front window of the Mac were used while driving.
