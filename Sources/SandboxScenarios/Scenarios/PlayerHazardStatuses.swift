import SimulationCore

extension SandboxScenario {
    /// The player starts on a wall floor with seven acid cells in the bottom row
    /// of the body, walks out of the acid trench and keeps losing health to
    /// the poison it left with.
    static let playerHazardStatuses = SandboxScenario(
        id: "player-hazard-statuses",
        title: "Acid poison outlasts contact",
        summary: "Acid poisons the player; stepping out of the trench stops the contact damage but the poison keeps draining health.",
        durationTicks: 264,
        durationRationale: "Acid poisons the player from tick 1; the player steps out of the trench at tick 11; poison drains health until tick 249; the clip ends 15 ticks later, at tick 264.",
        worldWidth: 96,
        worldHeight: 48,
        seed: 1,
        layout: SandboxLayout(
            shapes: [
                SandboxShape(.sanctuaryWall, SandboxRect(x: 1, y: 1, width: 94, height: 10)),
                SandboxShape(.acid, SandboxRect(x: 40, y: 10, width: 10, height: 1)),
            ],
            player: CellPosition(x: 41, y: 10)
        ),
        inputs: [
            SandboxInput(tick: 8, action: .move(1)),
            SandboxInput(tick: 13, action: .move(0)),
        ],
        camera: SandboxCamera(center: CellPosition(x: 48, y: 16), longEdgeCells: 64),
        showsPlayerHealth: true
    )
}
