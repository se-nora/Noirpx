import SimulationCore

extension SandboxScenario {
    /// A crawler and a scuttler chase the idle player, stop at the edge of a
    /// lava trench on either side, catch fire from the trench, and burn to death.
    static let creaturesLavaTrench = SandboxScenario(
        id: "creatures-lava-trench",
        title: "Crawler and scuttler at two lava trenches",
        summary: "A scuttler and a crawler chase the player, halt at two lava trenches, and burn to death there.",
        durationTicks: 105,
        durationRationale: "Both creatures chase from tick 1, halt at the trench edges by tick 66, and burn to death at ticks 62 and 69; 36 ticks show the aftermath.",
        worldWidth: 128,
        worldHeight: 72,
        seed: 1,
        layout: SandboxLayout(
            shapes: [
                SandboxShape(.solid, SandboxRect(x: 1, y: 1, width: 126, height: 10)),
                SandboxShape(.lava, SandboxRect(x: 49, y: 6, width: 8, height: 5)),
                SandboxShape(.lava, SandboxRect(x: 70, y: 6, width: 8, height: 5)),
            ],
            player: CellPosition(x: 61, y: 11),
            creatures: [
                SandboxCreature(kind: .scuttler, position: CellPosition(x: 31, y: 11), direction: 1),
                SandboxCreature(kind: .crawler, position: CellPosition(x: 89, y: 11), direction: -1),
            ]
        ),
        inputs: [],
        camera: SandboxCamera(center: CellPosition(x: 64, y: 20), longEdgeCells: 128)
    )
}
