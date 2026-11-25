import Foundation
import GamePresentation
import SimulationCore
import os

/// Runs the simulation on a dedicated thread `com.noirpx.simulation` at a fixed
/// 60 Hz tick rate. Owns `CaveRun`, `FixedTickScheduler`, and `WandController`.
/// Communicates with the main thread via a double-buffered `SnapshotBundle`
/// and an `InputSlot` for latest-value input plus a FIFO command queue for
/// world-mutating actions.
final class SimulationWorker {
    // Thread and synchronization
    private let condition = NSCondition()
    private let doubleBuffer: DoubleBuffer<SnapshotBundle>
    private let inputSlot: InputSlot
    private var thread: Thread?
    private let threadExitSemaphore: DispatchSemaphore

    // Worker-owned state (only accessed on worker thread)
    private var caveRun: CaveRun?
    private var scheduler = FixedTickScheduler()
    private var wandController: WandController?
    private var worldBounds: FixtureViewport.CellRange?
    private var worldSize: (Int, Int) = (0, 0)
    private var totalSteps: UInt64 = 0
    private var runStartTick: UInt64 = 0
    private var runDeathCaptured = false
    private var currentSeed: UInt64 = 42
    private var caveRunSession = CaveRunSession(seed: 42)

    // Viewport (write from main thread, read on worker to compute activeChunks)
    private var viewport: FixtureViewport?
    private let viewportLock = OSAllocatedUnfairLock()

    // Lifecycle
    private var isRunning = false
    private var shouldStop = false

    // Run control (main thread signals, worker processes, main thread waits)
    private var pendingRunControl: RunControlRequest?
    private var runControlSemaphore: DispatchSemaphore?

    init() {
        self.doubleBuffer = DoubleBuffer(initial: .empty)
        self.inputSlot = InputSlot()
        self.threadExitSemaphore = DispatchSemaphore(value: 0)
    }

    // MARK: - Public API (called from MainActor)

    /// Starts the worker thread and initializes the first run.
    func start() {
        isRunning = true
        shouldStop = false
        thread = Thread { [weak self] in
            self?.runLoop()
            self?.threadExitSemaphore.signal()
        }
        thread?.name = "com.noirpx.simulation"
        thread?.qualityOfService = .userInitiated
        thread?.start()
    }

    /// Stops the worker thread. Blocks until the thread exits.
    func stop() {
        condition.lock()
        shouldStop = true
        condition.unlock()
        condition.broadcast()
        // Wait for thread to exit via semaphore
        threadExitSemaphore.wait()
    }

    /// Writes the latest input payload. Called from MainActor each frame.
    func writeInput(_ payload: InputPayload) {
        inputSlot.write(payload)
    }

    /// Writes the latest viewport. Called from MainActor each render frame.
    /// Used by the worker to compute `activeChunks` for `advance`.
    func writeViewport(_ viewport: FixtureViewport?) {
        viewportLock.lock()
        self.viewport = viewport
        viewportLock.unlock()
    }

    /// Reads the front buffer. Called from MainActor each frame.
    func readFront() -> SnapshotBundle {
        doubleBuffer.read()
    }

    // Run control requests (block until acknowledged)
    func requestRestart(newSeed: Bool) {
        performRunControl(.restart(newSeed: newSeed))
    }

    func requestNewRun() {
        performRunControl(.newRun)
    }

    func requestNextLevel() {
        performRunControl(.nextLevel)
    }

    func requestExitSanctuary() {
        performRunControl(.exitSanctuary)
    }

    func requestPurchaseSanctuaryOffer(_ offerId: String) {
        performRunControl(.purchaseSanctuaryOffer(offerId: offerId))
    }

    /// Enqueues a world-mutating command (main thread).
    func enqueueCommand(_ command: SimulationCommand) {
        inputSlot.enqueueCommand(command)
    }

    private func performRunControl(_ request: RunControlRequest) {
        let semaphore = DispatchSemaphore(value: 0)
        condition.lock()
        pendingRunControl = request
        runControlSemaphore = semaphore
        condition.unlock()
        condition.broadcast()
        semaphore.wait() // Block until worker signals completion
    }

    // MARK: - Worker Thread Loop

