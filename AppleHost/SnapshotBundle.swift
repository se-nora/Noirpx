import Foundation
import GamePresentation
import SimulationCore

/// Complete immutable state published by the simulation worker each tick.
/// Contains the full `SimulationSnapshot` plus session-only state (character,
/// creatures, flask, HUD fields) needed by the main thread for rendering,
/// UI, and telemetry. All fields are `Sendable` so the bundle can be safely
/// transferred across the thread boundary via the double buffer.
public struct SnapshotBundle: Sendable {
    /// The core simulation snapshot (chunks, blastFlash, projectiles, debris).
    public let snapshot: SimulationSnapshot

    /// Character presentation state.
    public let character: FixtureCharacter

    /// All creatures in the current run (session-only, not in snapshot digest).
    public let creatures: [Creature]

    /// Flask state (session-only).
    public let flask: Flask

    /// Health and max health.
    public let health: Int
    public let maxHealth: Int

    /// Levitation energy of the character.
    public let levitationEnergy: Int

    /// Run gold collected.
    public let runGold: Int

    /// Run kills count.
    public let runKills: Int

    /// Current level index (1-based).
    public let level: Int

    /// Biome name for the current level.
    public let biomeName: String

    /// Sanctuary state.
    public let sanctuaryState: SanctuaryState

    /// True while a streamed run's character is inside a sanctuary room.
    public let inStreamedSanctuary: Bool

    /// Active perks for this run.
    public let activePerks: Set<PerkType>

    /// The active wand as the worker's `WandController` fires it. In a Cave Run,
    /// `CaveRun.wands[0]` is the single owner of its slots and selected slot
    /// (`activeSlotIndex`, cycled by `[` / `]`): wand edits, slot cycling and craft
    /// delivery change the run first, and the worker copies the changed fields into
    /// the controller, which owns mana, cooldowns and cast state. A streamed run
    /// has no `CaveRun`, so there the controller's wand is the only copy.
    public let activeWand: Wand

    /// Slot of `activeWand` that fires next in the cast sequence
    /// (`WandController.nextSlotIndex`).
    public let nextWandSlotIndex: Int

    /// The secondary wand (wands[1]), if present.
    public let secondaryWand: Wand?

    /// Wand parts the Cave Run carries, in the order collected; empty for a
    /// streamed run.
    public let carriedParts: [WandPart]

    /// Current mana available for casting.
    public let mana: Int

    /// Maximum mana for the active wand.
    public let maxMana: Int

    /// Whether casting is currently in progress (WandController castState == .casting).
    public let isCasting: Bool

    /// Whether the current level is complete (goal reached).
    public let isLevelComplete: Bool

    /// Current simulation tick (completed tick count).
    public let tick: UInt64

    /// Tick at which the run began (restored from the save after a load).
    /// Play time is `tick &- runStartTick` (`CaveRun.playTimeTicks`): the origin
    /// is rebased on every level and may lie "before" tick 0.
    public let runStartTick: UInt64

    /// Run outcome.
    public let outcome: CaveRun.Outcome

    /// Cause of death if outcome == .died.
    public let causeOfDeath: CaveRun.DamageCause?

    /// World bounds for viewport calculation.
    public let worldBounds: FixtureViewport.CellRange?

    /// World size (width x height in cells).
    public let worldSize: (width: Int, height: Int)

    /// World spawn Y (top of the cave), used to compute depth on main thread.
    public let worldSpawnY: Int

    /// World spawn cell, used by the presentation-only world map to mark the spawn POI.
    public let worldSpawn: CellPosition

    /// Cells left down to the cave's exit, floored at 0; nil where there is no
    /// exit to reach (sanctuary and streamed runs).
    public let cellsToExit: Int?

    /// Worker telemetry: tick time in microseconds. The advance; for a streamed
    /// run it includes the camera's viewport and tracker step.
    public let tickTimeUs: UInt64

    /// Worker telemetry: bundle construction + double-buffer write time of the
    /// previous publish, in microseconds (a bundle cannot hold its own). Reset
    /// at every run start; 0 is no sample.
    public let publishTimeUs: UInt64

    /// Total simulation steps executed since run start (for sim/wall ratio).
    public let totalSteps: UInt64

    /// Simulator's view of sim-vs-wall ratio (steps due / expected steps).
    /// Matches FixedTickScheduler.simulatedToWallRatio (1.0 = on time).
    public let simulatedToWallRatio: Double

    /// Run modifiers applied at creation (hardcore, noSanctuary, pacifist).
    public let runModifiers: RunModifiers

