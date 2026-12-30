---
id: hud-readability-settings
title: Make Text Scale change the size of the HUD
status: planning
priority: 45
complexity: 7
epic: interface
depends: []
blocked-by: []
areas: [game-presentation, hud, app-host]
runner: claude
refinement-costs: 2.86
refinement-costs-architect: 0.97
refinement-costs-manager: 1.64
refinement-costs-po: 0.25
---

## Why

Text Scale is saved and shown in the Accessibility tab and changes nothing on
screen. On a phone, small text is what a player would try to fix with it. High
Contrast, once part of this goal, is `hud-high-contrast`.

## Open question for the project owner

The "Text Scale" setting does nothing today. The pixel-style letters would look
blurry if only the text were enlarged by the amounts it offers (0.75, 1.0, 1.25,
1.5, 2.0). They stay sharp if text, buttons and panels grow together in a few
fixed sizes. A bigger HUD covers more of the game. Should "Text Scale" become
"HUD Size", which does that? On a Mac the sizes would be about 67%, 100%, 133%,
167% and 200%; iPhones would have fewer.

- Yes, make it "HUD Size" (recommended).
- No, enlarge only the text, even if it looks blurry.
- No, remove the setting.

## Findings from refinement (code reading at c33826542)

- `DisplayTextRun.scale` is a whole number and the HUD canvas is magnified by a
  whole `pixelScale = max(1, height / 450)`, so sharp steps exist only in whole
  device pixels per HUD pixel. Sharp steps: Mac default 2686x1534, 0.67x, 1x,
  1.33x, 1.67x, 2x; iPhone landscape 2556x1179, 0.5x, 1x, 1.5x, 2x; SE landscape
  1334x750, 1x, 2x; portrait 1179x2556, 0.8x, 1x, 1.2x.
- Touch targets follow the scale in `AppleHost/MetalRenderer.swift`.
- `SettingsLayoutFitTests` varies `textScale` but only the slider thumb moves.

## Scope

Holds for a "HUD Size" answer.

- A size step on the HUD canvas, used by drawing and hit regions. Offer on each
  screen only the steps whose canvas is at least a named minimum.
- A stored Text Scale value maps to the nearest offered step.
- Check `sanctuary-shop-phone-layout` and `sanctuary-shop-narrow-portrait`: they
  are better delivered first.
- Out of scope: a new font, VoiceOver, world colours, redesign beyond fitting.

## Acceptance

Draft, finished after the answer.

- For the default Mac size, iPhone landscape, SE landscape and portrait, a test
  lists the offered steps; each is a whole pixel scale and none falls below the
  minimum canvas.
- At the smallest and largest step every UI catalog entry keeps its text inside
  its panel and the canvas, with no overlapping text or hit regions and no touch
  target below the minimum.
- At the default step every catalog picture except the setting's own row is
  identical to today's.
- Changing the step applies without restarting, and clicks hit the moved controls.
- The UI catalog gains largest-step entries for title, pause, settings, sanctuary
  and in-run HUD, with PNGs in the QA evidence.