    /// Runs the simulation at a fixed 60 Hz rate, mirroring the host's display-link
    /// timer. The loop period is max(interval, advance_time): when the sim keeps up
    /// we sleep so the scheduler sees a consistent interval delta (ratio 1.0); when
    /// the sim lags we run immediately and the scheduler catches up (ratio < 1.0).
    /// This matches the main-thread behaviour exactly.
    private func runLoop() {
        Thread.current.name = "com.noirpx.simulation"

        // Next scheduled fire time, seeded from wall clock. Advanced by one fixed
        // interval per tick processed.
        var nextFireTime = ProcessInfo.processInfo.systemUptime

        while true {
            condition.lock()
            if shouldStop {
                condition.unlock()
                break
            }

            // Check for pending run control request first (highest priority)
            if let request = pendingRunControl {
                pendingRunControl = nil
                let semaphore = runControlSemaphore
                runControlSemaphore = nil
                condition.unlock()
                processRunControlRequest(request)
                semaphore?.signal()
                continue
            }

            // Wait until the scheduled fire time if we're ahead (sim keeps up).
            // If we're behind (sim lags), don't sleep; loop immediately to catch up.
            let now = ProcessInfo.processInfo.systemUptime
            if nextFireTime > now {
                condition.wait(until: Date(timeIntervalSinceNow: nextFireTime - now))
            }

            // wait() releases and reacquires the lock. Feed real time to the
            // scheduler so totalWallTime tracks actual elapsed time (matches main).
            let fireTime = ProcessInfo.processInfo.systemUptime
            let steps = scheduler.steps(at: fireTime)
            condition.unlock()

            // Always drain commands (restart/newRun can create caveRun even when steps == 0)
            drainAndProcessCommands()

            if steps > 0, caveRun != nil {
                for _ in 0..<steps {
                    advanceRun()
                }
            }

            nextFireTime = fireTime + scheduler.interval
        }
    }

    /// Drains and processes FIFO commands (restart, newRun, etc.). May create caveRun.
    private func drainAndProcessCommands() {
        // Drain pending commands first (restart/newRun can create caveRun)
        let commands = inputSlot.drainCommands()
        for command in commands {
            switch command {
            case .restart(let newSeed):
                do {
                    let newRun = try newSeed ? caveRunSession.newRun() : caveRunSession.restart()
                    caveRun = newRun
                    currentSeed = newRun.seed
                    runStartTick = newRun.currentTick
                    runDeathCaptured = false
                    scheduler.reset()
                    totalSteps = 0
                    let activeWand = newRun.wands[0]
                    wandController = WandController(
                        wand: activeWand,
                        manaPool: ManaPool(
                            maximum: activeWand.manaMax,
                            regenerationPerTick: activeWand.manaRegenPerTick,
                            startingMana: activeWand.manaMax
                        )
                    )
                } catch {
                    doubleBuffer.write(.empty)
                    return
                }

            case .newRun:
                do {
                    let newRun = try caveRunSession.newRun()
                    caveRun = newRun
                    currentSeed = newRun.seed
                    runStartTick = newRun.currentTick
                    runDeathCaptured = false
                    scheduler.reset()
                    totalSteps = 0
                    let activeWand = newRun.wands[0]
                    wandController = WandController(
                        wand: activeWand,
                        manaPool: ManaPool(
                            maximum: activeWand.manaMax,
                            regenerationPerTick: activeWand.manaRegenPerTick,
                            startingMana: activeWand.manaMax
                        )
                    )
                } catch {
                    doubleBuffer.write(.empty)
                    return
                }

            default:
                // Other commands require existing caveRun
                if var run = caveRun {
                    applyCommand(command, run: &run)
                    caveRun = run
                }
            }
        }
    }

