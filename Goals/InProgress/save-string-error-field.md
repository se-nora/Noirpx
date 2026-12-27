---
id: save-string-error-field
title: Name the right field when a run save holds a non-UTF-8 string
status: inprogress
priority: 20
complexity: 2
track: noita
depends: [wand-part-save-codec]
blocked-by: []
areas: [persistence-core]
runner: claude
---

## Why

`payloadString()` in `SaveCodec.decodeRun`
(`Sources/SimulationCore/Persistence/SaveCodec.swift`) reports every non-UTF-8
string as `.coursePosition`. A damaged wand part id is rejected, but the error
points at the wrong field.

## Scope

- Each string read in the run save decoder reports its own field.
- No save format or `rulesVersion` change.

## Acceptance

- A non-UTF-8 part id is rejected with an error that names `.wandPartId`, and
  `testPartIdThatIsNotUTF8IsRejected` pins it.
- Every other string read through the same helper reports its own field, each
  pinned by a test.
- Valid saves decode as before: the save fixture constants are unchanged.

## Result

A run save that holds a non-UTF-8 string is now rejected with an error naming
the field that holds it, instead of `.coursePosition`. `payloadString` takes the
field as a required argument, `SaveField` has five new cases, and every read is
pinned by a test that fails against the previous codec. The save format,
`rulesVersion` and the fixture constants are unchanged.

QA skipped: the only area is `persistence-core`, no app, presentation or Metal
file changed, and code review plus test evidence cover every criterion. No
showcase scenario or visual check: only the field named in a load error changes.

Unverified: app launch.
