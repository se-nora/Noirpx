# Manual verification report

- Commit: b760f9318 (`git rev-parse --short HEAD`, worktree `manual-verification`)
- Date: 2026-12-21
- macOS version: not captured (`sw_vers -productVersion` was denied in the
  session that wrote this report; the kernel was Darwin 27.2.0). The app
  under test reported NOIRPX 0.411.0 on its title screen.
- iOS Simulator: iPhone 17 Pro (iOS 26.4), Debug build only.
- Legend: PASS (the evidence shows before and after values, or a code-cited
  fact) / FAIL (observed to not work) / UNVERIFIED (not shown, reason given) /
  NOT-IMPLEMENTED (the code path does not exist) / n/a.
- Evidence: PNGs live in the worktree's `build/launch/<session>/` and are not
  committed (`build/` is gitignored). Scratch notes live in `.goal/mv-*.md`.
  Coordinates in captures are capture pixels (2686x1534).
- Debug and Release are separate columns and are never merged. A Debug cell
  that reads "UNVERIFIED: not run" means that row was not driven in Debug.

## Results

macOS key bindings are in `AppleHost/InputMetalView_macOS.swift`.

| ID | Goal item | Actual binding file:line | Debug | Release | Evidence | Follow-up |
|---|---|---|---|---|---|---|
| M1 | Launch macOS app | n/a (the app opens on the title screen, `docs/game-states.md`) | PASS | PASS | Debug: `goto cave-run`, `build/launch/mv-debug-02/cave-run.png` (cave world, HP/MP/LV/FL bars, Water Jet strip). Release: real window, `build/launch/mv-window/01-title.png` (title: New Run, Daily Run, Streamed Run, Continue greyed, Sandbox, Settings, Quit) | none |
| M2 | Start new Cave Run | Title flow: New Run, seed keypad, Start (`scripts/headless-states/cave-run.script`) | PASS (screen title -> playing, seed 42, tick 111, world cave) | PASS (New Run, seed 42, Cave Run started, `build/launch/mv-window/02-after-new-run.png`, `03-seed-42.png`, `04-run-start.png`: HUD HP/MP/LV/FL, "Exit 458", Water Jet slot 8 MP) | Debug: mv-debug-03 (`click-tag titleNewRun`, `titleSeedDigit:4`, `:2`, `titleSeedStart`, `until loaded` 1893 ms). An earlier Debug attempt without the seed steps timed out (`{"error":"timed out after 600000 ms (screen title)"}`, mv-debug-01), which came from the missing seed steps | none |
| M3 | Move: A/D, Left/Right | `InputMetalView_macOS.swift:76` (`movementKeyCodes` 0, 2, 123, 124), `:242-254` | PASS | PASS | Debug: `key d hold=600` x -495 -> -458, `key a hold=600` -> -495 (+37, -37). Release: d -495 -> -459 (+36), a -> -495 (-36), right -> -457 (+38), left -> -494 (-37); `build/launch/mv-release-01/m3-after-walk.png` (cave, character after walk). Health fell during the walks (see Findings) | none |
| M4 | Jump: Space, W, Up | `InputMetalView_macOS.swift:76` (49, 13, 126), `:242-254` | PASS for rise (+16 while held, y 207 -> 223); landing after release not read | PASS (y 208 -> 223 held for Space, W and Up; back to 208 after release) | `state` values only, no PNG | none |
| M5 | Held jump levitates | `InputMetalView_macOS.swift:76` (49), `:242-254` | UNVERIFIED: not run in Debug | UNVERIFIED: Held jump rises 6 px and lands (y 234 -> 240, ticks 5238 to 5384, 10 samples, then 235 at 5405, 234 at 5418). Tap: the first sample was taken only after `keyup`, so the tap apex was never sampled. Tap apex < held apex is not shown | mv-release-03 (`state` values, no PNG). Earlier pass (mv-release-02): max y tap 240, max y held 240 in coarse samples, no difference shown. Samples are 50 ms apart and `state` reads take longer, so the apex between samples is not measured | none |
| M6 | Paint: left-drag | `InputMetalView_macOS.swift:403-407` (`paint`), `:421-423` (`paintCell`) | UNVERIFIED: not run in Debug | PASS for paint (sand-colored streak from about (715,530) to (853,567) after `drag 760 560 900 600 1000`; none before). Bottom-left label "Rock" -> "Sand"; cannot tell hover from selection, so no selection claim | `build/launch/mv-release-01/m6-before-drag.png` (no streak), `m6-after-drag.png` (streak) | none |
| M7 | Cast: right-click hold | `InputMetalView_macOS.swift:377-401` (`rightMouseDown` calls `onCastHeld(true)`, `rightMouseUp` calls `onCastHeld(false)`) | UNVERIFIED: not run in Debug | PASS (`heldButtons` [] -> ["right"] while held, [] after `up`) | `build/launch/mv-release-01/m7-right-cast-held.png` (HUD shows "Water Jet 8mp cd12" and "Wet 2") | none |
| M8 | Material cycling: 1-9 | `InputMetalView_macOS.swift:66-67` (`materialShortcutKeys` 1-9, 0), `:217`; cycle key `:170-173` (F, `onCycleMaterial`) | UNVERIFIED: not run in Debug | UNVERIFIED: `state` has no material field; the bottom-left label is the material under the pointer, not the selection. Keys 1, 3, 4, 5, 7 show a colour that fits Rock, Water, Fire, Pitch, Steam (3 is a very small blue dot). Keys 2, 6, 8, 9, 0, f show no clear stroke of the expected colour. Discovery gating (`MaterialDiscovery.selectable`) was not checked per key | `build/launch/mv-release-03/m8-key1-paint.png` to `m8-key9-paint.png`, `m8-key0-paint.png`, `m8-keyf-paint.png`; `build/launch/mv-release-02/m8-key1.png` | none |
| M9 | Wand cycling | `InputMetalView_macOS.swift:156-166` (`[` keyCode 33 `onCycleWandSlot(-1)`, `]` keyCode 30 `onCycleWandSlot(1)`) | UNVERIFIED: not run in Debug | PASS (`key ]`: highlight on slot 2; `key [`: slot 1 "Water Jet 8mp") | `build/launch/mv-release-01/m9-wand-next.png`, `m9-wand-prev.png` (orange frame moves between slots) | none |
| M10 | Brush radius up/down | `InputMetalView_macOS.swift:225-232` (`=` keyCode 24, `-` keyCode 27, `onBrushRadiusStep`), `AppleHost/GameModel.swift:1564-1574` | UNVERIFIED: not run in Debug | PASS for `=` drawing a ring and `-` removing it (radius 1 baseline over rock: no ring; after `=` x3 a ring of about 33 px, about 35 px in the capture; after `-` x3 and x6 no ring). Pixel size is by eye and radius values are inferred from step count, not read | `build/launch/mv-release-02/m10-before-radius-rock.png`, `m10-radius-up3.png`, `m10-radius-down3.png`, `m10-radius-down6.png` | none |
| M11 | Fluid: collect, pour, throw | `InputMetalView_macOS.swift:128-133` (C, `onToggleCraftingGrid`), `:135-140` (V, `onCollectFluid`), `:142-147` (B, `onPourFluid`), `:149-154` (T, `onThrowFlask`) | UNVERIFIED: not run in Debug | UNVERIFIED: C: no crafting grid visible; C needs sanctuary or the craft-anywhere perk (`AppleHost/GameModel.swift:~795, ~1694`, `Sources/GamePresentation/CraftingGating.swift:11-16`), so no effect is expected in a fresh run. V, B, T: FL bar empty before and after, no fluid in reach (`Sources/SimulationCore/Session/CaveRun.swift:1530, 1555, 1675`; `Flask.swift:21`). A positive test with water within reach 3 was not run | `build/launch/mv-release-03/m11-c-clean.png`, `m11-vbt-empty-flask.png` (cave, label "Rock", FL bar empty, no crafting grid); `build/launch/mv-release-02/m11-after-v.png`, `m11-after-b.png`, `m11-after-t.png` (B and T captured but not read) | none |
| M12 | Restart R, new run N | `InputMetalView_macOS.swift:114-117` (R keyCode 15, `onRestart`), `:121-124` (N keyCode 45, `onNewRun`) | PASS (R: tick 301 -> 0, seed 42 kept; N: seed 42 -> 11400714819323198527, playing at tick 195) | PASS (R: tick 5457 -> 4, seed 42 kept; N: seed changed to 11400714819323198527) | `state` values only | none |
| M13 | Pause: Escape | `InputMetalView_macOS.swift:108-111` (`onEscape`) | PASS (playing -> paused tick 283 -> playing tick 295) | PASS (playing -> paused -> playing) | `state` values only | none |
| I1 | iOS: launch app, start new Cave Run | `AppleHost/InputMetalView_iOS.swift:160-194` (touch handlers) | UNVERIFIED for starting a run (title reached; starting a run needs touch). PASS for launch: muted, NOIRPX 0.411.0 title with New Run, Daily Run, Streamed Run, Continue greyed, Sandbox, Settings. HUD not reached | UNVERIFIED: not run | `build/launch/mv-ios/title.png` | candidate: iOS touch injection (see Candidate follow-ups) |
| I2 | iOS: L/R buttons | `InputMetalView_iOS.swift:160-194` (touch handlers); the on-screen button route was not read | UNVERIFIED: `simctl io` has no tap/touch/swipe verb; `screenctl` needs a Simulator.app PID and Simulator.app is not running | UNVERIFIED: not run | `.goal/mv-ios.md` command table | `touch-adapter-host-wiring` |
| I3 | iOS: J button | same as I2 | UNVERIFIED: same as I2 | UNVERIFIED: not run | `.goal/mv-ios.md` | `touch-adapter-host-wiring` |
| I4 | iOS: drag paints | `InputMetalView_iOS.swift:177`, `:194` (`onPaintHeld`), `:256` (`onPaintStroke`) | UNVERIFIED: same as I2 | UNVERIFIED: not run | `.goal/mv-ios.md` | `touch-adapter-host-wiring` |
| I5 | iOS: long-press (>0.35 s) casts | `InputMetalView_iOS.swift:12` and `:38` declare `onCastChanged`, `onCastHeld`; `:294`, `:325` only forward `onCastChanged`; no call site invokes either | FAIL (NOT-IMPLEMENTED): the iOS view never invokes them. Only the macOS view invokes `onCastHeld` (`InputMetalView_macOS.swift:385`, `:400`). `README.md:30` documents right-mouse casting (macOS only); `README.md:52` states wand casting is not yet available | UNVERIFIED: not run | `.goal/mv-ios.md` | `touch-adapter-host-wiring` |
| I6 | iOS: material/wand cycling via HUD | HUD tags (existing HUD) | UNVERIFIED: same as I2; no run reached | UNVERIFIED: not run | `.goal/mv-ios.md` | `touch-adapter-host-wiring` |
| R1 | Start recording (debug menu or hotkey) | `Sources/InputAdapters/ReplayRecorder.swift:107` (`--record-replay`), `AppleHost/HostView.swift:43-53` (folder from `NOIRPX_REPLAY_DIR`) | UNVERIFIED: not run in Debug | PASS for the `--record-replay` launch flag only. No in-app toggle and no hotkey exist: NOT-IMPLEMENTED | Release window, PID 49212: launched with `--muted --record-replay`, file created | `replay-recorder-debug-toggle`, `replay-record-commands` |
| R2 | Play 30-60 s with varied input | `AppleHost/SimulationWorker.swift:439` (60 Hz) | UNVERIFIED: not run in Debug | PASS: New Run (Cave Run, seed 42, world "Mossy Surface"), 33 s wall time (05:20:25 to 05:20:58) of d, a, Space, s and a drag; 2325 consecutive tick lines (ticks 1..2325) = 38.75 s at 60 Hz | `build/launch/mv-window/04-run-start.png`, `05-after-walk.png`, `06-midrun.png`, `07-late-run.png` | none |
| R3 | Stop recording, file in `~/Library/Application Support/Noirpx/replays/` | `AppleHost/HostView.swift:43-53` | UNVERIFIED: not run in Debug | PASS for a file written to the `NOIRPX_REPLAY_DIR` folder: `/tmp/noirpx-mv-replay-1/EC5BECC7-DC64-41CB-879F-95B1BC95B49E-000001.jsonl`, 736720 bytes, 2326 lines: a header `version 1, seed 42, size 1024x512, level 1, biome Mossy Surface, startTick 0, modifiers 0` and 2325 tick lines, validated by `.goal/validate-replay.py` with 0 problems. The default `~/Library/Application Support/Noirpx/replays/` folder was not exercised: UNVERIFIED. No stop control exists in the app (see R1) | `/tmp/noirpx-mv-replay-1/` (not committed) | `replay-recorder-debug-toggle` |
| R4 | Same seed, playback follows the exact same path, health, outcome | no `ReplayPlayer` or `startPlayback` in `AppleHost` (`rg -n 'startPlayback\|ReplayPlayer' AppleHost` returns nothing); `Sources/InputAdapters/ReplayPlayer.swift:56,118` | NOT-IMPLEMENTED (hosted) | NOT-IMPLEMENTED (hosted); nothing was played back in the app | PASS for the library on a 256x128 CaveRun only (`testReplayPlayer_replaysVariedScriptBitIdenticallyAndDiverges`, 750 ticks); the hosted Cave Run (1024x512 header) and the Streamed Run replay are NOT covered; follow-ups `replay-host-playback`, `replay-streamed-run-playback`. | `replay-host-playback`, `replay-streamed-run-playback` |
| R5 | Play back a replay (debug menu) | none in `AppleHost`; no playback item on the title screen (`build/launch/mv-window/01-title.png`) | NOT-IMPLEMENTED | NOT-IMPLEMENTED | same grep as R4 | `replay-host-playback` |
| R6 | `SimulationSnapshot.digest` matches at each tick | depends on R5 | NOT-IMPLEMENTED (hosted) | NOT-IMPLEMENTED (hosted) | PASS for the library on a 256x128 CaveRun only (`testReplayPlayer_replaysVariedScriptBitIdenticallyAndDiverges`, 750 ticks); the hosted Cave Run (1024x512 header) and the Streamed Run replay are NOT covered; follow-ups `replay-host-playback`, `replay-streamed-run-playback`. | `replay-host-playback`, `replay-streamed-run-playback` |
| R7 | Digest shown in a debug overlay | none in `AppleHost` | NOT-IMPLEMENTED | NOT-IMPLEMENTED | no digest overlay in the host | `replay-digest-overlay` (new) |
| B1 | `bindings.json` exists in `~/Library/Application Support/Noirpx/` | `Sources/InputAdapters/BindingStore.swift:110` (`fileName`), `:140` (`load(from:)`), `:159` (`save(to:)`); `AppleHost/GameModel.swift:883` | FAIL = NOT-IMPLEMENTED: the host does not reference `BindingStore`, `KeyboardMouseAdapter`, `TouchAdapter` or `InputAdapterFactory`, and never writes or reads the file | FAIL = NOT-IMPLEMENTED: `ls -la /tmp/noirpx-mv-saves-1` empty; `ls -la "$HOME/Library/Application Support/Noirpx"` shows only `saves/` | `.goal/mv-window.md` | `keyboard-mouse-host-wiring` (acceptance: host writes and loads `bindings.json`), `touch-adapter-host-wiring` |
| B2 | `bindings.json` valid, defaults for keyboard, gamepad, touch | `Sources/InputAdapters/BindingStore.swift:65-104` (`defaults`: keyboard, gamepad, touch) | n/a (library) | n/a (library) | PASS for the library: `scripts/run-unit-tests.py -c release --scratch-path .build --filter BindingStoreTests`: 21 XCTest passed (`.goal/mv-bindings-test.log`). The app never writes or reads the file | `keyboard-mouse-host-wiring` |
| G1 | No crashes, hangs or input latency spikes | n/a | none observed over the Debug runs listed in Instances | none observed over the Release runs listed in Instances (33 s real-window play, clean Cmd+Q quit). Latency UNVERIFIED: no latency was measured | `.goal/mv-*.md` | none |

