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

## Result

What changed: a late seeded stamping pass in `CaveWorldGenerator.generateFull`
(after `sealHazards`, before `enforceBorders`) places one sealed biome-themed
room per band: 3 per run and biome, 8 biomes (moss column, timber support, coal
seam, submerged ruins, frost crystal, mushroom cap, basalt column, crystal
cluster). Rooms go in solid rock only, clear of shafts, tunnels, vaults, the
spawn template, landing cells and earlier structures, at least 6 cells from
spawn and goal, with a hazard-free 1-cell margin. Worlds without structure
kinds are byte-identical to main. `SimulationSnapshot.digestVersion` moves from
21 to 22 (`rulesVersion` stays 32). 41 scenario fingerprints and the replay
goldens were re-recorded; docs and PLAN.md are updated.

Narrowed slice (decided by the project owner brief): one template per biome and
one preferred kind per band; sealed rooms only. The goal's premises were
corrected against the code: the generator is cavern-first, sealed pockets are
`VaultGenerator`/`SealedPocket`, hazards are kept contained by `sealHazards`, and
streamed worlds are out of scope.

Showcase scenario: none. Authored sandbox scenarios are built from a
`SandboxLayout` and cannot invoke `CaveWorldGenerator`, and streamed worlds place
no structures. The committed evidence is `testStructureKindMatchesMotifs`,
`testFinalGridHoldsTemplate` and the pinned world fingerprints in
`CaveStructureTemplateTests`.

QA skipped: area is generation, the diff touches only Sources/SimulationCore, Tests, docs, scripts and Goals (no UI, rendering, host, audio, input, assets; no AppleHost/, Noirpx.xcodeproj/, GamePresentation or .metal), and the reviewer's APPROVE plus the tester's PASS give command evidence for every criterion. Visual check: `goalq.py visual-required` says not required.

Unverified:

1. After rebasing onto main, `NOIRPX_WARNING_GATE=1 scripts/checks.sh --quick`
   passed in this worktree (4222 xctest passed, 49 skipped; 65 Swift Testing
   tests passed). The slow tier was run only for the re-pinned
   `CaveRunTests/testCrossSeed42_256x128PhasedSlow`.
2. No margin width can prove structures stay static. The evidence is a census
   over 72 worlds (216 structures, seeds 42 and 1-8, levels 1-8): 0 changed in
   600 ticks at margin 1, 5 changed at margin 0. Seeds outside that set were
   not tested. The committed tests check 120 ticks over the whole matrix and
   600 ticks for the five formerly eaten worlds; the full 600-tick census is
   not kept in the repository.
3. Slow-tier pin: `NOIRPX_SLOW_TESTS=1 swift test --filter
   CaveRunTests/testCrossSeed42_256x128PhasedSlow -c release` passed on the
   committed pin 0xaea752722808401f with 1, 2 and 4 workers (121 rows each).
4. No app launch: the change has no UI or rendering part.
5. If `material-terrain-tiers` (in progress) changes generation, the
   pre-change fingerprints embedded in `testPassOnlyChangesStructureCells` and
   the world-cell pins need re-recording after the merge conflict.

Follow-ups filed: `world-biome-structure-templates-second-motif` and
`world-biome-structure-templates-open-access`.