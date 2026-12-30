---
id: reduced-motion-takes-effect
title: Make Reduced Motion calm the screen
status: todo
priority: 36
complexity: 5
epic: interface
depends: [camera-shake-visible, creature-hit-flash-fades]
blocked-by: []
areas: [game-presentation, renderer, app-host]
runner: claude
refinement-costs: 2.86
refinement-costs-architect: 0.97
refinement-costs-manager: 1.64
refinement-costs-po: 0.25
---

## Why

The Reduced Motion switch, and the system setting it follows, reach the settings
panel and nothing that draws the world. A player who turns it on because shake
or flicker makes them unwell sees no difference. Depends on
`camera-shake-visible`, which makes shake visible and adds the creature-impact
and player-hit shake events, and on `creature-hit-flash-fades`, without which a
weaker creature flash has no effect.

## Scope

In effect means the system setting or the game switch
(`HUDAccessibility.swift`), read live, so a change applies without a restart.
`systemReduceMotionProvider` in `AppleHost/GameModel.swift` is the test seam.

Design:

- A new `PresentationSettings` value (`Equatable`, `Sendable`) in
  `Sources/GamePresentation/` with one field, `reducedMotion`. Its default draws
  today's picture. Later accessibility goals add their own field when they use it.
- `GameModel` builds it. `MetalRenderer.draw` reads it once at the top of the
  frame (today it reads the display state only at the HUD step) and passes it to
  the camera, the composed frame, the flashes, the exit marker and the witch
  layer. The CPU capture paths take it as a parameter with the default.
- Not a global flag, and not a frozen frame tick: the same tick drives creature
  animation.

While in effect:

| What | Behaviour |
| --- | --- |
| Camera shake, from every source | Off. Events are still consumed and no trauma is stored, so nothing replays when the setting is turned off. |
| Material shimmer (water, fire, steam, lava, acid, blood, slime, magic liquid, glass, burning pitch and oil) | Holds one phase on both drawing paths (`FixturePixels.cellColor`, and the second copy in `MaterialAtlas` if it still exists). |
| Marching dashes of the exit marker | Held still; the line stays visible. |
| Blast flash | Softened: same cells, position and 12-tick life, peak alpha capped at about one third (a named constant delivery may tune), no expanding ring. |
| Creature and boss hit flash | Softened with the same cap. |
| Camera follow, particles, lights, creature and witch animation, debris, projectiles, interpolation, HUD, loading screen, map | Unchanged. |

PLAN.md records that a later effect that shakes or jumps the view, flashes or
blinks reads `PresentationSettings`.

Out of scope: simulation changes, saves, replays, digests and tick order;
creature animation; slowing the game; the other accessibility settings. The
setting is not claimed to make the game safe for photosensitive players.

## Acceptance

- With the setting on, a test drives an explosion, a creature impact and a player
  hit beside the character: on every tick the unrounded camera position equals
  the follow-only position. The same events with the setting off differ from it
  on at least one tick. Turning the setting off after an event causes no late
  shake.
- With the setting on, for every material, burning and not, composed frames of an
  unchanged pool at ticks 0 and 4 are byte-identical. With it off, the shimmering
  materials differ.
- With the setting on, the exit marker is identical at ticks 0, 8 and 16 and its
  dashes are still there.
- With the setting on, on the app and CPU paths: the blast flash is visible on
  its first tick, never above the cap and has no ring cells; the creature and boss
  hit flashes are never above the cap and leave transparent sprite pixels alone.
- With the setting off, the composed frame and camera positions are identical to
  today's, and existing scenario fingerprints are unchanged.
- The system setting alone has the same effect as the switch. A change applies on
  the next drawn frame of the same game session.
- Simulation digests are equal with the setting on and off.
- QA evidence holds labelled off/on PNG pairs of a blast, a creature hit and a
  lava pool, and `## Result` shows them and says that no showcase scenario fits
  because scenarios carry no settings.

## Result

Written at delivery.
