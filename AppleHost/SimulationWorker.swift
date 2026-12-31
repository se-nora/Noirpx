import Foundation
import GamePersistence
import GamePresentation
import InputAdapters
import SandboxScenarios
import SimulationCore
import os

/// Active-chunk viewport long edge for the simulation.
/// Kept separate from the input/render viewport (FixtureViewport.longEdgeCells = 509)
/// so the simulated region is independent of rendering scale. Matches the
/// original LiveViewport value on main (300).
private let simulationActiveLongEdgeCells = 300

/// Runs the simulation on a dedicated thread `com.noirpx.simulation` at a fixed
/// 60 Hz tick rate. Owns `CaveRun` (or, with a streamed-run start, a
/// `StreamedRun`), `FixedTickScheduler`, and `WandController`.
/// Communicates with the main thread via a double-buffered `SnapshotBundle`
/// and an `InputSlot` for latest-value input plus a FIFO command queue for
/// world-mutating actions.
final class SimulationWorker {
    // Thread and synchronization
    private let condition = NSCondition()
    /// Read directly only by `TestWatch`; everything else uses `readFront`.
    let doubleBuffer: DoubleBuffer<SnapshotBundle>
    private let inputSlot: InputSlot
    private var thread: Thread?
    private let threadExitSemaphore: DispatchSemaphore

    // Worker-owned state (only accessed on worker thread)
    private var caveRun: CaveRun?
    /// The streamed run in streamed mode. At most one of `caveRun` and
    /// `streamedRun` is non-nil. Mutated in place: a copy would share the
    /// world's chunk storage and force a copy-on-write of it.
    private var streamedRun: StreamedRun?
    /// The current streamed run's camera, the run's residency input: fresh at
    /// every streamed run start, advanced once per successful step. Written
    /// only here; internal so tests can read it.
    private(set) var streamedRunCamera = StreamedRunCamera()
    /// Set once the current streamed run's advance has thrown and been logged.
    private var streamedRunFailureLogged = false
    private var scheduler = FixedTickScheduler()
    private var wandController: WandController?
    /// Where and when the held explosion brush last fired.
    private var paintedBlastTrail = PaintedBlastTrail()
    private var worldBounds: FixtureViewport.CellRange?
    private var worldSize: (Int, Int) = (0, 0)
    private var totalSteps: UInt64 = 0
    /// The save slots of the current run, deleted when it dies. Replaced at
    /// every run start and load; a level change or sanctuary keeps it.
    private var runSaveLedger = RunSaveLedger(identity: nil)
    private var currentSeed: UInt64 = 42
    private var caveRunSession: CaveRunSession
    
    // Previous snapshot for dirty rect computation
    private var previousSnapshot: SimulationSnapshot?

    /// When each creature entered its animation state, kept across the bundles
    /// of one run generation. `beginRunGeneration()` alone resets it.
    private var creatureAnimationTracking = CreatureAnimationTracking.runStart

    // Sandbox mode (scripted scenario playback), exclusive with the cave-run and
    // streamed-run modes: while a scenario is installed `caveRun`, `streamedRun`,
    // and `wandController` are nil.
    private var sandboxRunner: SandboxRunner?
    /// Error text once `step()` threw; playback holds at that tick.
    private var sandboxFailure: String?
    private var sandboxScenarioId: String?
    /// Set by every scenario start, even one whose runner failed to build, so
    /// `endSandbox()` knows a sandbox (or failure) bundle may be published.
    private var sandboxActive = false
    /// Bumped on every run start and published in each bundle, so the renderer
    /// can tell apart runs with equal seed and level.
    private var runGeneration: UInt64 = 0
    /// Run generation of the headless exit-shaft job (`.clearExitShaft`); nil
    /// when no job runs. `enqueueExitShaft` ends it.
    private var exitShaftGeneration: UInt64?

    /// Audio playback injected from the host. Set once before `start()` from
    /// the main thread; thereafter read only on the worker thread when creating
    /// new `CaveRun` instances in `applyRunControl`.
    private var audioPlayback: AudioPlayback?

    /// Receives, for the duration of one tick, an occlusion view over the last
    /// published snapshot (`refreshOcclusionWorld`). Set once before `start()`
    /// from the main thread; thereafter used only on the worker thread.
    private var occlusionSink: (any AudioOcclusionWorldSink)?
    /// Run generation of the world this worker last installed into
    /// `occlusionSink`; non-nil iff the worker has a world installed.
    private var installedOcclusionGeneration: UInt64?

    // Viewport (write from main thread, read on worker to compute activeChunks)
    private var viewport: FixtureViewport?
    private let viewportLock = OSAllocatedUnfairLock()

    // Run-start bookkeeping (restart/newRun/loadRun). `runStartsEnqueued` is
    // bumped on the main thread, `runStartsAppliedCount` on the worker after the
    // command has been processed and its baseline bundle (if any) written.
    private let runStartLock = OSAllocatedUnfairLock()
    private var runStartsEnqueued: UInt64 = 0
    private var runStartsAppliedCount: UInt64 = 0

    // Lifecycle
    private var isRunning = false
    private var shouldStop = false
    /// When true, the worker skips advancing the simulation but still drains
    /// commands so run-control (.restart, .newRun) works from any screen.
    private var isPaused = false

    /// Start of the current streamed run, which `restart` repeats; nil while
    /// the current mode is the Cave Run.
    private var activeStreamedStart: StreamedRun.Start?

    /// Where the consumed inputs of each run are recorded (`--record-replay`);
    /// nil when recording is off. Set once in `init`.
    private let replayRecorder: ReplayRecorder?
    /// True while this worker's own `startRecording` succeeded and its file is
    /// open. A worker that did not open the file never records or stops it.
    private var ownsReplayRecording = false
    /// Tick of the line last recorded into the current file; the next line is
    /// `replayTick + 1`. Separate from `totalSteps`, which resets on a clock
    /// reset and skips steps that throw or find the run dead. Touched on the
    /// worker thread only (the test thread for a worker never started).
    private var replayTick: UInt64 = 0

    /// Microsecond clock every tick and publish sample reads. Precondition:
    /// monotonic, never decreasing (interval subtraction traps otherwise).
    private let timingClock: @Sendable () -> UInt64
    /// One tick and one publish sample per published tick, recorded on the
    /// publishing thread and drained by the main thread each frame.
    private let timingLog = WorkerTimingLog(capacity: 600)

    /// Monotonic microseconds since boot. Never decreases, as `timingClock`
    /// requires.
    static let uptimeMicroseconds: @Sendable () -> UInt64 = {
        UInt64(ProcessInfo.processInfo.systemUptime * 1_000_000)
    }

    /// Worker count of the phased schedule every Cave Run of the app host
    /// runs on: 2 on a machine with 2 or more active cores, otherwise 1.
    static let hostPhasedWorkerCount = ProcessInfo.processInfo.activeProcessorCount >= 2 ? 2 : 1

    /// Rows the exit-shaft job empties under the character's body each tick, from
    /// the row under its feet down. `FixtureCharacter.advance` caps the fall at 12
    /// quarter-cells, 3 cells, a tick and tests the row under the body before each
    /// one-cell step (rows `y - 1` to `y - 3`), then the row under where it stops
    /// for `grounded` (at most `y - 4`). The next tick's rows start at most 3 rows
    /// lower, so the rows of consecutive ticks leave no gap.
    static let exitShaftRowsPerTick = 4

    /// - Parameter phasedWorkerCount: Worker count of the phased schedule of
    ///   every Cave Run this worker builds or restores; tests pass their own.
    /// - Parameter replayRecorder: Records the input each tick of each run
    ///   consumes into one file per run; nil records nothing.
    /// - Parameter timingClock: Microseconds read around each tick and each
    ///   publish; must never decrease. Tests pass a scripted clock.
    /// - Parameter startingRunCache: Serves the Cave Runs this worker starts;
    ///   nil, as in the game, generates every run.
    init(
        phasedWorkerCount: Int = SimulationWorker.hostPhasedWorkerCount,
        replayRecorder: ReplayRecorder? = nil,
        timingClock: @escaping @Sendable () -> UInt64 = SimulationWorker.uptimeMicroseconds,
        startingRunCache: StartingRunCache? = nil
    ) {
        self.replayRecorder = replayRecorder
        self.timingClock = timingClock
        self.doubleBuffer = DoubleBuffer(initial: .empty)
        self.inputSlot = InputSlot()
        self.threadExitSemaphore = DispatchSemaphore(value: 0)
        self.caveRunSession = CaveRunSession(phasedWorkerCount: phasedWorkerCount, startingRunCache: startingRunCache)
    }

