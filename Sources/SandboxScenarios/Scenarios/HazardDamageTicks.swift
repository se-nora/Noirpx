import SimulationCore

extension SandboxScenario {
    /// The idle player stands three rows deep in a solid-walled lava basin and
    /// loses health on every tick until death.
    static let hazardDamageTicks = SandboxScenario(
        id: "hazard-damage-ticks",
        title: "Lava drains health every tick",
        summary: "The player stands in a shallow lava basin and loses health every tick until death.",
        durationTicks: 67,
        durationRationale: "Health drops on every tick from tick 1 and the player dies at tick 47; 20 ticks show the aftermath, ending at tick 67.",
        worldWidth: 128,
        worldHeight: 72,
        seed: 1,
        layout: SandboxLayout(
            shapes: [
                SandboxShape(.solid, SandboxRect(x: 1, y: 1, width: 126, height: 10)),
                SandboxShape(.lava, SandboxRect(x: 54, y: 8, width: 21, height: 3)),
            ],
            player: CellPosition(x: 62, y: 8)
        ),
        inputs: [],
        camera: SandboxCamera(center: CellPosition(x: 64, y: 14), longEdgeCells: 64),
        showsPlayerHealth: true
    )
}
