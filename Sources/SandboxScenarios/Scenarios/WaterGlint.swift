import SimulationCore

extension SandboxScenario {
    /// The player's light, behind a crystal pane, grazes a flush water pool.
    /// Each surface cell reflects a Fresnel share of the light that reaches it,
    /// so the far, grazing end of the pool shows a blue glint. The alcove is
    /// sealed, so the light reaches the pool only through the pane, which keeps
    /// the glint unclipped. Everything is still.
    static let waterGlint = SandboxScenario(
        id: "water-glint",
        title: "Grazing light on water",
        summary: "The player's light shines through a crystal pane and leaves a blue glint along the surface of a water pool.",
        durationTicks: 120,
        durationRationale: "The layout is static from tick 0 (measured) and nothing moves; 120 ticks hold the lit scene for the in-app capture.",
        worldWidth: 128,
        worldHeight: 72,
        seed: 1,
        layout: SandboxLayout(
            shapes: [
                SandboxShape(.solid, SandboxRect(x: 1, y: 1, width: 126, height: 10)),
                // Left wall, the ledge the player stands on, and the roof.
                SandboxShape(.solid, SandboxRect(x: 1, y: 11, width: 2, height: 30)),
                SandboxShape(.solid, SandboxRect(x: 3, y: 11, width: 31, height: 10)),
                SandboxShape(.solid, SandboxRect(x: 1, y: 36, width: 33, height: 5)),
                SandboxShape(.crystal, SandboxRect(x: 30, y: 21, width: 4, height: 15)),
                // Pool flush with the ledge, held by the right wall.
                SandboxShape(.water, SandboxRect(x: 34, y: 11, width: 90, height: 10)),
                SandboxShape(.solid, SandboxRect(x: 124, y: 11, width: 3, height: 10)),
            ],
            player: CellPosition(x: 20, y: 21)
        ),
        inputs: [],
        camera: SandboxCamera(center: CellPosition(x: 64, y: 36), longEdgeCells: 128)
    )
}
