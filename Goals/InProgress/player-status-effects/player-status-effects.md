---
id: player-status-effects
title: Player statuses gate movement and casting, include wet, and show in the HUD
status: inprogress
priority: 19
complexity: 6
track: noita
depends: [player-status-effect-slots, player-status-hazard-mapping, player-status-visual-flags, player-status-replay-test]
blocked-by: []
areas: [sim-rules, character, ui, hud]
group: player-status-effects
runner: claude
---

## Why

Creatures carry statuses that change what they can do: a frozen or stunned
creature cannot move, a frozen one cannot attack, water makes a creature wet and
puts out its fire (`StatusTickResult.movementBlocked` and `attackBlocked` in
`Sources/SimulationCore/Session/StatusEffect.swift`; the wet and burning
interaction in `Sources/SimulationCore/Session/Creature.swift`). The four
sub-goals of this group give the player the same slots, hazard sources, snapshot
flags and a replay test, but each of them leaves three things to "another
slice": nothing makes a frozen or stunned player stop moving or casting, the
player never becomes wet although the hazard mapping needs "ice contact while
wet", and the player sees no status on screen. This goal closes the group: after
it, a status on the player has the same consequences it has on a creature and is
visible in the HUD.

## Scope

Systems: `Sources/SimulationCore/Session/` (player status tick and its use in
`CaveRun`), the character controller input path in `CaveRun`, wand firing gate
(`WandController` call site in `AppleHost/SimulationWorker.swift` and the
sandbox scenario runner), `Sources/GamePresentation/` (`SnapshotBundle`,
`HUDLayout`), `Sources/HUDRender/UICatalog.swift`,
`Sources/SandboxScenarios/Scenarios/`, `docs/interfaces/hud.md`.

1. **Blocking.** The player's status tick yields the same `StatusTickResult` a
   creature's does. While `movementBlocked` is set, walk, jump and levitation
   input are ignored (gravity and knockback still apply). While `attackBlocked`
   is set, wand fire, kick and flask throw are ignored. The rule is read from
   `StatusTickResult`, not re-derived per status, so a status added later to the
   creature rule applies to the player without a second table.
2. **Wet.** Contact with water makes the player wet with the duration creatures
   get; wet removes burning and burning removes wet exactly as for creatures.
   The interaction is one function shared by creature and player, not a copy.
   The hazard mapping's "ice contact while wet freezes" then has its input.
3. **HUD.** The published snapshot carries each active player status with its
   remaining ticks. The HUD draws one row of status entries (name and remaining
   seconds) near the health bar; the row is absent when no status is active. An
   exhaustive switch over `CreatureStatus` supplies label and color, so a new
   status does not compile until it has both.
4. **UI catalog.** `UICatalog` gains a HUD state with three statuses active.
5. **Showcase.** One scenario `player-status-effects` in
   `Sources/SandboxScenarios/Scenarios/`, registered in `SandboxCatalog.all`:
   the scripted player walks through fire, then water, then stands next to an
   explosion, so burning, wet (fire out) and stunned (input ignored) appear in
   that order.

Non-goals:
- Levitation as a status. Levitation is the energy-meter mechanic delivered by
  Merged `levitation`; it has no slot.
- Polymorph (Todo `material-teleport-polymorph`), electrified from conductive
  materials (Todo `material-electricity`), drinking effects (Todo
  `material-ingestion-effects`), stains on the character (Todo
  `material-stains-and-coatings`).
- New statuses (blessed, cursed, corroded) and new status rules for creatures.
- Character sprite tint, status particles and screen vignette.
- Slot storage, hazard sources, snapshot flags and the replay test themselves;
  those are the four sub-goals.

Assumptions:
- Frozen blocks both movement and casting and stunned blocks movement only, as
  `StatusTickResult` defines for creatures today. If the player should differ,
  that is one switch in the shared rule, not a second rule.
- Berserk has no player meaning yet; it is listed in the HUD switch and has no
  source for the player.

## Acceptance

- `swift test` is green, including the four sub-goals' tests unmodified.
- SimulationCore test: a frozen player given walk, jump and fire input for the
  status duration does not change horizontal position and fires no projectile;
  the tick after expiry the same input moves the player and fires.
- SimulationCore test: a stunned player cannot walk but can fire.
- SimulationCore test: a burning player entering water is wet and not burning on
  the next status tick; a wet player touching fire loses wet and does not start
  burning on that tick (same expectation as the existing creature test).
- Test named for intent: the player and a creature given the same status
  sequence produce the same `movementBlocked` and `attackBlocked` values every
  tick.
- GamePresentation test: the HUD status row lists exactly the active statuses in
  `CreatureStatus.allCases` order with remaining seconds, and is absent with no
  status.
- `HUDRender --catalog <dir>` writes the new HUD state picture; its path is in
  the QA evidence.
