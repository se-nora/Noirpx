---
id: player-harm-step
title: One place decides how the player is hurt
status: todo
priority: 20
complexity: 7
epic: player
depends: []
blocked-by: []
areas: [sim-rules, streaming]
runner: claude
---

## Why

`PlayerVitals` already holds the player's health arithmetic for both kinds of
run. The step around it is still written out in each run: which hits count, what
blocks them, how large a blast's damage is, which statuses follow, and in what
order. `CaveRun` has all of it, `StreamedRun` has part of it, and the blast
formula exists twice. A new harm rule has to be added in both places or goes
missing in one, and it can only be tested by building a world.

The project owner settled the decisions below. Nothing changes in play.

## Scope

### 1. The module

`PlayerVitals` (`Sources/SimulationCore/Session/PlayerVitals.swift`) grows into
the one place for player harm. It also holds the player's statuses
(`StatusSlots`, today `CaveRun.playerStatuses`). It keeps knowing nothing about
worlds, audio, clocks or perks. A run calls two steps:

- **What hit her:** the tick's bite and shot damage, its blasts and the body's
  position. The step decides which blasts reach the body, their damage (6 HP per
  cell of radius, at most 45 each), what is blocked, and the blast stun. Order:
  bites, blasts, shots, then the stun if she survived.
- **What she stands in:** the materials at the body and under it (read through a
  closure the run passes) and the landing. Order: contact damage, the statuses
  from fire, lava and acid, water, ice, then the status countdown with burning
  and poison damage, then the fall.

They are two steps because both runs move and collect pickups between them, and
that order stays. Death ends a step at once, as today.

Single sources that only one run has (falling ice, boss shots) keep using
`damage`, and the fall limit keeps using `kill`. Exact names and signatures are
the implementer's choice.

### 2. What a run passes in

One small value says what differs for this player: immune to fire, to
explosions, to bites, and the damage scale. The module makes every immunity
check itself; no run checks one before calling.

- `CaveRun` derives the value from its perks each time it needs it. It is not
  stored or saved.
- `StreamedRun` passes the neutral value until `streamed-perks-core` lands.
- Fire immunity blocks fire, lava and acid contact and burning damage, and the
  statuses they give. It does not block poison damage, water or ice. Explosion
  immunity blocks blast damage and the stun. Bite immunity blocks bite damage;
  the bite still happens.

### 3. The runs

- `CaveRun.advanceCreatures` and `CaveRun.advance` call the two steps. The status
  rules, the immunity checks and the blast formula leave `CaveRun`.
- `StreamedRun.advance` calls the same steps. It still passes only the blasts it
  counts today (`streamed-run-harm-rules` changes that).
- A streamed run does not gain statuses yet, because its save cannot hold them.
  One clearly named switch on the call says so. `streamed-run-player-statuses`
  deletes the switch.
- Status and blast constants move with the rules. Delete the old `CaveRun`
  spellings and update their users; leave no forwarding copies.
- Hurt and death sounds stay in `CaveRun.changeVitals`, which wraps the calls.

### 4. Tests

- Each harm rule is tested on the module directly, without a world.
- Each run keeps one wiring test per source: bite, blast, shot, material contact
  and landing, plus falling ice, boss shot and fall limit for Cave Run.
- Delete a world-building test once a direct test covers the same rule. Do not
  keep both. Tests of what a status does to movement, casts, saves, digests and
  the HUD stay.
- Add no production code that only tests call.

### 5. Docs

`docs/interfaces/cave-world-and-cave-run.md` ("Health and damage") and
`docs/interfaces/world-streaming.md` ("Player damage") describe the module once
and link to it. If `docs/GLOSSARY.md` exists, add **player harm**: everything
that takes the player's health or gives a status.

**Out of scope:** new or changed damage, partial resistance, sounds, saving
statuses in a streamed run, `BeaconRun` (deleted by `beacon-run-removal`).

## Acceptance

- `SimBenchmark --digest`, `Tests/ScenarioFingerprints` and every replay golden
  are unchanged. No save format or rules version moves, and saves are
  byte-identical.
- The blast damage formula and each immunity check exist once in `Sources`.
  Neither `CaveRun` nor `StreamedRun` contains one; the report shows the search.
- A direct test for every rule in sections 1 and 2, with and without each
  immunity, and with the damage scale.
- A direct test of the order: a lethal bite records contact when a blast lands
  in the same tick, and a lethal contact gives no status and no fall damage.
- The wiring tests of section 4 pass for both runs.
- The two steps do not allocate, and `SimBenchmark --tick-passes` shows no
  measurable slowdown of the run logic on `cave_run_512x256`.
- `## Result` lists each deleted test with the direct test that replaces it.

## Result
