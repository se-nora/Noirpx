import SimulationCore

extension SandboxScenario {
    /// Character descends through a vertical shaft, reaches the exit band, completes the level,
    /// enters the sanctuary (full heal, shop), and exits to the next level (biome change).
    static let levelTransitionShowcase = SandboxScenario(
        id: "level-transition-showcase",
        title: "Level completion, sanctuary, and next biome",
        summary: "Character falls through a vertical shaft to the exit band, the level completes, the sanctuary appears with full heal and shop, and exiting advances to the next biome level.",
        durationTicks: 480,
        durationRationale: "Fall to exit band ~120 ticks, level completion + sanctuary entry ~60 ticks, sanctuary shop interaction ~120 ticks, exit sanctuary to level 2 ~60 ticks, level 2 biome visible ~120 ticks.",
        worldWidth: 128,
        worldHeight: 64,
        seed: 1,
        layout: SandboxLayout(
            shapes: [
                // Left wall of shaft (right side of world, away from playback panel)
                SandboxShape(.solid, SandboxRect(x: 68, y: 1, width: 30, height: 62)),
                // Right wall of shaft (world edge)
                SandboxShape(.solid, SandboxRect(x: 97, y: 1, width: 30, height: 62)),
                // Platform in upper portion of shaft (y: 30-42, above panel coverage)
                SandboxShape(.solid, SandboxRect(x: 31, y: 30, width: 66, height: 13)),
            ],
            player: CellPosition(x: 82, y: 28),
            spells: []
        ),
        inputs: [
            // Let the character fall naturally; no inputs needed for basic descent
        ],
        camera: SandboxCamera(center: CellPosition(x: 82, y: 16), longEdgeCells: 128)
    )
}