    // MARK: - Public API (called from MainActor)

    /// Injects an `AudioPlayback` implementation (e.g., `AudioEngine`) so that
    /// every new `CaveRun` created by the worker receives it via
    /// `CaveRun.setAudioPlayback`. Must be called before `start()` or before
    /// the first run-control command is processed.
    func setAudioPlayback(_ playback: AudioPlayback?) {
        audioPlayback = playback
    }

    /// Injects the engine that receives the per-tick occlusion world. Must be
    /// called before `start()`.
    func setAudioOcclusionSink(_ sink: (any AudioOcclusionWorldSink)?) {
        occlusionSink = sink
    }

    /// Grants `.craftAnywhere` to every run this worker starts or loads (the
    /// `--craft-anywhere` launch argument). Call before `start()` or before the
    /// first run-control command is processed.
    func grantCraftAnywhere() {
        grantedPerks = [.craftAnywhere]
    }

    private var grantedPerks: Set<PerkType> = []

    /// Optional synchronous progress observer emitted during `CaveRun.init`.
    /// Called on the worker thread; the caller is responsible for hopping to
    /// the main thread for UI updates. Defaults to `nil`.
    private var progressCallback: (@Sendable (SimulationProgress) -> Void)?

    /// Registers a progress callback forwarded to every `CaveRun` created by
    /// this worker. Must be called before `start()`.
    func setProgressCallback(_ callback: (@Sendable (SimulationProgress) -> Void)?) {
        progressCallback = callback
    }

    /// Called on the worker thread when a save completes successfully.
    /// Provides the request id, the slot index and `SaveSlotMetadata` for the
    /// saved slot. Every `.saveRun` command ends in exactly one of this and
    /// `onSaveFailed`.
    var onSaveCompleted: ((UInt64, Int, SaveSlotMetadata) -> Void)?

    /// Called on the worker thread when a save fails or is refused.
    /// Provides the request id, the slot index and the error.
    var onSaveFailed: ((UInt64, Int, Error) -> Void)?

    /// Called on the worker thread when a load completes (baseline bundle
    /// already published to the double buffer). Provides the request id, the
    /// slot and the loaded run's streamed start (nil for a Cave Run).
    var onLoadCompleted: ((UInt64, Int, StreamedRun.Start?) -> Void)?

    /// Called on the worker thread when a load fails.
    /// Provides the request id, the slot index and the error.
    var onLoadFailed: ((UInt64, Int, Error) -> Void)?

    /// Called on the worker thread once a dead run's save slots have been
    /// deleted. Provides the slots it tried to delete (ascending, possibly
    /// none) and the message of the first one that could not be deleted.
    var onRunSavesDeleted: (([Int], String?) -> Void)?

    /// Called on the worker thread when a scenario fails: its runner could not
    /// be built (the front buffer then holds `.empty`) or a step threw
    /// (playback holds at that tick). Provides the scenario id and error text.
    var onSandboxFailed: ((_ scenarioId: String, _ message: String) -> Void)?

    /// Called on the worker thread when `.nextLevel` or `.exitSanctuary` could
    /// not build the next level; the run stays latched at the exit or in its
    /// sanctuary. Provides the generation of that run.
    var onNextLevelFailed: ((_ runGeneration: UInt64) -> Void)?

    /// Called immediately after a bundle is published to the double buffer.
    /// Runs synchronously, in publish order, on the publishing thread (the
    /// worker thread, or the caller of `pump(steps:)` in tests). Copy out what
    /// you need; keep nothing of the bundle after the call.
    var onBundlePublished: ((_ bundle: SnapshotBundle) -> Void)?

    /// Called on the worker thread when a `.tryCraft` command settles:
    /// `delivered` is true when the spell is in the wand.
    var onCraftSettled: ((_ request: UInt64, _ delivered: Bool) -> Void)?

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

    /// Stops the worker thread. Blocks until the thread exits; returns at once
    /// for a worker whose thread was never started. Closes an open replay file.
    func stop() {
        guard thread != nil else {
            finishReplayRecording()
            return
        }
        condition.lock()
        shouldStop = true
        condition.unlock()
        condition.broadcast()
        // Wait for thread to exit via semaphore
        threadExitSemaphore.wait()
        finishReplayRecording()
    }

    /// Pauses or resumes simulation advancement. Called from MainActor when
    /// `GameModel.appScreen` changes between screens that advance the
    /// simulation (`.playing` and `.sandbox`, see `AppScreen.advancesSimulation`)
    /// and those that do not. When paused, `pump(steps:)` still drains and
    /// processes commands but skips stepping the installed scenario or cave run.
    func setSimulationPaused(_ paused: Bool) {
        condition.lock()
        isPaused = paused
        condition.unlock()
        if paused {
            inputSlot.clearPaintPress()
        }
        condition.broadcast()
    }

    /// Writes the latest input snapshot (MainActor, each frame). The worker
    /// reads its held fields, `jump`, `paintPressed`, `paintPressCell` and
    /// `castPressed`. It ignores `paintClicks`, `paintStrokes`,
    /// `fluidActions`, `craftingActions`, `wandSlotDelta` and `runControl`;
    /// those actions go only through `enqueueCommand` and `enqueueRunStart`.
    func writeInput(_ snapshot: InputSnapshot) {
        inputSlot.write(snapshot)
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

    /// Reads the front buffer with its publication time (`ProcessInfo.systemUptime`
    /// seconds), both from one lock acquisition. Called from MainActor each frame.
    func readFrontPublished() -> (bundle: SnapshotBundle, publishedAt: Double) {
        let published = doubleBuffer.readPublished()
        return (bundle: published.value, publishedAt: published.publishedAt)
    }

    /// Moves the tick and publish samples recorded since the last drain into
    /// `drain`, oldest first, and empties the store. Called from MainActor
    /// each frame; never waits on the worker beyond a short lock.
    func drainTimingSamples(into drain: inout WorkerTimingDrain) {
        timingLog.drain(into: &drain)
    }

    /// Drops the samples not yet drained (telemetry reset).
    func discardTimingSamples() {
        timingLog.discardAll()
    }

    /// Enqueues a world-mutating command with a target tick (main thread).
    func enqueueCommand(_ command: SimulationCommand, targetTick: UInt64) {
        inputSlot.enqueueCommand(command, targetTick: targetTick)
    }

    /// Enqueues a run-start command (restart/newRun/loadRun) at targetTick 0
    /// and returns its request number. Once `runStartsApplied()` reaches that
    /// number, the front buffer holds that run's bundle, or `.empty` if the run
    /// could not be built; a refused load keeps the previous bundle.
    @discardableResult
    func enqueueRunStart(_ command: SimulationCommand) -> UInt64 {
        runStartLock.lock()
        runStartsEnqueued += 1
        let request = runStartsEnqueued
        inputSlot.enqueueCommand(command, targetTick: 0)
        runStartLock.unlock()
        return request
    }

    /// Number of run-start commands the worker has finished processing.
    func runStartsApplied() -> UInt64 {
        runStartLock.lock()
        defer { runStartLock.unlock() }
        return runStartsAppliedCount
    }

    private func markRunStartApplied() {
        runStartLock.lock()
        runStartsAppliedCount += 1
        runStartLock.unlock()
    }

    // MARK: - Internal test accessors

    /// When true, `.nextLevel` and `.exitSanctuary` treat the build as failed.
    /// Valid only while the thread is not running.
    internal var failsNextLevelBuildForTesting = false

    /// When true, the next Cave Run advance throws before stepping, as a
    /// failing step would. Valid only while the thread is not running.
    internal var failsNextAdvanceForTesting = false

    /// Called inside every timed publish window, after the bundle is built and
    /// before it is written, so a test can make the build take time.
    internal var onPublishBuildForTesting: (() -> Void)?

    private struct InjectedAdvanceFailure: Error {}

    /// Number of run-start commands enqueued so far (for testing).
    internal func runStartsEnqueuedCount() -> UInt64 {
        runStartLock.lock()
        defer { runStartLock.unlock() }
        return runStartsEnqueued
    }

    /// Drains commands from the input slot up to `upToTick` (for testing).
    internal func drainTestCommands(upToTick: UInt64) -> [SimulationCommand] {
        inputSlot.drainCommands(upToTick: upToTick)
    }

    /// Completed ticks and session digest of the installed scenario runner;
    /// `nil` outside sandbox mode. Valid only while the thread is not running.
    internal var sandboxStateForTesting: (completedTicks: Int, sessionDigest: UInt64)? {
        guard let runner = sandboxRunner else { return nil }
        return (runner.tick, runner.run.sessionDigest)
    }

    /// Seed the next restart or level of a cave run derives from. Valid only
    /// while the thread is not running.
    internal var sessionSeedForTesting: UInt64 {
        caveRunSession.seed
    }

    /// The cave run's active wand; nil outside cave-run mode. Valid only while the thread is not running.
    internal var runActiveWandForTesting: Wand? { caveRun?.wands.first }

    /// The worker's wand controller. Valid only while the thread is not running.
    internal var wandControllerForTesting: WandController? {
        get { wandController }
        set { wandController = newValue }
    }

    /// The cave run; nil outside cave-run mode. Valid only while the thread is not running.
    internal var caveRunForTesting: CaveRun? {
        get { caveRun }
        set { caveRun = newValue }
    }

    /// The streamed run; nil outside streamed mode. Valid only while the thread is not running.
    internal var streamedRunForTesting: StreamedRun? {
        get { streamedRun }
        set { streamedRun = newValue }
    }

    /// The cave run session's modifiers. Valid only while the thread is not running.
    internal var caveRunSessionModifiersForTesting: RunModifiers {
        get { caveRunSession.modifiers }
        set { caveRunSession.modifiers = newValue }
    }

    /// The generation the next published bundle carries. Valid only while the thread is not running.
    internal var runGenerationForTesting: UInt64 { runGeneration }

    /// The creature animation tracking the next published bundle continues. Valid only while the thread is not running.
    internal var creatureAnimationTrackingForTesting: CreatureAnimationTracking { creatureAnimationTracking }

    /// Run generation of the exit-shaft job; nil when none runs. Valid only while the thread is not running.
    internal var exitShaftGenerationForTesting: UInt64? { exitShaftGeneration }

    /// Writes `bundle` to the front buffer, as a publish would. Valid only
    /// while the thread is not running.
    internal func publishForTesting(_ bundle: SnapshotBundle,
                                    publishedAt: Double = ProcessInfo.processInfo.systemUptime) {
        doubleBuffer.write(bundle, publishedAt: publishedAt)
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

            pump(steps: steps)

            nextFireTime = fireTime + scheduler.interval
        }
    }

