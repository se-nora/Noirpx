import SimulationCore

/// Plays a validated streamed-run scenario one fixed tick at a time
/// (`SandboxRunner` plays a Cave Run one).
///
/// Per tick, in declaration order, the tick's actions apply: `move` sets the
/// held direction, `jump` presses jump this tick (buffered, see character.md),
/// `levitate` sets the held jump,
/// `cast` fires the spell from the character's body center toward its aim
/// while the character lives. Then the streamed run advances once: the
/// character moves, the world ticks and streams the chunks the runner's
/// residency source ranks for the new focus, and the creatures step.
/// Callers pass a fresh GamePresentation `StreamedRunCamera`, the residency
/// the app's streamed run uses. The runner has no randomness of its own; the
/// world generator's seed is the only source.
public struct StreamedSandboxRunner {
    public let scenario: SandboxScenario
    /// The scenario's streamed world.
    public let streamed: SandboxStreamedWorld
    public private(set) var run: StreamedRun
    /// Completed ticks, 0...scenario.durationTicks.
    public private(set) var tick: Int = 0
    /// Chunks installed by the steps so far (the start's install excluded).
    public private(set) var installsAfterStart: Int = 0
    private var residency: any StreamedRunResidencySource
    private var heldMove: Int = 0
    private var heldJump = false
    private let actionsByTick: [Int: [SandboxAction]]

    public var isFinished: Bool { tick >= scenario.durationTicks }

    /// - Parameter residency: a fresh source; the runner calls it once for
    ///   the start and once per step.
    /// - Throws: `SandboxError.wrongRunKind` for a Cave Run scenario, before
    ///   validation; then the first validation error.
    public init(scenario: SandboxScenario, residency: some StreamedRunResidencySource) throws {
        guard let streamed = scenario.streamed else {
            throw SandboxError.wrongRunKind(id: scenario.id, actual: scenario.runKind)
        }
        try scenario.validate()
        self.scenario = scenario
        self.streamed = streamed
        var source = residency
        run = try StreamedRun(seed: scenario.seed, start: streamed.start) { source.residency(focus: $0) }
        self.residency = source
        actionsByTick = scenario.actionsByTick
    }

    /// Applies this tick's scripted actions and advances one tick.
    /// - Throws: `SandboxError.alreadyFinished` past the time box;
    ///   `SandboxError.castFailed` when a cast spawns no projectile;
    ///   `SandboxError.actionNotSupportedInStreamedRun` for an action other
    ///   than `move`, `jump`, `levitate` or `cast`.
    public mutating func step() throws {
        guard !isFinished else { throw SandboxError.alreadyFinished }
        var jump = false
        for action in actionsByTick[tick] ?? [] {
            switch action {
            case .move(let direction):
                heldMove = direction
            case .jump:
                jump = true
            case .levitate(let held):
                heldJump = held
            case .cast(let spell, let aim):
                guard run.vitals.outcome == .playing else { continue }
                guard let blueprint = RecipeRegistry.blueprintById[spell] else {
                    throw SandboxError.spellNotCastable(spell)
                }
                let id = run.castSpell(blueprint: blueprint, origin: run.character.cameraCenter, toward: aim)
                guard id != 0 else { throw SandboxError.castFailed(tick: tick, spell: spell) }
            case .castWand, .paint, .paintedBlast:
                throw SandboxError.actionNotSupportedInStreamedRun(tick: tick)
            }
        }
        var source = residency
        let report = try run.advance(horizontal: heldMove, jump: jump, heldJump: heldJump) {
            source.residency(focus: $0)
        }
        residency = source
        installsAfterStart += report.installed.count
        tick += 1
    }
}
