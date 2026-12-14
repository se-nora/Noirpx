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

Written at delivery.