    /// One loop iteration without the clock. Always drains due commands, so
    /// run control (.restart, .newRun, .startSandbox) is processed even when
    /// paused (e.g. starting a run from the title screen); then, unless paused,
    /// advances `steps` ticks of the installed scenario, else of the cave run.
    /// `runLoop` calls it on the worker thread; tests call it on a worker whose
    /// thread was never started.
    func pump(steps: Int) {
        defer { clearOcclusionWorld() }
        refreshOcclusionWorld()
        condition.lock()
        let paused = isPaused
        condition.unlock()

        drainAndProcessCommands(upToTick: totalSteps + 1)

        guard !paused, steps > 0 else { return }
        if sandboxRunner != nil {
            advanceSandbox(steps: steps)
        } else if caveRun != nil || streamedRun != nil {
            for _ in 0..<steps {
                advanceRun()
            }
        }
    }

    /// Drains and processes commands due at or before `upToTick`.
    /// Run-control commands (restart/newRun/startBossArena/nextLevel/exitSanctuary, sanctuary
    /// purchase, perk take, shop reroll and wand assembly, gold and wand part grants, and exit-shaft
    /// request) have targetTick=0 and are applied immediately. Other commands apply when targetTick == upToTick.
    private func drainAndProcessCommands(upToTick: UInt64) {
        let commands = inputSlot.drainCommands(upToTick: upToTick)
        // if !commands.isEmpty { NSLog("[Worker] draining %d commands, upToTick=%llu", commands.count, upToTick) }
        for command in commands {
            syncOcclusionWorld()
            switch command {
            case .restart(let newSeed):
                endSandbox()
                beginRunGeneration()
                if let start = activeStreamedStart {
                    if applyStreamedRunControl(seed: newSeed ? nextSessionSeed(nil) : caveRunSession.seed, start: start) {
                        restartReplayRecording()
                    }
                } else if applyRunControl({ try newSeed ? caveRunSession.newRun(modifiers: caveRunSession.modifiers) : caveRunSession.restart() }) {
                    runSaveLedger = RunSaveLedger(identity: UUID())
                    restartReplayRecording()
                }
                markRunStartApplied()
            case let .newRun(seed, modifiers):
                endSandbox()
                beginRunGeneration()
                activeStreamedStart = nil
                if applyRunControl({ try caveRunSession.newRun(seed: seed, modifiers: modifiers) }) {
                    runSaveLedger = RunSaveLedger(identity: UUID())
                    restartReplayRecording()
                }
                markRunStartApplied()
            case .startBossArena(let seed):
                endSandbox()
                beginRunGeneration()
                activeStreamedStart = nil
                if applyRunControl({ try caveRunSession.bossArenaRun(seed: seed) }) {
                    runSaveLedger = RunSaveLedger(identity: UUID())
                    restartReplayRecording()
                }
                markRunStartApplied()
            case let .newStreamedRun(seed, start):
                endSandbox()
                beginRunGeneration()
                activeStreamedStart = start
                if applyStreamedRunControl(seed: nextSessionSeed(seed), start: start) {
                    restartReplayRecording()
                }
                markRunStartApplied()
            case .startSandbox(let scenario):
                beginRunGeneration()
                applySandboxStart(scenario)
                finishReplayRecording()
                markRunStartApplied()
            case .endSandbox:
                endSandbox()
            case .nextLevel:
                if var run = caveRun, run.isLevelComplete,
                   case .notInSanctuary = run.sanctuaryState {
                    let unlockedSpellIds = RecipeRegistry.standard.recipes.map { $0.id }
                    let next = failsNextLevelBuildForTesting ? nil : run.nextLevel(unlockedSpellIds: unlockedSpellIds)
                    if let next {
                        beginRunGeneration()
                        if applyRunControl({ next }) {
                            restartReplayRecording()
                        }
                    } else {
                        onNextLevelFailed?(runGeneration)
                    }
                }
            case .exitSanctuary:
                if var run = caveRun, case .inSanctuary = run.sanctuaryState {
                    let next = failsNextLevelBuildForTesting ? nil : run.exitSanctuary()
                    if let next {
                        beginRunGeneration()
                        if applyRunControl({ next }) {
                            restartReplayRecording()
                        }
                    } else {
                        onNextLevelFailed?(runGeneration)
                    }
                }
            case .purchaseSanctuaryOffer(let offerId):
                if var run = caveRun, case .inSanctuary = run.sanctuaryState {
                    _ = run.purchaseSanctuaryOffer(offerId)
                    applyRunControl { run }
                }
            case .takeSanctuaryPerk(let perk):
                // Applying the run rebuilds the wand controller, so wand perks act on the next cast.
                if var run = caveRun, case .inSanctuary = run.sanctuaryState,
                   case .taken = run.takeSanctuaryPerk(perk) {
                    applyRunControl { run }
                }
            case .rerollSanctuaryShop:
                if var run = caveRun, case .inSanctuary = run.sanctuaryState,
                   run.rerollSanctuaryShop(unlockedSpellIds: RecipeRegistry.standard.recipes.map { $0.id }) == .rerolled {
                    applyRunControl { run }
                }
            case let .assembleWand(coreId, gripId, emitterId):
                // Applying the run rebuilds the wand controller: idle, full mana.
                if var run = caveRun, case .inSanctuary = run.sanctuaryState,
                   run.assembleWand(coreId: coreId, gripId: gripId, emitterId: emitterId) == .assembled {
                    applyRunControl { run }
                }
            case .grantWandParts:
                if var run = caveRun, case .inSanctuary = run.sanctuaryState {
                    run.grantHeadlessWandParts()
                    applyRunControl { run }
                }
            case .grantGold(let amount):
                if var run = caveRun, case .inSanctuary = run.sanctuaryState {
                    run.grantGold(amount)
                    applyRunControl { run }
                }
            case let .saveRun(slot, request):
                if let run = streamedRun {
                    // Encoded in full before the store touches the slot; a dead run is refused.
                    do {
                        let bytes = try RunSavePreparation.streamedSaveBytes(run: run, wands: wandController)
                        var metadata = SaveSlotMetadataExtraction().metadata(
                            from: run, slot: slot, date: Date(), fileSize: bytes.count
                        )
                        metadata.runIdentity = runSaveLedger.identity
                        try SaveStore.effectiveShared.save(slot: slot, runBytes: bytes, metadata: metadata)
                        runSaveLedger.recordSaved(slot: slot)
                        onSaveCompleted?(request, slot, metadata)
                    } catch {
                        onSaveFailed?(request, slot, error)
                    }
                    break
                }
                guard let run = caveRun, let wc = wandController else {
                    onSaveFailed?(request, slot, RunSaveRefusal.noActiveRun)
                    break
                }
                do {
                    let saveState = try RunSavePreparation.saveState(run: run, wandController: wc)
                    let bytes = try SaveCodec().encodeRun(saveState)
                    var metadata = SaveSlotMetadataExtraction().metadata(
                        from: run, slot: slot, date: Date(), fileSize: bytes.count
                    )
                    metadata.runIdentity = runSaveLedger.identity
                    try SaveStore.effectiveShared.save(slot: slot, runBytes: bytes, metadata: metadata)
                    runSaveLedger.recordSaved(slot: slot)
                    onSaveCompleted?(request, slot, metadata)
                } catch {
                    onSaveFailed?(request, slot, error)
                }
            case let .loadRun(slot, bytes, runIdentity, request):
                applyLoad(slot: slot, bytes: bytes, runIdentity: runIdentity, request: request)
            case let .loadRunFromSlot(payload, request):
                // A failed read changes nothing: no sandbox end, no new generation.
                let bytes: [UInt8]
                do {
                    bytes = try payload.readBytes()
                } catch {
                    onLoadFailed?(request, payload.slot, error)
                    markRunStartApplied()
                    break
                }
                applyLoad(slot: payload.slot, bytes: bytes, runIdentity: payload.metadata.runIdentity,
                          request: request)
            case let .tryCraft(spell, request):
                onCraftSettled?(request, deliverCraft(spell))
            case .clearExitShaft(let generation):
                // A request for a run already replaced starts nothing.
                exitShaftGeneration = caveRun != nil && generation == runGeneration ? generation : nil
            default:
                // Regular commands require existing caveRun
                if caveRun != nil {
                    applyCommand(command, run: &caveRun!)
                } else if streamedRun != nil {
                    applyStreamedCommand(command)
                }
            }
        }
        syncOcclusionWorld()
    }