## Findings

- Host input wiring: `rg -n 'BindingStore|KeyboardMouseAdapter|TouchAdapter|InputAdapterFactory' AppleHost` prints
  nothing (re-run for this report). The host builds `ShimInputAdapter(bindings: .defaults)`
  at `AppleHost/GameModel.swift:883`, so it uses the in-code defaults
  (`BindingStore.swift:65`) and never calls `load(from:)` (`:140`) or
  `save(to:)` (`:159`). A user `bindings.json` is therefore ignored and none is
  created.
- Hosted replay: the recorder works in the real window (R1-R3); playback does not exist in
  the host (R4-R7).
- Health drops while walking: Release M3 health 100 -> 82 across the four walk
  commands; Debug M3 100 -> 94 after `d` and 88 after `a`. The cause was not investigated.
- Title to playing in Debug timed out once (mv-debug-01) because the seed keypad steps were
  missing; with the steps (mv-debug-03) it reached playing in 1893 ms.
- M12 N: the world generated a new seed (11400714819323198527) in both Debug and Release.
- Brush radius is `=` and `-`; `[` and `]` are wand previous/next.

## NOT-IMPLEMENTED

- Hosted bit-identical replay is NOT-IMPLEMENTED: the app never plays a recording back
  (no `ReplayPlayer` or `startPlayback` in `AppleHost`), so no digest was compared in the
  app (R4, R5, R6).
