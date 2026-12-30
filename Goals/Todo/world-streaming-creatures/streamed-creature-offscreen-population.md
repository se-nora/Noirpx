---
id: streamed-creature-offscreen-population
title: Keep streamed creatures from appearing inside the view
status: todo
priority: 48
complexity: 5
epic: creatures
depends: [streamed-creature-simulation, noita-view-width, streamed-creature-cap-benchmark]
blocked-by: []
areas: [creature-ai, entities, streaming]
group: world-streaming-creatures
runner: claude
refinement-costs: 1.74
refinement-costs-architect: 0.57
refinement-costs-manager: 0.97
refinement-costs-po: 0.20
---

## Why
Creatures should look as if they were already there, not pop into view. A
planned creature appears when its chunk enters the simulated region (4 chunks,
at least 256 cells, from the focus chunk) and vanishes when it leaves. Serves
PLAN.md pillar 3 (Hostile caves).

"Edge pop-in" in `docs/interfaces/world-streaming.md` says this is often inside
the view. From code reading (not measured) it is only a thin strip at the
509-cell view, and the 427-cell view of `noita-view-width` leaves about 42
cells of margin, so there may be nothing to fix.

## Scope
- First, on unchanged code: a scripted streamed traverse that records, for all
  four directions at walking speed and at the fastest focus speed (8 cells per
  tick), how many creature bodies overlap the view on their first or last
  listed tick, and how deep. The view is the one on `main` at delivery, grown
  by the drawn camera's residency lag (16 cells). Chunks load with camera
  priority, as in the app.
- If the count is zero: keep the traverse test, rewrite "Edge pop-in" and the
  matching "Known limits" bullet, change no behaviour.
- If it is not zero: populate chunk radius 5, step only radius 4, evict beyond
  radius 5. A ring chunk that is not resident yet is populated once it is. Ring
  creatures wait frozen (close chunks first, far ones on demand).
- Files: `StreamedCreatures.swift`, a step filter in `CreatureTick.swift`,
  tests, docs.
- Non-goals: creatures that follow the player across unloaded chunks, saving
  creatures, load clearance (`streamed-load-spawn-clearance`), simulating
  radius 5, withholding spawns inside the view.

## Acceptance
- `## Result` records the before-change counts and depths per direction and
  speed.
- After the change (or unchanged, if zero) the traverse test shows no creature
  body overlapping the view grown by 16 cells on its first or last listed tick.
  Start, restore, deaths and split or summoned creatures are excluded by name.
- "Edge pop-in" and "Known limits" describe the measured behaviour.
- Only if the ring is added:
  - A ring creature keeps position, health and state while frozen, is not
    targeted, and resumes when its chunk is simulated.
  - Ring creatures never cause a spawn in a simulated chunk to be refused at
    the 162 cap (121 chunks can plan 242).
  - No-duplicate, killed-record and cap tests pass; moved digests and
    fingerprints are listed.
  - The `streamed-creature-cap-benchmark` mode is run before and after.
- A showcase scenario is added only if behaviour changes; otherwise
  `## Result` says why not.
