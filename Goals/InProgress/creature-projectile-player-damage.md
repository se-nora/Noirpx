---
id: creature-projectile-player-damage
title: Make creature projectiles damage the player in Cave Run
status: inprogress
priority: 5
complexity: 5
track: noita
depends: []
blocked-by: []
areas: [sim-rules, entities]
runner: claude
---

## Why

Ranged creatures appear unable to hurt the player in Cave Run, which removes
their threat from the core loop. This comes from reading the code at 3103d37a;
nothing has been run, so reproduce it first.

- `CaveRun.advanceCreatures` tests `lastProjectilePaths` against creatures only,
  and no `DamageCause` covers a projectile.
- `Simulation.advanceProjectiles` treats `ownerBodyCells` (the player's body) as
  friendly for every `ownerId != 0`, so creature projectiles also pass through
  the player.
- `FixtureCharacter.id` is 1 and creature ids start at 1, so `ownerId` alone
  cannot tell the player's projectiles from the first creature's.
- Possibly related: the creature hit loop does not exclude the shooter, and a
  path starts at the shooter's center, so a shooter may hit itself.

## Scope

- First, a deterministic test that fails because a creature's non-explosive
  projectile crosses the player and health does not change. If it cannot fail,
  record why in `## Result` and change no behavior.
- Give projectile ownership an unambiguous identity for player versus creature,
  carried through to `lastProjectilePaths`.
- Apply the species' `projectileDamage` with the same damage-protection gating
  as the other causes, under its own `DamageCause`, updating every consumer.
- The player's own projectiles keep their current `friendlyFire` behavior.
- If the shooter self-hit reproduces, fix it with the same owner identity.

Out of scope: player status effects, resistances and knockback (see
`health-damage-system`), creature friendly fire between different creatures,
and explosion damage.

## Acceptance

- [ ] The reproducing test fails before the fix and passes after.
- [ ] A creature projectile damages the player once, and not while the
      damage-protection timer runs.
- [ ] A creature with id 1 can damage the player; the player's own projectiles
      without `friendlyFire` still cannot.
- [ ] A creature does not take damage from its own projectile.
- [ ] Same seed and inputs give identical health and session digest.
- [ ] A showcase scenario shows a ranged creature's shot lowering player health
      within its time box, and its rendered MP4 path is in the QA evidence.

## Result

Creature shots now damage the player in Cave Run. Normal play does not show it
yet: no generated Cave Run roster contains a ranged creature
(`ranged-creatures-in-generated-caves`).

Reproduced on main: `CreatureShotRegressionTests` failed 2 of 2 (the turretmoth
bolt never lowered player health in 200 ticks; the turretmoth took damage from
its own shot).

- `ProjectileOwner` (world, player, creature) replaces `ownerId`, from spawn
  through `lastProjectilePaths`.
- A creature-owned path crossing the player's body deals the species'
  projectile damage plus bonus, at most once per tick (strongest shot), under
  `DamageCause.creatureProjectile` (save code 9), gated by damage protection and
  applied after contact and blast damage.
- The shooter is excluded from its own shot's creature hits. Player shots keep
  the `friendlyFire` behavior.
- `SaveCodec.rulesVersion` is 21: saves from rules 20 are rejected.
- Showcase: `turretmoth-bolt-hits-player`, 73 ticks. MP4:
  `/Users/nora/Noirpx-worktrees/creature-projectile-player-damage/.goal/showcase/turretmoth-bolt-hits-player.mp4`.

Deferred: the showcase player stands at the edge of the turret's detection range
(x=90; x=91 does not fire), guarded by the showcase test and fingerprint. The
specs `creature-wand-casting-core` and `creature-wand-casting-integration` still
name the removed `ownerId`; their pass has to use `owner: .creature(id:kind:)`.

Unverified: MP4 frames not viewed; no play-test, device or performance evidence;
one turretmoth hit takes 60 of 100 health and shots pass through the player
(`creature-shot-damage-tuning`); once-only damage is tested for `firebolt`, the
only creature shot, not for a slower shot that could stay in the body past the
30-tick protection. In the streamed run creature shots still cannot hit the
player.

QA skipped: no visual area or app-host path changes, and the code review
(APPROVE) plus the test run (PASS, with command results) cover every acceptance
criterion.

Delivery checks, two intermittent failures not caused by this branch:
`StreamedWorldSlowTests` tick P95 at load average 65 (passed in the next two
runs), and the `sanctuary` headless route ending on `died` (passed on rerun).
The route death is `fallDamage` with no projectile in the run; it reproduced
when `dig-to-exit` started 31 to 40 ticks behind the worker, which supports the
lead in `sanctuary-route-load-flake`.