- The digest overlay is NOT-IMPLEMENTED (R7).
- A recording toggle in the app and a recording hotkey are NOT-IMPLEMENTED; only the
  launch flag `--record-replay` exists (R1).
- Loading and writing `bindings.json` in the app is NOT-IMPLEMENTED (B1).
- iOS long-press cast is NOT-IMPLEMENTED (I5): `onCastChanged` and `onCastHeld` are never
  invoked in `AppleHost/InputMetalView_iOS.swift`.

## UNVERIFIED

- iOS touch rows I2, I3, I4, I6 (and starting a run in I1): no touch injection route.
  Probe texts:
  - `simctl io` has no tap/touch/swipe verb (`xcrun simctl io <udid> help`:
    enumerate, poll, recordVideo, screenshot, screenConfig only).
  - `screenctl` needs a Simulator.app PID; `pgrep -x Simulator` exit 1 (Simulator.app
    not running).
  - `screenctl capture --pid 36484 --out build/launch/mv-ios/screenctl-probe.png`: exit 3,
    "screenctl: pid 36484 runs /Users/nora/Library/Developer/CoreSimulator/Devices/D862B563-CADA-4B14-93CB-14857EB5E4FB/data/Containers/Bundle/Application/CE9950C5-372D-47A9-B4C3-D7F61EE3B204/Noirpx.app/Noirpx, outside the allowed roots /Users/nora/Noirpx-worktrees".
