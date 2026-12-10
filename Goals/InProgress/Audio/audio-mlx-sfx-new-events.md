---
id: audio-mlx-sfx-new-events
title: Sounds for player hurt and death, gold pickup, flask use and spell hits
status: inprogress
priority: 1
complexity: 6
track: noita
depends: [sfx-integrate]
blocked-by: []
areas: [audio, assets, sim-rules]
runner: claude
group: audio
---

## Why

PLAN.md pillar 6 (presentation and feel). The Stable Audio 3 set
(`Assets/audio/sfx/`, `docs/sfx-plan.md`) has sounds for the player being hurt
and dying, picking up gold, using the flask and a spell hitting its target. The
game has no audio event for any of these, so the player hears nothing when
their own character takes damage or dies, collects gold, or fills, pours or
throws the flask. After this goal each of those actions plays its generated
sound, a different take each time.

Rewritten 2026-12-09: the sounds first came from AudioGen WAVs converted to
CAFs. Those WAVs are non-commercial (`docs/audio-licences.md`) and are deleted
by `sfx-integrate`; the event contract and call sites below are unchanged. The
id keeps its old name.

## Scope

**Before you start: Git LFS.** The `.m4a` files under `Assets/audio/sfx/` are stored
in Git LFS. Without it a checkout holds ~130-byte pointer files and nothing
decodes. Once per machine: `brew install git-lfs`, then `git lfs install`. In
this goal's worktree: `git lfs pull`. Check: every line of
`git lfs ls-files -I 'Assets/audio/sfx/**'` shows `*` (file present), not `-` (pointer
only), and `head -c 40` of any of the files does not print
`version https://git-lfs`. If the files stay pointers (no network, no LFS),
block the goal instead of working around it.

- **Event contract** (`Sources/SimulationCore/Session/AudioEvent.swift`): add

  ```swift
  case playerHurt(position: CellPosition, damage: Int, tick: UInt64)
  case playerDeath(position: CellPosition, tick: UInt64)
  case goldPickup(position: CellPosition, cells: Int, tick: UInt64)
  case flaskCollect(position: CellPosition, material: Material, tick: UInt64)
  case flaskPour(position: CellPosition, material: Material, tick: UInt64)
  case flaskThrow(impact: CellPosition, tick: UInt64)
  case spellHit(position: CellPosition, tick: UInt64)
  ```

  with `Simulation.emit…Audio` helpers like the existing ones. `AudioEvent` is
  a side-effect argument only: it does not enter the snapshot, digest, replay
  or save format. Update every exhaustive switch over `AudioEvent` and
  `AudioRouter.SoundID` in the same change (position lookup in
  `AudioEngine`, `soundID(for:)`, bus and priority, the preload list).
- **Call sites** (`Sources/SimulationCore/Session/CaveRun.swift`):
  - `playerHurt` wherever character health goes down (contact, hazard, fall
    and the other `health = max(health - …, 0)` sites), at most once per tick.
  - `playerDeath` once, when `outcome` becomes `.died`; route the several
    transition sites through one place so it cannot fire twice or be missed.
    A death tick plays the death sound, not the hurt sound.
  - `goldPickup` once per tick from `collectGold()` when at least one cell was
    collected.
  - `flaskCollect` / `flaskPour` from `collectFluid` / `pourFluid` on success,
    throttled so holding the input plays at most one sound every 6 ticks;
    `flaskThrow` from `throwFlask` on success.
  - `spellHit` when a projectile damages a creature, at most once per creature
    per tick.
- **Sounds**: map the new events in `AudioManifest.json`, in the key-to-takes
  form `sfx-integrate` introduces, and bundle their takes through
  `scripts/bundle-sfx-assets.sh` if that goal did not already:

  | Manifest key | Sound (takes) |
  |---|---|
  | `playerHurt` | `player/hurt` (5) |
  | `playerDeath` | `player/death` (2) |
  | `goldPickup` | `pickup/gold` (6) |
  | `flaskCollect` | `pickup/flask_collect` (4) |
  | `flaskPour` | `pickup/flask_pour` (3) |
  | `flaskThrow` | `pickup/flask_throw` (4) |
  | `spellHit` | `wand/spell_hit` (5) |

  The player is a young woman (`docs/sfx-plan.md`); hurt and death are her
  voice.
- `docs/interfaces/host-and-input.md`; `Noirpx.xcodeproj` entries for any
  newly bundled takes.
- Tests: SimulationCore tests with a recording `audioPlayback` for every call
  site above (including the throttles and the single death event); extend
  `AudioPlaybackHookTests` and the router mapping tests.

Non-goals: doors (the game has no doors); item and perk pickups
(`pickup/item`, `pickup/perk`) until there are items and perks to pick up;
material contact; creature vocals (`sfx-integrate`); new mechanics.

## Acceptance

- A recorded run shows exactly one `playerDeath` per death, no `playerHurt` on
  the death tick, at most one `playerHurt` per tick, one `goldPickup` per tick
  that collected gold, flask sounds no more often than every 6 ticks while the
  input is held, and one `spellHit` per damaged creature per tick.
- Replays and simulation digests are byte-identical with and without an
  `audioPlayback` attached.
- Every new manifest key resolves to its takes, every take loads and is
  played from its manifest `start_frame`, and consecutive plays of one key use
  different takes. The bundle-provenance check of `sfx-integrate` passes.
- `scripts/checks.sh <worktree> --full` passes; `xcodebuild test -scheme
  Noirpx -destination 'platform=macOS,arch=arm64' -only-testing:AppleHostTests`
  passes for the audio test classes; the macOS app launches.

Not provable by tests, to be listed as unverified in `## Result`: how the
sounds are perceived and their loudness, and hearing them in play (take
damage, die, pick up gold, fill, pour and throw the flask, hit a creature with
a spell).

## Result

Hurt, death, gold pickup, flask collect/pour/throw and spell hit now emit audio
events and play their Stable Audio 3 takes (29 takes bundled). Decisions: gold
loot counts as a gold pickup; a creature bolt that damages another creature
also plays `spellHit`; the player's voice follows the sfx volume slider.

Checks on the branch: SimulationCore focused 54/0; `checks.sh --quick` with the
warning gate; AppleHostTests audio classes 46/0 (decoded audio 37.15 MiB of
48); replay cross-check 5/5; Release app launches into Cave Run and the death
screen (headless). `checks.sh --full` runs at delivery.

Gains (peer level / mean take RMS, capped at 0.99 peak):

| Key | Mean RMS | Peak | Peer level | Gain |
|---|---|---|---|---|
| playerHurt | .0702 | .892 | .0758 | 1.08 |
| playerDeath | .0709 | .886 | .0788 | 1.11 |
| goldPickup | .0675 | .913 | .0542 | 0.80 |
| flaskCollect | .0656 | .892 | .0542 | 0.83 |
| flaskPour | .0695 | .893 | .0542 | 0.78 |
| flaskThrow | .0701 | .779 | .0542 | 0.77 |
| spellHit | .0461 | .894 | .0773 | 1.10 |

No showcase scenario: the change is sound only and showcase MP4s are silent;
scenarios also have no flask action.

Unverified: how the sounds are perceived and their loudness (`spellHit` is
peak-capped, about 3.7 dB under its peer); hearing each action in play (take
damage, die, pick up gold, fill, pour and throw the flask, hit a creature);
iPhone.

Follow-ups: `audio-sfx-loudness-balance` and `simulation-copy-shared-state`
(Planning). `creature-projectile-player-damage` is not merged: it should test
that a creature shot emits `playerHurt` or `playerDeath`.
