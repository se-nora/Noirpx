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