    /// Seed of the current run.
    public let seed: UInt64

    /// Renderer-facing frame computed from this snapshot and previous snapshot.
    public let renderFrame: RenderFrame?

    /// Incremental snapshot published alongside the full snapshot on steady-state ticks.
    /// Contains only changed chunks, removed chunks, and the full validity set.
    /// Optional for backward compatibility; `nil` on baseline/error bundles.
    public let incrementalSnapshot: IncrementalSnapshot?

    /// Chunks a streamed world holds as resident (host-only, never saved).
    /// A resident chunk may be empty and so absent from `snapshot.fullKeys`;
    /// a visible chunk outside the mask is not loaded. `nil` for a Cave Run.
    public let residentChunks: Set<ChunkPosition>?

    /// Worker run counter, bumped on every run start (restart, new run, load,
    /// next level, sanctuary exit, streamed run, scenario start). Lets the
    /// renderer tell two runs with the same seed and level apart.
    public let runGeneration: UInt64

    /// Scenario playback state; `nil` outside sandbox mode.
    public let sandbox: SandboxPlaybackState?

    /// Test seam: nil in every bundle the host builds. A test sets it on a copy
    /// and watches it through a weak reference to see how long that copy lives.
    var lifetimeProbeForTesting: (AnyObject & Sendable)? = nil

    /// Player status effects (burning, poisoned, frozen, stunned, etc.).
    public let playerStatuses: StatusSlots

    public init(
        snapshot: SimulationSnapshot,
        character: FixtureCharacter,
        creatures: [Creature],
        flask: Flask,
        health: Int,
        maxHealth: Int,
        levitationEnergy: Int,
        runGold: Int,
        runKills: Int,
        level: Int,
        biomeName: String,
        sanctuaryState: SanctuaryState,
        activePerks: Set<PerkType>,
        activeWand: Wand,
        nextWandSlotIndex: Int = 0,
        secondaryWand: Wand?,
        mana: Int,
        maxMana: Int,
        isCasting: Bool,
        isLevelComplete: Bool,
        tick: UInt64,
        runStartTick: UInt64 = 0,
        outcome: CaveRun.Outcome,
        causeOfDeath: CaveRun.DamageCause?,
        worldBounds: FixtureViewport.CellRange?,
        worldSize: (width: Int, height: Int),
        worldSpawnY: Int,
        worldSpawn: CellPosition,
        cellsToExit: Int? = nil,
        tickTimeUs: UInt64,
        publishTimeUs: UInt64,
        totalSteps: UInt64,
        simulatedToWallRatio: Double,
        seed: UInt64,
        runModifiers: RunModifiers,
        renderFrame: RenderFrame?,
        incrementalSnapshot: IncrementalSnapshot? = nil,
        residentChunks: Set<ChunkPosition>? = nil,
        runGeneration: UInt64 = 0,
        sandbox: SandboxPlaybackState? = nil,
        playerStatuses: StatusSlots = StatusSlots(),
        inStreamedSanctuary: Bool = false,
        carriedParts: [WandPart] = []
    ) {
        self.snapshot = snapshot
        self.character = character
        self.creatures = creatures
        self.flask = flask
        self.health = health
        self.maxHealth = maxHealth
        self.levitationEnergy = levitationEnergy
        self.runGold = runGold
        self.runKills = runKills
        self.level = level
        self.biomeName = biomeName
        self.sanctuaryState = sanctuaryState
        self.inStreamedSanctuary = inStreamedSanctuary
        self.activePerks = activePerks
        self.activeWand = activeWand
        self.nextWandSlotIndex = nextWandSlotIndex
        self.secondaryWand = secondaryWand
        self.carriedParts = carriedParts
        self.mana = mana
        self.maxMana = maxMana
        self.isCasting = isCasting
        self.isLevelComplete = isLevelComplete
        self.tick = tick
        self.runStartTick = runStartTick
        self.outcome = outcome
        self.causeOfDeath = causeOfDeath
        self.worldBounds = worldBounds
        self.worldSize = worldSize
        self.worldSpawnY = worldSpawnY
        self.worldSpawn = worldSpawn
        self.cellsToExit = cellsToExit
        self.tickTimeUs = tickTimeUs
        self.publishTimeUs = publishTimeUs
        self.totalSteps = totalSteps
        self.simulatedToWallRatio = simulatedToWallRatio
        self.seed = seed
        self.runModifiers = runModifiers
        self.renderFrame = renderFrame
        self.incrementalSnapshot = incrementalSnapshot
        self.residentChunks = residentChunks
        self.runGeneration = runGeneration
        self.sandbox = sandbox
        self.playerStatuses = playerStatuses
    }

