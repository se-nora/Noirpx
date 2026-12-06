import SimulationCore

extension SandboxScenario {
    /// Lava poured onto a fire column that fills the gap between two pitch
    /// shelves: the lava moves into the burning cells instead of stalling above
    /// them, and falls into the stone basin below, where it stays molten.
    static let lavaThroughFire = SandboxScenario(
        id: "lava-through-fire",
        title: "Lava pours through a burning shelf",
        summary: "Lava poured onto a burning gap between pitch shelves flows through the fire and pools molten in the basin below.",
        durationTicks: 138,
        durationRationale: "Lava first displaces a fire cell at tick 3 and the last of it clears the shelf level (y 23 and up) at tick 108; 30 ticks show the settled molten pool in the basin.",
        worldWidth: 128,
        worldHeight: 72,
        seed: 1,
        layout: SandboxLayout(
            shapes: [
                SandboxShape(.solid, SandboxRect(x: 1, y: 1, width: 126, height: 10)),
                SandboxShape(.solid, SandboxRect(x: 40, y: 11, width: 4, height: 12)),
                SandboxShape(.solid, SandboxRect(x: 84, y: 11, width: 4, height: 12)),
                SandboxShape(.pitch, SandboxRect(x: 44, y: 34, width: 18, height: 4)),
                SandboxShape(.pitch, SandboxRect(x: 66, y: 34, width: 18, height: 4)),
                SandboxShape(.fire, SandboxRect(x: 62, y: 34, width: 4, height: 4)),
            ],
            player: CellPosition(x: 12, y: 11)
        ),
        inputs: SandboxInput.repeating(.paint(.lava, SandboxRect(x: 62, y: 40, width: 3, height: 3)),
                                       from: 0, through: 88, every: 4),
        camera: SandboxCamera(center: CellPosition(x: 64, y: 36), longEdgeCells: 128)
    )
}
