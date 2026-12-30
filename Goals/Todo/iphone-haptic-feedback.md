---
id: iphone-haptic-feedback
title: iPhone taps for harm, nearby blasts, her casts and her landings
status: todo
priority: 47
complexity: 5
epic: controls
depends: [run-casts-held-input]
blocked-by: []
areas: [app-host, host, hud, game-presentation, simulation-worker, sim-rules, docs-interfaces]
refinement-costs: 5.95
refinement-costs-architect: 2.25
refinement-costs-manager: 3.21
refinement-costs-po: 0.49
---

## Why

The app has no haptic code, so on iPhone a hit or a blast is only seen and
heard, and the game may be played muted. PLAN.md pillar 5 (survival kit) and
pillar 6 (presentation).

## Scope

In, in both the Cave Run and the Streamed Run, on iPhone:

- A tap for her harm, her death, a blast near her, her own cast, and a soft or
  hard landing.
- A "Haptics" setting in the Accessibility tab, on by default, saved with the
  other settings, and shown (also to VoiceOver) only where the hardware
  supports haptics.

Numbers (refinement assumptions, kept as named constants; ticks are 60 per
second):

- At most one tap per tick: death beats everything, otherwise the strongest.
- Harm at most once per 30 ticks (burning and poison are continuous).
- Her cast is the lightest tap, at most once per 15 ticks.
- A blast tap gets weaker with distance and stronger with radius; none at 60
  cells or more.
- Landing: a soft tap from a fall distance of 20 cells up to
  `PlayerVitals.safeFallCells` (24), a hard tap above it. A level full jump
  measures less (about 17 from the code, not run) and makes none; if delivery
  measures 20 or more, raise the soft threshold. This differs on purpose from
  the soft landing sound, which plays after every jump.

Design (from the refinement architect):

- Taps come from each tick's published bundle, not from audio events: the
  Streamed Run sends none to the app, and sound may be off. Harm is a drop in
  health, death a change of run outcome, a landing comes from `landedThisTick`
  and `lastLandingFallDistance`.
- The core publishes presentation data only, none of it in digests or saves:
  the tick's blasts (centre, radius) beside `BlastFlash`, which is capped and
  merges blasts so it cannot say how near one was; `safeFallCells` as public;
  and the step's count of her spawned shots, if `run-casts-held-input` does not
  already report it. Creature shots and payload releases are not counted.
- A pure value type in `GamePresentation` maps those values to none or one tap
  (kind, strength 0...1), testable with SwiftPM. The first bundle of a new or
  loaded run or level, a repeated or lower tick, a changed max health and an
  empty or sandbox bundle only set its baseline.
- The app feeds it from the callback that runs on every published tick
  (`onBundlePublished`), not from the frame update, which can skip ticks. Taps
  go to the main actor and are never kept to play later.
- A small host adapter: the iOS one uses `UIImpactFeedbackGenerator` and takes
  support from `CHHapticEngine.capabilitiesForHardware().supportsHaptics`
  (Apple behaviour not checked in refinement); macOS reports unsupported; tests
  use a recording fake.
- Update `docs/interfaces/host-and-input.md` and `docs/interfaces/hud.md`.

Out: controller rumble, continuous rumble, touch button taps, menu, pickup,
victory and sandbox taps, per-material textures, an intensity slider, caster or
owner fields, any change to audio events or the audio engine, and tuning on a
physical device.

## Acceptance

- [ ] Mapping tests: harm, death, a near blast, a soft landing, a hard landing
      and her cast each give their own kind of tap.
- [ ] Sweeps over one value at a time: strength never falls as damage, blast
      radius or fall distance rises, and never rises with blast distance; a
      blast at 60 cells or more gives none at any radius. Two far blasts on
      opposite sides of her in one tick give none.
- [ ] Fall distances 19, 20, 24 and 25 give none, soft, soft and hard. A level
      full jump in the real simulation makes no tap.
- [ ] Several signals in one tick give one tap (death first, else the
      strongest); continuous harm gives at most one per 30 ticks and rapid
      casts at most one per 15.
- [ ] A new run, a loaded save, a level change, a repeated tick, healing and a
      changed max health make no tap, and none is made while paused or in
      menus.
- [ ] App tests with the recording fake, in both runs: harm, death, a landing,
      a near blast and her cast each reach it; a creature's shot, a cast that
      spawns nothing and a cast after death do not.
- [ ] The same taps are made with sound muted and with no audio engine. With
      Haptics off or unsupported hardware, none are.
- [ ] The setting is on by default and survives a relaunch. Where unsupported,
      it is absent from the screen and from the accessibility elements.
- [ ] A new `UICatalog` entry shows the toggle (it forces "supported", so it
      appears on macOS); the existing catalog pictures are unchanged.
- [ ] State digests, save bytes, replay results and
      `Tests/ScenarioFingerprints` are unchanged.
- [ ] The macOS build and, because the change is iOS code, `scripts/checks.sh
      <worktree> --ios` pass with no new warning.
- [ ] `## Result` states that how it feels on an iPhone was not verified, and
      that no showcase scenario applies because a video cannot show a tap.

## Result

Not started.