    /// Creates an empty bundle for initialization (no active run).
    public static var empty: SnapshotBundle {
        SnapshotBundle(
            snapshot: SimulationSnapshot(
                tick: 0,
                seed: 0,
                randomState: 0,
                chunks: [],
                blastFlash: BlastFlash(cells: [], tick: 0),
                projectiles: [],
                debris: [],
                rigidBodies: []
            ),
            character: FixtureCharacter(position: CellPosition(x: 0, y: 0)),
            creatures: [],
            flask: Flask(),
            health: CaveRun.baseMaxHealth,
            maxHealth: CaveRun.baseMaxHealth,
            levitationEnergy: FixtureCharacter.maxLevitationEnergy,
            runGold: 0,
            runKills: 0,
            level: 1,
            biomeName: "surface",
            sanctuaryState: .notInSanctuary,
            activePerks: [],
            activeWand: Wand(),
            secondaryWand: nil,
            mana: 0,
            maxMana: 0,
            isCasting: false,
            isLevelComplete: false,
            tick: 0,
            runStartTick: 0,
            outcome: .playing,
            causeOfDeath: nil,
            worldBounds: nil,
            worldSize: (0, 0),
            worldSpawnY: 0,
            worldSpawn: CellPosition(x: 0, y: 0),
            tickTimeUs: 0,
            publishTimeUs: 0,
            totalSteps: 0,
            simulatedToWallRatio: 1.0,
            seed: 0,
            runModifiers: .none,
            renderFrame: nil,
            incrementalSnapshot: nil,
            sandbox: nil,
            playerStatuses: StatusSlots()
        )
    }

    /// Creates a bundle from a `CaveRun` and worker telemetry.
    /// Reads `run.simulation.snapshot` (which carries `IncrementalChunks` with
    /// `dirty` and `fullKeys`), captures `run.incrementalSnapshot`, then drains
    /// dirty/removed chunk sets via `run.takeDirtyChunks()` /
    /// `run.takeRemovedChunks()`. The captured `IncrementalSnapshot` is stored
    /// in `SnapshotBundle.incrementalSnapshot`.
    public static func from(
        _ run: inout CaveRun,
        wandController: WandController,
        tickTimeUs: UInt64,
        publishTimeUs: UInt64,
        totalSteps: UInt64,
        simulatedToWallRatio: Double,
        worldBounds: FixtureViewport.CellRange?,
        previousSnapshot: SimulationSnapshot?,
        runGeneration: UInt64,
        sandbox: SandboxPlaybackState? = nil
    ) -> SnapshotBundle {
        let activeWand = wandController.wand
        let secondaryWand = run.wands[safe: 1]
        var deadTracking: [UInt64: UInt64] = [:]

        // Populate COW cache first, then capture incremental payload before draining.
        let fullSnapshot = run.simulation.snapshot
        let incremental = run.incrementalSnapshot

        // Drain dirty/removed sets after both snapshots are built.
        _ = run.takeDirtyChunks()
        _ = run.takeRemovedChunks()

        let renderFrame = RenderFrameBuilder.make(
            snapshot: fullSnapshot,
            previousSnapshot: previousSnapshot,
            character: run.character,
            creatures: run.creatures,
            blastFlash: fullSnapshot.blastFlash,
            projectileSnapshots: fullSnapshot.projectiles,
            debrisSnapshots: fullSnapshot.debris,
            rigidBodySnapshots: fullSnapshot.rigidBodies,
            deadCreatureTracking: &deadTracking,
            pickups: run.pickups,
            exitBoundaryRow: run.exitBoundaryRow
        )

        return SnapshotBundle(
            snapshot: fullSnapshot,
            character: run.character,
            creatures: run.creatures,
            flask: run.flask,
            health: run.health,
            maxHealth: run.maxHealth + run.perkMaxHealthBonus,
            levitationEnergy: run.character.levitationEnergy,
            runGold: run.runGold,
            runKills: run.runKills,
            level: run.level,
            biomeName: run.biomeName,
            sanctuaryState: run.sanctuaryState,
            activePerks: run.activePerks,
            activeWand: activeWand,
            nextWandSlotIndex: wandController.nextSlotIndex,
            secondaryWand: secondaryWand,
            mana: Int(wandController.manaPool.current),
            maxMana: Int(wandController.manaPool.maximum),
            isCasting: {
                if case .casting = wandController.castState { return true }
                return false
            }(),
            isLevelComplete: run.isLevelComplete,
            tick: run.currentTick,
            runStartTick: run.runStartTick,
            outcome: run.outcome,
            causeOfDeath: run.causeOfDeath,
            worldBounds: worldBounds,
            worldSize: (run.world.size.width, run.world.size.height),
            worldSpawnY: run.world.spawn.y,
            worldSpawn: run.world.spawn,
            cellsToExit: run.sanctuaryState == .notInSanctuary ? max(0, run.cellsToExitBand) : nil,
            tickTimeUs: tickTimeUs,
            publishTimeUs: publishTimeUs,
            totalSteps: totalSteps,
            simulatedToWallRatio: simulatedToWallRatio,
            seed: run.seed,
            runModifiers: run.modifiers,
            renderFrame: renderFrame,
            incrementalSnapshot: incremental,
            runGeneration: runGeneration,
            sandbox: sandbox,
            playerStatuses: run.playerStatuses,
            carriedParts: run.carriedParts
        )
    }

