---
id: pickup-save-state
title: Persist live pickups across save and resume
status: inprogress
priority: 44
complexity: 4
track: noita
depends: [creature-corpse-loot-carry]
blocked-by: []
areas: [entities, persistence-core]
runner: claude
---

## Why
Loot lying in the world disappears when a run is saved and resumed, so quitting
right after a kill destroys the reward. Persistent world state is part of the
Noita-like contract; corpse cells already survive a save, but the pickups next
to them do not.

## Scope
Save CaveRun.pickups (id, drop, position, remainingTicks) and nextPickupId in
the run save, and restore them on resume. Bump SaveCodec.rulesVersion by one
and follow the codec's existing version policy for older saves. Validate on
load and fail closed: unknown drop kind, flask fill not collectible, position
outside world bounds, remainingTicks outside 1...PickupEntity.lifetimeTicks,
duplicate ids, more than CaveRun.maxLivePickups, or an id >= nextPickupId are
explicit SaveErrors. Update save-format.md, cave-world-and-cave-run.md, and the
PLAN.md open-decisions note that pickups are session-only. Out of scope:
carriedFlask persistence (restored from the species today, which is enough
until creatures can use up their flasks), corpse decay, the save UI.
No visible change, so no showcase; say so in the Result.

## Acceptance
- A run saved with 3 live pickups (gold and flask) resumes with the same ids,
  drops, positions, remainingTicks and nextPickupId.
- From that save, the resumed run and an unsaved control run produce the same
  sessionDigest, pickups and runGold on every tick for 300 ticks.
- Each invalid-pickup case listed in Scope has a test that expects its specific
  SaveError.
- carriedFlask stays derived on restore, pinned by a round-trip test: a living
  healmender saved and restored still carries its species' flask; one killed
  before the save restores with nil and drops no second flask after resume.
- `grep -rn 'rulesVersion = 17' Sources Tests` is empty after the bump.
- scripts/checks.sh --quick passes.

## Result
Run saves carry every live pickup (id, drop, position, remainingTicks) in id
order plus nextPickupId; restore validates them and puts them back, so saved
pickups behave as in an unsaved run. SaveCodec.rulesVersion is 23; older saves,
Beacon Run v1 included, are rejected without migration.

Unverified: no device run and no iOS app build. In the macOS app, a seed 42 run
was saved to slot 1 and resumed through Continue (headless, same position, no
error), but it held no pickups; pickups surviving a resume in the app are
covered only by PickupSaveTests, since no headless route produces a drop. The
visual check is recorded UNVERIFIED.

No showcase scenario: this pass changes only save and restore data. Pickup
spawn, fall, collection, expiry and rendering are unchanged, so a scenario would
show nothing new. Coverage comes from PickupSaveTests.
