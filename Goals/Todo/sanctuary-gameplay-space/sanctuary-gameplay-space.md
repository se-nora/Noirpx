---
id: sanctuary-gameplay-space
title: Sanctuary is a walkable room with heal, shop, wand and perk stations
status: todo
priority: 22
complexity: 8
epic: run
depends: [sanctuary-perk-choice, sanctuary-shop-mix, sanctuary-shop-reroll, sanctuary-run-save, wand-sanctuary-assemble-ui, player-status-effect-slots, boss-arena-daily-seeds]
blocked-by: []
areas: [app-host, ui, hud, sim-rules, worldgen]
group: sanctuary-gameplay-space
runner: claude
refinement-costs: 0.64
refinement-costs-general-purpose: 0.63
refinement-costs-manager: 0.01
---

## Why

The sanctuary is the pause between levels where a run's build changes: heal,
spend gold, edit the wand, take a perk. Today it is a menu over a frozen room:
`SanctuaryWorldGenerator` builds a room, but while `SanctuaryState` is
`.inSanctuary` the character cannot move, cast or dig, healing happens instantly
on entry, and everything is one panel. A place the player walks through, with a
station for each service, makes the sanctuary part of the world instead of an
interruption of it, lets the player test a new wand before descending, and gives
each service its own moment. The three sub-goals deliver the services (perk
choice, shop mix, reroll); this goal turns them into a space.

## Scope

Systems: `Sources/SimulationCore/World/SanctuaryWorldGenerator.swift`,
`Sources/SimulationCore/Session/` (`SanctuaryState`, `CaveRun` sanctuary
stepping and stations), `AppleHost/SimulationWorker.swift`,
`AppleHost/GameModel.swift`, `Sources/GamePresentation/` (sanctuary panels,
interaction prompt), `Sources/HUDRender/UICatalog.swift`,
`docs/interfaces/hud.md`, PLAN.md sanctuary section.

1. **Room.** `SanctuaryWorldGenerator` stamps a room large enough for four
   stations on a flat floor with indestructible walls: heal pedestal, shop
   stand, wand bench, perk altar, and an exit at the far side from the spawn.
   Station positions are part of the generated world and deterministic per seed
   and level. The room is a self-contained piece that can be written into any
   world at any position, so the continuous world can reuse it.
2. **Walking.** In the sanctuary the character moves, jumps and levitates
   normally. Wand fire works; the room's walls, floor and stations cannot be
   destroyed, moved or covered permanently (cells written inside the room by
   spells or the flask are cleared when the player leaves).
3. **Safer, not immune.** No creature, nest or hazard spawns in the room, but
   damage and death work there as anywhere else, so what the player brings in
   (her own blasts, fire, spilled acid) can hurt her (`PLAN.md`, "Protected areas
   are safer, not absolutely safe").
4. **Stations.** Each station has an interaction radius. Inside it the HUD shows
   a prompt and the interact input opens that station's panel:
   - heal pedestal: health rises to maximum over 180 ticks while the player
     stays in the radius, and all player statuses are cleared when it
     completes; entering the sanctuary no longer heals by itself;
   - shop stand: the shop panel with buy and reroll;
   - wand bench: wand edit and the assemble panel of
     `wand-sanctuary-assemble-ui`;
   - perk altar: the free perk choice.
   The single sanctuary panel of `level-complete-transition-wiring` is split
   into these per-station panels; no service is reachable without standing at
   its station.
5. **Exit.** Walking into the exit leaves the sanctuary (`exitSanctuary`); the
   panel's "Continue" button is removed in the same cutover.
6. **State.** Station progress (heal done, perk taken, reroll used) lives in
   `SanctuaryState`. Panel open or closed is host UI state, not simulation
   state.
7. **Save.** A run saved in the sanctuary restores the player position, heal
   progress, perk choice, shop offers and reroll state.
8. **Docs.** PLAN.md and `docs/interfaces/hud.md` describe the walkable
   sanctuary, the stations and the tags.

Non-goals:
- Placing sanctuaries inside one continuous world (Todo
  `world-continuous-descent`); that goal keeps this room, its stations and their
  rules when it moves the room in-world.
- A shopkeeper creature, dialogue, or stealing.
- New perks, wand parts, shop categories.
- Camera lock to room bounds beyond what the camera already does for a small
  world.

Assumptions:
- The sanctuary stays a separate world reached through `nextLevel`, as
  `sanctuary-run-save` also assumes.
- Heal takes 180 ticks and needs the player to stay at the pedestal; leaving
  pauses it.
- Wand fire is allowed in the room so a bought wand can be tried, at the
  player's own risk. The room's own cells cannot be changed.

## Acceptance

- SimulationCore test: the room written at a non-zero offset into a larger
  world has the same cells and station positions, shifted by that offset.
- `swift test` green; sub-goal tests pass unmodified except where a panel moved
  to a station.
- SimulationCore test: the generated room contains the four stations and the
  exit at distinct positions reachable on foot from the spawn (path over the
  floor with no blocking cell), for the five daily seeds
  (`DailyWorld.seeds`), each on another level.
- SimulationCore test: scripted input walks the player from spawn to the heal
  pedestal; health reaches maximum exactly 180 ticks after entering the radius
  and statuses are empty; health does not change before the player reaches it.
- SimulationCore test: shop purchase, reroll and perk pick are refused with a
  typed result when the player is outside the station radius and succeed
  inside.
- SimulationCore test: after 600 ticks of wand fire at walls, floor and
  stations, every wall, floor and station cell equals the generated room.
- SimulationCore test: the player's own blast and a spilled acid cell each cost
  her in the room the same health as in a cave.
- SimulationCore test: no creature exists in the sanctuary at any tick of a
  1000-tick stay.
- SimulationCore test: walking into the exit yields the next level with perks,
  wand, gold and flask preserved.
- Save round trip: a run saved mid-heal with a taken perk, one bought offer and
  a used reroll restores equal `SanctuaryState` and player position; replaying
  the same inputs after restore and on an unsaved control gives identical state
  hashes.
- GamePresentation tests: the prompt appears only inside a station radius; each
  station opens only its own panel.
- `HUDRender --catalog <dir>` writes one picture per station panel plus the
  prompt; macOS Release `--headless` screenshots show the room, each station
  panel and the next level after the exit. Paths in the QA evidence.
- `grep` shows no remaining "Continue" sanctuary tag handler and no instant
  heal in `enterSanctuary`.
- macOS app builds and launches; the launched game is closed afterwards.
- Showcase scenario: the sandbox runs one authored world without level
  transitions, so it cannot enter a sanctuary; `## Result` says so and cites the
  headless screenshots. If the sandbox has gained a way to start in a sanctuary
  by then, add scenario `sanctuary-visit` (walk, heal, buy, pick perk, exit)
  with its time box justified by the measured events.

## Result
