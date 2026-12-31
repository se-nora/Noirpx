import Foundation
import GamePresentation
import SandboxScenarios
import SimulationCore

/// Builds, publishes and times the snapshot bundles of whichever run the
/// worker owns.
///
/// A publish writes the bundle to the front buffer, records its timing sample
/// when it is a timed one, and then calls `onBundlePublished`, so the callback
/// finds both in place. It takes the run by value and keeps nothing of it: a
/// kept copy would share the world's chunk storage and force a copy-on-write
/// of it on the next tick. It does not drain the run's dirty and removed chunk
/// sets either; the next tick clears them.
///
/// Used on the worker thread, or the test thread of a worker never started.
/// `readFront`, `readFrontPublished`, `drainTimingSamples` and
/// `discardTimingSamples` are also safe on the main thread.
final class SnapshotPublisher {
    /// One run to publish, with the facts only that kind of run has.
    enum Run {
        /// `worldBounds` is the worker's stored value: a failed tick publishes
        /// the last good one.
        case cave(CaveRun, wandController: WandController, worldBounds: FixtureViewport.CellRange?)
        /// `grantedPerks` are the launch-granted ones, the only active perks
        /// of a streamed run.
        case streamed(StreamedRun, wandController: WandController, grantedPerks: Set<PerkType>)
        case sandbox(SandboxRunner)
    }

    /// Read directly only by `TestWatch`, through the worker; everything else
    /// uses `readFront`.
    let doubleBuffer = DoubleBuffer<SnapshotBundle>(initial: .empty)

    /// Called right after a bundle is published to the double buffer, on the
    /// publishing thread, in publish order.
    var onBundlePublished: ((_ bundle: SnapshotBundle) -> Void)?

    /// Called inside every timed publish window, after the bundle is built and
    /// before it is written, so a test can make the build take time.
    var onPublishBuildForTesting: (() -> Void)?

    /// When each creature entered its animation state, kept across the bundles
    /// of one run generation. `beginRunGeneration()` alone resets it.
    private(set) var creatureAnimationTracking = CreatureAnimationTracking.runStart

    /// One publish sample per timed publish, with the tick's own sample when it
    /// has one; recorded on the publishing thread and drained by the main
    /// thread each frame.
    private let timingLog = WorkerTimingLog(capacity: 600)

    /// Microsecond clock, read at the start and end of every timed publish and
    /// never otherwise. Must never decrease.
    private let timingClock: @Sendable () -> UInt64

    init(timingClock: @escaping @Sendable () -> UInt64) {
        self.timingClock = timingClock
    }

    // MARK: - Publishing

    /// Publishes the bundle of a tick and records its build-and-write time.
    /// - Parameter tickMicroseconds: The tick's own time. Nil only for the
    ///   sandbox reset bundle, which no tick made; nil for another kind of run
    ///   is a misuse.
    func publish(
        _ run: Run,
        totalSteps: UInt64,
        simulatedToWallRatio: Double,
        runGeneration: UInt64,
        tickMicroseconds: UInt64?
    ) {
        let start = timingClock()
        let bundle = makeBundle(
            run,
            totalSteps: totalSteps,
            simulatedToWallRatio: simulatedToWallRatio,
            runGeneration: runGeneration
        )
        onPublishBuildForTesting?()
        doubleBuffer.write(bundle)
        timingLog.record(publishMicroseconds: timingClock() - start, tickMicroseconds: tickMicroseconds)
        onBundlePublished?(bundle)
    }

    /// Publishes the first bundle of a Cave Run or streamed run, before any
    /// tick: no timing sample, and `totalSteps` is 0. The sandbox's first
    /// bundle is a timed `publish`; passing `.sandbox` here is a misuse.
    func publishBaseline(_ run: Run, simulatedToWallRatio: Double, runGeneration: UInt64) {
        publishUntimed(makeBundle(
            run,
            totalSteps: 0,
            simulatedToWallRatio: simulatedToWallRatio,
            runGeneration: runGeneration
        ))
    }

    /// Publishes `.empty`, for a worker without a run: no timing sample.
    func publishEmpty() {
        publishUntimed(.empty)
    }

    /// Starts a new run's bundles: drops the previous run's undrained timing
    /// samples and its creature animation tracking. Publishes nothing.
    func beginRunGeneration() {
        timingLog.discardAll()
        creatureAnimationTracking = .runStart
    }

    private func publishUntimed(_ bundle: SnapshotBundle) {
        doubleBuffer.write(bundle)
        onBundlePublished?(bundle)
    }

