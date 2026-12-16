import SimulationCore

extension SandboxScenario {
    /// A scuttler cut off from the idle player by a wall to the ceiling follows
    /// waypoints down the stairs, through the flooded tunnel under the wall and
    /// up the far side, and bites.
    static let creatureUnderpassChase = SandboxScenario(
        id: "creature-underpass-chase",
        title: "Scuttler chases under a wall",
        summary: "A scuttler takes the flooded tunnel under a wall that cuts it off from the player and bites.",
        durationTicks: 92,
        durationRationale: "The scuttler passes x 71 under the wall at tick 52 and first bites at tick 72; 20 ticks show the bite.",
        worldWidth: 128,
        worldHeight: 56,
        seed: 7,
        layout: SandboxLayout(
            shapes: [
                SandboxShape(.solid, SandboxRect(x: 1, y: 1, width: 126, height: 19)),
                // Left surface, then its stairs down into the tunnel.
                SandboxShape(.solid, SandboxRect(x: 1, y: 20, width: 50, height: 4)),
                SandboxShape(.solid, SandboxRect(x: 51, y: 20, width: 3, height: 3)),
                SandboxShape(.solid, SandboxRect(x: 54, y: 20, width: 3, height: 2)),
                SandboxShape(.solid, SandboxRect(x: 57, y: 20, width: 3, height: 1)),
                // Stairs up out of the tunnel, then the right surface.
                SandboxShape(.solid, SandboxRect(x: 76, y: 20, width: 3, height: 1)),
                SandboxShape(.solid, SandboxRect(x: 79, y: 20, width: 3, height: 2)),
                SandboxShape(.solid, SandboxRect(x: 82, y: 20, width: 3, height: 3)),
                SandboxShape(.solid, SandboxRect(x: 85, y: 20, width: 42, height: 4)),
                // The wall over the tunnel, and the water on its floor.
                SandboxShape(.solid, SandboxRect(x: 64, y: 24, width: 8, height: 31)),
                SandboxShape(.water, SandboxRect(x: 60, y: 20, width: 16, height: 1)),
            ],
            player: CellPosition(x: 85, y: 24),
            creatures: [
                SandboxCreature(kind: .scuttler, position: CellPosition(x: 57, y: 21), direction: 1),
            ]
        ),
        inputs: [],
        camera: SandboxCamera(center: CellPosition(x: 68, y: 30), longEdgeCells: 96),
        showsPlayerHealth: true
    )
}
