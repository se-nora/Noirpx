---
id: ice-rests-on-water
title: Ice rests on water instead of sinking
status: todo
priority: 53
epic: materials
depends: [material-thermal-model]
blocked-by: []
areas: [sim-rules, sandbox-scenarios]
group: frost-step-perk
runner: claude
complexity: 4
---

## Why

Ice falls like sand and trades places with the water below it, so a pool can never have an ice surface: whatever
freezes on top goes to the bottom. Ice that stays on the water lets cold make a bridge or a lid over a pool (PLAN.md,
pillar 1, Living material world), and `frost-step-perk` needs it.

## Scope

- Ice no longer displaces water, on any movement path: the plain fall (`IceBehavior.canDisplace`) and the
  velocity-driven paths in `MaterialVelocityResolver`, including block movement. Falling ice stops on the water surface.
- Ice still falls through empty cells and still sinks through oil. When the water under it flows away, it falls.
- The declared `density` of ice goes below water and stays above oil, with the catalog ordering test and the density and
  ice lines of `docs/interfaces/materials-reactions.md` following (the permafrost line says "like ice" there).
- Bump `rulesVersion` (main's value plus 1), as for every change of deterministic rules.

Out of scope: ice placed under water rising to the surface (it stays where it is); permafrost, which keeps sinking;
melting and freezing rules; any other material.

## Acceptance

- [ ] Ice dropped onto a full pool, from 1 cell and from high enough to carry velocity, is still on the surface after
      600 ticks and never below a water cell it fell onto.
- [ ] When the water under it is drained, the ice falls. Ice still falls through air and sinks through oil.
- [ ] Tests that assert the old sinking (`RestingMaterialDigestPinTests`, the catalog ordering test) assert the new rule
      instead; their other checks stay.
- [ ] Equal digests with 1, 2 and 4 workers.
- [ ] Stored digests, save fixtures and scenario fingerprints are recorded again only where this change moves them, and
      `## Result` lists them.
- [ ] A time-boxed showcase shows ice falling onto water, resting on it, and falling when the water drains; its
      fingerprint is committed and the rendered MP4 is opened and described.
- [ ] `NOIRPX_WARNING_GATE=1 scripts/checks.sh <worktree> --quick` passes.

## Result

Written at delivery: a short merge summary and the unverified dimensions.
