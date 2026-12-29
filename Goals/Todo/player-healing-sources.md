---
id: player-healing-sources
title: Add healing ichor, a liquid found in sealed Cave Run vaults
status: todo
priority: 62
complexity: 6
track: noita
depends: [boss-arena-daily-seeds]
blocked-by: []
areas: [sim-rules, worldgen]
runner: claude
refinement-costs: 1.83
refinement-costs-general-purpose: 1.35
refinement-costs-manager: 0.48
---

## Why

Today a hurt player gets health back only at a sanctuary or through the
maxHealth perk. After this change some sealed rock vaults in Cave Run hold
healing ichor. The player digs in, the liquid pours out, and standing in it
restores health while the liquid drains away. This serves PLAN.md "Player
survival kit" and the living material world pillar.

## Scope

Settled choices:

- The one heal source is a liquid material, `Material.ichor` (next free raw
  value), shown as "Healing Ichor". A liquid fits the falling-sand world: it
  flows, spills and can be lost. A heal pickup, a regeneration perk and a
  flask drink are not built.
- It moves as a plain liquid like blood (`LiquidMovementBehavior`), does not
  burn, and has no reactions of its own. Other materials and blasts treat it
  by their existing general rules. It heals only the player.
- Healing: after the tick's damage (material contact and statuses), while the
  run is playing and health is below `effectiveMaxHealth`, one ichor cell
  inside the player body is removed and restores 2 HP (2000 thousandths),
  capped at `effectiveMaxHealth`. At most one cell per tick. At full health no
  cell is consumed. A dead player is never healed. Each cell heals at most
  once. The cell choice and removal are deterministic and survive a save taken
  between the heal and the removal.
- Where: `VaultGenerator` fills every vault whose `index % 4 == 0` with ichor.
  The other vaults keep their current gold or `magicLiquid` choice and their
  current positions. A vault holds 9 to 25 cells, so 18 to 50 HP.
- No farming: ichor is not in `MaterialBrush.drawable` (so neither the brush
  nor wand materials can create it) and not in `Flask.collectibleLiquids` (so
  no flask, palette or shop copy).
- On screen: its own colour, clearly different from `magicLiquid`, blood and
  slime, with a soft glow so it reads in the dark. The pool shrinks as the
  health bar rises. No new HUD element, number or sound.
- Every exhaustive consumer of `Material` gets the new case (catalog,
  behaviour, stepper, presentation, particles, audio).
- `SaveCodec.rulesVersion` moves. Other version numbers follow the
  determinism policy in docs/interfaces/save-format.md.
- If material-liquid-roster has already added a healing liquid when this goal
  starts, give these rules to that material instead of adding a second one.

Out of scope: ichor in the streamed run's world, a flask or drink action,
other heal sources, healing creatures, player ResistanceProfile.

## Acceptance

- [ ] A test with the player standing in ichor: health rises 2 HP per tick,
      one cell is gone per heal, and it stops at `effectiveMaxHealth`.
- [ ] Tests: no cell is consumed at full health; nothing heals after death or
      when the same tick's damage kills; with blood money's reduced maximum the
      heal stops at that maximum.
- [ ] Deterministic replay and save/restore in the middle of healing give the
      same health, cells and digest. The digest is the same at any worker
      count. A paused run does not heal.
- [ ] A generation test on the five daily seeds (`DailyWorld.seeds`), one
      level each: vaults with
      `index % 4 == 0` hold ichor and stay sealed. Existing vault tests pass.
- [ ] A test: `MaterialBrush.drawable` and `Flask.collectibleLiquids` do not
      contain ichor.
- [ ] A time-boxed showcase scenario: a hurt player breaches an ichor pool and
      health rises within the time box (asserted by a test). Its fingerprint is
      recorded. The MP4 path is in the QA evidence and shows ichor that reads
      apart from the other liquids.
- [ ] Zero new warnings.

## Result

Written at delivery.
