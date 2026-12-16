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

## Result
Bombs dig again: `bomb` and `gunpowder_blast` go from radius 3 / power 100 to radius 4 /
power 140, the `suicidegrub` blast from power 80 to 130, and `SaveCodec.rulesVersion` is 26.
New showcase scenario: `bomb-crater`.

Totals over 20 bomb blasts:

| Material | Recipe | Destroyed | Crumbled | Debris spawned | Debris lost |
|---|---|---|---|---|---|
| Sand | before (3/100) | 227 | 0 | 75 | 23 |
| Sand | after (4/140) | 742 | 0 | 202 | 27 |
| Rock | before (3/100) | 5 | 179 | 3 | 2 |
| Rock | after (4/140) | 124 | 528 | 54 | 15 |

Why 4/140: the targets are sand 520 to 866 destroyed and rock at least 88 destroyed. A sweep
found no radius 3 power up to 250 meeting both; at radius 4, power 130 destroys only 82 rock and
140 is the lowest tried that meets both. The sweep output was not kept.

`suicidegrub` at 4/130: sand 667 destroyed; rock 82 destroyed, 529 crumbled, 34 debris spawned,
13 lost (it used to leave rock nearly untouched). Its old power 80 was not measured: it is
inferred to destroy at most the 372 sand that sweep gave at radius 4 / power 100, assuming a
weaker blast never destroys more.

Debris loss is kept as an intended limit, pinned by a test: more is lost in absolute terms (sand
23 to 27, rock 2 to 15) but a smaller share of what spawns.

Side effects:
- Bomb self-damage goes from 18 to 24 HP and reaches one cell further.
- Creature damage goes from 100 to 140 (bomb) and 80 to 130 (grub); armored creatures take half.
  No kill outcome changes.
- Camera shake from a bomb is stronger because its flash is wider: at least 29% more shake input
  by the formula, and the on-screen offset grows with its square (not measured). Neighbor heating
  and the push on rigid bodies are stronger too.
- Chained gunpowder blasts still use 3/100.

Deviation: "the existing blast tests pass unmodified" is not met as written. A projectile reads
radius and power from the recipe when it hits, so a test cannot hold the old values. Recipe
value checks and probe geometry changed in `ExplosionBlastEdgeTests`,
`ExplosionBlastShapeTests`, `PlayerDamageModelTests` and `DiggingSpellsTests`; no assertion was
weakened.

Fingerprints: `timer-payload-bomb` moved (one floor surface cell at (74,7) is now removed, the
wall is intact) and `bomb-crater` is new; `explosion-blast-shape` and `explosion-flash` are
unchanged. No goldens moved.

Not verified: feel and performance on a physical device; nobody has watched the showcase videos;
launching the app binary directly was refused by permissions, so it was run only through
`scripts/noirpx-headless` (a still shows a clear bowl in sand and only a faint dent in rock).
