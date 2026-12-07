---
id: save-slot-card-preview
title: Health and wand preview on save slot cards
status: inprogress
priority: 11
complexity: 4
track: noita
depends: [save-slots-ui-title, save-slots-ui-pause]
blocked-by: []
areas: [persistence-core, persistence-io, app-host, ui]
group: run-save-resume
runner: claude
---

## Why

The player should recognise a saved run by its health and wand, not only by seed and depth. `run-save-resume` promises this preview, but `SaveSlotMetadata` does not store it.

## Scope

**In scope:**
- Add health, max health and a short active-wand summary to `SaveSlotMetadata` as optional fields, filled by `SaveSlotMetadataExtraction`.
- Sidecars written without these fields still decode, list and load.
- Show the preview on the shared slot card, so both the title (load) and pause (save) pickers get it.

**Out of scope:**
- The save payload format, digests and replay goldens
- Wand icons or new art
- Any other change to the pickers

## Acceptance

- [ ] A new save's sidecar holds health, max health and the active wand summary (test)
- [ ] A sidecar fixture without the new fields is reported occupied, loads, and shows a blank preview (test)
- [ ] Card layout test shows health and wand summary in both picker modes, without overlapping the other fields at the smallest supported size
- [ ] `scripts/checks.sh <worktree> --full` passes (Release tests and macOS Debug build)

## Result

Each occupied save-slot card and the overwrite dialog show a fifth line with
health and the active wand (`HP 73/100  Firebolt +2`: the first spell in slot
order plus `+N` others, or `No spells`). The values come from three new optional
sidecar fields (`health`, `maxHealth`, `wandSummary`) filled from the live
`CaveRun` at save time. A sidecar without them still lists as occupied, loads and
leaves the row blank; a field of the wrong JSON type reports the slot corrupted.
A too-wide line shortens only the spell name. Cards are one height (five 12 px
rows). VoiceOver reads the same facts. Save payload, digests and replay goldens
are unchanged.

No showcase scenario: this changes a menu card, and sandbox scenarios render the
world.

Unverified: iPhone layout and VoiceOver speech; portrait, stacked and shortened
lines are covered by tests, not captured; live values seen only at 100/100; the
live legacy load used a current save with the keys removed. Known limit from this
change: on the unlisted 480x270 canvas the save-mode Close button ends 3 px below
the canvas (tracked in `slot-picker-visual-polish`).
