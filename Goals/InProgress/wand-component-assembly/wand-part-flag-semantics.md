---
id: wand-part-flag-semantics
title: Give wand part flags (alwaysCast, manaFree, noSpread, chainCast) behavior in WandController
status: inprogress
priority: 44
complexity: 5
track: noita
depends: [wand-part-types-and-stats]
blocked-by: []
areas: [spell-system]
runner: claude
group: wand-component-assembly
---

## Why

`WandPartFlags` (`alwaysCast`, `manaFree`, `noSpread`, `chainCast`) are carried by `WandPart` but nothing reads them, so a part's flags have no effect on casting. Assembled wands need these modifiers to make part choice matter in the build-craft loop.

## Scope

- Carry the flags of the assembled parts onto the composed wand (a wand-level flag set derived from its parts) without changing the stat composition.
- `WandController` honors each flag deterministically, with no new RNG draws:
  - `alwaysCast`: define and implement the always-cast behavior (which spell, when it fires) and document it.
  - `manaFree`: casts spend no mana.
  - `noSpread`: spread is treated as zero when casting.
  - `chainCast`: define and implement the chained-cast behavior and document it.
- Document the behavior in `docs/interfaces/spells-crafting.md`.
- Out of scope: part loot drops, assembly UI, save codec (their own goals).

## Acceptance

- Each of the four flags changes casting behavior as documented, with a focused test per flag and a test that a wand without the flag is unchanged.
- Same seed and same parts replay to identical casts (determinism test).
- A visible-behavior showcase scenario or a stated reason none fits.
- All tests pass: `swift test --parallel -c release`

## Note from wand-part-loot-drops

Dropped wand parts carry no flags, so in play no part has one yet. This goal or
a follow-up must decide which drops get them.

## Result

A wand assembled from parts now carries the union of their flags, and
`WandController` honors them with no new random draws. The rules are in
`docs/interfaces/spells-crafting.md`, "Wand part flags":

- `manaFree`: every slot costs 0 mana.
- `noSpread`: the wand casts as with spread 0; multicast and divide_by offsets
  stay.
- `alwaysCast`: one free, unmodified firebolt per fired non-modifier spell.
- `chainCast`: one extra spell in the same tick, with no second hop and no
  chaining from a `draw_many` window.

The firebolt as the always-cast spell and the one-hop limit on chaining are the
loop's assumptions, not owner decisions; both can be changed later.

No effect in play yet: dropped parts carry no flags, and this goal gives none to
any drop. `wand-part-flag-drops` takes that over, after `wand-part-save-codec`.

Known limits: neither save codec keeps `Wand.flags` (pinned by tests), and HUD
and panel readouts still show the mana cost and spread that a flagged wand
ignores (`wand-part-flag-display`).

Showcase: scenario `wand-part-flags` (100 ticks),
`/Users/nora/Noirpx-worktrees/wand-part-flag-semantics/.goal/showcase/wand-part-flags.mp4`.
The two firebolts in each group overlap and look like one; tests, not the
picture, prove the firebolt count, free casting and zero spread.

Checks after rebasing onto the boss encounter work (two conflicts in the
scenario model and runner, and the scenario added to the hosted catalog list):

- 190 focused tests (scenario, wand part, fingerprint and boss suites) passed in
  release through `scripts/run-unit-tests.py`.
- Hosted `GameModelSandboxTests` (Debug): 17 passed, 0 failed.

Checks before that rebase:

- Focused suites through `scripts/run-unit-tests.py`: 423 passed, 0 failed.
- `scripts/checks.sh <worktree> --quick`: exit 0; XCTest 4493 passed, 50
  skipped, 0 failed; Swift Testing 65 passed; warning gate 0 warnings in the
  package release build.
- macOS and iOS app builds and the full check set: run by
  `merge-goal.sh --checks full`, which refuses the merge if they fail.

Code review APPROVE, PO ACCEPT. QA skipped: no visual area or path, and review
plus tests give command evidence for every criterion.

Unverified: the app was not launched, nobody played the MP4, no device or
performance measurement, and the balance of the flags is unjudged.
