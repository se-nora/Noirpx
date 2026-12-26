import SimulationCore

extension SandboxScenario {
    /// The player drops 34 cells onto a sand bed, which throws sand up beside
    /// the feet, then runs right and jumps into a pool level with the sand,
    /// which throws water up. Sand bed and pool are a wall apart, so neither
    /// runs into the other.
    static let playerBodySplash = SandboxScenario(
        id: "player-body-splash",
        title: "Body splash in sand and water",
        summary: "A long fall throws up sand beside the feet, and a jump into a pool throws up water.",
        // Landing on the sand at tick 17, its 8 cells at rest by 29; into the
        // pool at 81, its 12 cells at rest by 97.
        durationTicks: 104,
        durationRationale: "The player lands on sand at tick 17 and enters the pool at 81; the thrown water is at rest at 97.",
        worldWidth: 96,
        worldHeight: 64,
        seed: 1,
        layout: SandboxLayout(
            shapes: [
                SandboxShape(.solid, SandboxRect(x: 1, y: 1, width: 94, height: 14)),
                SandboxShape(.sand, SandboxRect(x: 1, y: 7, width: 36, height: 8)),
                SandboxShape(.water, SandboxRect(x: 41, y: 9, width: 40, height: 6)),
            ],
            player: CellPosition(x: 12, y: 49)
        ),
        inputs: [
            SandboxInput(tick: 34, action: .move(1)),
            SandboxInput(tick: 55, action: .jump),
            SandboxInput(tick: 82, action: .move(0)),
        ],
        camera: SandboxCamera(center: CellPosition(x: 48, y: 32), longEdgeCells: 112)
    )
}
