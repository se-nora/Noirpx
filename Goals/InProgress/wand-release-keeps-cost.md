---
id: wand-release-keeps-cost
title: Releasing cast keeps spent mana and the wand recharge
status: inprogress
priority: 3
complexity: 3
track: noita
depends: []
blocked-by: []
areas: [spells]
---

## Why

Releasing cast mid-sequence refunds the mana of spells that already fired
(`WandController.cancelCast` refunds `manaReserved`) and resets the wand to
idle, and a release during recharge also resets it to idle. A quick tap
therefore fires a spell for free and skips the recharge, so casting costs
nothing and has no rhythm. The README's host test command also names a test
plan the shared scheme does not use, so it fails as written.

## Scope

- Release during a cast sequence ends it like running out of slots: spent
  mana stays spent and the wand enters its recharge. Release during
  recharge or idle changes nothing.
- Remove `Spell.manaReserved`, which only existed for the refund; the save
  format keeps its byte as a reserved zero so existing saves load.
- Fix the README host test command.
- Non-goals: mana balance, cast delay tuning.

## Acceptance

- [ ] A tap spends the first spell's mana and puts the wand into recharge;
      tapping during recharge does not cast or reset it (tests)
- [ ] Holding still fires the full sequence; save/load round trips pass
- [ ] README host test command runs as written
- [ ] `swift test --parallel -c release` passes; AppleHost tests pass
- [ ] Xcode macOS Debug build succeeds and the app launches
