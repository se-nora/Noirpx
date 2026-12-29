import SimulationCore

extension SandboxScenario {
    /// A summoner wandering a walled pen calls a minion every 180 ticks while
    /// the idle player stands far outside it.
    static let summonerCallsMinions = SandboxScenario(
        id: "summoner-calls-minions",
        title: "Summoner calls minions",
        summary: "A summoner pacing a walled pen calls a minion on a fixed tick cadence, far from the idle player.",
        durationTicks: 380,
        durationRationale: "The minions appear at ticks 180 and 360; 20 ticks show the second one standing beside the summoner.",
        worldWidth: 128,
        worldHeight: 72,
        seed: 1,
        layout: SandboxLayout(
            shapes: [
                SandboxShape(.solid, SandboxRect(x: 1, y: 1, width: 126, height: 10)),
                SandboxShape(.solid, SandboxRect(x: 64, y: 11, width: 2, height: 4)),
                SandboxShape(.solid, SandboxRect(x: 100, y: 11, width: 2, height: 4)),
            ],
            player: CellPosition(x: 22, y: 11),
            creatures: [
                SandboxCreature(kind: .summoner, position: CellPosition(x: 80, y: 11), direction: -1),
            ]
        ),
        inputs: [],
        camera: SandboxCamera(center: CellPosition(x: 64, y: 20), longEdgeCells: 96)
    )
}
