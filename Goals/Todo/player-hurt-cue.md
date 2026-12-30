---
id: player-hurt-cue
title: The screen shows when the witch is being hurt
status: todo
priority: 31
complexity: 5
track: noita
depends: []
blocked-by: []
areas: [game-presentation, hud, app-host, capture-tools]
runner: claude
refinement-costs: 7.05
refinement-costs-architect: 3.16
refinement-costs-manager: 3.89
---

## Why

When the witch loses health, the only signs are the health bar and, in a Cave
Run, a sound. Creatures flash when hit; the witch does not. A player watching
the fight misses fire, acid or lava eating their health, and with the sound off,
or in a Streamed Run, which is silent in play, there is no cue near the action.
PLAN.md pillars 5 (player survival kit) and 6 (readable presentation).

## Scope

No visual cue for the witch's damage exists: `playerHurt` reaches only audio, and
the only flashes are the creature, boss and blast flashes.

Cue:

- A deep crimson tint (about rgb(190, 0, 20)) in a band along the four canvas
  edges: at most alpha 96/255 at the outer edge, falling to 0 across one twelfth
  of the shorter canvas side. It ignores safe-area insets and has no hit region.
  The rasterizer has no gradient; nested rings that do not overlap are enough.
- It holds full strength for 36 ticks after the last health drop, then fades over
  18, so it is gone 54 ticks (0.9 s) after that drop. A new drop restores full
  strength without stacking. Strength does not scale with damage. The longest
  gap between drops of a continuous source is 31 ticks (fire contact), so fire,
  burning, poison, lava, acid and repeated bites read as one steady cue.
- Time is simulation ticks, so pause freezes the cue under the pause scrim.
- Under reduced motion (`DisplayListState.reducedMotion`) it is at full strength
  for the hold, then off, with no fade.
- Color, alpha and band width are named constants to confirm on pictures. The
  hold stays above 31 ticks.

Trigger, from published snapshots only (`health`, `maxHealth`, `tick`,
`runGeneration`, outcome), in Cave Run and Streamed Run:

- A cue starts when, against the last observed bundle, the run generation and
  maximum health are equal, the tick is not lower, the run is still being played
  and health is lower. Skipped ticks therefore do not lose a hit.
- Otherwise the bundle is only a new baseline, so the first bundle, healing, a
  new run, a level change, a save load and a perk that lowers maximum health show
  nothing. A generation change or a backwards tick (Cave Run sanctuary entry)
  also clears a cue in progress.
- A hit healed back between two observed bundles, or in the same step as a
  maximum-health change, shows no cue. Accepted.

Where it lives:

- A small pure tracker value type and a HUD display-list component in
  `Sources/GamePresentation/`, not a renderer or shader pass. The component is
  the first child of `GameUI.standard`, so every meter, panel and scrim draws
  over it.
- `GameModel` owns the tracker and feeds it in `update`, after the early returns
  for pending runs, empty bundles and sandbox. `displayState` only reads the
  strength, computed from the tick the tracker observed: hit testing and
  accessibility call that getter too, and the front buffer may move between
  reads.
- The cue is drawn only in the in-game HUD: not on menus, in sandbox playback or
  after the run ends (a dead Streamed Run stops publishing, so it would stay on
  the death screen).
- `CaptureComparison` cannot show it today: the scenario readout adds only the
  HUD bar, passes no health for streamed runs and builds no cave state without a
  status. Extend it (`Sources/CaptureComparison/ScenarioRender.swift`) so the
  showcase videos show the cue. Prefer updating an existing scenario with hazard
  damage in each run kind over adding one.
- `docs/interfaces/hud.md` states the trigger rule, constants and reduced-motion
  behaviour, and that the cue stays translucent under High Contrast
  (`hud-high-contrast`, which makes panel fills opaque, must exempt it).

Out of scope: a flash or flinch on the witch sprite, damage numbers or
direction, knockback (`player-knockback`), camera shake (`camera-shake-visible`),
creature flashes (`creature-hit-flash-fades`), status icons
(`streamed-run-player-statuses`), sounds (`streamed-run-sound-effects`), the
rest of reduced motion (`reduced-motion-takes-effect`), any change under
`Sources/SimulationCore`.

## Acceptance

- [ ] Tracker tests: one drop gives full strength on the update that observes
      it, stays full through tick +36 and is zero from tick +54.
- [ ] Tracker tests: drops every 31 ticks, and on consecutive ticks, hold full
      strength on every tick and never exceed the cap.
- [ ] Tracker tests: a drop across skipped ticks triggers; a first bundle, a
      heal, a generation change, a backwards tick and a changed maximum health do
      not.
- [ ] Tracker test: under reduced motion the strength is only ever full or zero.
- [ ] Component tests: outer alpha at most 96/255 and falling inward, no pixel
      changed outside the band, nothing drawn at zero strength, on menus, in
      sandbox playback or after the run ends, no hit region, and the same health
      bar fill pixels with and without the cue.
- [ ] Hosted `GameModel` test: one health drop sets the state field after one
      `update` for a Cave Run bundle pair and for a Streamed Run pair; loading a
      low-health save does not.
- [ ] UI catalog entries show the cue on Mac (Cave Run and Streamed Run) and on
      phone portrait with insets, with a clear centre and a legible health bar
      and health text. Existing catalog pictures are byte-identical.
- [ ] Pictures of the cue over lava and over a light background are opened and
      described.
- [ ] `CaptureComparison --scenario <id> --frames ...` gives stills before,
      during and after the cue for one Cave Run and one Streamed Run scenario,
      with the hazard damage inside the time box.
- [ ] A headless state route (`scripts/headless-states/`, listed in
      `docs/game-states.md`) captures the cue in the real app while it is still
      shown.
- [ ] Nothing under `Sources/SimulationCore` changes, digest tests pass
      unmodified and no existing scenario fingerprint changes.
