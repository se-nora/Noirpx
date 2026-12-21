---
id: manual-verification
title: macOS + iOS simulator run; record/playback replay
status: inprogress
priority: 44
complexity: 5
track: test
depends: [gamemodel-adapter, replay-player]
blocked-by: []
areas: [test]
runner: claude
group: input-controls-core
---

## Why

Automated tests verify logic, but manual verification ensures the full input pipeline works end-to-end on both platforms and that replay produces bit-identical runs.

## Scope

Perform manual verification on both platforms:

1. **macOS verification**:
   - Launch macOS app (Debug/Release)
   - Start new Cave Run
   - Test movement: A/D, Left/Right arrows → character moves left/right
   - Test jump: Space, W, Up arrow → character jumps
   - Test held jump: Hold Space → character levitates (existing mechanic)
   - Test paint: Left-click drag → paints selected material
   - Test cast: Right-click hold → casts wand at aim position
   - Test material cycling: 1-9 keys → cycle materials
   - Test wand cycling: `[` `]` → cycle wand slots/materials
   - Test brush radius: `[` `]` → radius up/down
   - Test fluid: C/V/B → collect/pour/throw flask
   - Test run control: R → restart, N → new run
   - Test pause: Escape → pause menu

2. **iOS Simulator verification**:
   - Launch iOS app in Simulator
   - Start new Cave Run
   - Test L/R/J on-screen buttons → move left/right, jump
   - Test drag anywhere (not on buttons) → paints material
   - Test long-press (>0.35s, not on buttons) → casts wand, aim follows finger
   - Test material/wand cycling via on-screen UI (existing HUD)

3. **Replay verification**:
   - Start recording (debug menu or hotkey)
   - Play for 30-60 seconds with varied input
   - Stop recording → file created in `~/Library/Application Support/Noirpx/replays/`
   - Start new run with same seed (from replay header)
   - Play back replay (debug menu)
   - Verify character follows **exact same path**, same health, same outcome
   - Verify `SimulationSnapshot.digest` matches at each tick (debug overlay)

4. **Bindings verification**:
   - Check `~/Library/Application Support/Noirpx/bindings.json` exists
   - Verify JSON is valid and contains default bindings for keyboard, gamepad, touch sections

## Acceptance

- macOS: All keyboard/mouse actions work as expected
- iOS Simulator: All touch actions work as expected (L/R/J, drag paint, long-press cast)
- Replay: Recorded run plays back with bit-identical simulation (same digest per tick)
- Replay file: Valid JSON Lines with header + one snapshot per tick
- Bindings file: Exists and contains valid default bindings for all platforms
- No crashes, hangs, or input latency spikes during play
- Debug build and Release build both verified

## Result

Report: `docs/manual-verification-report.md` (29 rows: M1-M13, I1-I6, R1-R7, B1,
B2, G1; Debug and Release cells kept separate). Evidence PNGs live in the
worktree's `build/launch/` and are not committed.

Test: `testReplayPlayer_replaysVariedScriptBitIdenticallyAndDiverges` in
`Tests/InputAdaptersTests/ReplayPlayerTests.swift` (ReplayPlayerTests 9 passed;
the new test about 2 s). Deviation: it runs 750 ticks of CaveRun seed 1 at 256x128
(about 2 s) where the scope asks 1800-3600; 1800 ticks measured 3.39 s, over
the 3 s default-tier budget. The `skip` tier is not used.

Showcase scenario: exempt (verification and tests-only).

New goal: `replay-digest-overlay` (Goals/Planning, depends on
`replay-host-playback`).

Verdict summary:

- macOS Release M1-M13: 10 PASS (M1, M2, M3, M4, M6, M7, M9, M10, M12, M13), 3
  UNVERIFIED (M5, M8, M11).
- macOS Debug M1-M13: 6 PASS (M1, M2, M3, M4, M12, M13), 7 UNVERIFIED (M5-M11,
  not run in Debug).
- iOS Simulator Debug I1-I6: 1 PASS (I1, title only), 4 UNVERIFIED (I2, I3, I4,
  I6), 1 FAIL = NOT-IMPLEMENTED (I5 long-press cast). iOS Release: 6
  UNVERIFIED (not run).
- Replay R1-R7: Release 3 PASS (R1 launch flag only, R2, R3), 4 NOT-IMPLEMENTED
  (R4-R7); Debug 3 UNVERIFIED (R1-R3, not run), 4 NOT-IMPLEMENTED (R4-R7).
  The recorded Cave Run (seed 42, 1024x512, 2325 tick lines) passes
  `.goal/validate-replay.py` with 0 problems.
- Bindings: B1 FAIL = NOT-IMPLEMENTED (the host never reads or writes
  `bindings.json`); B2 PASS for the library (BindingStoreTests, 21 passed).
- G1: no crashes or hangs observed over the runs listed; input latency
  UNVERIFIED.

Replay bit-identity is proven for the library on a 256x128 CaveRun only; the
hosted Cave Run and Streamed Run replay are not covered: replay-host-playback,
replay-streamed-run-playback.

UNVERIFIED dimensions:

- iOS touch rows (I2, I3, I4, I6, and starting a run in I1): `simctl io` has no
  tap/touch/swipe verb, Simulator.app is not running so `screenctl` has no
  PID to drive, and `screenctl capture --pid 36484` exited 3 (outside the allowed
  roots).
- M5: the tap apex was never sampled, so tap < held is not shown (held jump
  rises 6 px, y 234 -> 240).
- M8: the selected material is not exposed by `state`; the label shows the
  material under the pointer; keys 2, 6, 8, 9, 0, f show no clear stroke.
- M11: C needs sanctuary or the craft-anywhere perk; V, B, T had no fluid in
  reach; no positive water test was run.
