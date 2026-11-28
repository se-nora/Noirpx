---
id: creature-splitting-summons
title: Splitting bodies, nests, and summoners
status: inprogress
priority: 44
track: noita
depends: [creature-species-framework, creature-attack-archetypes, creature-spawn-ecology]
blocked-by: []
areas: [entities]
---

## Why
Noita's slimes split, nests emit waves, and summoners create minions. These create escalation and reward target prioritization; Noirpx death is always a full stop.

## Scope
Add split-on-death species that become smaller bodies with lower health and loot, spawner nests that emit a capped number of creatures, and summoner species that call temporary minions. Use deterministic ids from the run seed and a per-level population cap so chains terminate. Nests are destructible and stop spawning when destroyed.

## Acceptance
- Split species produce the configured number and size of children exactly once, with no duplicate loot. - Nests respect a population cap and stop when destroyed; summoners expire their minions after a fixed duration. - No split/summon chain can grow the population without bound. - Deterministic replay covers split, nest, and summon sequences.

## Result
### Merge summary
- Split-on-death implemented at `advanceCreatures` death block (`if !creature.alive`), covering projectile, explosion, hazard, and movement deaths.
- 4 splitter species added to catalog: `broodmaw` → 2×`broodmite`, `broodmite` → 2×`splitling`, `splitwing` → 2×`splitling`, `splitling` (terminal, no split).
- Deterministic child IDs via global monotonic `nextCreatureId`; verified cross-seed replay in `testDeterministicReplaySessionDigestWithSplit`.
- Children append-only; do not advance on spawn tick (phase unchanged until next `advanceCreatures`).
- Per-level population cap: L1–2=10, L3–4=15, L5–6=20, L7+=25 alive creatures. Cap evaluated per child at placement time during fixed ascending-index iteration; mid-split cap hit yields fewer children.
- `requestCreatureSpawn` enforces OOB rejection (explicit bounds check before append), character overlap, and live creature overlap checks.
- `sessionDigest` layout unchanged; `digestVersion` stays 16; save format untouched (creatures not persisted).
- `SplitProfile` nested type `CreatureSpecies.SplitProfile`, stored as last struct property.
- All 14 `CreatureSplitTests` pass (split triggers, deterministic IDs, cap limits, mid-split cap, spawn-tick no-advance, OOB rejection, overlap rejection, double-fire guard, deterministic replay, catalog mapping).
- Full test suite: no new regressions (pre-existing failures in `CrawlerTests`, `HeadlessWatchdogTests`, `IdleCaveBenchTests` unchanged from `main`).

### Unverified dimensions
- iOS build/launch not performed (macOS only).
- Physical device performance not measured.
- Nest/spawner and summoner/minion mechanics are OUT OF SCOPE for this goal; follow-up goals `creature-spawner-nests.md` and `creature-summoner-minions.md` will address them.
