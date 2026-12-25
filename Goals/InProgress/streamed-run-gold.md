---
id: streamed-run-gold
title: Gold in the streamed run
status: inprogress
priority: 18
complexity: 6
runner: claude
track: noita
depends: [world-continuous-descent]
blocked-by: []
areas: [sim-rules, persistence-core, hud]
---

## Why
The one continuous world (world-continuous-descent) has sanctuaries but no gold, so a streamed run has nothing to collect or spend. Cave Run has both.

## Scope
Gold pickups and kill drops in the streamed run under Cave Run's rules, shown in the HUD and the death summary, saved with the run. Gold is kept across sanctuaries and save/load. The shop is a separate goal (streamed-sanctuary-shop).

## Acceptance
- A test shows gold from pickups and kills counted under Cave Run rules in a streamed run.
- The HUD shows gold and the death summary includes it.
- Gold is equal after save and load; the streamed save format version is bumped, older saves are refused, and docs/interfaces/save-format.md says so.

## Result

The streamed run now has gold: pickups and kill drops under Cave Run's rules, `Gold N` in the HUD and death summary, saved with the run and kept across sanctuaries. The streamed save format goes from version 6 to 7, so existing version 6 streamed saves can no longer be loaded. Showcase scenario: `streamed-gold-pickup`. Delivery runs the full checks (AppleHostTests, iOS and warning-gated app builds) and refuses the merge if they fail.

Player-visible limits:
- A reload brings killed creatures back and kills now pay, so gold can be farmed by saving and reloading (`streamed-killed-record-save` closes this).
- Gold painted with the brush pays like natural gold, which is intended while painting is available.

Not verified:
- No gold was collected, and no total above 0 was seen, in the running app (including a kill drop, and Save & Quit then Continue with gold). The evidence is tests, HUD catalog renders and the sandbox showcase video. Painting gold was not possible because no tried start had gold in view, and the brush only offers discovered materials.
- The death in the running app was a fall through the `streamed-died` route (`Gold 0`), not painted lava or acid, and eight Explosion-brush blasts did not kill. The painted-lava death is covered by `testStreamedDeathShowsDeathScreenWithStreamedDepthAndCause`.
- Nothing was checked on an iPhone (phone layout seen only in catalog renders), and the per-tick cost was not measured.

Follow-ups:
- `streamed-save-checksum` still says version 5 to 6. It must now bump 7 to 8, refuse version 7, and raise the size limits from 278,727,028.
- Raise `streamed-killed-record-save` and make `streamed-sanctuary-shop` depend on it, so farmed gold cannot buy offers.
- The checksum, killed-record, kill-count and shop goals may each change the save format: run them one after another, taking the version number from `main`.
- Worth adding: a headless route that reaches a streamed run with gold, saves, continues and dies.
- `streamed-run-kill-count` was added to Planning.
- AppleHost files changed although this goal's areas omit app-host.