    /// Loads the run of save `bytes` from `slot` (a streamed run if they start
    /// with `StreamedRunCodec.magic`, else a Cave Run keeping `runIdentity`),
    /// reports to `onLoadCompleted` or `onLoadFailed`, and marks the run start
    /// applied. A refused save changes nothing.
    private func applyLoad(slot: Int, bytes: [UInt8], runIdentity: UUID?, request: UInt64) {
        // Decoded in full before anything changes: a refused save leaves the
        // current run, sandbox and generation as they were.
        if bytes.starts(with: StreamedRunCodec.magic) {
            // A streamed run carries the identity from its sidecar; a legacy
            // streamed save passes nil, and nil never matches nil.
            do {
                let loaded = try StreamedRunCodec().decode(bytes, workers: caveRunSession.phasedWorkerCount)
                endSandbox()
                beginRunGeneration()
                installStreamedRun(loaded.run, camera: StreamedRunCamera(), wandController: loaded.wand, identity: runIdentity)
                restartReplayRecording()
                runSaveLedger.recordLoaded(slot: slot)
                onLoadCompleted?(request, slot, loaded.run.start)
                // A save of a run already dead (an older build wrote one) is
                // deleted now. After the load is reported, so the model
                // shows a delete failure instead of clearing it with the
                // load's status.
                deleteRunSavesIfDead()
            } catch {
                onLoadFailed?(request, slot, error)
            }
            markRunStartApplied()
            return
        }
        do {
            let state = try SaveCodec().decodeRun([UInt8](bytes))
            var newRun = try CaveRun.restore(from: state, schedule: caveRunSession.schedule())
            newRun.setAudioPlayback(audioPlayback)
            // Rebuild wand controller with restored runtime state for active wand.
            // Secondary wands are created with default runtime state.
            let activeWand = newRun.wands[0]
            var wc = WandController(
                wand: activeWand,
                manaPool: ManaPool(
                    maximum: activeWand.manaMax,
                    regenerationPerTick: activeWand.manaRegenPerTick,
                    startingMana: activeWand.manaMax
                ),
                seed: newRun.seed,
                wandIndex: 0
            )
            if state.wandRuntimes.indices.contains(0) {
                wc.restoreRuntimeState(state.wandRuntimes[0])
            }
            endSandbox()
            beginRunGeneration()
            // Sync session seed from restored run so restart/level flows match.
            caveRunSession = CaveRunSession(seed: newRun.seed, modifiers: newRun.modifiers, phasedWorkerCount: caveRunSession.phasedWorkerCount, startingRunCache: caveRunSession.startingRunCache)
            applyNewRun(&newRun, wandController: wc)
            restartReplayRecording()
            runSaveLedger = RunSaveLedger(identity: runIdentity)
            runSaveLedger.recordLoaded(slot: slot)
            onLoadCompleted?(request, slot, nil)
            // A save of a run already dead (an older build wrote one) is
            // deleted now. After the load is reported, so the model
            // shows a delete failure instead of clearing it with the
            // load's status.
            deleteRunSavesIfDead()
        } catch {
            onLoadFailed?(request, slot, error)
        }
        markRunStartApplied()
    }

    /// Installs the world of the last published bundle into `occlusionSink`
    /// when it belongs to the current run, else clears what this worker
    /// installed. A streamed run, a sandbox and the title have no `caveRun`
    /// and so no world. The bundle read is one tick stale at most.
    private func refreshOcclusionWorld() {
        guard let occlusionSink else { return }
        guard caveRun != nil else {
            clearOcclusionWorld()
            return
        }
        let bundle = doubleBuffer.read()
        guard bundle.runGeneration == runGeneration else {
            clearOcclusionWorld()
            return
        }
        occlusionSink.setTickOcclusionWorld(SnapshotWorldProvider(snapshot: bundle.snapshot))
        installedOcclusionGeneration = runGeneration
    }

    /// Re-installs after a run control command changed `runGeneration`.
    private func syncOcclusionWorld() {
        if installedOcclusionGeneration != runGeneration {
            refreshOcclusionWorld()
        }
    }

    private func clearOcclusionWorld() {
        guard installedOcclusionGeneration != nil else { return }
        occlusionSink?.setTickOcclusionWorld(nil)
        installedOcclusionGeneration = nil
    }

    /// Puts a crafted spell into the firing wand's `slotIndexForNewSpell`. In a
    /// Cave Run, `CaveRun.wands[0]` owns the slots: the run takes the spell first
    /// and the controller copies that one slot, so its other slots keep their live
    /// cooldowns. A streamed run has no `CaveRun`; the controller takes it
    /// directly. False, changing nothing, when no run is loaded, `CraftingGating`
    /// refuses or the run refuses the slot.
    private func deliverCraft(_ spell: Spell) -> Bool {
        guard var wc = wandController else { return false }
        if var run = caveRun {
            guard CraftingGating.isAllowed(
                outcome: run.outcome, sanctuaryState: run.sanctuaryState, perks: run.activePerks),
                let wand = run.wands.first else { return false }
            guard wc.wand.slots.count == wand.slots.count else {
                assertionFailure("controller and run active wand capacity diverged"); return false
            }
            let slot = wand.slotIndexForNewSpell
            guard run.placeSpellInActiveWand(spell, at: slot) == .applied else { return false }
            caveRun = run
            wc.wand.slots[slot] = run.activeWand.slots[slot]
            wandController = wc
            return true
        }
        guard streamedRun != nil, CraftingGating.isAllowed(
            outcome: .playing, sanctuaryState: .notInSanctuary, perks: grantedPerks) else { return false }
        wc.setSpell(spell, at: wc.wand.slotIndexForNewSpell)
        wandController = wc
        return true
    }

