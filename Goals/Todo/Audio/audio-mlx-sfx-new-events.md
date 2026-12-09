---
id: audio-mlx-sfx-new-events
title: Sounds for player hurt and death, gold pickup, flask use and spell hits
status: todo
priority: 62
complexity: 6
track: noita
depends: [audio-mlx-sfx-existing-events]
blocked-by: []
areas: [audio, assets, sim-rules]
runner: claude
group: audio
---

## Why

PLAN.md pillar 6 (presentation and feel). `generate-audio-assets-mlx` produced
sounds for the player being hurt and dying, picking something up, using the
flask and a spell hitting its target. The game has no audio event for any of
these, so the player hears nothing when their own character takes damage or
dies, collects gold, or fills, pours or throws the flask. After this goal each
of those actions plays its generated sound.

## Scope

**Licence and replacement (2026-12-09).** The AudioGen WAVs this goal converts
are non-commercial (CC-BY-NC 4.0 weights, `docs/audio-licences.md`): what it
bundles from them is for development builds only and must not reach a release.
`sfx-integrate` later replaces every bundled file converted from them with the
Stable Audio 3 takes in `Assets/audio/sfx/<category>/` and deletes the WAVs.
The lasting part of this goal is its events, call sites, resolver and manifest
keys; keep the conversions simple.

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
- **Assets**: extend `scripts/convert-sfx-assets.py` with these rows, same
  format as the other converted effects:

  | Source | Bundled as | Manifest key |
  |---|---|---|
  | `player_hurt.wav` | `player-hurt.caf` | `playerHurt` |
  | `player_death.wav` | `player-death.caf` | `playerDeath` |
  | `item_pickup.wav` | `gold-pickup.caf` | `goldPickup` |
  | `flask_collect.wav` | `flask-collect.caf` | `flaskCollect` |
  | `flask_pour.wav` | `flask-pour.caf` | `flaskPour` |
  | `flask_throw.wav` | `flask-throw.caf` | `flaskThrow` |
  | `spell_hit.wav` | `spell-hit.caf` | `spellHit` |

  Choose length windows that fit each action (pickup and hurt short, death
  longest) and record them in the converter's table.
- `AppleHost/Resources/Audio/AudioManifest.json`, `Noirpx.xcodeproj` entries
  for the seven files, `docs/interfaces/host-and-input.md`.
- Tests: SimulationCore tests with a recording `audioPlayback` for every call
  site above (including the throttles and the single death event); extend
  `AudioPlaybackHookTests` and the router mapping tests.

Use the committed WAVs as they are; do not regenerate them. If a source is
missing or silent, block the goal.

Non-goals: doors and `door_open` / `door_close` (the game has no doors);
`electric_zap`, `gas_hiss` and `water_flow` (nothing would play them);
creature vocals (`audio-assets-creature-vocals`); new mechanics.

## Acceptance

- A recorded run shows exactly one `playerDeath` per death, no `playerHurt` on
  the death tick, at most one `playerHurt` per tick, one `goldPickup` per tick
  that collected gold, flask sounds no more often than every 6 ticks while the
  input is held, and one `spellHit` per damaged creature per tick.
- Replays and simulation digests are byte-identical with and without an
  `audioPlayback` attached.
- Every new manifest key resolves to a file that loads through
  `AudioAssetLoader`; each new file is 1 channel at 44,100 Hz, non-silent,
  with no click at either end (same thresholds as the other converted
  effects); running the converter twice reproduces the committed files.
- `scripts/checks.sh <worktree> --full` passes; `xcodebuild test -scheme
  Noirpx -destination 'platform=macOS,arch=arm64' -only-testing:AppleHostTests`
  passes for the audio test classes; the macOS app launches.

Not provable by tests, to be listed as unverified in `## Result`: how the
sounds are perceived and their loudness, and hearing them in play (take
damage, die, pick up gold, fill, pour and throw the flask, hit a creature with
a spell).
