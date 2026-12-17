---
id: sanctuary-panel-clears-player
title: Sanctuary panel leaves the player and room visible
status: inprogress
priority: 30
complexity: 4
track: noita
depends: [level-complete-transition-wiring]
blocked-by: []
areas: [ui, hud]
runner: claude
---

## Why
PLAN.md pillar 4 (descent and run structure). With five offers the sanctuary
panel covers most of the lower sanctuary room and reaches the player; the shop
can offer six rows, which hides the player.

## Scope
Change the placement or sizing of `SanctuaryPanelComponent` so the player and
the room stay visible at five and six rows on Mac and phone canvases, for
example by anchoring to a side or the top, or by using shorter rows when touch
controls are off. Touch targets keep their size. Offers, keys and action tags do
not change.

## Acceptance
- A layout test: at six rows the panel frame does not overlap the player's
  screen rect on Mac, phone-portrait and landscape-phone canvases.
- The existing sanctuary panel fit tests pass.
- A headless capture of a macOS Release run shows the sanctuary panel with the
  player visible.

## Result

`SanctuaryPanelComponent` now keeps clear of the player's screen rect (`playerScreenRect`: the 32x24 room plus a 3-cell margin, centred on the canvas, because the sanctuary world is the room alone and the viewport centres it). Placement tiers, first valid wins: Beside the room (landscape, right-aligned below the HUD bars), Below the room, Below relaxed (two columns, titles cut to 2 glyphs), then the old bottom-centre layout as a fallback. Touch targets keep their size; offers, keys and action tags are unchanged; `HudBar.clusterHeight` is shared with the wand strip; the room constants are public; `hud.md` and `cave-world-and-cave-run.md` are updated.

Evidence: layout tests clear the player at five and six rows on Mac, iPhone SE portrait (2x) and four landscape phones, touch on and off, with the longest-name wand. SanctuaryPanelLayoutTests 28, WandAssemblyPanelLayoutTests 13 unmodified, StandardHUDTests 49, DisplayListTests 12, HudBarLayoutTests 26, SandboxPlaybackLayoutTests 7, and `checks.sh --quick` with the warning gate are green. A Release headless capture shows the panel beside the room with the player visible (`build/launch/sanctuary-after/sanctuary.png`, five rows).

Showcase scenario: none; the panel is hidden under sandboxPlayback, so no scenario can show it.

Unverified:
1. Six rows were never seen in a real app run (the seed gave four spells); they are covered by layout tests only.
2. On 3x iPhone portrait (235x511) and iPad portrait (341x455) no placement clears the room with touch-size rows. Those canvases keep the old layout and still cover part of the room (possibly the player), so the phone-portrait criterion holds only on the 2x iPhone SE canvas. Follow-up goal: `sanctuary-shop-narrow-portrait`.
3. No iOS simulator or device capture; phone results come from layout tests.
4. The camera zoom animation into the sanctuary was not checked.
5. The wand assembly panel is unchanged and on landscape can still cover the room. Follow-up goal: `wand-assembly-panel-clears-player`.