    /// Advances the simulation by one tick and publishes the bundle.
    private func advanceRun() {
        guard var run = caveRun else { return }

        // Read latest input payload for continuous / per-tick state
        let payload = inputSlot.read()
        let controls = payload.controls

        // Compute active chunks from worker's viewport + character camera center
        let activeChunks = computeActiveChunks(run: run)

        // Tick wand controller
        if var wandController = wandController {
            let pendingCasts = wandController.tick()

            // Spawn pending casts if aim is set
            if let aim = payload.castAim, !pendingCasts.isEmpty {
                let origin = CellPosition(
                    x: run.character.position.x + FixtureCharacter.width / 2,
                    y: run.character.position.y + FixtureCharacter.height / 2
                )
                for pending in pendingCasts {
                    do {
                        try run.castSpell(blueprint: pending.blueprint, origin: origin, toward: aim)
                    } catch {
                        continue
                    }
                }
            }
        }

        // Process held paint actions
        for (cell, material) in payload.heldInput.paintThisTick(
            material: payload.selectedMaterial,
            activeChunks: activeChunks
        ) {
            try? run.paint(material, at: cell)
        }

        // Process one-shot paint commands (from commands queue)
        // (already applied above via drainCommands, but payload.paintCommands
        //  may also carry paint from the payload path)
        for (cell, material) in payload.paintCommands {
            try? run.paint(material, at: cell)
        }

        // Process fluid actions
        for action in payload.fluidActions {
            switch action {
            case .collect(at: let cell):
                _ = run.collectFluid(at: cell)
            case .pour(at: let cell):
                _ = run.pourFluid(at: cell)
            case .throwFlask(at: let cell):
                run.throwFlask(at: cell)
            }
        }

        // Process wand slot delta
        if payload.wandSlotDelta != 0, var wandController = wandController {
            wandController.cycleActiveSlot(payload.wandSlotDelta)
        }

        // Tick the simulation
        let tickStartUs = nowUs()
        do {
            try run.advance(
                horizontal: controls.horizontal,
                jump: controls.jump,
                heldJump: controls.heldJump,
                activeChunks: activeChunks
            )
        } catch {
            let errorBundle = SnapshotBundle.from(
                run,
                wandController: wandController!,
                tickTimeUs: nowUs() - tickStartUs,
                publishTimeUs: 0,
                totalSteps: totalSteps + 1,
                simulatedToWallRatio: scheduler.simulatedToWallRatio,
                worldBounds: worldBounds
            )
            doubleBuffer.write(errorBundle)
            return
        }
        let tickTimeUs = nowUs() - tickStartUs

        totalSteps += 1

        // Update world bounds (for viewport)
        worldBounds = computeWorldBounds(run: run)
        worldSize = (run.world.size.width, run.world.size.height)

        // Build and publish snapshot bundle
        let publishStartUs = nowUs()
        let bundle = SnapshotBundle.from(
            run,
            wandController: wandController!,
            tickTimeUs: tickTimeUs,
            publishTimeUs: nowUs() - publishStartUs,
            totalSteps: totalSteps,
            simulatedToWallRatio: scheduler.simulatedToWallRatio,
            worldBounds: worldBounds
        )
        doubleBuffer.write(bundle)

        caveRun = run
    }

    // MARK: - Command Application