    /// Seed of a new run: `seed`, or the session seed advanced by the same
    /// step `CaveRunSession.newRun` takes.
    private func nextSessionSeed(_ seed: UInt64?) -> UInt64 {
        seed ?? (caveRunSession.seed &+ 0x9e3779b97f4a7c15)
    }

    /// Starts a streamed run at `start` from `seed` (recentering
    /// behind the loading screen) and publishes its baseline bundle. On
    /// success the session keeps `seed`; on failure, like `applyRunControl`,
    /// emits error progress and writes `.empty`. Returns true when the run was
    /// installed.
    @discardableResult
    private func applyStreamedRunControl(seed: UInt64, start: StreamedRun.Start) -> Bool {
        do {
            var camera = StreamedRunCamera()
            let newRun = try StreamedRun(seed: seed, start: start, workers: caveRunSession.phasedWorkerCount) {
                camera.residency(focus: $0)
            }
            installStreamedRun(newRun, camera: camera, wandController: .streamedRunStart(seed: newRun.seed), identity: UUID())
            return true
        } catch {
            progressCallback?(SimulationProgress(stage: .error, message: error.localizedDescription))
            doubleBuffer.write(.empty)
            onBundlePublished?(.empty)
            return false
        }
    }

    /// The header of the installed run's replay file; nil when no run is
    /// installed. A streamed run has a fixed world size, level 1 and no
    /// modifiers.
    private func replayRunInfo() -> ReplayRunInfo? {
        if let run = caveRun {
            return ReplayRunInfo(
                seed: run.seed, width: run.size.width, height: run.size.height,
                level: run.level, biome: run.biomeName, startTick: 0,
                modifiers: run.modifiers.rawValue
            )
        }
        if let run = streamedRun {
            let cells = StreamedWorld.worldCells
            return ReplayRunInfo(
                seed: run.seed, width: cells.maxX - cells.minX + 1, height: cells.maxY - cells.minY + 1,
                level: 1, biome: run.biomeName, startTick: 0, modifiers: nil
            )
        }
        return nil
    }

    /// Records the input one tick consumed, if this worker owns an open file.
    /// A failed write closes the file and logs why.
    private func recordReplayTick(_ snapshot: InputSnapshot) {
        guard ownsReplayRecording, let replayRecorder else { return }
        replayTick &+= 1
        if !replayRecorder.record(snapshot: snapshot, tick: replayTick) {
            finishReplayRecording()
        }
    }

    /// Closes this worker's replay file, if it has one, and logs the outcome.
    private func finishReplayRecording() {
        guard ownsReplayRecording, let recorder = replayRecorder else { return }
        ownsReplayRecording = false
        do {
            let url = try recorder.stopRecording()
            NSLog("[SimulationWorker] replay saved: %@", url.path)
        } catch {
            NSLog("[SimulationWorker] replay failed: %@", String(describing: error))
        }
    }

    /// Closes the current replay file and opens one for the run just
    /// installed. A failed start leaves this worker unrecorded: the recorder's
    /// open file, if another worker holds it, stays that worker's.
    private func restartReplayRecording() {
        finishReplayRecording()
        guard let recorder = replayRecorder, let info = replayRunInfo() else { return }
        do {
            let url = try recorder.startRecording(runInfo: info)
            ownsReplayRecording = true
            replayTick = info.startTick
            NSLog("[SimulationWorker] replay recording: %@", url.path)
        } catch {
            NSLog("[SimulationWorker] replay not recorded: %@", String(describing: error))
        }
    }

    /// Makes `run` the active run (a new start's, or one a load decoded)
    /// with `camera` as its residency input, and publishes its baseline
    /// bundle. The session and `restart` keep the run's seed and start.
    /// `wandController` becomes the run's wand: a new start passes
    /// `WandController.streamedRunStart(seed:)`, a load the wand state its
    /// save decoded to. A streamed run carries `identity` from its sidecar;
    /// a new or restarted run mints a fresh one; a legacy streamed load
    /// passes nil. The ledger starts with that identity.
    private func installStreamedRun(_ run: StreamedRun, camera: StreamedRunCamera,
                                    wandController: WandController, identity: UUID?) {
        runSaveLedger = RunSaveLedger(identity: identity)
        caveRun = nil
        streamedRun = run
        streamedRunCamera = camera
        activeStreamedStart = run.start
        resetPaintedBlast()
        caveRunSession.seed = run.seed
        caveRunSession.modifiers = .none
        streamedRunFailureLogged = false
        scheduler.reset()
        totalSteps = 0
        self.wandController = wandController
        let bundle = SnapshotBundle.from(
            streamed: run,
            wandController: wandController,
            activePerks: grantedPerks,
            totalSteps: 0,
            simulatedToWallRatio: scheduler.simulatedToWallRatio,
            animationTracking: &creatureAnimationTracking,
            runGeneration: runGeneration
        )
        doubleBuffer.write(bundle)
        onBundlePublished?(bundle)
        previousSnapshot = nil
    }

    /// Forgets the explosion brush's trail and its unconsumed press: neither
    /// carries over into another run.
    private func resetPaintedBlast() {
        inputSlot.clearPaintPress()
        paintedBlastTrail.reset()
    }

    /// Starts a new run generation: a run start, level change or sanctuary
    /// exit. Samples of the previous generation not yet drained are dropped, and
    /// so is its creature animation tracking.
    private func beginRunGeneration() {
        runGeneration &+= 1
        timingLog.discardAll()
        creatureAnimationTracking = .runStart
    }

    /// Applies a run-control command that produces a new `CaveRun`. Writes a
    /// baseline bundle immediately so the main thread sees the new world
    /// within the same frame (no visual stutter). Returns true when the run
    /// was installed; false when `makeRun` returned nil or threw.
    @discardableResult
    private func applyRunControl(_ makeRun: () throws -> CaveRun?) -> Bool {
        do {
            guard var newRun = try makeRun() else { return false }
            // Inject audio playback into every new run so simulation can emit
            // AudioEvent on the fixed tick.
            newRun.setAudioPlayback(audioPlayback)
            applyNewRun(&newRun)
            return true
        } catch {
            // Emit error progress so the UI can show a failure state instead of
            // hanging on the loading screen. Writing `.empty` keeps the existing
            // "no valid bundle" contract in GameModel.update().
            progressCallback?(SimulationProgress(stage: .error, message: error.localizedDescription))
            doubleBuffer.write(.empty)
            onBundlePublished?(.empty)
            return false
        }
    }

