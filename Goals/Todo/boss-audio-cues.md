---
id: boss-audio-cues
title: Sound cues for the Facet Regent's wind-ups, strikes, hits and death
status: todo
priority: 30
complexity: 5
track: noita
depends: [boss-as-creature]
blocked-by: []
areas: [audio, host, sim-engine, sim-rules, entities]
runner: claude
refinement-costs: 3.56
refinement-costs-architect: 1.23
refinement-costs-manager: 2.33
---

## Why

The Facet Regent's wind-ups, strikes, summons, hits and death make no sound of
their own. A player who looks away from a telegraph gets no warning. PLAN.md
pillar 6.

Project owner: there is no "the boss"; a boss is a sturdier creature under the
same rules.

## Scope

Written for the shape after `boss-as-creature`: the Regent is a `facetRegent`
creature.

- Two new `AudioEvent` cases, creature wind-up and creature strike, for every
  kind that winds up, with creature id, kind, attack, position and tick.
  Emitted from the fixed tick: the wind-up where it starts, the strike where it
  lands (summon included). Do not detect them on the host by comparing frames:
  a strike is not published state, and the host can skip ticks. `Creature` has
  no audio access, so it reports through its tick result and the creature tick
  emits, as hurt audio does.
- Only a kind with a sound row is heard; there is no fallback sound. The Regent
  is the first audible kind. Other wind-ups last 3 to 8 ticks, too short to
  warn anyone.
- Hit and death use the existing `creatureHurt` and `creatureDeath` events with
  `facetRegent` sound keys.
- Sounds come from committed takes in `Assets/audio/sfx/`; no new generation.
  Proposed (by name, not listened to): wind-up `wand/recharge`, shard burst
  `material/ice_shatter`, prism beam `material/ice_crack`, floor eruption
  `creature/boss_slam`, summon `creature/boss_phase`, hit and death
  `creature/crystalstalker_hurt` and `_death`. Leave `boss_roar` for the boss
  appearing (`docs/sfx-plan.md`).
- The wind-up take (about 1.5 s) outlasts every Regent wind-up (0.6 to 1 s):
  trim it when bundling, or stop it at the strike.
- Files: `AudioEvent.swift`, `Creature.swift`, the creature tick,
  `Simulation.swift`, `AppleHost/AudioRouter.swift`,
  `AppleHost/AudioEngine.swift`, `scripts/bundle-sfx-assets.sh` and the audio
  manifest (set gains the way `audio-sfx-loudness-balance` does),
  `docs/sfx-plan.md`, `docs/interfaces/host-and-input.md`.
- `Sources/SimulationCore` gets no playback code.

Non-goals: the appear and defeated music (`boss-encounter-stingers`), new sound
takes, sound for other kinds, a sandbox audio sink, visible cues
(`creature-windup-cue`), balance or wind-up length changes.

## Acceptance

- Simulation tests: each of the four Regent attacks emits exactly one wind-up
  event on the tick it starts and one strike event on the tick it lands, the
  summon included.
- A cancelled wind-up (phase change, stun, death) emits no strike event.
- Loading a save made during a wind-up emits no wind-up event; the strike is
  still emitted once.
- One hit gives one `creatureHurt` and the defeat one `creatureDeath`; both
  resolve to `facetRegent` sound keys.
- Host tests: every Regent wind-up and strike resolves to a bundled key at the
  Regent's position; wind-ups and strikes of every other kind (looped over all
  kinds) resolve to none.
- The wind-up sound does not play on past its strike.
- Digests, save bytes and `Tests/ScenarioFingerprints` are the same with and
  without an audio sink. Existing audio tests pass.
- Running the bundle script again changes nothing.
- Showcase exempt (audio only). Audible quality is not claimed.

## Result

Not started.
