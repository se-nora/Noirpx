---
id: audio-slider-bugfix
title: Fix audio settings sliders jumping to 0 volume
status: inprogress
priority: 2
complexity: 3
track: noita
depends: []
blocked-by: []
areas: [app-host, ui, audio]
runner: claude
---

## Why

In the Settings screen, all three audio sliders (Master, SFX, Music) exhibit the same bug:
when clicking or dragging the slider, the volume immediately jumps to 0. The slider thumb
cannot be moved to any other value.

Root cause: `HUDLayout.swift` creates the slider hit region with a fixed action tag value
of 0:

```swift
("Master", state.masterVolume, .setMasterVolume(0)),
("SFX", state.sfxVolume, .setSfxVolume(0)),
("Music", state.musicVolume, .setMusicVolume(0)),
```

And the hit region covers the entire row (label + slider + value). The `handleActionTag`
in `GameModel.swift` receives this fixed value and sets the volume to 0.

## Scope

Fix the slider interaction so clicking/dragging on the slider track/thumb computes the
volume from the click position within the slider track bounds.

**Files to change:**
1. `Sources/GamePresentation/HUDLayout.swift` — change slider hit region to cover only
   the slider track area, add a new action tag type that includes slider geometry
2. `Sources/GamePresentation/DisplayList.swift` — add new action tag case
3. `Sources/GamePresentation/HUDAccessibility.swift` — add label/hint/value for new tag
4. `AppleHost/InputMetalView.swift` and platform variants — pass click position to
   `onActionTag` callback (or add new callback for slider drag)
5. `AppleHost/GameModel.swift` — handle new action tag, compute volume from position

**Acceptance criteria:**
- Clicking anywhere on the slider track moves the thumb to that position
- Dragging the thumb moves it smoothly along the track
- Volume values persist: min 0, max 100 (0.0 to 1.0 internally)
- All three sliders (Master, SFX, Music) work independently
- Settings persist across app restarts
- Accessibility labels/hints/values work for the sliders
- No showcase scenario needed (UI-only fix); state in `## Result`

## Acceptance

- Clicking anywhere on the slider track moves the thumb to that position
- Dragging the thumb moves it smoothly along the track
- Volume values persist: min 0, max 100 (0.0 to 1.0 internally)
- All three sliders (Master, SFX, Music) work independently
- Settings persist across app restarts
- Accessibility labels/hints/values work for the sliders

## Evidence required

- Screen recording or manual test demonstrating:
  - Master slider movable to 25%, 50%, 75%, 100%
  - SFX slider movable to 25%, 50%, 75%, 100%
  - Music slider movable to 25%, 50%, 75%, 100%
  - Volume persists after app restart
  - Accessibility voiceover reads correct values

## Result

The Master, SFX and Music sliders in Settings now set the volume from where they are
clicked or dragged (0 to 100%), on macOS and iOS (iOS is compiled only, never run). A
left-button press that starts on a slider (and, by the same code, a touch on iOS)
drives only that slider until release, even past its track or the panel, and never
paints the world or activates another control. The value shown matches the value set, and each slider's accessibility
value is its percentage.

No showcase scenario: sandbox scenarios cannot express the Settings screen.

Checked: unit tests including a regression test that fails on `main`; macOS host tests
that press, drag and release through the real input view; persistence through a fresh
router and model on the same stored settings; an iOS Simulator build; headless captures
of clicks at 25, 50, 75 and 100%.

Not verified: dragging by hand in the running app (the headless drag command was denied),
any iOS behaviour at runtime (tap or drag), audible volume, VoiceOver by hand, a screen
recording, and relaunching the real app.

Known limits, filed as follow-up goals: VoiceOver presents the sliders as buttons with no
increment or decrement action, so a VoiceOver user cannot choose a volume (activating a
slider sets it to its middle); a right-click on the HUD still casts, as before. Pressing
Escape during a drag is untested.