- iOS Release build: not run (all I rows).
- M5: the tap apex was never sampled, so tap < held is not shown.
- M8: the selected material is not exposed by `state`; the label shows the material under
  the pointer. Keys 2, 6, 8, 9, 0, f show no clear stroke.
- M11: C needs sanctuary or the craft-anywhere perk; V, B, T had no fluid in reach; no
  positive water test was run. B and T captures (`m11-after-b.png`, `m11-after-t.png`) were
  not read.
- Debug M5-M11 were not run.
- R3 default replay folder `~/Library/Application Support/Noirpx/replays/` not exercised.
- G1 input latency: not measured.
- Position change under input in the real window: screenctl has no state read, so
  `.goal/mv-window.md` shows no position before and after for the real-window walk; M3 and M4
  values come from the headless runs.

## Goal-text mismatches

The goal text names keys that do not match the app:

- "Material cycling: 1-9 keys cycle materials": `1`-`9` and `0` select a material
  (`InputMetalView_macOS.swift:66-67`, `:217`); the cycle key is F (keyCode 3, `:170-173`).
- "Wand cycling: `[` `]`": matches `InputMetalView_macOS.swift:156-166` (`[` previous, `]` next).
- "Brush radius: `[` `]`": the actual keys are `=` (up) and `-` (down),
  `InputMetalView_macOS.swift:225-232`; `[` and `]` cycle wand slots.
