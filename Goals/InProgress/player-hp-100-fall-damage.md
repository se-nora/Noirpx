---
id: player-hp-100-fall-damage
title: Start runs with 100 HP and measure fall damage from the last apex
status: inprogress
priority: 1
complexity: 5
track: noita
depends: []
blocked-by: []
areas: [sim-rules]
---

## Why

Nora's report: the player spawns with 3 HP instead of 100, and fall damage
kills the player who fell, levitated, and then drifted slowly onto a rock.

Two causes in the fall-damage path:

1. Two landing detectors disagree. `FixtureCharacter.advance` clears
   `fallStartY` whenever it sees a landing, so an ordinary landing reaches
   `CaveRun` step 7 with a fall distance of 0. When a sideways move puts the
   character onto a surface, it is already standing when the tick starts.
   Then `advance` never clears the marker, while `CaveRun` (which compares
   against the stored `grounded`) still sees a landing. The damage is then
   the full height from the original takeoff.
2. The distance is measured from takeoff, so levitation in between does not
   count. With 3 HP and a top tier of 3 damage at 8 cells, that is instant
   death.

## Scope

- Health is a 100-HP pool: `CaveRun.maxHealth = 100`; runs start at 100
  (hardcore stays at 1). World damage stays in the shared creature damage
  units (creatures have 2-6 HP). The player converts units to HP at one
  boundary constant. Every player damage site goes through one
  `CaveRun` damage function. The max-health perk grants a proportional
  bonus.
- Fall damage in HP, measured from the apex of the current free fall. Any
  airborne tick with vertical velocity >= 0 (jump rise, levitation thrust,
  hover) resets the fall origin to the current cell. A flat jump (about
  19.5 cells to apex) is free; damage then grows linearly with distance.
- One landing event, owned by `FixtureCharacter`: a stored-grounded
  false→true transition records the landing fall distance and clears the
  origin. `CaveRun` reads only that event.
- HUD: the health readouts show a number or meter, not one heart per HP.
- Save: the rules version is bumped, because the meaning of health changed.

## Acceptance

- A new run has health 100 / maxHealth 100.
- Falling, levitating, then drifting down onto a rock (including a sideways
  landing) does only the damage for the distance fallen since the last
  levitation thrust.
- A flat jump does no damage. A long free fall does damage proportional to
  distance, and a very long fall can kill.
- A normal vertical landing after a real free fall does damage (regression:
  it used to be 0).
- All checks green; the macOS app shows 100/100 HP.