    // MARK: - Reading

    /// Reads the front buffer.
    func readFront() -> SnapshotBundle {
        doubleBuffer.read()
    }

    /// Reads the front buffer with its publication time (`ProcessInfo.systemUptime`
    /// seconds), both from one lock acquisition.
    func readFrontPublished() -> (value: SnapshotBundle, publishedAt: Double) {
        doubleBuffer.readPublished()
    }

    /// Moves the samples recorded since the last drain into `drain`, oldest
    /// first, and empties the store.
    func drainTimingSamples(into drain: inout WorkerTimingDrain) {
        timingLog.drain(into: &drain)
    }

    /// Drops the samples not yet drained.
    func discardTimingSamples() {
        timingLog.discardAll()
    }

    /// Writes `bundle` to the front buffer only: no timing sample, no callback.
    func publishForTesting(_ bundle: SnapshotBundle,
                           publishedAt: Double = ProcessInfo.processInfo.systemUptime) {
        doubleBuffer.write(bundle, publishedAt: publishedAt)
    }

    // MARK: - Building

    private func makeBundle(
        _ run: Run,
        totalSteps: UInt64,
        simulatedToWallRatio: Double,
        runGeneration: UInt64
    ) -> SnapshotBundle {
        switch run {
        case let .cave(run, wandController, worldBounds):
            return caveBundle(
                run,
                wandController: wandController,
                worldBounds: worldBounds,
                sandbox: nil,
                totalSteps: totalSteps,
                simulatedToWallRatio: simulatedToWallRatio,
                runGeneration: runGeneration
            )
        case let .streamed(run, wandController, grantedPerks):
            return streamedBundle(
                run,
                wandController: wandController,
                grantedPerks: grantedPerks,
                totalSteps: totalSteps,
                simulatedToWallRatio: simulatedToWallRatio,
                runGeneration: runGeneration
            )
        case let .sandbox(runner):
            let cave = runner.cave
            let scenario = runner.scenario
            return caveBundle(
                runner.run,
                wandController: WandController(),
                worldBounds: FixtureViewport.CellRange(
                    x: 0...cave.worldWidth - 1,
                    y: 0...cave.worldHeight - 1
                ),
                sandbox: SandboxPlaybackState(
                    scenarioId: scenario.id,
                    cameraCenter: cave.camera.center,
                    cameraLongEdgeCells: cave.camera.longEdgeCells,
                    completedTicks: runner.tick,
                    durationTicks: scenario.durationTicks
                ),
                totalSteps: totalSteps,
                simulatedToWallRatio: simulatedToWallRatio,
                runGeneration: runGeneration
            )
        }
    }

    /// The bundle of a `CaveRun`, played or scripted (`sandbox` non-nil).
    private func caveBundle(
        _ run: CaveRun,
        wandController: WandController,
        worldBounds: FixtureViewport.CellRange?,
        sandbox: SandboxPlaybackState?,
        totalSteps: UInt64,
        simulatedToWallRatio: Double,
        runGeneration: UInt64
    ) -> SnapshotBundle {
        // First: it fills the snapshot cache `incrementalSnapshot` reads.
        let snapshot = run.simulation.snapshot
        let wand = WandFacts(wandController)
        let renderFrame = renderFrame(
            snapshot: snapshot,
            character: run.character,
            witch: run.witchBody,
            creatures: run.creatures,
            pickups: run.pickups,
            boss: run.boss,
            exitBoundaryRow: run.exitBoundaryRow,
            background: .cave(run.biomeName)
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
            activeWand: wand.active,
            nextWandSlotIndex: wand.nextSlotIndex,
            secondaryWand: run.wands.count > 1 ? run.wands[1] : nil,
            mana: wand.mana,
            maxMana: wand.maxMana,
            isCasting: wand.isCasting,
            isLevelComplete: run.isLevelComplete,
            tick: run.currentTick,
            runStartTick: run.runStartTick,
            outcome: run.outcome,
            causeOfDeath: run.causeOfDeath,
            worldBounds: worldBounds,
            worldSize: (run.world.size.width, run.world.size.height),
            worldSpawnY: run.world.spawn.y,
            worldSpawn: run.world.spawn,
            cellsToExit: run.sanctuaryState == .notInSanctuary && run.exitIsOpen ? max(0, run.cellsToExitBand) : nil,
            boss: run.boss,
            totalSteps: totalSteps,
            simulatedToWallRatio: simulatedToWallRatio,
            seed: run.seed,
            runModifiers: run.modifiers,
            renderFrame: renderFrame,
            incrementalSnapshot: run.incrementalSnapshot,
            runGeneration: runGeneration,
            sandbox: sandbox,
            playerStatuses: run.playerStatuses,
            carriedParts: run.carriedParts
        )
    }

