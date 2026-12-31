import SimulationCore

extension SandboxScenario {
    /// The layout and camera of `thermalFrozenVault` in a cave at 35 degrees: the
    /// ice on the left pool melts and neither pool freezes.
    static let thermalEmberShafts = SandboxScenario(
        id: "thermal-ember-shafts",
        title: "Ember shafts: ice melts, nothing freezes",
        summary: "The frozen vault layout at 35 degrees: the ice melts and nothing freezes.",
        durationTicks: 780,
        durationRationale: "The ice has melted by tick 91; the box matches the frozen vault's, whose pool takes until tick 751 to freeze, so the two play side by side.",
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
        ambientCelsius: 35
    )
}