    /// Builds a bundle identical to `from(...)` but with a non-nil `incrementalSnapshot`.
    /// Used by the simulation worker on steady-state ticks to publish dirty/removed/allKeys
    /// alongside the full snapshot (which remains unchanged for digest verification).
    public static func fromIncremental(
        _ run: CaveRun,
        wandController: WandController,
        snapshot: SimulationSnapshot,              // pre-computed full snapshot (digest source)
        incrementalSnapshot: IncrementalSnapshot,  // pre-computed incremental payload
        tickTimeUs: UInt64,
        publishTimeUs: UInt64,
        totalSteps: UInt64,
        simulatedToWallRatio: Double,
        worldBounds: FixtureViewport.CellRange?,
        previousSnapshot: SimulationSnapshot?,
        castEvents: [CastEvent] = []
    ) -> SnapshotBundle {
        let activeWand = wandController.wand
        let secondaryWand = run.wands[safe: 1]
        var deadTracking: [UInt64: UInt64] = [:]

        let renderFrame = RenderFrameBuilder.make(
            snapshot: snapshot,
            previousSnapshot: previousSnapshot,
            character: run.character,
            creatures: run.creatures,
            blastFlash: snapshot.blastFlash,
            projectileSnapshots: snapshot.projectiles,
            debrisSnapshots: snapshot.debris,
            rigidBodySnapshots: snapshot.rigidBodies,
            deadCreatureTracking: &deadTracking,
            pickups: run.pickups,
            exitBoundaryRow: run.exitBoundaryRow
        )

        return SnapshotBundle(
            snapshot: snapshot,
            character: run.character,
            creatures: run.creatures,
            flask: run.flask,
            health: run.health,
            maxHealth: run.maxHealth + run.perkMaxHealthBonus,
            levitationEnergy: run.character.levitationEnergy,
            runGold: run.runGold,
            runKills: run.runKills,
            level: run.level,
            biomeName: run.biomeName,
            sanctuaryState: run.sanctuaryState,
            activePerks: run.activePerks,
            activeWand: activeWand,
            nextWandSlotIndex: wandController.nextSlotIndex,
            secondaryWand: secondaryWand,
            mana: Int(wandController.manaPool.current),
            maxMana: Int(wandController.manaPool.maximum),
            isCasting: {
                if case .casting = wandController.castState { return true }
                return false
            }(),
            isLevelComplete: run.isLevelComplete,
            tick: run.currentTick,
            runStartTick: run.runStartTick,
            outcome: run.outcome,
            causeOfDeath: run.causeOfDeath,
            worldBounds: worldBounds,
            worldSize: (run.world.size.width, run.world.size.height),
            worldSpawnY: run.world.spawn.y,
            worldSpawn: run.world.spawn,
            cellsToExit: run.sanctuaryState == .notInSanctuary ? max(0, run.cellsToExitBand) : nil,
            tickTimeUs: tickTimeUs,
            publishTimeUs: publishTimeUs,
            totalSteps: totalSteps,
            simulatedToWallRatio: simulatedToWallRatio,
            seed: run.seed,
            runModifiers: run.modifiers,
            renderFrame: renderFrame,
            incrementalSnapshot: incrementalSnapshot,
            sandbox: nil,
            playerStatuses: run.playerStatuses,
            carriedParts: run.carriedParts
        )
    }

