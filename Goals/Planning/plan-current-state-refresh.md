---
id: plan-current-state-refresh
title: Bring PLAN.md's state and gap table up to date
status: planning
priority: 30
complexity: 3
track: noita
depends: []
blocked-by: []
areas: [docs, docs-interfaces]
runner: claude
---

## Why

Planning and refinement passes read `PLAN.md` to decide what the game lacks. Its
current state section is headed v0.69.0, lists seventeen materials (there are
30), and its gap table calls delivered work such as projectiles missing. That
leads to duplicate or wrong goals.

## Scope

- Rewrite "Current state" and "Gap analysis toward Noita-like play" from the code
  and `Goals/`, as a present-tense description without version, date or change
  history.
- Name in the gap table only goals that are still open. A gap with no goal says
  so.
- In `docs/interfaces/host-and-input.md`, correct "Chunk priority bands (not
  wired)": `StreamedRunCamera` uses `ViewportTracker` and the app host uses that
  camera.
- Keep pillar names and numbers and other headings as they are, because goal
  files cite them.
- Non-goals: performance measurements, architecture sections, milestones,
  Beacon Run passages (`beacon-run-removal` owns them), code.

## Acceptance

- [ ] The two sections contain no version number or date in the current state
      heading, and no claim of seventeen materials.
- [ ] The material count and names match `Material.allCases`.
- [ ] Every goal id in the gap table exists in `Goals/` outside `Merged/` and
      `Dropped/`.
- [ ] Each statement that something is missing or present was checked against
      code; the report lists the file checked for each gap table row.
- [ ] No heading outside the two sections changes.
- [ ] `host-and-input.md` no longer says no host code calls `ViewportTracker`,
      and what it says about which chunks are simulated matches the code.

## Result

Written at delivery.
