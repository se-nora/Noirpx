---
id: light-tint-perceptibility-spike
title: Measure which light-tint candidate makes submerged sand look blue
status: inprogress
priority: 1
complexity: 4
track: noita
depends: []
blocked-by: []
areas: [rendering]
group: light-tint-perceptibility
runner: claude
---

## Why

`light-material-tint` delivers a measured but unseen effect: submerged sand has
a B/R gain of x1.099 on the CPU composite and x1.064 in the app, and reads
darker olive-brown by eye (`Goals/Merged/light-translucent-filtering/0.280.0.light-material-tint.md`).
Which of four candidate fixes makes the tint readable, if any does, depends on
numbers nobody has measured, so `light-tint-perceptibility` cannot pick one
(PLAN.md pillar 6, readable atmospheric presentation). This spike measures and
recommends; it ships no lighting change.

## Scope

- A test-only harness (CPU composite, no GPU) in
  `Tests/SandboxScenariosTests/` beside the existing B/R gain test in
  `SandboxShowcaseTests.swift` (`light-through-liquids`). It builds the
  composite of dry sand and submerged sand as the app does
  (`RenderFrameBuilder.make`, `FixturePixels.lightMapFromRenderFrame`,
  `applyLightMap`) and varies the candidate:
  - (a) ambient inside or under a translucent material takes that material's
    tint;
  - (c) a hue shift in the composite instead of a pure multiply;
  - (d) a different ambient level (0.15 app default, 0.5 video, and values
    between);
  - (b) a stronger water T, measured last and only to show how far it would
    have to go; the shipped water T table stays untouched.
- Receivers: sand and rock; submerged depths 5, 11 and 15 cells (the
  `light-through-liquids` pool is 11 deep; the harness builds the other two
  layouts in-test, no new scenario).
- Measure the difference between dry and submerged receivers after matching
  lightness, as CIEDE2000 delta E, and the B/R ratio, per candidate and depth.
  The visibility threshold is delta E 2.3 (one just-noticeable difference);
  the owner may amend it in the result review.
- Record the table in PLAN.md (new section "Light tint perceptibility
  candidates") with a recommendation: the least invasive candidate reaching
  the threshold at 11 cells over sand, or "none reaches it".
- Non-goals: any change to shipped lighting, optics tables or shaders;
  captures of the running app (the parent goal does those).

## Acceptance

- The harness test runs in the default unit tier and prints one row per
  (candidate, receiver, depth) with delta E and B/R; it asserts only that the
  baseline (no candidate) reproduces the merged goal's x1.099 CPU gain within
  0.005.
- PLAN.md holds the table, the threshold, and the recommendation; the
  recommendation names one candidate or "none reaches the threshold at 11
  cells; owner question: may water T exceed R/B 0.75 at 15 cells".
- `git diff` shows changes under `Tests/` and PLAN.md only.
- `swift test -c release --filter <the harness test class>` is the run
  command named in the result.

## Result

A measurement harness, a table and recommendation in PLAN.md ("Light tint
perceptibility candidates") and a comparison page at
`docs/comparisons/light-tint-perceptibility-spike/index.html`. No shipped
lighting, optics or shader change.

Run: `swift test -c release --filter LightTintPerceptibilityTests`. It prints
72 rows. Baseline: `baseline_dE00=1.815; recommend candidate=a setting=column`,
CPU gain 1.0989 (required 1.099 within 0.005). Its other assertions (CIEDE2000
reference pairs, the harness composite equals the shipped path, the method and
integrity checks, row count) check the harness, not the candidates.

The diff goes beyond the acceptance line "`Tests/` and PLAN.md only": it adds
`docs/comparisons/light-tint-perceptibility-spike/`, which the project rule
"Spike comparison pages" (main 81b07ef4) requires. No showcase scenario applies
(tests and docs only).

Not verified: every candidate in the app and on iPhone (CPU gain 1.099 against
1.064 in the app); how readable the hue is at the submerged lightness (L* about
17 against 51); (a) under an opaque roof; motion; whether 2.3 matches what the
eye sees; why dE00 does not always grow with depth; the test's runtime in the
default tier. Of the page's modes, only the first view was rendered.

Light tint spike, finished (tests and docs only, the game is unchanged): sand under water barely changes colour today. It measures 1.8 against a "just noticeable" threshold of 2.3. I measured four fixes on still frames from the CPU stand-in for the renderer, not from the app. Three pass the threshold under 11 cells of water. (a) Tint the dim background light by the water above each cell (5.2). It only changes what lies under water or other see-through material. My pick. (b) Make water absorb more red (3.0 at R/B 0.60 over 15 cells instead of today's 0.75). This changes how water absorbs light in the shipped game. (c) Exaggerate the colour of all light (4.3 at k=2). It changes every coloured light in the game, and at stronger settings also deepens the water and turns the wall next to the pool orange-brown. Raising the background light (d) does not pass. Caveat: by eye none of them makes the sand plainly blue. With (a) it turns a bit more olive and at normal brightness looks almost like today, because sand under water is very dark. The attached pictures show every option, and the full comparison is docs/comparisons/light-tint-perceptibility-spike/index.html. Which should the next goal build: a, b, c, keep today's look (drop the follow-up), or none of these and try something else (say what, or a different threshold)?
