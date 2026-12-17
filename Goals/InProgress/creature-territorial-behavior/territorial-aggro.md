---
id: territorial-aggro
title: Aggro radius chase when player enters territory
status: inprogress
priority: 25
complexity: 4
track: noita
depends: [territory-component]
blocked-by: []
areas: [creature-ai, entities]
runner: claude
group: creature-territorial-behavior
---

## Why

Creatures defend their territory by chasing the player when they enter it, creating emergent defense behavior without a faction system.

## Scope

- Aggro radius: creature chases player when player is inside creature's territory radius
- Uses existing `detectionRadius` / `loseInterestRadius` from `CreatureSpecies` for the chase distance
- When player leaves territory, creature returns to patrol (or idle/wander)
- Integrated into `Creature.advance()` state machine via `updateState`
- Reads published snapshot; never mutates terrain

Out of scope: infighting between creatures (see creature-factions-and-packs), full faction system.

## Acceptance

- [ ] Creature chases player when player enters its territory radius
- [ ] Creature returns to patrol/idle when player leaves territory
- [ ] No chase outside territory (uses existing detection radius as fallback)
- [ ] Deterministic: same seed + inputs = identical aggro behavior
- [ ] `swift test --parallel -c release` passes for new tests
- [ ] Xcode macOS Debug build succeeds

## Result

Members of a streamed territory now chase the player from any distance while
the player's cell is inside the territory (`distance <= detectionRadius ||
playerInTerritory`). A chaser gives up only when it is beyond
`loseInterestRadius` and the player is outside the territory, so the existing
60-tick wander and idle timing applies once the player leaves, and outside a
territory behavior is unchanged. Turrets, non-members and Cave Run are
unchanged. The streamed creature digest now folds the territory memberships:
the golden streamed digest moved from 0x3c6706414c7745df to 0x1a557ff4eeabb9ed
(the old value passes with the fold removed, so the move comes from the fold
alone) and seven streamed scenario fingerprints changed; no Cave Run
fingerprint changed. `docs/interfaces/world-streaming.md` describes the rule,
the digest and the golden.

Showcase: scenario `streamed-territory-aggro` (seed 337, 80 ticks, a scuttler
member chases from tick 1 at a gap of 57 cells, beyond its detection radius of
35, and closes to 37 by tick 80), with a time-box test. MP4:
`.goal/showcase/streamed-territory-aggro.mp4` in the worktree. The
`showcase-videos.sh` cap of 3 skipped the scenario, so it was rendered with
`CaptureComparison --scenario` directly.

Checks: SimulationCoreTests release 2099 passed; `scripts/checks.sh --quick`
exit 0 (xctest 3358 passed, 47 skipped; swift-testing 32 passed); macOS Debug
and Release builds succeeded with only the baselined AppIntents warning. Code
review APPROVE, QA PASS, PO ACCEPT.

Unverified:
- A direct Debug app launch with `--muted` was denied by the permission system;
  only a headless Release launch and stop was done, and its mute state was not
  observed.
- Aggro in real time in the interactive app; only MP4 stills were inspected.
- Which of the seven streamed fingerprints moved from the digest fold and which
  from behavior; each scenario's own test still passes.
- Performance of the 192x192 aggro range, including burrower members digging
  toward a far player; filed as `territorial-aggro-cost-measure`.
- iPhone behavior and performance.
- Gameplay feel of a territory-wide aggro range.
