---
id: wand-part-pickup-sound
title: Play the item pickup sound when a wand part is collected
status: todo
priority: 46
complexity: 4
epic: spells-and-wands
depends: [wand-part-loot-drops]
blocked-by: []
areas: [audio, sim-engine, host]
group: wand-part-pickup-feedback
runner: claude
---

## Why

PLAN.md pillar 6. Collecting a wand part makes no sound. The `pickup/item` row of
`docs/sfx-plan.md` reads "needs a hook (item pickup, once there are items)" and
wand parts are the first items; gold (`pendingPlayerAudio.goldCells`,
`flushPlayerAudio`) and flasks already have audio events.

## Scope

Files: `Sources/SimulationCore/Session/AudioEvent.swift` (new case
`itemPickup(position:tick:)`), `Sources/SimulationCore/Session/CaveRun.swift`
(`advancePickups` records a pending count in `PendingPlayerAudio`, flushed in
`flushPlayerAudio` next to gold), `Sources/SimulationCore/Session/Simulation.swift`
(an `emitItemPickupAudio` beside `emitGoldPickupAudio`), `AppleHost/AudioRouter.swift`,
`AppleHost/AudioEngine.swift` (every `switch` on `AudioEvent`: position, tick,
manifest key, line 544 list), `scripts/bundle-sfx-assets.sh` (row
`itemPickup|pickup/item|<gain>`), `AppleHost/Resources/Audio/`, `docs/sfx-plan.md`
row 113, `docs/interfaces/host-and-input.md`, tests in
`Tests/SimulationCoreTests/` and `AppleHostTests`.

1. One `itemPickup` event per tick in which at least one part is collected
   (several parts in one tick make one sound), emitted only when a part is
   actually appended to `carriedParts`, never on refusal.
2. The event is presentation-only: not saved, digested or carried, like
   `pendingPlayerAudio`.
3. Every consumer of `AudioEvent` handles the new case (exhaustive switches); gain
   chosen in the same peer group as `goldPickup` and `flaskCollect`.

Overlap: `wand-part-pickup-cue` edits the same `advancePickups` branch; both carry
`sim-engine` and serialize.

Non-goals: refusal sound, flask and gold changes, new takes.

## Acceptance

- A test collecting one part emits exactly one `itemPickup`; collecting two in one
  tick emits one; a refused part (24 carried) emits none.
- The seeded simulation digest of a run that collects parts is identical with and
  without an audio sink.
- `AudioManifest.json` contains `itemPickup` after `scripts/bundle-sfx-assets.sh`,
  a second run changes nothing, and the router and engine tests for every
  `AudioEvent` case pass.

## Result