    /// The bundle of a `StreamedRun`: its snapshot, character, creatures,
    /// incremental snapshot and residency mask, the depth bands' background
    /// over the resident chunks, the streamed world's bounds, and its vitals
    /// (health out of `PlayerVitals.baseMaxHealth`, outcome and cause of
    /// death). The outcome and cause are assigned as they are, without a
    /// switch: `CaveRun.Outcome` and `CaveRun.DamageCause` are the
    /// `PlayerVitals` types. Gold and the gold pickups are the run's. Only the
    /// Cave Run-only fields stay neutral (level 1, no flask contents or kills).
    private func streamedBundle(
        _ run: StreamedRun,
        wandController: WandController,
        grantedPerks: Set<PerkType>,
        totalSteps: UInt64,
        simulatedToWallRatio: Double,
        runGeneration: UInt64
    ) -> SnapshotBundle {
        // First: it fills the snapshot cache `incrementalSnapshot` reads.
        let snapshot = run.snapshot
        let cells = StreamedWorld.worldCells
        let wand = WandFacts(wandController)
        let renderFrame = renderFrame(
            snapshot: snapshot,
            character: run.character,
            witch: run.witchBody,
            creatures: run.creatures,
            pickups: run.pickups,
            boss: nil,
            exitBoundaryRow: nil,
            background: .streamed(generator: run.world.generator, residentChunks: run.residentChunks)
        )

        return SnapshotBundle(
            snapshot: snapshot,
            character: run.character,
            creatures: run.creatures,
            flask: Flask(),
            health: run.vitals.health,
            maxHealth: PlayerVitals.baseMaxHealth,
            levitationEnergy: run.character.levitationEnergy,
            runGold: run.runGold,
            runKills: 0,
            level: 1,
            biomeName: run.biomeName,
            sanctuaryState: .notInSanctuary,
            activePerks: grantedPerks,
            activeWand: wand.active,
            nextWandSlotIndex: wand.nextSlotIndex,
            secondaryWand: nil,
            mana: wand.mana,
            maxMana: wand.maxMana,
            isCasting: wand.isCasting,
            isLevelComplete: false,
            tick: run.currentTick,
            runStartTick: 0,
            outcome: run.vitals.outcome,
            causeOfDeath: run.vitals.causeOfDeath,
            worldBounds: FixtureViewport.CellRange(x: cells.minX...cells.maxX, y: cells.minY...cells.maxY),
            worldSize: (cells.maxX - cells.minX + 1, cells.maxY - cells.minY + 1),
            worldSpawnY: cells.maxY,
            worldSpawn: run.spawn,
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

    /// The frame of any run. Every argument is explicit: `RenderFrameBuilder.make`
    /// has defaults that would hide a missing one.
    private func renderFrame(
        snapshot: SimulationSnapshot,
        character: FixtureCharacter,
        witch: WitchBody,
        creatures: [Creature],
        pickups: [PickupEntity],
        boss: BossEncounter?,
        exitBoundaryRow: Int?,
        background: BackgroundBiomeSource
    ) -> RenderFrame {
        RenderFrameBuilder.make(
            snapshot: snapshot,
            previousSnapshot: nil,
            character: character,
            witch: witch,
            creatures: creatures,
            blastFlash: snapshot.blastFlash,
            projectileSnapshots: snapshot.projectiles,
            debrisSnapshots: snapshot.debris,
            rigidBodySnapshots: snapshot.rigidBodies,
            animationTracking: &creatureAnimationTracking,
            pickups: pickups,
            boss: boss,
            exitBoundaryRow: exitBoundaryRow,
            background: background
        )
    }

    /// The bundle fields a `WandController` supplies for every kind of run.
    private struct WandFacts {
        let active: Wand
        let nextSlotIndex: Int
        let mana: Int
        let maxMana: Int
        let isCasting: Bool

        init(_ controller: WandController) {
            active = controller.wand
            nextSlotIndex = controller.nextSlotIndex
            mana = Int(controller.manaPool.current)
            maxMana = Int(controller.manaPool.maximum)
            if case .casting = controller.castState {
                isCasting = true
            } else {
                isCasting = false
            }
        }
    }
}