    /// Applies a world-mutating command to the run. Called on the worker thread
    /// before each tick's `advance`. Commands are applied in FIFO order.
    private func applyCommand(_ command: SimulationCommand, run: inout CaveRun) {
        switch command {
        case .paint(at: let cell, material: let material):
            try? run.paint(material, at: cell)

        case .fluidAction(let action):
            switch action {
            case .collect(at: let cell):
                _ = run.collectFluid(at: cell)
            case .pour(at: let cell):
                _ = run.pourFluid(at: cell)
            case .throwFlask(at: let cell):
                run.throwFlask(at: cell)
            }

        case .cycleWandSlot(let delta):
            wandController?.cycleActiveSlot(delta)

        case .castAim(let cell):
            // Cast aim is carried in the input payload; no worker state to update.
            break

        case .setCastHeld(let held):
            // Cast held state lives in HeldInput (read from payload each tick).
            break

        case .cycleWandMaterial(let direction):
            // Wand material selection is UI state; main thread tracks it.
            break

        case .toggleGrid:
            // Crafting grid toggle is UI state; main thread tracks visibility.
            break

        case .tryCraft:
            // Crafting is UI-driven on main thread; wand state sync happens
            // via payload or the main thread placing crafted spells into the wand.
            break

        case .placeInGrid(let index, let material):
            // Crafting grid placement is UI-only state.
            break

        case .clearGridSlot(let index):
            // Crafting grid clearing is UI-only state.
            break

        case .restart(let newSeed):
            do {
                run = try newSeed ? caveRunSession.newRun() : caveRunSession.restart()
                currentSeed = run.seed
                runStartTick = run.currentTick
                runDeathCaptured = false
                scheduler.reset()
                totalSteps = 0
                let activeWand = run.wands[0]
                wandController = WandController(
                    wand: activeWand,
                    manaPool: ManaPool(
                        maximum: activeWand.manaMax,
                        regenerationPerTick: activeWand.manaRegenPerTick,
                        startingMana: activeWand.manaMax
                    )
                )
            } catch {
                doubleBuffer.write(.empty)
                return
            }

        case .newRun:
            do {
                run = try caveRunSession.newRun()
                currentSeed = run.seed
                runStartTick = run.currentTick
                runDeathCaptured = false
                scheduler.reset()
                totalSteps = 0
                let activeWand = run.wands[0]
                wandController = WandController(
                    wand: activeWand,
                    manaPool: ManaPool(
                        maximum: activeWand.manaMax,
                        regenerationPerTick: activeWand.manaRegenPerTick,
                        startingMana: activeWand.manaMax
                    )
                )
            } catch {
                doubleBuffer.write(.empty)
                return
            }

        case .nextLevel:
            guard run.isLevelComplete else { return }
            guard case .notInSanctuary = run.sanctuaryState else { return }

            let unlockedSpellIds = RecipeRegistry.standard.recipes.map { $0.id }
            if let next = run.nextLevel(unlockedSpellIds: unlockedSpellIds) {
                run = next
                currentSeed = next.seed
                runStartTick = next.currentTick
                runDeathCaptured = false
                scheduler.reset()
                totalSteps = 0
                if next.sanctuaryState == .notInSanctuary {
                    let activeWand = next.activeWand
                    wandController = WandController(
                        wand: activeWand,
                        manaPool: ManaPool(
                            maximum: activeWand.manaMax,
                            regenerationPerTick: activeWand.manaRegenPerTick,
                            startingMana: activeWand.manaMax
                        )
                    )
                }
            }

        case .exitSanctuary:
            guard case .inSanctuary = run.sanctuaryState else { return }
            if let next = run.exitSanctuary() {
                run = next
                currentSeed = next.seed
                runStartTick = next.currentTick
                runDeathCaptured = false
                scheduler.reset()
                totalSteps = 0
                let activeWand = next.activeWand
                wandController = WandController(
                    wand: activeWand,
                    manaPool: ManaPool(
                        maximum: activeWand.manaMax,
                        regenerationPerTick: activeWand.manaRegenPerTick,
                        startingMana: activeWand.manaMax
                    )
                )
            }

        case .purchaseSanctuaryOffer(let offerId):
            guard case .inSanctuary = run.sanctuaryState else { return }
            _ = run.purchaseSanctuaryOffer(offerId)

        case .resetClock:
            scheduler.reset()
            totalSteps = 0
            runStartTick = run.currentTick
        }
    }

    // MARK: - Run Control Processing

    /// Processes a run control request. Called on the worker thread while holding
    /// no locks (the caller already released the condition lock).
    private func processRunControlRequest(_ request: RunControlRequest) {
        guard var run = caveRun else { return }

        var localRun = run
        var localWandController = wandController
        var localTotalSteps = totalSteps
        var localRunStartTick = runStartTick
        var localCurrentSeed = currentSeed
        var localRunDeathCaptured = runDeathCaptured

        switch request {
        case .restart(let newSeed):
            do {
                localRun = try newSeed ? caveRunSession.newRun() : caveRunSession.restart()
                localCurrentSeed = localRun.seed
                localRunStartTick = localRun.currentTick
                localRunDeathCaptured = false
                scheduler.reset()
                localTotalSteps = 0
                let activeWand = localRun.wands[0]
                localWandController = WandController(
                    wand: activeWand,
                    manaPool: ManaPool(
                        maximum: activeWand.manaMax,
                        regenerationPerTick: activeWand.manaRegenPerTick,
                        startingMana: activeWand.manaMax
                    )
                )
            } catch {
                doubleBuffer.write(.empty)
                return
            }

        case .newRun:
            do {
                localRun = try caveRunSession.newRun()
                localCurrentSeed = localRun.seed
                localRunStartTick = localRun.currentTick
                localRunDeathCaptured = false
                scheduler.reset()
                localTotalSteps = 0
                let activeWand = localRun.wands[0]
                localWandController = WandController(
                    wand: activeWand,
                    manaPool: ManaPool(
                        maximum: activeWand.manaMax,
                        regenerationPerTick: activeWand.manaRegenPerTick,
                        startingMana: activeWand.manaMax
                    )
                )
            } catch {
                doubleBuffer.write(.empty)
                return
            }

        case .nextLevel:
            guard localRun.isLevelComplete else { return }
            guard case .notInSanctuary = localRun.sanctuaryState else { return }

            let unlockedSpellIds = RecipeRegistry.standard.recipes.map { $0.id }
            if let next = localRun.nextLevel(unlockedSpellIds: unlockedSpellIds) {
                localRun = next
                localCurrentSeed = next.seed
                localRunStartTick = next.currentTick
                localRunDeathCaptured = false
                scheduler.reset()
                localTotalSteps = 0
                if next.sanctuaryState == .notInSanctuary {
                    let activeWand = next.activeWand
                    localWandController = WandController(
                        wand: activeWand,
                        manaPool: ManaPool(
                            maximum: activeWand.manaMax,
                            regenerationPerTick: activeWand.manaRegenPerTick,
                            startingMana: activeWand.manaMax
                        )
                    )
                }
            }

        case .exitSanctuary:
            guard case .inSanctuary = localRun.sanctuaryState else { return }
            if let next = localRun.exitSanctuary() {
                localRun = next
                localCurrentSeed = next.seed
                localRunStartTick = next.currentTick
                localRunDeathCaptured = false
                scheduler.reset()
                localTotalSteps = 0
                let activeWand = next.activeWand
                localWandController = WandController(
                    wand: activeWand,
                    manaPool: ManaPool(
                        maximum: activeWand.manaMax,
                        regenerationPerTick: activeWand.manaRegenPerTick,
                        startingMana: activeWand.manaMax
                    )
                )
            }

        case .purchaseSanctuaryOffer(let offerId):
            guard case .inSanctuary = localRun.sanctuaryState else { return }
            _ = localRun.purchaseSanctuaryOffer(offerId)
        }

        caveRun = localRun
        wandController = localWandController
        totalSteps = localTotalSteps
        runStartTick = localRunStartTick
        currentSeed = localCurrentSeed
        runDeathCaptured = localRunDeathCaptured

        // Publish updated state immediately
        let bundle = SnapshotBundle.from(
            localRun,
            wandController: localWandController!,
            tickTimeUs: 0,
            publishTimeUs: 0,
            totalSteps: totalSteps,
            simulatedToWallRatio: scheduler.simulatedToWallRatio,
            worldBounds: computeWorldBounds(run: localRun)
        )
        doubleBuffer.write(bundle)
    }

