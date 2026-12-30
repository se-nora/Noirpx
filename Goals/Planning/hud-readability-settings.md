---
id: hud-readability-settings
title: Make Text Scale and High Contrast work
status: planning
priority: 44
complexity: 7
track: noita
depends: []
blocked-by: []
areas: [game-presentation, hud, app-host]
runner: claude
---

## Why

Both settings are saved and shown in the Accessibility tab, and neither changes
how any screen is drawn. On a phone, small text over a busy cave is the thing a
player would try to fix with them.

## Scope

- Text Scale changes the size of HUD and menu text, with panels and hit regions
  laid out to fit.
- High Contrast gives text and controls a strong backing and outline.
- Unknown: whether the bitmap font stays crisp at 0.75, 1.25 and 1.5. If some
  offered steps cannot be drawn well, ask the owner before removing them.
- Non-goals: a new font, VoiceOver, world colours, the other accessibility
  settings, redesigning screens beyond what fitting requires.

## Acceptance

- [ ] Each offered text step draws a different text size on the HUD and menus.
- [ ] A test over every screen in the UI catalog, at the smallest and largest
      steps and at the smallest supported iPhone landscape size and the default
      Mac size, finds no text outside its control and no overlapping hit regions.
- [ ] With High Contrast on, every text item has at least 7:1 contrast against
      its own backing.
- [ ] At 1.0x with High Contrast off, the catalog pictures are identical to today.
- [ ] Both settings apply without restarting.
- [ ] The UI catalog gains large text and high contrast entries, and the PNGs are
      in the QA evidence. No showcase scenario fits, because scenarios carry no
      settings.

## Result

Written at delivery.
