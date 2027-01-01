import SimulationCore

extension SandboxScenario {
    /// Two shallow pools in a cave at -5 degrees. The left one touches ice and
    /// freezes; the right one has none and stays liquid. Same layout and camera as
    /// `thermalEmberShafts`: only the temperature of the cave differs.
    static let thermalFrozenVault = SandboxScenario(
        id: "thermal-frozen-vault",
        title: "Frozen vault: water by ice freezes",
        summary: "At -5 degrees, water touching ice freezes and water with no ice stays liquid.",
        durationTicks: 780,
        durationRationale: "The pool touching ice has frozen over by tick 751.",
        worldWidth: 32,
        worldHeight: 20,
        seed: 1,
        layout: SandboxLayout(
            shapes: [
                SandboxShape(.solid, SandboxRect(x: 1, y: 1, width: 30, height: 2)),
                SandboxShape(.solid, SandboxRect(x: 8, y: 3, width: 1, height: 4)),
                SandboxShape(.solid, SandboxRect(x: 13, y: 3, width: 6, height: 4)),
                SandboxShape(.solid, SandboxRect(x: 23, y: 3, width: 2, height: 4)),
                SandboxShape(.water, SandboxRect(x: 9, y: 3, width: 4, height: 1)),
                SandboxShape(.water, SandboxRect(x: 19, y: 3, width: 4, height: 1)),
                SandboxShape(.ice, SandboxRect(x: 9, y: 4, width: 1, height: 1)),
                SandboxShape(.ice, SandboxRect(x: 12, y: 4, width: 1, height: 1)),
            ],
            player: CellPosition(x: 1, y: 3)
        ),
        inputs: [],
        camera: SandboxCamera(center: CellPosition(x: 16, y: 10), longEdgeCells: 36),
        ambientCelsius: -5
    )
}