    /// Applies a newly created `CaveRun` as the active run, resetting the
    /// scheduler, total steps, and publishing a baseline bundle.
    /// - Parameter wandController: Optional pre-built wand controller (used for
    ///   load, where runtime state must be restored from the save). When nil,
    ///   a fresh controller is created (used for newRun / restart).
    private func applyNewRun(_ newRun: inout CaveRun, wandController: WandController? = nil) {
        sandboxRunner = nil
        sandboxFailure = nil
        sandboxScenarioId = nil
        sandboxActive = false
        if grantedPerks.contains(.craftAnywhere) {
            newRun.grantCraftAnywhere()
        }
        caveRun = newRun
        streamedRun = nil
        activeStreamedStart = nil
        resetPaintedBlast()
        currentSeed = newRun.seed
        scheduler.reset()
        totalSteps = 0
        // Initialize wandController unconditionally — safe even in sanctuary
        // (no aim/cast commands are sent there), avoids nil on edge paths.
        let activeWand = newRun.wands[0]
        if let wc = wandController {
            self.wandController = wc
        } else {
            self.wandController = WandController(
                wand: activeWand,
                manaPool: ManaPool(
                    maximum: activeWand.manaMax,
                    regenerationPerTick: activeWand.manaRegenPerTick,
                    startingMana: activeWand.manaMax
                ),
                seed: newRun.seed,
                wandIndex: 0
            )
        }
        // The controller never stores the perks: the run's wand perks reach it here,
        // for every run start, load and perk take.
        self.wandController?.perkValues = newRun.wandPerkValues
        // Publish baseline bundle immediately, from the controller just installed
        // (the parameter is nil for every run but a load).
        let bundle = SnapshotBundle.from(
            &newRun,
            wandController: self.wandController ?? WandController(),
            totalSteps: 0,
            simulatedToWallRatio: scheduler.simulatedToWallRatio,
            worldBounds: computeWorldBounds(run: newRun),
            previousSnapshot: nil,
            animationTracking: &creatureAnimationTracking,
            runGeneration: runGeneration
        )
        doubleBuffer.write(bundle)
        onBundlePublished?(bundle)
        // Clear previous snapshot on new run
        self.previousSnapshot = nil
    }

    /// Applies the commands due this tick; returns whether one of them started
    /// a new run generation.
    private func drainTickCommands() -> Bool {
        let generation = runGeneration
        drainAndProcessCommands(upToTick: totalSteps + 1)
        return runGeneration != generation
    }

    /// The held brush's work for the tick that consumed `input`. A run start
    /// in that tick's drain drops the consumed paint press, as
    /// `resetPaintedBlast` does for one still in the slot.
    private func heldBrushAction(for input: InputSnapshot, runStarted: Bool) -> BrushAction? {
        BrushAction.held(
            paintHeld: input.paintHeld,
            paintCell: input.paintCell,
            paintPressed: input.paintPressed && !runStarted,
            paintPressCell: input.paintPressCell,
            brushRadius: Int(input.brushRadius),
            explosionSelected: input.explosionBrushSelected,
            material: input.selectedMaterial,
            trail: &paintedBlastTrail
        )
    }

    /// Advances the simulation by one tick and publishes the bundle.
    /// Consumes transient input exactly once per tick via `consumeTransient()` so
    /// edges (jump press, cast press) do not repeat on catch-up ticks. Drains commands due at or
    /// before the next worker tick (`totalSteps + 1`). Mutates `caveRun` in
    /// place: a local copy would duplicate its chunk storage every tick.
    /// So a tick whose `advance` throws keeps the effects already applied that
    /// tick (casts, strokes, drained dirty sets); `Simulation.advance` itself
    /// throws only before mutating.
    private func advanceRun() {
        refreshOcclusionWorld()
        defer { clearOcclusionWorld() }
        if streamedRun != nil {
            advanceStreamedRun()
            return
        }
        guard caveRun != nil else { return }

        // One atomic read: this tick's input including its edges (jump press,
        // cast press); the slot keeps only held state for later ticks.
        let input = inputSlot.consumeTransient()
        let movement = input.characterInput

        // Compute active chunks from worker's viewport + character camera center
        let activeChunks = computeActiveChunks(run: caveRun!)

        // Held cast: start a cast sequence when held & not already casting.
        // tryStartCast's .idle guard plus cooldown already prevents double-fire.
        let isCasting: Bool
        if var wc = wandController {
            isCasting = !wc.isIdle
            let shouldAttempt = HeldCastRule.shouldAttempt(
                castHeld: input.castHeld,
                castPressed: input.castPressed,
                isCasting: isCasting,
                attackBlocked: caveRun!.playerAttackBlocked
            )
            if shouldAttempt {
                _ = wc.tryStartCast()
            }
            self.wandController = wc
        } else {
            isCasting = false
        }

        // Tick wand controller (handles cast delay / recharge state machine)
        var pendingCasts: [WandController.PendingCast] = []
        if var wc = wandController {
            pendingCasts = wc.tick()
            self.wandController = wc
        }

        // Release path: cancel cast when held is released mid-sequence
        if HeldCastRule.shouldStop(castHeld: input.castHeld, isCasting: isCasting),
           var wc = wandController {
            wc.cancelCast()
            self.wandController = wc
        }

        // Drain commands due at or before the next worker tick.
        let runStarted = drainTickCommands()
        recordReplayTick(input)

        // The drain may have removed the run (run-control commands).
        guard caveRun != nil else { return }

        // Spawn pending casts after the drain, so they reach a run it installed.
        if let aim = input.castAim, !pendingCasts.isEmpty {
            let origin = CellPosition(
                x: caveRun!.character.position.x + FixtureCharacter.width / 2,
                y: caveRun!.character.position.y + FixtureCharacter.height / 2
            )
            for pending in pendingCasts {
                let aimed = CellPosition(x: aim.x + pending.aimOffset.x, y: aim.y + pending.aimOffset.y)
                caveRun!.castSpell(blueprint: pending.blueprint, origin: origin, toward: aimed)
            }
        }

        // Held brush: this tick's dab or painted blast
        switch heldBrushAction(for: input, runStarted: runStarted) {
        case let .stroke(from, to, radius, material):
            try? caveRun!.enqueuePaintStroke(from: from, to: to, radius: radius, material: material,
                                             clip: activeChunks)
        case let .blast(center, radius):
            _ = try? caveRun!.enqueuePaintedBlast(center: center, radius: radius)
        case nil:
            break
        }
        enqueueExitShaft(into: &caveRun!)

        // Tick the simulation
        let tickStartUs = timingClock()
        do {
            if failsNextAdvanceForTesting {
                failsNextAdvanceForTesting = false
                throw InjectedAdvanceFailure()
            }
            try caveRun!.advance(input: movement, activeChunks: activeChunks)
        } catch {
            let tickMicroseconds = timingClock() - tickStartUs
            exitShaftGeneration = nil
            let errorPublishStartUs = timingClock()
            let errorBundle = SnapshotBundle.from(
                &caveRun!,
                wandController: wandController ?? WandController(),
                totalSteps: totalSteps + 1,
                simulatedToWallRatio: scheduler.simulatedToWallRatio,
                worldBounds: worldBounds,
                previousSnapshot: previousSnapshot,
                animationTracking: &creatureAnimationTracking,
                runGeneration: runGeneration
            )
            onPublishBuildForTesting?()
            doubleBuffer.write(errorBundle)
            timingLog.record(publishMicroseconds: timingClock() - errorPublishStartUs,
                             tickMicroseconds: tickMicroseconds)
            onBundlePublished?(errorBundle)
            return
        }
        let tickMicroseconds = timingClock() - tickStartUs

        totalSteps += 1

        // Update world bounds (for viewport)
        worldBounds = computeWorldBounds(run: caveRun!)
        worldSize = (caveRun!.world.size.width, caveRun!.world.size.height)

        // Build and publish snapshot bundle
        let publishStartUs = timingClock()

        // Store previous snapshot for next frame's dirty rect diff
        let prevSnapshot = self.previousSnapshot

        // from() reads incrementalSnapshot before draining dirty/removed sets internally.
        let bundle = SnapshotBundle.from(
            &caveRun!,
            wandController: wandController ?? WandController(),
            totalSteps: totalSteps,
            simulatedToWallRatio: scheduler.simulatedToWallRatio,
            worldBounds: worldBounds,
            previousSnapshot: prevSnapshot,
            animationTracking: &creatureAnimationTracking,
            runGeneration: runGeneration
        )
        onPublishBuildForTesting?()
        doubleBuffer.write(bundle)
        timingLog.record(publishMicroseconds: timingClock() - publishStartUs,
                         tickMicroseconds: tickMicroseconds)
        onBundlePublished?(bundle)

        deleteRunSavesIfDead()
    }

    /// Deletes the current run's save slots once it has died: those
    /// `RunSaveDeletion.slotsToDelete` picks from the ledger and the slots on
    /// disk. The ledger closes on the first call, so a death deletes once
    /// however many dead ticks follow; a failed deletion is reported, not
    /// retried. Does nothing while the run is alive.
    private func deleteRunSavesIfDead() {
        guard caveRun?.outcome == .died || streamedRun?.vitals.outcome == .died,
              let closed = runSaveLedger.closeForDeath() else { return }
        let store = SaveStore.effectiveShared
        let slots = RunSaveDeletion.slotsToDelete(
            identity: closed.identity, knownSlots: closed.knownSlots, statuses: store.slotStatuses()
        )
        let failures = RunSaveDeletion.deleteSlots(slots, in: store)
        onRunSavesDeleted?(slots, failures.first?.message)
    }

