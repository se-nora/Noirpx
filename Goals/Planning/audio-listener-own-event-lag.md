---
id: audio-listener-own-event-lag
title: Mix the player's own sounds from the raw body center
status: planning
priority: 31
complexity: 3
track: noita
depends: []
blocked-by: []
areas: [audio, host]
group: audio-engine
runner: claude
---

## Why

The audio listener trails the body center by about 8.2 cells per cell/tick of speed (6-tick half-life smoothing). While the player moves, her own sounds (hurt, gold pickup, flask, casts from the body) pan about 0.33 toward the direction of travel walking, lose 13 % (walking) to 40 % (falling) of their gain, play 1.7-5 % sharp, and can be occluded by terrain between the trail and the body (PLAN.md, "Listener smoothing").

## Scope

- `AudioEngine` keeps the raw target next to the smoothed listener (one lock hold). An event whose position lies within the character body around the raw target (|dx| <= 2, |dy| <= 4, from `FixtureCharacter` 5x9) is mixed against the raw target: pan and gain from the raw offset, rate 1.0 (source and listener move together), and occlusion from the raw target, in `.real`/`.skipped` at play time and in `.deterministic` at play and drain time. Every other event keeps the smoothed listener.
- Out of scope: changing the half-life, smoothing math, camera follow.

## Acceptance

- Walking at 1 cell/tick, a `.playerHurt` at the body center plays pan 0, gain 1, rate 1.0; an explosion 30 cells ahead still uses the smoothed listener (pan, gain, Doppler unchanged from today).
- A wall between the trailing listener and the body does not occlude an own event.
- `testOwnEventTrailsBodyCenterWhileWalking` is replaced by a test of the new behavior; the docs and the PLAN.md note are rewritten to match.
- Audible check with `--sound`, recorded in the Result.

## Result