- "Fluid: C/V/B collect/pour/throw": the actual keys are V collect, B pour, T throw
  (`InputMetalView_macOS.swift:135-154`); C opens the crafting grid (`:128-133`).
- "iOS long-press (>0.35 s) casts the wand": `onCastChanged` and `onCastHeld` are declared
  (`AppleHost/InputMetalView_iOS.swift:12`, `:38`) and `onCastChanged` is forwarded
  (`:294`, `:325`) but neither is invoked; the only long-press recognizer
  (`:71`, `:123-128`, `:150`) responds to the cycle-material tag.
- "Start recording (debug menu or hotkey)": only `--record-replay` exists.
- "Play back replay (debug menu)" and "digest matches (debug overlay)": no playback and no
  overlay exist in the host.
- "bindings.json ... default bindings": the app never writes the file; defaults come from
  the library (`BindingStore.swift:65`).

## Checks run

- `ReplayPlayerTests`: 9 passed. The new test
  `testReplayPlayer_replaysVariedScriptBitIdenticallyAndDiverges` runs in about 2 s, 750 ticks of
  CaveRun seed 1, 256x128. The scope asks 1800-3600 ticks; 1800 ticks measured 3.39 s, over
  the 3 s default-tier budget, so the test uses 750 ticks (about 2 s) and documents it in its
  doc comment. The `skip` tier is not used.
