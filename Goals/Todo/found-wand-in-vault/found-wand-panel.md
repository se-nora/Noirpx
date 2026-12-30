---
id: found-wand-panel
title: See both wands' spells and stats before swapping
status: todo
priority: 44
epic: spells-and-wands
depends: [found-wand-swap]
blocked-by: []
areas: [hud, ui, app-host]
runner: claude
complexity: 4
group: found-wand-in-vault
---

## Why
PLAN.md pillar 2 (wands have stats and slot order) and pillar 6 (readable
presentation). With `found-wand-swap` a player can take a found wand, but stats
such as cast delay and recharge can only be felt after the swap, not compared.

## Scope
- While the ground wand is in reach, the take prompt grows into a panel with the
  spells and stats of both wands: maximum mana, regeneration, cast delay,
  recharge and slot count, labelled held and on the ground.
- Tapping or clicking it still takes. It reads published state only; no rule or
  save change.
- `UICatalog.swift` entries, including wands with every slot filled.
- Non-goals: comparing wands anywhere else (shop, wand editing), new wand stats.

## Acceptance
- [ ] In reach, the panel shows both wands' spells and the five stats, and the
  values match the wands in a test. After a swap the two sides are exchanged.
- [ ] It is not shown out of reach, behind an intact vault wall, or during pause,
  death or the sanctuary.
- [ ] On macOS and in narrow portrait it stays on screen and covers neither the
  character nor the wand, shown by the UI catalog pictures.
- [ ] Take by key, click and tap works as before.
- [ ] A lit capture shows the panel in a run, opened and described.

## Result
Not started.
