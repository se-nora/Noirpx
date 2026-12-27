---
id: ragdoll-hat-detach
title: Explosions blow the witch's hat off
status: inprogress
priority: 9
complexity: 6
track: noita
depends: [ragdoll-render-layer]
blocked-by: []
areas: [character, ragdoll, rendering, renderer]
runner: claude
group: ragdoll-attachments
---

## Why

PLAN.md pillar 6 (readable, atmospheric presentation), feeding on pillar 1 (explosions): a blast knocks the hat
off the witch's head, it tumbles into the cave and lies there until she picks it up.

## Scope

- The hat is worn or free. A free hat is a body with its own joints (base, front, back, tip) on the
  `ragdoll-core` integer solver: it starts moving away from the blast, collides with cells and comes to rest.
- Cosmetic but deterministic: fixed tick, integer state, no randomness. It reads cells and the tick's explosion
  events; nothing reads it back and it writes no cells or commands. It stays out of `sessionDigest`,
  `stateDigest`, the snapshot, `SaveCodec` and `StreamedRunCodec`; no version bump. Keep the rig beside
  `FixtureCharacter`, not inside it (`StreamedRunSaveLimits.validateCharacter` rejects unsaved character state).
- Trigger: any blast that reaches the body (`CreatureTick.blastReachesBody`), including the player's own and
  including with `perkExplosionImmunity`. `CaveRun`'s `blastReached` is set only without immunity, so it cannot
  be reused. Read the events before `explosionDamageEvents` is cleared, in both `CaveRun` and `StreamedRun`
  (`StreamedCreatures.swift`).
- The hat is worn again when:
  - the body box overlaps it (walking, falling or levitating), at least 30 ticks after it came off;
  - 1800 ticks have passed since it came off;
  - it leaves the simulated region or would touch a non-resident chunk (tested with `StreamedWorld.isResident`
    and `simulatedRegion` before collision, because a missing chunk reads as empty);
  - the level changes, she enters a sanctuary, the run restarts or a save loads.
- On death the free hat stops updating. If `ragdoll-death-collapse` has merged, it instead keeps stepping with the
  body until the collapse finishes and is not worn again.
- Publishing and drawing: the `ragdoll-publish` joints and hat-worn flag carry the free hat, with a per-piece
  discontinuity flag (add it if missing) so a return is not interpolated. A free hat can be far from the witch,
  so it is drawn on its own, outside her sprite buffer, in both the Metal and CPU capture paths.
- Non-goals: the wand, knockback and hit triggers (`ragdoll-wand-detach`); wind (there is none); pushing
  materials (`ragdoll-world-interaction`); any reuse of `PickupEntity` or loot. The character's collision box
  does not change.

## Acceptance

- The same seed and inputs give identical hat joint positions and attachment flags on every tick, compared
  directly (digests do not cover them).
- In both `CaveRun` and `StreamedRun`, a blast reaching the body takes the hat off and moves it away from the
  blast centre; a blast out of reach does not. The player's own blast does it, and so does a blast with
  explosion immunity on (health unchanged).
- On static ground a free hat comes to rest and its joints stay unchanged for at least 60 ticks; removing the
  floor makes it fall again.
- A hat coming off under a low ceiling or against a wall never has a joint inside a blocking cell.
- Overlapping the body box re-wears the hat, not sooner than 30 ticks after it came off, and the next blast takes
  it off again. An unrecovered hat is worn again 1800 ticks after it came off.
- Leaving the simulated region, the next level, a sanctuary, restart and load each give a worn hat, and no
  interpolated frame draws it between the old and new positions.
- A test forces the hat off in one of two otherwise identical runs: `sessionDigest`, `stateDigest` and encoded
  save bytes are equal on every tick, including mid-flight. `rulesVersion`, the streamed format version and
  `characterByteCount`, and existing replay goldens are unchanged.
- A hat resting well outside the witch's sprite buffer appears in both Metal and CPU capture output, within
  2/255 per channel of each other.
- The hat's per-tick step allocates nothing after setup.
- Showcase scenario: an explosion blows the hat off, it comes to rest, and the witch walks over it and wears it
  again; a test confirms this within the time box, and the rendered MP4 path is part of the QA evidence.

## Result

A blast that reaches the witch, her own included, now blows her hat off. It flies away from the blast, collides,
comes to rest, and returns when she touches it (from tick 30), after 1800 ticks, or on a change of place, in Cave
Run and Streamed Run.

It is cosmetic only: digests, saves, versions, replay goldens and existing fingerprints are unchanged. The rules
live in `DetachedPiece`, which `ragdoll-wand-detach` can reuse.

Evidence: 5109 XCTest passed in `checks.sh --quick`, 22 hosted tests passed, Metal and CPU pictures match, QA ran.
Showcase scenario: `witch-hat-blown-off`.

Not verified in the app: the free hat was never seen in flight, at rest or returning, in either run type. One
headless Cave Run capture appears to show her bareheaded after a blast. A muted windowed launch was denied, and the
showcase MP4 was checked as stills, not played. Also not verified: iOS build or device, frame cost of the second
picture and texture upload, and a picture of a hat resting in the dark. An unlit hat renders pure black, so she may
not find it before the timer returns it.

Known behaviour: the hat tip is softer than the brim so it can lie still; rest is not guaranteed on rough ground; a
blast at the edge of its reach misses if she steps away that tick.