- `BindingStoreTests`: 21 passed (`.goal/mv-bindings-test.log`).
- `scripts/legacy-input-check.sh`: PASS.
- `NOIRPX_WARNING_GATE=1 scripts/checks.sh --quick`: exit 0.
- Release app build (`.goal/mv-release-build.log`): EXIT=0, one non-Swift warning
  (appintentsmetadataprocessor, "Metadata extraction skipped, no AppIntents.framework
  dependency found"), no error lines.
- Code review (opus): APPROVE.

## Instances

All instances were started by this verification; each is confirmed exited unless noted.

| Session | Build | PID | Stop and check |
|---|---|---|---|
| mv-release-01 | Release | 16677 | `stop` (`stopped pid 16677`); no separate `ps` check |
| mv-release-02 | Release | 12311 | `stop`; `kill -0` failed after 3 s |
| mv-release-03 | Release | 31129 | `stop`; `kill -0 31129` fails |
| mv-window | Release | 49212 (parent 49211) | Cmd+Q; `kill -0 49212`: no such process |
| mv-debug-01 | Debug | 28539 | stopped after the timeout; no separate `ps` check |
| mv-debug-02 | Debug | 1913 | `stop` (`stopped pid 1913`); no separate `ps` check |
| mv-debug-03 | Debug | 21759 | `stop`; `kill -0` failed after 3 s |
| iOS Simulator | Debug | 36484 | `simctl terminate`, `simctl shutdown`; `simctl list devices booted` lists none |

## Candidate follow-ups

No goals were created for these, except `player-health-loss-while-walking` (planning).

- Headless record and replay driver support, so a recording and a hosted replay can be
  driven and compared without a real window.
- iOS touch injection into the Simulator, so I1-I6 can be driven.
- `player-health-loss-while-walking`: explain the health loss during the M3 walks (Release
  100 -> 82, Debug 100 -> 94 -> 88) and pin it as intended or fix it.
