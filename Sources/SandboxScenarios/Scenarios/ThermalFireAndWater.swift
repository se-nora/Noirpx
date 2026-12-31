import SimulationCore

extension SandboxScenario {
    /// One flame lit inside a small pool boils four cells of water and is spent. The
    /// steam rises past the wooden beam above, which stays unlit, and condenses
    /// under the ceiling.
    static let thermalFireAndWater = SandboxScenario(
        id: "thermal-fire-and-water",
        title: "One flame boils four cells of water",
        summary: "A flame in a small pool boils about four water cells and goes out; the wood above the steam stays unlit.",
        durationTicks: 300,
        durationRationale: "The flame is lit on tick 60, boils its first cell at tick 61 and is spent at tick 64; the last steam condenses under the ceiling at tick 215 and the water falls back.",
        worldWidth: 32,
        worldHeight: 16,
        seed: 1,
        layout: SandboxLayout(
            shapes: [
                SandboxShape(.solid, SandboxRect(x: 1, y: 1, width: 30, height: 2)),
                SandboxShape(.solid, SandboxRect(x: 9, y: 3, width: 6, height: 4)),
                SandboxShape(.solid, SandboxRect(x: 18, y: 3, width: 6, height: 4)),
                SandboxShape(.water, SandboxRect(x: 15, y: 3, width: 3, height: 3)),
                SandboxShape(.wood, SandboxRect(x: 13, y: 11, width: 7, height: 1)),
            ],
            player: CellPosition(x: 2, y: 3)
        ),
        inputs: [
            SandboxInput(tick: 60, action: .paint(.fire, SandboxRect(x: 16, y: 4, width: 1, height: 1))),
        ],
        camera: SandboxCamera(center: CellPosition(x: 16, y: 8), longEdgeCells: 32)
    )
}