    // MARK: - Helpers

    private func computeActiveChunks(run: CaveRun) -> ChunkRegion {
        let extents = run.world.extents
        let worldBounds = FixtureViewport.CellRange(
            x: extents.minX...extents.maxX,
            y: extents.minY...extents.maxY
        )

        viewportLock.lock()
        let vp = viewport
        viewportLock.unlock()

        guard let viewport = vp else {
            return ChunkRegion(x: 0...0, y: 0...0)
        }

        // Build a viewport clamped to world bounds, centered on character camera
        guard let clamped = FixtureViewport(
            drawableWidth: viewport.width,
            drawableHeight: viewport.height,
            center: run.character.cameraCenter,
            longEdgeCells: LiveViewport.longEdgeCells,
            worldBounds: worldBounds
        ) else {
            return ChunkRegion(x: 0...0, y: 0...0)
        }
        return clamped.activeChunks
    }

    private func computeWorldBounds(run: CaveRun) -> FixtureViewport.CellRange {
        let extents = run.world.extents
        return FixtureViewport.CellRange(
            x: extents.minX...extents.maxX,
            y: extents.minY...extents.maxY
        )
    }

    private func nowUs() -> UInt64 {
        UInt64(ProcessInfo.processInfo.systemUptime * 1_000_000)
    }

    // MARK: - Session State

    private struct CaveRunSession {
        var seed: UInt64
        var wands: [Wand] = []
        var level: Int = 1
        init(seed: UInt64 = 42) { self.seed = seed }
        func restart() throws -> CaveRun {
            let config = CaveBiomeRoster.config(forLevel: 1, height: 512)
            return try CaveRun(seed: seed, width: 1024, height: 512, level: 1, biomeConfig: config)
        }
        mutating func newRun() throws -> CaveRun {
            let next = seed &+ 0x9e3779b97f4a7c15
            let config = CaveBiomeRoster.config(forLevel: 1, height: 512)
            let run = try CaveRun(seed: next, width: 1024, height: 512, level: 1, biomeConfig: config)
            seed = next
            level = 1
            return run
        }
        mutating func advanceLevel() throws -> CaveRun {
            level += 1
            let next = seed &+ 0x9e3779b97f4a7c15 &* UInt64(level)
            let config = CaveBiomeRoster.config(forLevel: level, height: 512)
            let run = try CaveRun(seed: next, width: 1024, height: 512, level: level, biomeConfig: config)
            seed = next
            return run
        }
    }
}
