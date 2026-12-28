import SimulationCore

extension SandboxScenario {
    /// The witch runs along a low passage without any glowing cell, turns, runs
    /// back and stops. The tip of her wand is the only coloured light, and its
    /// glow slides along the floor and the ceiling with her.
    static let wandLightDarkCave = SandboxScenario(
        id: "wand-light-dark-cave",
        title: "Wand light in a dark cave",
        summary: "The witch runs through a dark passage and turns back; the blue glow of her wand slides along the rock.",
        durationTicks: 110,
        durationRationale: "Measured in completed ticks: she starts running right at 9, turns at 59, stops at 99 and her feet come to rest at 102; 8 ticks show the glow at rest.",
        worldWidth: 120,
        worldHeight: 68,
        seed: 1,
        layout: SandboxLayout(
            shapes: [
                // Floor and ceiling, 15 cells apart: the glow reaches both. The
                // ceiling ends below the rows the playback panel covers.
                SandboxShape(.solid, SandboxRect(x: 1, y: 1, width: 118, height: 10)),
                SandboxShape(.solid, SandboxRect(x: 1, y: 26, width: 118, height: 32)),
            ],
            player: CellPosition(x: 20, y: 11)
        ),
        inputs: [
            SandboxInput(tick: 8, action: .move(1)),
            SandboxInput(tick: 58, action: .move(-1)),
            SandboxInput(tick: 98, action: .move(0)),
        ],
        camera: SandboxCamera(center: CellPosition(x: 60, y: 34), longEdgeCells: 120),
        videoAmbient: .game
    )
}
