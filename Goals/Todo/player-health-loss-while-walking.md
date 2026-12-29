---
id: player-health-loss-while-walking
title: Name the source of health loss on the seed 42 walk
status: todo
priority: 61
complexity: 2
track: noita
depends: []
blocked-by: []
areas: [character]
runner: claude
refinement-costs: 1.83
refinement-costs-general-purpose: 1.35
refinement-costs-manager: 0.48
---

## Why

docs/manual-verification-report.md (row M3 and Findings) records health falling
during short walks on Cave Run seed 42: 100 to 82 in Release, 100 to 94 to 88
in Debug. The cause was not investigated. After this goal the source is named
and pinned, and anything that is not intended damage is fixed. This serves
PLAN.md "Player survival kit".

## Scope

What reading the code shows:

- Every observed drop (6, 6, 18) is a multiple of 6 HP, the bite of most
  species (`CreatureSpecies`, `biteHitPoints`). A creature bites on body
  contact (`Sources/SimulationCore/Session/CreatureTick.swift`, around line
  397), and `CreatureSpawn.swift` only keeps a Chebyshev radius of 10 cells
  clear around the spawn.
- So the most likely cause is creature bites, which is intended behaviour.
  Fall, material contact and statuses are unlikely on a flat 37-cell walk, but
  reading cannot rule them out.
- Release and Debug likely differ because the walk held keys for wall-clock
  time, so the two builds ran different tick counts.

Work:

- Reproduce while developing, in a test that is not committed (committed tests
  use the daily seeds only): build the seed 42 Cave Run the app builds, hold the M3
  moves (right, left, right, left) for fixed tick counts, and record for each
  health drop the tick, `lastDamageCause`, the amount and, for a bite, the
  species. Choose tick counts that cover the distances in the report's M3
  table.
- If all drops are bites: change no product code. Say so in Result and update
  the health-loss lines in docs/manual-verification-report.md.
- If another source appears: fix it, with a regression test on an authored
  world rather than a pinned seed, and update the report.
- Bite behaviour is already covered by `PlayerDamageTypeTests`; add tests to
  existing files.

Out of scope: balance changes, spawn distance, damage feedback on screen,
healing, knockback.

## Acceptance

- [ ] Result lists each drop of the reproduced walk with tick, cause, amount
      and species, and the health after each of the four moves.
- [ ] Either Result shows every drop is a creature bite and no product code
      changed, or a fix lands with a regression test that fails without it.
- [ ] The report's health-loss findings state the cause.
- [ ] Zero new warnings. Scenario fingerprints and digests are unchanged
      unless a fix is meant to move them; a fix that changes rules moves
      `SaveCodec.rulesVersion`.

## Result

Written at delivery.
