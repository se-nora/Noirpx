---
id: explosion-power-tuning
title: Retune bomb radius and power after the round blast shape
status: inprogress
priority: 22
complexity: 5
track: noita
depends: [explosion-blast-shape]
blocked-by: []
areas: [sim-rules]
group: explosion-propagation
runner: claude
---

## Why
The round, falloff blast shape (merged 0.267.0) made bombs dig much less. The merged goal
measured (radius 3, power 100, 20 ticks; destroyed / crumbled): sand 693/0 before and 227/0
after; rock 88/0 before and 5/179 after. The `bomb` and `gunpowder_blast` recipes
(RecipeRegistry.swift ~245-285) still use `explosionRadius: 3`, `explosionPower: 100`, tuned for
the square rule. The rim now carries `blastRimPowerPercent` of power
(ExplosionConstants.swift), so rock at the rim only crumbles.

## Scope
- Reproduce the baseline with the blast-shape measurement protocol, then retune `explosionRadius`
  and `explosionPower` for the explosive recipes (and creature blasts that share the rule only
  if the numbers show they regressed).
- Assumption: target sand destroyed within 25% of 693 and rock destroyed (not only crumbled) at
  least 88 for a bomb; change the targets here if the owner disagrees.
- Debris: sparser craters reach the debris-drop rule (debris is lost when the neighbours are
  full) more often. Count debris spawned and lost before and after, and either lose less or keep
  the loss as an intended limit.
- Correct the blast bullet in PLAN.md (line ~899, "loose rims"): crumbled rock falls as sand into
  the crater.
- Record before and after counts in the Result; update PLAN.md and
  `docs/interfaces/materials-reactions.md` numbers; re-record moved fingerprints and goldens,
  bump `SaveCodec.rulesVersion`.
Out of scope: blast shape rules, cell cap (`explosion-cap-claims`), damage reach, camera shake.

## Acceptance
- A test fires the bomb recipe into sand and rock and asserts destroyed counts meet the targets.
- The Result holds a count table (destroyed, crumbled, debris spawned, debris lost) for the bomb
  in sand and in rock, before and after, with the chosen values and the reason for them.
- A test pins how much debris is lost when the neighbours are full: less than before, or kept
  with a test named for that intent.
- Per-tick caps (8 blasts, 512 cells) still hold; the existing blast tests pass unmodified.
- The explosion-blast-shape and explosion-flash scenarios still pass with re-recorded evidence.