- Showcase: `player-status-effects` has `durationTicks` justified by the
  measured ticks of the three events; a test asserts burning, then wet without
  burning, then stunned, all inside the time box. Rendered with
  `.build/release/CaptureComparison --scenario player-status-effects --out
  .goal/showcase/player-status-effects.mp4`; the absolute MP4 path is in the QA
  evidence.
- Replay determinism test of the group still passes byte-identical.
- macOS app builds and launches; `docs/interfaces/hud.md` describes the status
  row.

## Result

- Shipped: player statuses gate movement and casting through the shared
  `StatusSlots.blocks(_:)` table (frozen blocks movement and attack, stunned
  blocks movement only; the same flags creatures read). The player water step
  (`CaveRun`) applies wet(120) and removes burning through
  `StatusSlots.applyWaterContact()`, shared with creatures. The host cast gate
  `HeldInput.shouldAttemptCast(isCasting:attackBlocked:)` is used by the cave
  path in `AppleHost/SimulationWorker.swift`; `SandboxRunner` skips `.cast` and
  `.castWand` while attack is blocked. The HUD draws status lines under the four
  bars (`DisplayListState.playerStatuses`, `HudBar`, catalog scene
  `hud-player-statuses`; picture `build/launch/hud-run1/catalog/hud-player-statuses.png`
  shows "Burning 3" orange, "Wet 2" blue, "Stunned 1"). Showcase scenario
  `player-status-effects`
  (`Sources/SandboxScenarios/Scenarios/PlayerStatusEffects.swift`,
  `durationTicks` 116): burning at tick 8, wet at tick 30 with burning removed,
  stun at tick 41, blocked through tick 100, walking again at tick 101. MP4:
  `/Users/nora/Noirpx-worktrees/player-status-effects/.goal/showcase/player-status-effects.mp4`
  (58 frames, 30 fps).
- Deviation. The goal said "a wet player touching fire loses wet and does not
  start burning on that tick (same expectation as the existing creature test)".
  Implemented: a wet player touching fire starts burning and stays wet, the
  existing creature rule (`Creature.applyDamage`); no creature test removes wet
  on fire. Project owner ruling: the goal's premise was false in code, and
  changing it is a new creature rule (a non-goal). Follow-up goal
  `wet-fire-interaction` is in Planning.
- "Same `StatusTickResult`" is met through the shared `StatusSlots` flags; the
  player has no `StatusTickResult` of its own.
- Timing pin: a status applied during a tick blocks the next D-1 advances (blast
  stun 59, ice freeze 119); applied between ticks it blocks D. Player wet reads
  119 after the contact tick, a creature's reads 120.
- Knockback is untestable on the player and no kick exists (follow-up
  `player-kick`).
- Replay and goldens: `scripts/replay-gate.sh` passed all 8 gated tests,
  `scripts/phased-replay-gate.sh` passed 8 replay tests. No golden digest moved.
  Only the new fingerprint file `Tests/ScenarioFingerprints/player-status-effects.txt`
  was added; no existing fingerprint moved.
- Layout: the wand strip, flask row, sanctuary panel and their touch hit regions
  shift down while a status shows (the status block height is 0 with none).
  Seconds are clamped at 99.
- A cast pressed while frozen is dropped, not queued. A wand cast on the first
  tick after a freeze ends is covered by inference (`playerAttackBlocked` false
  after expiry plus `testStunnedPlayerCanCastWand`), not by its own test; the
  acceptance line of follow-up `player-fluid-actions-gated` closes it.
- The `SimulationWorker` cast gate is verified by `HeldInput` tests, the macOS
  and iOS simulator builds and a grep only; there is no runtime test of the host
  path. `StatusSlots.waterWetTicks` is internal, not public as the spec listed.
  `HudBar`'s `(remainingTicks + 59) / 60` could overflow near `Int.max` (the sim
  keeps statuses at or below `Int32.max`; the display is clamped at 99).
- Frame 22 of the showcase shows a small pink square inside the player; its
  source was not examined. Recorded as unexplained, not as a defect.
- Checks: focused 19 suites, 272 tests passed;
  `NOIRPX_WARNING_GATE=1 scripts/checks.sh <worktree> --quick` exit 0; code
  review APPROVE (opus); tester PASS; QA PASS with unverified dimensions; PO
  ACCEPT with unverified dimensions.
- Unverified: the status row in the running app (only catalog and capture
  renders were seen); iOS touch layout on a device; a physical device; the
  streamed run (statuses are not wired there; follow-up
  `streamed-run-player-statuses`); performance (not measured); the MP4 itself
  (agents cannot play it; frames 10, 22 and 40 were opened; the visual check is
  recorded UNVERIFIED); the full test suite until `merge-goal.sh` runs.