    /// The exit-shaft job's work for the coming tick: empties the
    /// `exitShaftRowsPerTick` rows under the character's body and one column
    /// either side, which powder falling in from a wall reaches first. The
    /// strokes apply at the start of the tick, before its material step and the
    /// character's move. Ends the job instead once its run is replaced, over, or
    /// latched at the exit band, so nothing is cleared in the next level.
    private func enqueueExitShaft(into run: inout CaveRun) {
        guard let generation = exitShaftGeneration else { return }
        guard generation == runGeneration, run.outcome == .playing, run.exitBoundaryRow != nil else {
            exitShaftGeneration = nil
            return
        }
        let body = run.character.position
        let left = body.x - 1
        let right = body.x + FixtureCharacter.width
        do {
            for row in (body.y - Self.exitShaftRowsPerTick)..<body.y {
                try run.enqueuePaintStroke(from: CellPosition(x: left, y: row), to: CellPosition(x: right, y: row),
                                           radius: 1, material: .empty, clip: nil)
            }
        } catch {
            NSLog("[SimulationWorker] exit shaft stopped: %@", String(describing: error))
            exitShaftGeneration = nil
        }
    }

    /// `advanceRun` for the streamed run: wand, commands, casts and held
    /// paint, then one step, publishing the bundle. Mutates `streamedRun` in
    /// place. A throwing step leaves the run and its camera unchanged, is
    /// logged once per run and publishes nothing. A dead run neither steps
    /// nor publishes; commands still apply.
    private func advanceStreamedRun() {
        let input = inputSlot.consumeTransient()
        let movement = input.characterInput

        let isCasting: Bool
        if var wc = wandController {
            isCasting = !wc.isIdle
            if HeldCastRule.shouldAttempt(castHeld: input.castHeld, castPressed: input.castPressed,
                                          isCasting: isCasting) {
                _ = wc.tryStartCast()
            }
            self.wandController = wc
        } else {
            isCasting = false
        }

        var pendingCasts: [WandController.PendingCast] = []
        if var wc = wandController {
            pendingCasts = wc.tick()
            self.wandController = wc
        }

        if HeldCastRule.shouldStop(castHeld: input.castHeld, isCasting: isCasting),
           var wc = wandController {
            wc.cancelCast()
            self.wandController = wc
        }

        let runStarted = drainTickCommands()
        recordReplayTick(input)

        // Run control may have replaced or ended the streamed run.
        guard let character = streamedRun?.character else { return }
        // A dead streamed run holds its died bundle: no tick, step or publish
        // until Restart/New Run.
        guard streamedRun?.vitals.outcome == .playing else { return }

        if let aim = input.castAim, !pendingCasts.isEmpty {
            let origin = CellPosition(
                x: character.position.x + FixtureCharacter.width / 2,
                y: character.position.y + FixtureCharacter.height / 2
            )
            for pending in pendingCasts {
                let aimed = CellPosition(x: aim.x + pending.aimOffset.x, y: aim.y + pending.aimOffset.y)
                streamedRun?.castSpell(blueprint: pending.blueprint, origin: origin, toward: aimed)
            }
        }

        switch heldBrushAction(for: input, runStarted: runStarted) {
        case let .stroke(from, to, radius, material):
            try? streamedRun?.enqueuePaintStroke(from: from, to: to, radius: radius, material: material)
        case let .blast(center, radius):
            _ = try? streamedRun?.enqueuePaintedBlast(center: center, radius: radius)
        case nil:
            break
        }

        // The camera's view and priorities are built inside the timed step;
        // a throwing step drops the advanced copy with the step.
        let tickStartUs = timingClock()
        var camera = streamedRunCamera
        do {
            try streamedRun?.advance(
                horizontal: movement.horizontal,
                jump: movement.jump,
                heldJump: movement.heldJump
            ) { camera.residency(focus: $0) }
            streamedRunCamera = camera
        } catch {
            if !streamedRunFailureLogged {
                streamedRunFailureLogged = true
                NSLog("[SimulationWorker] streamed run step failed: %@", String(describing: error))
            }
            return
        }
        let tickMicroseconds = timingClock() - tickStartUs

        totalSteps += 1

        guard let run = streamedRun else { return }
        let publishStartUs = timingClock()
        let bundle = SnapshotBundle.from(
            streamed: run,
            wandController: wandController ?? WandController(),
            activePerks: grantedPerks,
            totalSteps: totalSteps,
            simulatedToWallRatio: scheduler.simulatedToWallRatio,
            animationTracking: &creatureAnimationTracking,
            runGeneration: runGeneration
        )
        onPublishBuildForTesting?()
        doubleBuffer.write(bundle)
        timingLog.record(publishMicroseconds: timingClock() - publishStartUs,
                         tickMicroseconds: tickMicroseconds)
        onBundlePublished?(bundle)
        deleteRunSavesIfDead()
    }

    // MARK: - Sandbox Mode

    /// Installs a fresh runner for `scenario` and publishes its tick-0 bundle.
    /// Discards the cave run (the player left it for the title screen) but
    /// keeps `caveRunSession`, so a later restart or level is unaffected.
    /// On failure publishes `.empty` and reports through `onSandboxFailed`.
    private func applySandboxStart(_ scenario: SandboxScenario) {
        runSaveLedger = RunSaveLedger(identity: nil)
        caveRun = nil
        streamedRun = nil
        wandController = nil
        previousSnapshot = nil
        sandboxFailure = nil
        sandboxActive = true
        sandboxScenarioId = scenario.id
        resetPaintedBlast()
        scheduler.reset()
        totalSteps = 0
        do {
            sandboxRunner = try SandboxRunner(scenario: scenario)
            publishSandbox(tickMicroseconds: nil)
        } catch {
            sandboxRunner = nil
            doubleBuffer.write(.empty)
            onBundlePublished?(.empty)
            onSandboxFailed?(scenario.id, String(describing: error))
        }
    }

    /// Advances the scenario up to `steps` ticks, publishing after each. Stops
    /// at the time box and after a failed step, so catch-up never passes
    /// `durationTicks` and a finished or failed run holds its last bundle.
    /// Only `SandboxRunner.step()` advances the run: no input, viewport,
    /// active chunks, or audio are read here.
    private func advanceSandbox(steps: Int) {
        for _ in 0..<steps {
            guard sandboxFailure == nil, let finished = sandboxRunner?.isFinished, !finished else { return }
            let tickStartUs = timingClock()
            do {
                try sandboxRunner?.step()
            } catch {
                let message = String(describing: error)
                sandboxFailure = message
                onSandboxFailed?(sandboxScenarioId ?? "", message)
                return
            }
            let tickMicroseconds = timingClock() - tickStartUs
            totalSteps += 1
            publishSandbox(tickMicroseconds: tickMicroseconds)
        }
    }

    /// Publishes the runner's current state with the scenario's fixed camera.
    /// Builds the bundle from a copy of the run: draining the copy's dirty sets
    /// leaves the runner's state (and digest) untouched. Records one publish
    /// sample and, unless `tickMicroseconds` is nil (the reset bundle), one
    /// tick sample.
    private func publishSandbox(tickMicroseconds: UInt64?) {
        guard let runner = sandboxRunner else { return }
        let scenario = runner.scenario
        let cave = runner.cave
        let publishStartUs = timingClock()
        var run = runner.run
        let bundle = SnapshotBundle.from(
            &run,
            wandController: WandController(),
            totalSteps: totalSteps,
            simulatedToWallRatio: scheduler.simulatedToWallRatio,
            worldBounds: FixtureViewport.CellRange(x: 0...cave.worldWidth - 1,
                                                   y: 0...cave.worldHeight - 1),
            previousSnapshot: nil,
            animationTracking: &creatureAnimationTracking,
            runGeneration: runGeneration,
            sandbox: SandboxPlaybackState(
                scenarioId: scenario.id,
                cameraCenter: cave.camera.center,
                cameraLongEdgeCells: cave.camera.longEdgeCells,
                completedTicks: runner.tick,
                durationTicks: scenario.durationTicks
            )
        )
        onPublishBuildForTesting?()
        doubleBuffer.write(bundle)
        timingLog.record(publishMicroseconds: timingClock() - publishStartUs,
                         tickMicroseconds: tickMicroseconds)
        onBundlePublished?(bundle)
    }

