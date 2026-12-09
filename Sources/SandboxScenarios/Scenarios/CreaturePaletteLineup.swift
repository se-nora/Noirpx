import SimulationCore

extension SandboxScenario {
    /// Six creatures (emberwing + 5 others) stand on solid floor beside a lava
    /// pool that none of them reaches, so each species colour reads against rock
    /// and against lava for the whole time box.
    static let creaturePaletteLineup = SandboxScenario(
        id: "creature-palette-lineup",
        title: "Creature palette lineup",
        summary: "Emberwing and five other species stand on lit floor beside a lava pool, all alive, showing distinct palette colors.",
        durationTicks: 120,
        durationRationale: "All 6 creatures are visible and alive from tick 1; the lineup needs no event, so 120 ticks (2 s) show the colours steady against rock and lava.",
        worldWidth: 128,
        worldHeight: 72,
        seed: 42,
        layout: SandboxLayout(
            shapes: [
                SandboxShape(.solid, SandboxRect(x: 1, y: 1, width: 126, height: 10)),
                SandboxShape(.lava, SandboxRect(x: 4, y: 6, width: 10, height: 5)),
                SandboxShape(.solid, SandboxRect(x: 58, y: 30, width: 12, height: 2)),
            ],
            player: CellPosition(x: 64, y: 32),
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