---
id: host-sim-thread-input
title: Input queue and world swap on the simulation worker
status: inprogress
priority: 7
track: perf
depends: [host-sim-thread-infra]
blocked-by: []
areas: [host]
group: host-sim-thread
---

## Why
With simulation on a worker thread, all input (movement, jump, paint, cast, flask actions, restart/new-run/level-advance) must reach the worker as tick-indexed commands in arrival order. Main thread must never call CaveRun mutating methods directly, or the snapshot handoff would race. This sub-goal adds the command queue and world-swap protocol so the worker is the single simulation owner.

## Scope
Host-side in `AppleHost` (depends on `host-sim-thread-infra`):
- **Command queue**: `ConcurrentBoundedQueue<SimulationCommand>` or locked FIFO on main thread, consumed by worker each tick before `CaveRun.advance`. Commands preserve arrival order; tick-indexed so a command for tick N+1 applies at tick N+1.
- **Input mapping**: Held paint (one cell/tick), held cast, movement/horizontal/jump/heldJump, flask collect/pour/throw — enqueued from main thread to worker in event order.
- **World swap**: Restart/new-run/level-advance/sanctuary exit create a new `CaveRun` on the worker and atomically publish it; worker resets scheduler and publishes a fresh baseline snapshot. Main thread observes via double buffer.
- **No input replay recording**: inputs are not recorded for replay (existing behavior preserved).
- No `SimulationCore` changes.

## Acceptance
- All replay/digest tests pass unchanged (input path is host-only).
- Same seed + same sequence of (tick, input) pairs reproduces identical snapshot digests as main-thread path.
- Restart/new-run/level-advance produce a fresh world on the worker with no visual stutter (publish baseline snapshot immediately).
- Main thread never holds `CaveRun` mutable state; worker is the single owner.

## Result
To be written at delivery.