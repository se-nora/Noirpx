# Character

`FixtureCharacter` starts at (-2, 6), has a 5 × 9-cell body, and advances once
after each completed material tick using that tick's snapshot. One horizontal
walking cell is attempted per tick (a liquid current can add one more, see
"Liquid current"); vertical velocity uses quarter-cell integer units,
with gravity and a bounded fall speed. When grounded horizontal movement is
blocked, the character can step up at most three cells, provided the upward and
horizontal paths are clear and the destination has support. Movement checks each newly entered edge,
including intermediate vertical cells, against rock, sand, pitch, and world bounds.
Empty space, water, fire and oil do not block the character; the character does not affect
material rules. A jump press stays buffered for 5 character ticks (its own
tick and the 4 after it) and fires on the first of those whose jump check finds
the character grounded; the oldest pending press fires first, one press per
jump. Held jump never buffers. Movement-blocking statuses clear the buffer. The
buffer counts character ticks, not wall-clock time: it is frozen while the run
does not advance. It is not saved: a restored run starts empty. Simultaneous
opposite directions cancel. Controls reset on lifecycle changes and window
focus loss. Painting a blocking material inside the
character is ignored, but an earlier queued edit or moving sand can overlap it;
edge-only collision permits it to leave such an overlap.

### Character physics

- Reuses `FixtureCharacter` exactly: 5 × 9 body, quarter-cell vertical units,
  max step height 3, gravity and bounded fall speed, jump only while grounded,
  step-up when blocked horizontally.
- Character advances *after* each material tick using that tick's snapshot.
- Hazards (lava, acid, fire, magicLiquid) are detected by the test harness
  but do not affect cave character outcome in this increment (accepted gap).

Liquid current: while the character is airborne (the tick a jump fires counts)
and the cell at its body centre holds a liquid (`Material.isLiquid`: water, oil,
lava, acid, blood, slime, magicLiquid), a quarter of that cell's chunk flow
(`SimulationSnapshot.liquidVelocity(at:)`) pushes it, at most 4 quarter-cells
(one cell) per tick per axis. The push never changes `verticalVelocity`: it
moves the position through two Q8 carries, whole cells horizontally (no
step-up; a blocked cell stops it) and whole quarter-cells into
`verticalRemainder`. Landing impact velocity is unchanged, while
`lastLandingFallDistance` counts the cells moved, push included. The push
applies while a movement-blocking status zeroes the input, as gravity does.
`StreamedRun` advances the character before the world tick, so its push reads
the previous completed tick. The carry (`liquidRemainderXQ8`,
`liquidRemainderYQ8`) is not saved: a restored run starts both at 0 and differs
from the never-saved run by under 1 cell horizontally and under 1 quarter-cell
vertically. See [liquid-flow-velocity.md](liquid-flow-velocity.md) 4.8.

### Levitation energy

- `FixtureCharacter.maxLevitationEnergy = 180` (integer ticks, 3 seconds at 60 Hz).
  The HUD meter scales against this static value.
- `effectiveMaxLevitationEnergy`: 180, x1.5 per levitation perk (`extraLevitation`,
  `levitationMaster`): 270 with one, 405 with both.
- `levitationEnergy: Int` (0…effective max), initialized to full energy. A character
  built by a Cave Run (sanctuary entry, next level, restore) starts at the effective
  max; reverting a levitation perk clamps to the new max.
- **Drain**: 1 energy/tick while `heldJump && !grounded && energy > 0 && post-gravity verticalVelocity <= levitationClimbCap`. Applies upward impulse
  of +3 quarter-cells after gravity (−1) → net +2 quarter-cells/tick, capped at 6
  quarter-cells/tick (`levitationClimbCap`), a 1.5 cells/tick climb. Ceiling collision
  clamps vertical velocity to ≤0; energy continues draining while held at ceiling.
- **Feel**: from a hover, full climb speed in 3 ticks. A jump comes first: with jump
  held, thrust engages on held tick 7 of the jump (velocity back at the cap). Braking
  from terminal fall speed reaches the safe landing speed in 4 ticks. A full tank (3 s)
  climbs about 268 cells.
- **Ledges**: holding jump at full climb speed past a ledge top does not land on it (a
  sideways move onto the ledge while rising lifts off again). Release, or descend at a
  safe speed, to land.
- **Recharge**: 2 energy/tick while `grounded && energy < effectiveMaxLevitationEnergy`,
  capped there.
- Zero energy produces no upward force; normal gravity applies.
- `levitationEnergy` resets to full on new character creation (no cross-session persistence).
