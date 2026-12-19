import SimulationCore

extension SandboxScenario {
    /// The player drops onto a floor and presses jump three ticks before
    /// landing, while still airborne. The press is buffered and fires on the
    /// first grounded tick, so the player lands and jumps straight back up.
    static let jumpBufferLanding = SandboxScenario(
        id: "jump-buffer-landing",
        title: "Jump pressed before landing",
        summary: "A jump pressed 3 ticks before touching down is remembered and fires on the first grounded tick.",
        durationTicks: 24,
        durationRationale: "Measured in completed ticks: the drop lands on tick 11 (advance 10) and the jump pressed on advance 7 fires on advance 11, rising at tick 12; the apex is reached on tick 22 and the clip ends 2 ticks later, enough to show the character turning at the top.",
        worldWidth: 64,
        worldHeight: 48,
        seed: 1,
        layout: SandboxLayout(
            shapes: [
                SandboxShape(.solid, SandboxRect(x: 1, y: 1, width: 62, height: 10)),
            ],
            player: CellPosition(x: 32, y: 26)
        ),
        inputs: [
            SandboxInput(tick: 7, action: .jump),
        ],
        camera: SandboxCamera(center: CellPosition(x: 32, y: 20), longEdgeCells: 64)
    )
}
