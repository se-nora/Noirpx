---
id: run-modifiers-summary
title: Show active modifiers in death summary
status: inprogress
priority: 3
track: noita
depends: [run-modifiers-core]
blocked-by: []
areas: [ui, gameplay]
group: seed-entry-run-customization
---

## Why

The death summary should tell the player which modifiers were active for the run, so the run outcome is interpretable (e.g. died on hardcore with health=1).

## Scope

**Changes:**
- `Sources/GamePresentation/HUDLayout.swift` (`summaryLines`): append active modifier names to the death summary lines.
- `DisplayListState`: expose current modifier config from `SnapshotBundle` session state (or derive from CaveRun).
- HUDRender: pass modifier config into DisplayListState.

**Non-goals:**
- Modifier-specific summary styling beyond text labels

## Acceptance

- [ ] Death summary lists active modifiers (e.g. "Modifiers: hardcore, pacifist")
- [ ] Summary shows "none" when no modifiers active
- [ ] `swift test --parallel -c release` passes
- [ ] Xcode macOS Debug build succeeds
