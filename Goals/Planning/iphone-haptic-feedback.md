---
id: iphone-haptic-feedback
title: iPhone taps for harm, nearby blasts, her casts and her landings
status: planning
priority: 47
complexity: 4
track: noita
depends: [witch-jump-and-landing-sounds]
blocked-by: []
areas: [app-host, host, hud, simulation-worker]
---

## Why

The app has no haptic code, so on iPhone a hit or a blast is only seen and
heard, and the game may be played muted. PLAN.md pillar 5 (survival kit) and
pillar 6 (presentation).

## Scope

- A host adapter makes haptic requests from two sources:
  - published events: her harm and death, explosions near her (weaker with
    distance) and her soft and hard landings;
  - her casts: the place where `SimulationWorker` releases her wand's pending
    casts, in both runs, when a projectile is spawned.
- `AudioEvent.spellCast` makes no request. It carries no caster, and creatures
  and payload releases emit it too.
- A cast tap is light and rate limited; several projectiles released in one
  tick make one.
- Taps do not depend on sound being on.
- The mapping is a pure part that a recording fake can test without a device.
- A Haptics setting, on by default, shown only where the hardware supports
  haptics. Without support nothing happens.
- Core simulation is unchanged.
- Out of scope: controller rumble, touch button taps, per-material textures,
  an intensity slider, a caster field on events, physical-device tuning.

## Acceptance

- [ ] Tests with a recording fake: harm, death, a near explosion and each
      landing make their request, a harder or nearer one is never weaker, and a
      far blast makes none.
- [ ] Tests in each run: a cast released by her wand that spawns projectiles
      makes exactly one request; a release that spawns none, a creature's cast
      and a payload release add none.
- [ ] A test: many events in one tick are limited to a stated number of requests.
- [ ] Tests: with the setting off or no hardware support, no request is made;
      with sound muted, requests are unchanged; the setting survives a relaunch.
- [ ] The settings screen with the toggle has a `UICatalog` entry.
- [ ] macOS and iOS simulator builds pass with no new warnings.
- [ ] `## Result` states that how it feels on an iPhone was not verified, and
      that no showcase scenario can show haptics.

## Result
