import SimulationCore

extension SandboxScenario {
    /// Left, a little ice in much water at room temperature melts. Right, a little
    /// water sealed among much cold ice freezes.
    static let thermalIceInWater = SandboxScenario(
        id: "thermal-ice-in-water",
        title: "Ice melts in warm water, cold ice freezes it",
        summary: "A little ice in much water melts; a little water among much cold ice freezes.",
        durationTicks: 360,
        durationRationale: "The ice in the warm pool has melted by tick 155 and the sealed water has frozen by tick 319.",
        worldWidth: 40,
        worldHeight: 24,
        seed: 1,
        layout: SandboxLayout(
            shapes: [
                SandboxShape(.solid, SandboxRect(x: 1, y: 1, width: 38, height: 2)),
                SandboxShape(.solid, SandboxRect(x: 8, y: 3, width: 1, height: 10)),
                SandboxShape(.solid, SandboxRect(x: 17, y: 3, width: 2, height: 10)),
                SandboxShape(.water, SandboxRect(x: 9, y: 3, width: 8, height: 6)),
                SandboxShape(.ice, SandboxRect(x: 12, y: 9, width: 2, height: 2)),
                SandboxShape(.solid, SandboxRect(x: 23, y: 3, width: 10, height: 12)),
                SandboxShape(.ice, SandboxRect(x: 24, y: 3, width: 8, height: 10)),
                SandboxShape(.water, SandboxRect(x: 27, y: 5, width: 1, height: 3)),
            ],
            player: CellPosition(x: 1, y: 3)
        ),
        inputs: [],
        camera: SandboxCamera(center: CellPosition(x: 20, y: 9), longEdgeCells: 40)
    )
}
