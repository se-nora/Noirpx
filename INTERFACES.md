# Simulation and host interface contracts

The milestone 1 choices below are a **provisional, single-owner prototype**.
They have not been reviewed by separate core and renderer contributors. That
review remains open. Do not treat these interfaces as independently reviewed,
particularly full-snapshot cost and GPU buffer ownership.

This file is an index. Each contract lives in one subsystem document under
`docs/interfaces/`:

- [Core grid and commands](docs/interfaces/core-grid-commands.md) - world
  coordinates, chunk storage, materials, command ordering, tick rules, and the
  phased material pass schedule.
- [Materials and reactions](docs/interfaces/materials-reactions.md) - material
  identifiers 8-15, the remains materials corpse, bone and ash (18-20), enemy
  material reactions, and burning terrain spread.
- [World streaming](docs/interfaces/world-streaming.md) - the finite
  16,384 × 32,768-cell streamed world: stateless generator, residency gate,
  the public band boundary depth (`StreamedWorldGenerator.bandBoundaryDepth`),
  install and eviction rules, priority-driven residency, modified-chunk store,
  per-chunk creature spawn plan and territories, acting-cell budget,
  `SimBenchmark --streaming`, `SimBenchmark --streaming-priority`, and the
  opt-in `StreamedRun` session, with its gold, the app enters with the
  `noirpx.settings.debug.streamedRun` launch argument.
- [Snapshots and digest](docs/interfaces/snapshots-digest.md) - immutable
  snapshots, thermal sidecars, and the FNV-1a digest.
- [Save format](docs/interfaces/save-format.md) - persistence format, wire
  layout, validation limits, and compatibility policy.
- [Cave world and Cave Run](docs/interfaces/cave-world-and-cave-run.md) - cave
  world generation, authored worlds, the deterministic Cave Run session, and
  creature death outputs (remains, loot tables, pickups), and the creature
  pathfinder.
- [Creatures](docs/interfaces/creatures.md) - the species catalog table, the
  biome matrix for Cave Run and the streamed world, placement gaps and axis
  coverage.
- [Character](docs/interfaces/character.md) - `FixtureCharacter` physics shared
  by Beacon Run and Cave Run.
- [Rigid bodies](docs/interfaces/rigid-bodies.md) - rigid body entities with
  AABB collision, gravity, impulse sources, and deterministic tick integration.
- [Ragdoll](docs/interfaces/ragdoll.md) - integer Verlet joints and rods with
  swept cell collision: rig validation, drive, release, rest, caller duties, the
  witch's rig data and pose, the body the runs publish, and the witch picture
  and layer that show it (sprite buffer, draw order, blend between ticks).
- [Beacon Run](docs/interfaces/beacon-run.md) - course generation, heat vent,
  damage, Chime Warden, and Silt Pulse.
- [Spells and crafting](docs/interfaces/spells-crafting.md) - spell/wand
  crafting system, recipes, and cast resolution.
- [Host and input](docs/interfaces/host-and-input.md) - host timing, renderer,
  camera, brush, input mapping, and the `InputSnapshot` contract (carried by `InputSlot`).
  Its "Background" rule covers the biome background behind empty cells:
  `BackgroundPattern`, `BackgroundStyle`, `BackgroundMotif`,
  `BackgroundBiomeSource`, `BackgroundBiomeColumns`, `RenderFrame.background`
  and the `background:` parameters of `RenderFrameBuilder.make`,
  `RenderFrame.init` and `FixturePixels.rasterizeChunk`.
  Its "Sandbox playback" section covers in-app scenario playback: worker
  sandbox mode, `runGeneration`, framing, and the atlas rule.
- [HUD](docs/interfaces/hud.md) - the shared Metal HUD tree, hit-testing and
  touch controls, material discovery, explored world map, and the title and
  pause slot pickers with overwrite and delete confirmation.

Rules that span subsystems are stated in the document that owns them. The
original single-file chronological order is not preserved.