    /// Leaves sandbox mode: drops the runner and any failure and, if a
    /// scenario was installed (even one that failed to start), publishes
    /// `.empty`. Returns whether anything was installed.
    @discardableResult
    private func endSandbox() -> Bool {
        let wasActive = sandboxActive
        sandboxRunner = nil
        sandboxFailure = nil
        sandboxScenarioId = nil
        sandboxActive = false
        if wasActive {
            doubleBuffer.write(.empty)
            onBundlePublished?(.empty)
        }
        return wasActive
    }

    // MARK: - Command Application

    /// Applies a world-mutating command to the run. Called on the worker thread
    /// before each tick's `advance`. Commands are applied in FIFO order.
    /// Run-control commands (.restart, .newRun, .startBossArena, .newStreamedRun, .nextLevel, .exitSanctuary,
    /// .purchaseSanctuaryOffer, .takeSanctuaryPerk, .rerollSanctuaryShop, .assembleWand, .grantWandParts, .grantGold) are handled in
    /// `drainAndProcessCommands` and are not passed here.
    private func applyCommand(_ command: SimulationCommand, run: inout CaveRun) {
        switch command {
        case .paint(at: let cell, material: let material):
            try? run.paint(material, at: cell)

        case let .paintStroke(from, to, radius, material):
            try? run.enqueuePaintStroke(from: from, to: to, radius: radius, material: material,
                                        clip: computeActiveChunks(run: run))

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
            // Index only: the controller's slots hold live cooldowns.
            if run.cycleActiveWandSlot(by: delta) == .applied {
                mirrorRunWandIntoController(run, includingSlots: false)
            }

        case .castAim:
            // Cast aim is carried in the input snapshot; no worker state to update.
            break

        case .setCastHeld:
            // The held cast comes from the input snapshot each tick, through
            // HeldCastRule. This command is a no-op to avoid double-fire.
            break

        case .cycleWandMaterial:
            // Wand material selection is UI state; main thread tracks it.
            break

        case .toggleGrid:
            // Crafting grid toggle is UI state; main thread tracks visibility.
            break

        case .placeInGrid:
            // Crafting grid placement is UI-only state.
            break

        case .clearGridSlot:
            // Crafting grid clearing is UI-only state.
            break

        case .commitWandEdit(let buffer):
            // The edit buffer lives in GameModel; the run owns the wand. Commit to
            // the run, then mirror. Sanctuary-only; casting is not expected there,
            // so the buffer's cooldowns are not expected below the live ones.
            if run.commitActiveWandSlots(buffer) == .applied {
                mirrorRunWandIntoController(run, includingSlots: true)
            }

        case .discardWandEdit:
            // The uncommitted buffer never reached the run, and the payload is
            // ignored. Re-align the controller with the run's wand (sanctuary-only;
            // casting is not expected there).
            mirrorRunWandIntoController(run, includingSlots: true)

        case .resetClock:
            scheduler.reset()
            totalSteps = 0

        case .restart, .newRun, .newStreamedRun, .nextLevel, .exitSanctuary, .purchaseSanctuaryOffer, .grantGold,
             .takeSanctuaryPerk, .rerollSanctuaryShop, .assembleWand, .grantWandParts, .saveRun, .loadRun, .loadRunFromSlot,
             .startBossArena, .startSandbox, .endSandbox, .tryCraft, .clearExitShaft:
            // Handled in drainAndProcessCommands; should not reach here.
            break
        }
    }

    /// Copies the run's selected slot, and with `includingSlots` its slots, into the
    /// controller. Mana, cooldown ticking, cast state and RNG stay controller-owned.
    /// Copy slots only in the sanctuary (commit/discard): copying them in a cave run
    /// would overwrite live per-slot cooldowns with the run's stale copy.
    private func mirrorRunWandIntoController(_ run: CaveRun, includingSlots: Bool) {
        guard var wc = wandController, let wand = run.wands.first else { return }
        guard wc.wand.slots.count == wand.slots.count else {
            assertionFailure("controller and run active wand capacity diverged"); return
        }
        if includingSlots { wc.wand.slots = wand.slots }
        wc.wand.activeSlotIndex = wand.activeSlotIndex
        wandController = wc
    }

    /// `applyCommand` for the streamed run: paint goes through the run's
    /// writer (dropped on a non-resident cell); wand and clock commands as for
    /// a Cave Run. Flask and other Cave Run-only commands are ignored.
    private func applyStreamedCommand(_ command: SimulationCommand) {
        switch command {
        case .paint(at: let cell, material: let material):
            _ = try? streamedRun?.paint(material, at: cell)

        case let .paintStroke(from, to, radius, material):
            try? streamedRun?.enqueuePaintStroke(from: from, to: to, radius: radius, material: material)

        case .cycleWandSlot(let delta):
            wandController?.cycleActiveSlot(delta)

        case .commitWandEdit(let buffer):
            if var wc = wandController, buffer.count == wc.wand.slots.count {
                wc.wand.slots = buffer
                self.wandController = wc
            }

        case .discardWandEdit(let preEditWand):
            if var wc = wandController {
                wc.wand = preEditWand
                self.wandController = wc
            }

        case .resetClock:
            scheduler.reset()
            totalSteps = 0

        default:
            break
        }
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
            longEdgeCells: simulationActiveLongEdgeCells,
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

    // MARK: - Session State

    private struct CaveRunSession {
        var seed: UInt64
        var modifiers: RunModifiers = .none
        var progressCallback: (@Sendable (SimulationProgress) -> Void)? = nil
        /// Worker count of the phased schedule of every run this session builds.
        let phasedWorkerCount: Int
        /// Serves the runs this session builds; nil generates each one.
        let startingRunCache: StartingRunCache?
        init(seed: UInt64 = 42, modifiers: RunModifiers = .none, phasedWorkerCount: Int, startingRunCache: StartingRunCache?) {
            self.seed = seed
            self.modifiers = modifiers
            self.phasedWorkerCount = phasedWorkerCount
            self.startingRunCache = startingRunCache
        }
        /// Throws `SimulationError.invalidWorkerCount` outside 1...64, failing the run start.
        func schedule() throws -> SimulationSchedule {
            try .phased(workers: phasedWorkerCount)
        }
        private func build(seed: UInt64, level: Int, modifiers: RunModifiers) throws -> CaveRun {
            let config = CaveBiomeRoster.config(forLevel: level, height: 512)
            if let startingRunCache {
                return try startingRunCache.run(seed: seed, width: 1024, height: 512, level: level, biomeConfig: config, modifiers: modifiers, schedule: schedule(), progressCallback: progressCallback)
            }
            return try CaveRun(seed: seed, width: 1024, height: 512, level: level, biomeConfig: config, modifiers: modifiers, progressCallback: progressCallback, schedule: schedule())
        }
        func restart() throws -> CaveRun {
            try build(seed: seed, level: 1, modifiers: modifiers)
        }
        mutating func newRun(seed: UInt64? = nil, modifiers: RunModifiers = .none) throws -> CaveRun {
            let effectiveSeed = seed ?? (self.seed &+ 0x9e3779b97f4a7c15)
            let run = try build(seed: effectiveSeed, level: 1, modifiers: modifiers)
            self.seed = effectiveSeed
            self.modifiers = modifiers
            return run
        }
        /// The boss level built from `seed`, with the character in its arena.
        mutating func bossArenaRun(seed: UInt64) throws -> CaveRun {
            var run = try build(seed: seed, level: CaveRun.bossLevel, modifiers: .none)
            guard run.placeCharacterInBossArena() else { throw SimulationError.bossArenaPlacementFailed }
            self.seed = seed
            modifiers = .none
            return run
        }
    }
}