    /// Builds a bundle from a `StreamedRun`: its snapshot, character,
    /// creatures, incremental snapshot and residency mask, the streamed
    /// world's bounds, and its vitals (health out of
    /// `PlayerVitals.baseMaxHealth`, outcome and cause of death). The outcome
    /// and cause are assigned as they are, without a switch:
    /// `CaveRun.Outcome` and `CaveRun.DamageCause` are the `PlayerVitals`
    /// types. Only the Cave Run-only fields stay neutral (level 1, no flask
    /// contents, gold or kills). `activePerks` are the launch-granted ones.
    /// Does not drain the run's dirty/removed sets; the next tick clears them.
    public static func from(
        streamed run: StreamedRun,
        wandController: WandController,
        activePerks: Set<PerkType> = [],
        tickTimeUs: UInt64,
        publishTimeUs: UInt64,
        totalSteps: UInt64,
        simulatedToWallRatio: Double,
        runGeneration: UInt64
    ) -> SnapshotBundle {
        let snapshot = run.snapshot
        let cells = StreamedWorld.worldCells
        var deadTracking: [UInt64: UInt64] = [:]

        let renderFrame = RenderFrameBuilder.make(
            snapshot: snapshot,
            previousSnapshot: nil,
            character: run.character,
            creatures: run.creatures,
            blastFlash: snapshot.blastFlash,
            projectileSnapshots: snapshot.projectiles,
            debrisSnapshots: snapshot.debris,
            rigidBodySnapshots: snapshot.rigidBodies,
            deadCreatureTracking: &deadTracking
        )

        return SnapshotBundle(
            snapshot: snapshot,
            character: run.character,
            creatures: run.creatures,
            flask: Flask(),
            health: run.vitals.health,
            maxHealth: PlayerVitals.baseMaxHealth,
            levitationEnergy: run.character.levitationEnergy,
            runGold: 0,
            runKills: 0,
            level: 1,
            biomeName: run.biomeName,
            sanctuaryState: .notInSanctuary,
            activePerks: activePerks,
            activeWand: wandController.wand,
            nextWandSlotIndex: wandController.nextSlotIndex,
            secondaryWand: nil,
            mana: Int(wandController.manaPool.current),
            maxMana: Int(wandController.manaPool.maximum),
            isCasting: {
                if case .casting = wandController.castState { return true }
                return false
            }(),
            isLevelComplete: false,
            tick: run.currentTick,
            runStartTick: 0,
            outcome: run.vitals.outcome,
            causeOfDeath: run.vitals.causeOfDeath,
            worldBounds: FixtureViewport.CellRange(x: cells.minX...cells.maxX, y: cells.minY...cells.maxY),
            worldSize: (cells.maxX - cells.minX + 1, cells.maxY - cells.minY + 1),
            worldSpawnY: cells.maxY,
            worldSpawn: run.spawn,
            tickTimeUs: tickTimeUs,
            publishTimeUs: publishTimeUs,
            totalSteps: totalSteps,
            simulatedToWallRatio: simulatedToWallRatio,
            seed: run.seed,
            runModifiers: .none,
            renderFrame: renderFrame,
            incrementalSnapshot: run.incrementalSnapshot,
            residentChunks: run.residentChunks,
            runGeneration: runGeneration,
            sandbox: nil,
            playerStatuses: StatusSlots(),
            inStreamedSanctuary: run.sanctuaryIndex != nil
        )
    }
}

/// Scripted scenario playback published with each sandbox bundle. The camera
/// is the scenario's fixed framing; the renderer reads it instead of following
/// the player.
public struct SandboxPlaybackState: Equatable, Sendable {
    public let scenarioId: String
    public let cameraCenter: CellPosition
    public let cameraLongEdgeCells: Int
    /// Ticks the runner has completed, 0...durationTicks.
    public let completedTicks: Int
    public let durationTicks: Int

    /// True once the time box is used up; the worker then holds the last frame.
    public var isFinished: Bool { completedTicks >= durationTicks }

    public init(scenarioId: String, cameraCenter: CellPosition, cameraLongEdgeCells: Int,
                completedTicks: Int, durationTicks: Int) {
        self.scenarioId = scenarioId
        self.cameraCenter = cameraCenter
        self.cameraLongEdgeCells = cameraLongEdgeCells
        self.completedTicks = completedTicks
        self.durationTicks = durationTicks
    }
}

/// Safe array access extension.
private extension Array {
    subscript(safe index: Int) -> Element? {
        indices.contains(index) ? self[index] : nil
    }
}
