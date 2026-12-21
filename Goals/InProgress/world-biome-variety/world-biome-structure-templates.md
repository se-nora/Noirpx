---
id: world-biome-structure-templates
title: Biome-themed structural templates
status: inprogress
priority: 42
complexity: 7
track: noita
depends: [world-continuous-descent]
blocked-by: []
areas: [generation]
runner: claude
group: world-biome-variety
---

## Why

Chambers (3–6 per level), vertical shafts (2–4), and side branches (1–3) provide the base cave topology, but biomes lack themed structural motifs. Noita biomes have signature architecture: Crystal Lab's crystal pillars and bridges, Coal Works' timber supports and machinery rooms, Frozen Vault's ice columns, Fungal Hollow's organic arches. Without these, descent feels repetitive — only material palette changes.

## Scope

Add a `StructureTemplate` registry and stamping pass to `CaveWorldGenerator`, running after chambers/shafts/branches and before material pocket/vein passes:

- Template types (per biome):
  - Crystal Lab: crystal pillars, glass bridges, prism rooms
  - Frozen Vault: ice columns, frozen arches, crystalline rooms
  - Coal Works: timber supports, machinery chambers, conveyor tunnels
  - Flooded Galleries: water pillars, drain rooms, siphon tunnels
  - Fungal Hollow: organic arches, spore pillars, mycelium bridges
  - Ember Shafts: basalt pillars, lava bridges, forge chambers
  - Collapsed Mine: support beams, shaft collapses, cart tracks
  - Mossy Surface: root pillars, vine bridges, overgrown rooms
- Each biome config lists 1–2 preferred template types per band
- Stamping: carves interior, builds wall ring (1 cell solid), protects from material passes
- No overlap with spawn/goal (clearance ≥ 6), no overlap with chambers/shafts/branches/hazards/sealed pockets
- Deterministic: same seed + size + config → identical template placement
- Round-robin distribution across feasible bands (like chambers/shafts)

Out of scope: template interior rewards/loot (handled by branch reward rooms), creature placement in templates (handled by creature rosters).

## Acceptance

- [ ] Each of the 8 biomes stamps ≥1 unique structural motif per run (when bands allow)
- [ ] No structure overlaps spawn/goal clearance radius 6
- [ ] No structure overlaps chambers, shafts, branches, hazards, or sealed pockets
- [ ] Same seed + size + config → bit-identical structure placement
- [ ] New digest version bumped; digest stable for fixed seed/size/config
- [ ] `swift test --parallel -c release` passes; structure template tests added