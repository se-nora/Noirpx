---
id: hud-wand-strip-live-visibility
title: Make the active-wand HUD strip render in the running app
status: todo
priority: 3
complexity: 3
track: noita
depends: [hud-active-wand-spell]
blocked-by: []
areas: [ui]
runner: claude
---

## Why

`hud-active-wand-spell` (0.217.0) shipped a `WandSlotStrip` that never draws in
the real app. It is guarded by `state.outcome == .playing`
(`Sources/GamePresentation/InGameComponents.swift`), but `AppleHost/GameModel.swift`
maps `CaveRun.Outcome.playing` to `outcome: nil` ("nil means playing for HUD").
Only `.died` is non-nil, so the strip returns early on every frame. The 18
headless tests passed because they build `DisplayListState` with
`outcome: .playing`, which the app never produces. The delivery also recorded
the visual check as UNVERIFIED with no captures, so nothing exercised the
running app. A late reviewer found this after the merge.

## Scope

- Hide the strip on `state.runEnded` (as the other in-game components do), not
  on `outcome == .playing`.
- Tests build the state the way `GameModel` does (`outcome: nil` while playing)
  and assert the strip draws; keep a test that it hides once the run has ended.
  Update `testHudBarOutputUnchangedInStandardTree`, which asserted the old
  behavior, and keep the other HudBar/StandardHUD tests green.
- Reviewer findings from the same review, already written but never delivered:
  spell color from the blueprint's primary material (`DisplayColor.material`)
  instead of the name-keyword table; the cooldown bar ratio clamped to 1.0 and
  drawn with a `HUDPanelStyle.cooldown` constant; the unused `spellNameWidths`
  array removed; the unused `"►"` mapping in `BitmapFont` removed; out-of-scope
  `HUDRender` changes not carried over; `docs/interfaces/hud.md` updated to match.
- Starting point, not a shortcut: commits `eede08b0` and `41d458ec` on
  `agent/hud-active-wand-spell` hold those edits. They were made by the manager
  of the previous pass and were never independently reviewed; cherry-pick or
  rewrite, then review as new code.
- Non-goals: wand editing UI, spell art, `WandController`, snapshot contract.

## Acceptance

- [ ] A headless test with `outcome: nil` (as the app builds it) draws the
      strip, and one with `.died` does not
- [ ] `swift test --parallel -c release` passes
- [ ] Xcode macOS Debug build succeeds and the app launches
- [ ] The visual check is PASS with captures of the launched app showing the
      strip before a cast, after a cast (cooldown shading) and after `[`/`]`
      slot cycling; an UNVERIFIED record is not acceptable for this goal
- [ ] An independent `noirpx-reviewer` run on the final state approves
- [ ] The showcase expectation of `hud-active-wand-spell` is met or its
      absence is stated in `## Result` with the reason

## Result
