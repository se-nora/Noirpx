---
id: snapshot-ui-requests
title: Add a UI request channel to InputSnapshot
status: planning
priority: 46
complexity: 6
track: platform
depends: [keyboard-mouse-adapter]
blocked-by: []
areas: [input-adapters]
runner: claude
---

## Why

`InputAction` cases such as pause, map, inventory, material picker, debug and
the material shortcuts have no field in `InputSnapshot`, so
`KeyboardMouseAdapter` leaves them unmapped. A host cannot route these keys
through the adapter until the contract can carry them.

## Scope

- Extend the `InputSnapshot` contract with a channel for one-shot UI requests
  (pause, map, inventory, picker, debug, material shortcut). This is a contract
  change: it needs a contract review and a fixed-tick, Codable-stable shape.
- `KeyboardMouseAdapter` fills the channel from the bindings it already reads.
- Every existing adapter and consumer is updated in the same change.
- Out of scope: the host reacting to the requests.

## Acceptance

- A bound pause, map, inventory, picker, debug or material-shortcut key yields
  exactly one request on the tick of its press, none while held.
- The snapshot round-trips through Codable and replays deterministically.
- Existing InputAdapters tests stay green.

## Result

Written at delivery.
