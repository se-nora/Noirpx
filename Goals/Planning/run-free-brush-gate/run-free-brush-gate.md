---
id: run-free-brush-gate
title: A real run has no free paint, erase or explosion brush
status: planning
priority: 24
track: noita
depends: []
blocked-by: []
areas: [app-host, game-presentation, hud, tooling, tests-infra]
runner: claude
complexity: 6
group: run-free-brush-gate
refinement-costs: 3.99
refinement-costs-architect: 1.64
refinement-costs-manager: 2.00
refinement-costs-po: 0.35
---

## Why
PLAN.md pillar 5 (player survival kit): in Cave Run and the Streamed Run, the mouse
brush paints materials, erases rock and sets off explosions anywhere on screen with no
reach, cost or limit (`GameModel.paintStroke` in `AppleHost/GameModel.swift`, the held
brush in `AppleHost/SimulationWorker.swift`, the picker in
`Sources/GamePresentation/InGameComponents.swift`).

## Owner question (this goal waits for it)
The project owner, 2026-12-30: "the brush is a dev tool for me to test various things, it
will not end up in the end-game game mode, all materials should be drawable always from
this brush tool". So the finished game has no brush, and until then nothing limits what it
paints, gold included (`brush-offers-every-material`). Open is only when it leaves the
runs that players get:
- A: now. It works only with the developer launch switch `--free-brush`; the material list
  stays for choosing crafting ingredients. Hand digging has no key yet
  (`character-dig-input`, Cave Run only), so until then rock is cleared by spells and
  bombs.
- B (recommended): later. The brush stays on in every run, with no switch, while the game
  is in development. This goal is then dropped, and removing the brush becomes a goal when
  the end-game mode is built.

## Scope (answer A)
Refine the rest of this section into Todo once the answer is in.
- One host policy on `GameModel`, applied at `paintStroke` and to the held-input snapshot
  after `inputAdapter.tick` and before `writeInput`, so it survives
  `keyboard-mouse-held-input`. It gates the free-brush source only, so flask painting can
  use the same button. `SimulationCore` paint calls and worker paint commands do not
  change. Sandbox playback is unchanged.
- The switch: launch argument `--free-brush`, shaped like `--craft-anywhere`
  (`GameModel.swift`, `AppleHost/HostView.swift`, default off in the app and headless).
  It changes the policy and starts no run. It is not a player setting.
- Headless: `HeadlessOptions.parse` rejects unknown arguments, and the `goto` command of
  `scripts/noirpx-headless` and `HeadlessStateRouteTests` accept only one route argument
  today. All three need to take the switch.
- With the switch off the picker appears only where crafting is allowed
  (`GameModel.isCraftingAllowed`), without Erase and Explosion.
- Turn the switch on where runs are painted: headless routes `died`, `explosion-brush`,
  `streamed-map`, `streamed-map-local`, `material-picker`, `brush-outline`;
  `scripts/footprint-run.py`; hosted tests that paint through `GameModel`. Grep again,
  this list may be incomplete.
- Update the goals that assume the free brush works in runs:
  `character-paint-input-macos` (free brush only with the switch on, flask by default),
  `character-paint-input-ios` (picker offers flask materials only unless the switch is
  on), `headless-witch-blast-route` (its route needs the switch).
- Non-goals: flask paint input, dig and spell balance, replays, removing the brush code.

## Acceptance
These hold under answer A.
- [ ] With the switch off, click, drag, held input and iOS world touch change no cell in
      either run kind, with a material and with Erase; Explosion also costs no HP.
- [ ] With the switch on, the existing brush tests pass.
- [ ] With the switch off, the picker shows only where crafting is allowed, offers no
      Erase or Explosion, and a recipe can still be crafted.
- [ ] Every headless route listed above still reaches its state with the switch on.
- [ ] `docs/interfaces/host-and-input.md`, `docs/interfaces/hud.md`, the README and
      PLAN.md say where the brush works and name the switch.
- [ ] No sandbox showcase scenario fits a host-only gate; `## Result` says so.

## Result
Written at delivery.
