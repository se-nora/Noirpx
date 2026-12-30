---
id: wand-feedback-sounds
title: The wand is heard to fizzle, recharge and change slot
status: todo
priority: 36
track: noita
depends: [run-casts-held-input, streamed-run-sound-effects, audio-listener-own-event-lag]
blocked-by: []
areas: [audio, sim-rules, spell-system, host]
runner: claude
complexity: 5
refinement-costs: 2.18
refinement-costs-architect: 0.69
refinement-costs-manager: 1.20
refinement-costs-po: 0.29
---

## Why

Casting with too little mana makes no sound: the worker discards the start
result (`_ = wc.tryStartCast()` in `AppleHost/SimulationWorker.swift`), so
`.insufficientMana` reaches no one. The end of a recharge and slot changes are
silent too (PLAN.md pillar 6, readable presentation). `wand/fizzle`,
`wand/recharge` and `wand/slot_switch` are recorded and marked "needs a hook"
in `docs/sfx-plan.md`. `run-casts-held-input` moves casting into the run step,
which is why this waits for it.

## Scope

In, in both the Cave Run and the Streamed Run:

- Fizzle when a press casts nothing for lack of mana, at most once per press,
  not every tick while the button is held. That covers a refused start and a
  sequence that starts (modifier first, draw many) and then aborts for mana
  with nothing cast. A sequence that cast something and then ran out stays
  silent until a later start fails.
- Recharge when a recharge of at least 30 ticks (after quick hands) ends and
  cast is not held on that tick, so held fire does not chatter. Starting wands
  recharge in 10 to 30 ticks and will seldom play it; assembled wands take 60
  or more. The 30 is one constant and a first guess.
- Slot switch when the active slot actually changes. Loading a run, editing a
  wand and changing level give none.

Design (from the refinement architect):

- The run emits these cues, from the shared casting step and the slot changes
  that `run-casts-held-input` and `run-owns-wand` put in the run. Not
  `WandController`, which creatures share.
- The aborted-sequence case needs a report out of `WandController.tick()`
  (today it ends the sequence silently). That report and the once-per-press
  latch are presentation only: not saved, digested or compared.
- The new events go on the player's own-event list of
  `audio-listener-own-event-lag`, share one level group, and rank below every
  combat and hurt cue in voice priority.
- `wand/recharge` is the wand's recharge sound. `boss-audio-cues` proposes the
  same take, by name only, for the Regent's wind-up; if that goal merged
  first, move the Regent wind-up to `creature/alert` in this delivery.

Wiring each new event needs: its arms in the exhaustive switches
(`AudioEngine.swift` position, velocity, tick and key; `AudioRouter.swift`
priority, ducking, music intensity); rows in `scripts/bundle-sfx-assets.sh`
and a run of it; level groups in `scripts/measure-sfx-levels.py` and
`SoundCatalogTests.swift` (whose new-event table and bundled-file count also
change); the "Plays on" column of `docs/sfx-plan.md` and the matching
`-Event` strings in `scripts/generate-sfx.ps1`; "Sound effects" in
`docs/interfaces/host-and-input.md`.

Out: cooldown clicks, HUD changes, creature wands, mana or recharge tuning,
new takes.

## Acceptance

- With a spell that costs more than the wand's maximum mana, holding cast for
  60 ticks gives exactly one fizzle; releasing and pressing again gives one
  more.
- A wand that fires until its mana runs out while cast is held gives exactly
  one fizzle in that press.
- A modifier-first or draw-many sequence that aborts for mana with nothing
  cast gives one fizzle.
- A refusal for cooldown or an empty slot, a press with no aim and a blocked
  attack give none.
- A 30-tick recharge that ends with cast released gives one cue on that tick;
  a 29-tick one gives none, and so does one that ends with cast held.
- A slot change gives one cue; a change request that leaves the slot as it was
  gives none.
- A hexmage's wand gives none of the three.
- The same cues are heard in the Cave Run and the Streamed Run.
- The new cues rank below combat and hurt cues in voice priority, so they
  never cut one off.
- Each key has takes and a level group, and `SoundCatalogTests` passes,
  including the 48 MiB decoded-memory budget. Running the bundle script a
  second time changes nothing.
- A test runs one scripted run twice, with and without a recording sink. The
  sink hears the new cues, and `stateDigest` and save bytes match.
- No file in `Tests/ScenarioFingerprints` changes.
- Showcase exempt (audio only). Audible quality is not claimed.

## Result

Not started.
