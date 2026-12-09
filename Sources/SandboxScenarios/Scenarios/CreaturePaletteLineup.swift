import SimulationCore

extension SandboxScenario {
    /// Six creatures (emberwing + 5 others) on solid floor with lava accent.
    /// Verifies species palette colors are distinct and emberwing is orange.
    static let creaturePaletteLineup = SandboxScenario(
        id: "creature-palette-lineup",
        title: "Creature palette lineup",
        summary: "Emberwing and five other species on solid floor with lava accent, demonstrating distinct palette colors.",
        durationTicks: 120,
        durationRationale: "All 6 creatures visible from tick 1; emberwing orange verified by tick 5; species distinguishable by tick 20; 100 ticks show stable palette",
        worldWidth: 128,
        worldHeight: 72,
        seed: 42,
        layout: SandboxLayout(
            shapes: [
                SandboxShape(.solid, SandboxRect(x: 1, y: 1, width: 126, height: 10)),
                SandboxShape(.lava, SandboxRect(x: 49, y: 6, width: 30, height: 5)),
            ],
            player: CellPosition(x: 64, y: 60),
            creatures: [
                SandboxCreature(kind: .emberwing,    position: CellPosition(x: 20, y: 11), direction: 1),
                SandboxCreature(kind: .spitling,     position: CellPosition(x: 40, y: 11), direction: 1),
                SandboxCreature(kind: .chargeshade,  position: CellPosition(x: 60, y: 11), direction: 1),
                SandboxCreature(kind: .scuttler,     position: CellPosition(x: 80, y: 11), direction: 1),
                SandboxCreature(kind: .slimeskimmer, position: CellPosition(x: 100, y: 11), direction: 1),
                SandboxCreature(kind: .crystalstalker, position: CellPosition(x: 120, y: 11), direction: -1),
            ]
        ),
        inputs: [],
        camera: SandboxCamera(center: CellPosition(x: 64, y: 20), longEdgeCells: 128)
    )
}