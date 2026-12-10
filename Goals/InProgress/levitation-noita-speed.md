---
id: levitation-noita-speed
title: Noita-like levitation speed
status: inprogress
priority: 2
complexity: 3
track: noita
depends: []
blocked-by: []
areas: [character, sim-rules]
runner: claude
---

## Why

Nora: levitation feels really slow and should be more Noita-like. Today the
climb is capped at `levitationClimbCap = 1` quarter-cell/tick, which is 0.25
cell/tick or 15 cells/s at 60 ticks/s: under two character heights (9 cells) per
second, and about 45 cells on a full tank.

## Scope

- Raise the levitation climb in
  `Sources/SimulationCore/Entities/FixtureCharacter.swift`
  (`levitationClimbCap`, and `levitationImpulsePerTick` so the cap is reached
  quickly). Target: about 6 quarter-cells/tick (1.5 cells/tick, 90 cells/s),
  reached from a hover in at most 10 ticks. Reference: Noita's
  `fly_speed_max_up` of about 95 px/s (seen in a mirrored mod file, not checked
  against the game's own `player.xml`).
- Holding jump during a fall must still brake and turn into a climb; the same
  acceleration applies, so recovery from a fall gets quicker too.
- Keep: energy capacity, drain and recharge (180 ticks is 3 s), jump velocity,
  gravity, horizontal speed, terminal fall speed, `safeLandingSpeed`.
- Keep the behaviour of `levitation-jump-bugfix`: pressing jump gives the normal
  jump first; thrust does not engage while the jump is still faster than the
  climb cap.
- Collision at the higher speed stays per cell: no tunnelling through thin
  ceilings.
- Update the comments, tests and scenario fingerprints that encode the old
  speed (levitation tests, `BrakedFall`, any scenario that levitates).
- Out of scope: a new fly or hover mode, horizontal air speed, perk changes.

## Acceptance

- A core test measures the sustained climb at 1.5 cells/tick and the time from
  hover to full speed at 10 ticks or less.
- A core test: a full tank climbs at least 5 times as far as before.
- A core test: levitating at full speed into a one-cell ceiling stops under it.
- A core test: levitation does not engage on the jump press tick.
- A braked fall still lands without damage; levitation tests, scenario
  fingerprints and the merge checks pass.
- A showcase scenario (new or updated) shows the climb and the braked descent.
- `## Result` states the final values and that the feel on a real device is
  unverified until Nora has played it.

## Result

Levitation climbs six times as fast. Final values: `levitationImpulsePerTick`
3 (was 2), `levitationClimbCap` 6 quarter-cells/tick (was 1), a 1.5 cells/tick
or 90 cells/s climb. From a hover, full speed takes 3 ticks; braking from
terminal fall speed to a safe landing speed takes 4; a full tank climbs about
268 cells (was about 45). Energy, jump, gravity, horizontal speed, terminal
fall speed and fall damage are unchanged.

- Holding jump at full climb speed past a ledge top no longer lands on it:
  release, or descend at a safe speed.
- The save rules version is 20, so runs saved under 19 or earlier are rejected.
- The `braked-fall` showcase now climbs at full speed, drops and brakes.

Unverified: the feel on a real device, until Nora has played it; the app was
not launched; Noita's reference speed was not checked against its own
`player.xml`.

QA skipped: no visual area or path in the diff, and the reviewer's APPROVE and
the tester's PASS give command evidence for every criterion.
