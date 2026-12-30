---
id: found-wand-swap
title: Break into a vault and swap your wand for the one inside
status: todo
priority: 43
epic: spells-and-wands
depends: [vault-spell-glyph]
blocked-by: []
areas: [sim-rules, spells, persistence-core, simulation-worker, app-host, input-adapters, rendering, hud, sandbox-scenarios]
runner: claude
complexity: 7
group: found-wand-in-vault
---

## Why
PLAN.md pillar 2 (wands have stats and slot order) and pillar 4. Exploring never
finds a whole wand. `Sources/SimulationCore/Spells/WandFactory.swift` builds only
the starting wand, and `Session/LootDrop.swift` drops gold, a flask fill or a wand
part. With this goal a sealed vault can hold a wand worth breaking in for.

## Scope
- Cave Run and Daily Run. The wand is in the lowest placed vault with an odd index
  that does not hold the spell glyph; a level without one has no found wand.
  `vault-spell-glyph` uses `index % 4 == 2` and `player-healing-sources` plans
  `index % 4 == 0`, so the three never share a vault.
- A new wand drop kind in `LootDrop` that carries the wand as the run holds it,
  placed only when a level is generated. It reuses the Held rule and the
  no-ageing, no-eviction exemption of `vault-spell-glyph`.
- Stats and spells come from the run seed, level and vault index under their own
  salt. Stat ranges are shared with the shop wands
  (`SanctuaryShopGenerator.makeWand`). It holds one or more spells from the glyph
  pool, each affordable with its mana.
- Walking over it never collects it, and the gold magnet does not widen its reach.
  On the ground it is frozen: no mana regeneration, no cooldown ticking.
- Taking is a new deliberate action: E on the keyboard, and a small HUD prompt
  that can be clicked or tapped and makes the same call, which covers touch. On
  macOS the host maps key codes itself unless `keyboard-mouse-host-wiring` has
  merged. If `worker-snapshot-one-shots` has merged, take travels in
  `InputSnapshot`; if not, it is a one-shot command like the others and
  `## Result` says so.
- Taking swaps: the found wand becomes the active wand and the old one lies in its
  place with its slots, installed parts, cooldowns, mana and base mana
  regeneration. It can be taken back. The number of carried wands does not change.
- Perks follow the held wand: the wand put down gets its own regeneration back,
  and the taken wand's regeneration is boosted once, as the shop path does.
- Save support for the ground wand, including its own installed parts. The Cave
  Run rules version goes up by one from its value on `main`. A ground wand with an
  unknown spell is refused, not loaded with an empty slot. If
  `cave-run-save-live-wand` has merged, its record covers the ground wand too.
- The ground wand is drawn with its own shape (`GamePresentation/RenderPickup`).
- A showcase scenario and a `UICatalog.swift` entry for the prompt.
- Non-goals: showing spells and stats (`found-wand-panel`), the controller button
  (`found-wand-controller-button`), the parent's non-goals.

## Acceptance
- [ ] Unit tests over sets of placed vault indices give the selection rule above,
  including the empty result.
- [ ] On each daily seed at the app's world size, level 1 holds one found wand at
  the centre of the vault the rule names, and that vault holds no glyph. If a seed
  cannot, the rule is fixed, not the seed. How many vaults the daily seeds place
  was not measured during refinement.
- [ ] The same seed and level give the same wand, and each of its spells costs no
  more than its maximum mana.
- [ ] A character touching an intact vault, or taking through its wall, does not
  get the wand.
- [ ] After a breach, walking over the wand changes nothing. Take swaps the two
  wands, and take again restores slots, parts, cooldowns, mana and regeneration
  exactly. The test compares these directly: the session digest does not cover
  them.
- [ ] The same take command at the same tick gives equal pickups, wands and digest
  in two runs of a core test.
- [ ] With the faster mana regeneration perk, the held wand is boosted after a
  swap, and repeated swaps do not stack the boost.
- [ ] After a swap the HUD slots and mana show the new wand at once, and the next
  cast uses it, also with cast held.
- [ ] One press or tap swaps once; holding E does not repeat, and tapping the
  prompt does not also cast, dig or move.
- [ ] The prompt shows only while the vault is breached and the wand is in reach,
  and not during pause, death or the sanctuary.
- [ ] The wand outlives the creature drop lifetime and more than the live pickup
  limit of later drops. Leaving the level keeps the held wand and removes the one
  on the ground.
- [ ] Save and load before and after a swap keep both wands. A damaged wand record
  is refused. Older saves are refused with the existing version error.
- [ ] Lit captures show the wand in its vault and the prompt beside it.
- [ ] A showcase scenario breaks a vault, takes the wand and casts from it.

## Result
Not started.
