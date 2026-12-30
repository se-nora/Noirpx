---
id: colorblind-treatment-spike
title: Choose how the colorblind modes tell materials apart
status: todo
priority: 40
complexity: 6
epic: interface
depends: []
blocked-by: []
areas: [game-presentation, renderer]
group: colorblind-setting-helps
runner: claude
---

## Why

Settings offers four colorblind modes and none changes the picture. Which
treatment should ship, and how strong, is a matter of looks that the project
owner judges on a comparison page, against pairs that were measured.

## Scope

- Fix the measuring tool. The matrices in
  `Sources/GamePresentation/Colorblind.swift` simulate colour blindness, they do
  not correct it, and they are applied transposed (`simd_float3x3` takes
  columns). Reproduce a published simulation, in linear light. Correct the
  comment that says the shader applies them, and the test in
  `Tests/GamePresentationTests/ColorblindTests.swift` that pins the wrong value.
- A colour distance (CIEDE2000 or OKLab, taking the closest pair of palette
  entries), and a committed Swift table of the material and HUD colour pairs that
  are hard to tell apart under each mode, with a named threshold. One command
  prints every pair's distance per mode and pass or fail.
- Candidates to measure: protanopia and deuteranopia, lava and fire against acid
  and slime, blood against topsoil, wood and volcanic rock, oil against acid,
  sand against acid and slime; tritanopia, water against magic liquid and pitch;
  HUD health against mana, affordable against dimmed shop items, the yellow,
  orange and green map markers. Achromatopsia gets its own short list.
- Gold and crystal share one palette (`MaterialPresentation.swift`), so they look
  alike to everyone. Keep that pair out of the colorblind test and report whether
  it is intended.
- A comparison page at `docs/comparisons/colorblind-treatment-spike/`. For each
  mode: today's picture and at most three treatments (for example a correction
  filter at two strengths, and a filter with a few targeted palette changes), on
  the same scene with the HUD. Each is shown as a player with normal sight sees it
  and as simulated, with the pair table before and after, including pairs that got
  worse. The page says the simulation is a model and that no colorblind person
  has checked it.
- The treatments exist only for the page. No mode changes what the game draws.

## Acceptance

- The simulation matches published reference values for at least six colours per
  type within a stated tolerance, and greys stay grey (channel spread at most
  1/255).
- The command prints the table; a test fails when a listed colour no longer exists
  where the table took it from.
- The page meets AGENTS.md "Spike comparison pages", `overview*.png` included, and
  `scripts/render-page.sh` (the loop skill's script) reports `PAGE OK`, with its
  `page.png` looked at.
- For each treatment the page states how many listed pairs reach the threshold and
  which unlisted pairs fell below it. If no treatment passes, it says so plainly.
- No shipping pixel, golden or fingerprint changes.
- `## Result` names the page, states what was not verified, recommends an option,
  and ends with one plain-words question: which set of treatments should ship,
  including none. Whether to remove Achromatopsia is asked separately and later,
  and only if it misses its list.

## Result
