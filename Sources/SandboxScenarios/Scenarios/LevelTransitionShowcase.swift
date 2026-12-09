import SimulationCore

extension SandboxScenario {
    /// The player erases the rock shelf under its feet, falls down the open
    /// shaft, and completes the level the moment its body reaches the exit band
    /// (the bottom sixteenth of the world). Completion latches: the world,
    /// including the water still pouring into the basin, freezes on that tick.
    static let levelTransitionShowcase = SandboxScenario(
        id: "level-transition-showcase",
        title: "Level completes at the exit band",
        summary: "The player erases the shelf under its feet, falls to the bottom band, and the level completes; the world freezes mid-splash.",
        durationTicks: 41,
        durationRationale: "The erase opens the shelf at tick 11, the body drops below it at tick 13 and reaches the exit band at tick 31, where completion latches; 10 frozen ticks show the latch holding the water still.",
        worldWidth: 128,
        worldHeight: 72,
        seed: 1,
        layout: SandboxLayout(
            shapes: [
                SandboxShape(.solid, SandboxRect(x: 48, y: 40, width: 32, height: 8)),
                SandboxShape(.solid, SandboxRect(x: 84, y: 1, width: 3, height: 16)),
                SandboxShape(.water, SandboxRect(x: 96, y: 44, width: 16, height: 12)),
            ],
            player: CellPosition(x: 62, y: 48)
        ),
        inputs: [
            SandboxInput(tick: 10, action: .paint(.empty, SandboxRect(x: 61, y: 40, width: 7, height: 8))),
        ],
        camera: SandboxCamera(center: CellPosition(x: 64, y: 36), longEdgeCells: 128)
    )
}
