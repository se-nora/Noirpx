import SimulationCore

extension SandboxScenario {
    /// A streamed run from the guide corridor at depth 1,000: the character
    /// falls down the shaft with no input, lands at tick 408 after 1,205
    /// cells and dies of the fall. From the next step on, move, jump and
    /// levitate are held: the dead character stays where it landed while its
    /// body collapses.
    static let streamedFallDeath = SandboxScenario(
        id: "streamed-fall-death",
        title: "Streamed fall death",
        summary: "The character falls down the guide corridor of the streamed world, dies on landing, and collapses where it landed although move, jump and levitate are held.",
        durationTicks: 438,
        durationRationale: "The character falls 1205 cells and lands at tick 408, losing all 100 HP and dying on that tick; move, jump and levitate are held for the 30 ticks after it and move nothing.",
        seed: 351,
        start: .corridor(depth: 1_000),
        cameraLongEdgeCells: 160,
        inputs: [
            SandboxInput(tick: 408, action: .move(1)),
            SandboxInput(tick: 408, action: .jump),
            SandboxInput(tick: 408, action: .levitate(true)),
        ],
        showsPlayerHealth: true
    )
}
