---
id: wand-part-flag-drops
title: Give some dropped wand parts behavior flags
status: todo
priority: 46
complexity: 5
epic: spells-and-wands
depends: [wand-part-flag-semantics, wand-part-save-codec, wand-part-flag-display]
blocked-by: []
areas: [spell-system, sim-engine, persistence-core]
runner: claude
refinement-costs: 1.83
refinement-costs-general-purpose: 1.35
refinement-costs-manager: 0.48
---

## Why

PLAN.md pillar 6. `alwaysCast`, `manaFree`, `noSpread` and `chainCast` change
casting, but no dropped part carries one, so play cannot produce a flagged wand.
It lands after `wand-part-flag-display` so a flagged part is readable from its
first drop.

## Scope

Who drops parts, how often, and which types and tiers stay as
`WandPartDropTable` has them. Only flags are added.

Rule, applied to each dropped part by its tier, for both `.chances` and
`.carriedLoadout` in `WandPartLoot.parts`:

| Tier | Chance of a flag |
|---|---|
| 0 | none |
| 1 | 20% |
| 2 | always |

With the standard tier weights (70/25/5) about one chance-rolled part in ten is
flagged. Rarer tier means rarer power, the same signal the player already reads.

A part gets at most one flag, chosen by its type: core `manaFree` (weight 3) or
`alwaysCast` (weight 1); grip `chainCast`; emitter `noSpread`. The type then
tells the player what to hope for, and an assembled wand has at most three.
Flags already on a loadout template are kept and the rolled flag is added.
So spitling (all tier 0) never drops a flag, burstback flags only its grip, and
turretmoth its core and emitter. Crawler and basher can flag any type.

Flags draw from their own `SplitMix64` (seed xor a new named salt), a fixed two
draws per produced part. Part counts, types, tiers, ids, gold and every other
loot roll are the same for a given seed as before.

Restore: `CaveRun.wand(from:)` sets `Wand.flags` to the union of the three
`installedParts` flag sets. A wand without installed parts has none. The saved
layout does not change, so only `SaveCodec.rulesVersion` moves to the next
value. The streamed run save refuses assembled wands already and stays so.

Docs: `docs/interfaces/spells-crafting.md` (part flags, the sentence about
readouts ignoring flags, and the `Wand.flags` save note).

Non-goals: new flags, changes to what a flag does, drop chances or tier weights,
flags on shop wands, flagged ground art.

## Acceptance

- [ ] Table test over seeds: tier 0 parts never flagged, tier 2 always, tier 1
      about one in five; each type gets only its listed flags.
- [ ] Test: for the same seeds, part count, type, tier, stat deltas and id match
      the values before the change; `LootTable` results are unchanged.
- [ ] `WandPartLootTests` assertions that dropped flags are empty or equal the
      template are replaced by the rule above.
- [ ] Test: a run with a flagged assembled wand is saved and restored; the
      restored wand has the same flags, costs and `sessionDigest`, and the same
      inputs give the same digests after restore at 1 and 4 workers.
- [ ] A save from the previous rules version is rejected with the rules-version
      error.
- [ ] One time-boxed showcase scenario, new or `WandPartFlags.swift` updated, in
      which a killed creature drops a flagged part; its test asserts the flagged
      part within the time box. Fingerprints that move are re-recorded.

## Result

Not started.
