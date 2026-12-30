---
id: wand-feedback-sounds
title: The wand is heard to fizzle, recharge and change slot
status: planning
priority: 36
track: noita
depends: [run-casts-held-input]
blocked-by: []
areas: [audio, sim-rules, host]
runner: claude
---

## Why

Casting with too little mana makes no sound: the worker discards the start
result (`AppleHost/SimulationWorker.swift:1106,1277`,
`_ = wc.tryStartCast()`), so `.insufficientMana` reaches no one. The end of a
recharge and slot changes are silent too. `wand/fizzle`, `wand/recharge` and
`wand/slot_switch` are recorded and marked "needs a hook" in
`docs/sfx-plan.md`. `run-casts-held-input` makes the run step report start
results, which is why this waits for it.

## Scope

In:

- fizzle when a cast is refused for lack of mana, once per press, not every tick
  while the button is held;
- recharge when a recharge of at least half a second ends (shorter ones stay
  silent so fast wands do not chatter; the half second is a first guess);
- slot switch when the active slot actually changes.

`boss-audio-cues` proposes the `wand/recharge` take for the Regent's wind-up.
The wand keeps that take; whichever goal lands second picks another for the
boss.

Out: cooldown clicks, HUD changes, creature wands, mana or recharge tuning.

## Acceptance

First cut:

- Holding cast without enough mana for 60 ticks gives exactly one fizzle;
  releasing and pressing again gives one more.
- A refusal for cooldown or an empty slot gives no fizzle.
- A long recharge gives one cue on the tick the wand is ready; a recharge under
  half a second gives none.
- A slot change gives one cue; a change request that leaves the slot as it was
  gives none.
- Each cue resolves to a bundled key with a gain.
- Digests, save bytes and `Tests/ScenarioFingerprints` are the same with and
  without an audio sink. Running the bundle script again changes nothing.
- Showcase exempt (audio only). Audible quality is not claimed.
