---
id: streamed-run-harm-rules
title: The streamed run hurts the player by Cave Run's rules
status: todo
priority: 20
complexity: 5
epic: player
depends: [player-harm-step]
blocked-by: []
areas: [sim-rules, streaming]
runner: claude
---

## Why

In a Cave Run every explosion that reaches the witch hurts her, her own
included. In the Streamed Run only blasts a creature queued do, so she can stand
in her own explosions unharmed. The run keeps a list of creature blasts and
matches it against the tick's explosions only to make that exception.

The project owner decided that the Streamed Run has the same rules.

The sanctuary is not such a difference. Cave Run's is a paused menu, so nothing
can act there. The project owner decided that protected areas are never
absolutely protected (`PLAN.md`, "Protected areas are safer, not absolutely
safe"), so a streamed sanctuary room keeps hurting her when danger gets in.

## Scope

- **Blasts:** `StreamedRun` passes every explosion of the tick to the harm step:
  her own spells, creature blasts, exploding shots, gunpowder and the Explosion
  brush. A blast that reaches the body hurts by the shared formula.
- **Delete the exception:** `StreamedCreatures.pendingBlasts`, the matching code,
  `queuedBlastCount` and `discardPendingBlasts`. Creature blasts leave the
  population digest with them. A queued explosion still blocks a save for its
  tick through `Simulation.pendingExplosions`.
- **Sanctuary:** no immunity. In a sanctuary room (`sanctuaryIndex`) hits,
  blasts and material contact hurt as outside. Falls there stay free and the
  one-time heal stays as it is.
- **Known limits:** remove the entry about explosions of creature projectiles
  from `docs/interfaces/world-streaming.md`, and correct its "Player damage"
  section and the decision "Vitals after the world tick" in `PLAN.md`.
- **Showcase:** a streamed scenario in which her own explosion hurts her, inside
  its time box.
- **Versions:** follow the policy in `docs/interfaces/save-format.md` for a rule
  change without a layout change. Streamed goldens and fingerprints move because
  of the digest; re-record them and name each in `## Result`.

**Out of scope:** Cave Run, damage amounts, statuses and stun
(`streamed-run-player-statuses`), being pushed by blasts (`player-knockback`),
falling ice and bosses in the streamed world, keeping creatures out of
sanctuaries.

## Acceptance

- The same explosion at the same distance costs the same health in both runs,
  for her own spell, a creature's blast, a creature-owned exploding shot and a
  painted blast. `testPaintedBlastDoesNotDamageStreamedCharacter` is replaced.
- Two explosions in one tick each hurt once. One out of reach does nothing.
- A death by her own blast reports an explosion as the cause and survives save
  and load of the dead run as other deaths do.
- In a used sanctuary room, a bite, a shot, a blast and lava each cost the same
  health as one step outside, and a long fall costs nothing. An unused room still
  heals once, and a used one does not.
- `grep -rn 'pendingBlasts\|queuedBlastCount' Sources Tests` finds nothing.
- The state digest is equal on one and on several workers.
- Cave Run goldens and fingerprints are unchanged.
- The showcase scenario's test asserts the health loss and its cause.

## Result
