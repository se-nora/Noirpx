---
id: player-body-temperature
title: The player's body warms and cools with the surroundings
status: todo
priority: 38
complexity: 7
epic: player
depends: [material-thermal-model, streamed-run-player-statuses]
blocked-by: []
areas: [sim-rules, player, streaming, persistence-core, hud]
runner: claude
---

## Why

A wet player who steps on ice is frozen at once for two seconds (`CaveRun.advance`, the
`supportRowHasIce` check). Owner (2026-12-29): that is unrealistic; the player should have a body
temperature that rises and falls with the surroundings. Cold and heat then become something the player
sees coming and can act on. Serves PLAN.md pillars 1 and 5.

## Scope

**Body temperature.** One integer value in thousandths of a degree, starting at 37 °C, stepped once per
tick in one shared type used by the Cave Run and the streamed run (next to `PlayerVitals`). It reads the
cell temperatures of material-thermal-model and never changes them. No random draws. Steps, with first
values kept as named constants in one place:

1. Surroundings `S`, limited to -40...100 °C. Start from the band's ambient temperature `A`. Touched
   cells are the non-empty cells in the body and in the row under the feet; with mean temperature `T`,
   move `S` from `A` towards `T` by `touched / (2 x body width)`, at most fully.
2. Nearby heat: each cell above 200 °C within 4 cells of the body adds 2 °C to `S`, at most 60 °C. Walls
   do not block it.
3. Target: `37 + (S - 20) / 8`; when wet and `S` is below 20, `37 + (S - 20) / 2`. Limited to 20...45 °C.
4. The body moves towards the target with a time constant of 10 seconds.

**Effects.** They replace the wet-on-ice freeze; delete `supportRowHasIce` and `iceFrozenTicks`.

| Body | Effect |
|---|---|
| 40 °C and above | overheated: loses 1 HP per second, cause fire; blocked by the fire immunity perk |
| 38 to 40 °C | sweating: warming is half as fast, with drops running off the player |
| 33 to 38 °C | none |
| below 33 °C | cold: walks 25 % slower |
| below 30 °C | freezing: walks 50 % slower |
| 28 °C and below | frozen solid (the existing `frozen` status) until the witch has warmed herself back to 30 °C |

Owner (2026-12-29): at extreme cold the player freezes solid; the player is a witch and slowly regains
body heat; a very cold witch also walks slower. So while frozen the body ignores the surroundings and
warms by 1 °C per second (first value): frozen for 2 seconds, then free at 30 °C, still at half speed
until it warms further. Cold never holds the player for good.

What this means in play:

| Situation | Target | Result |
|---|---|---|
| dry, temperate cave | 37 °C | nothing |
| dry, Frozen Vault (-5 °C) | 33.9 °C | nothing |
| staying wet on 0 °C ice in a temperate cave | 32 °C | 25 % slower after about 16 seconds, never frozen |
| staying wet in the Frozen Vault | 24.5 °C | frozen after about 13 seconds |
| standing beside a lava pool | up to 44.5 °C | sweating after about 1.5 seconds, overheated after about 9 |

**Sweating** (owner, 2026-12-29: strong nearby heat is welcome; it makes the player sweat and, past a
threshold, slowly costs health). At 38 °C and above, the step towards a warmer target uses twice the
time constant. That cooling is the purpose of the drops: they show only while it applies, are drawn
from published state, and never change the world.

**Visible to the player** (owner, 2027-01-02: a body temperature indicator of the witch in the top right
overlay). Two parts in `HudBar`:

- A readout that is always shown, not only while an effect is active: one right-aligned line directly
  under the four bars, `Body 37°C`, in whole degrees. It is neutral between 33 and 38 °C, turns blue
  below and orange above, and red at 40 °C and above. Everything under it moves down by one line, and the
  cluster does not get wider. It follows the body in the Cave Run and in the streamed run.
- While an effect is active, its name in the status block (`HudBar.statusLines`): Cold, Freezing, Sweating
  or Overheated, without repeating the temperature. Frozen keeps its row.

The HUD reads the value from published state. Add the readout and the states to
`Sources/HUDRender/UICatalog.swift`.

**Saved state.** The value is in both save codecs and in the session digests. Bump the format and rules
versions as `docs/interfaces/save-format.md` asks; no migration code. A new level and the sanctuary set
it to 37 °C, as statuses do not follow the player either.

**Docs.** The "Survival kit" row and the hazard status paragraph in PLAN.md,
`docs/interfaces/cave-world-and-cave-run.md`, `docs/interfaces/character.md`, `docs/interfaces/hud.md`.

**Boundaries with other goals.**
- streamed-run-player-statuses gives the streamed run its status slots; this goal builds on them.
- creature-knockouts-and-freezing keeps the creature rule (wet plus frost or ice). Creatures get no body
  temperature here.
- witch-knockouts-and-severing decides what the frozen witch's body does. This goal only decides when
  `frozen` starts.
- wet-fire-interaction and material-stains-and-coatings decide how long the player is wet. This goal
  only reads `wet`.
- Contact damage and burning from fire and lava stay as they are.

**Out of scope:** clothing or perks against cold, food, breath and shiver visuals, new sounds.

## Acceptance

- Stepping wet onto ice does not freeze the player on that tick or within the next 5 seconds.
- One test per row of the "in play" table gives the stated result; times within 10 %.
- Drying off or leaving the cold brings the body back above 33 °C within 10 seconds in a temperate cave.
- A frozen player's body temperature rises each tick even in the coldest surroundings, and they are
  free within 2 seconds at half walking speed.
- A player held in the cold is frozen, breaks free, and can walk for at least 3 seconds before freezing
  again.
- The body temperature readout is on screen from the first tick of a run, reads `Body 37°C` at rest, and
  changes as the body warms and cools; each color range has a test. It fits beside the other HUD parts on
  the narrowest supported screen, with statuses, flask swatches and boss bar shown.
- Sweating starts at 38 °C and stops below it; drops are drawn only then, and between 38 and 40 °C
  warming takes twice as long.
- Overheating beside lava without touching it costs 1 HP per second; with fire immunity it costs none.
- The Cave Run and the streamed run give the same temperatures for the same cells and inputs.
- Same-seed replay is identical. Saving while freezing and restoring continues with the same digests.
- Positions at the world edge and beside unloaded chunks are safe; unavailable cells count as ambient.
- The step allocates nothing and its cost is measured against the 8 ms p95 tick budget (local Mac
  figures only, not iPhone evidence).
- Showcase: in the Frozen Vault a wet player slows down, reaches lava, warms up and walks normally again,
  with the HUD line visible. A test pins each event inside the time box. Its MP4 path is part of the QA
  evidence.
- `scripts/checks.sh --full` passes.

## Result
