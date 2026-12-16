import SimulationCore

extension SandboxScenario {
    /// A lone fire cell and a lone lava cell in a dark cave, each behind a
    /// full-height rock wall from the player. The player's light crosses at
    /// least 41 rock cells to reach either one, so it never lights them; each
    /// glowing cell stays readable by its own self-light floor until the fire
    /// burns out.
    static let emissiveSelfLight = SandboxScenario(
        id: "emissive-self-light",
        title: "Glowing cells in the dark",
        summary: "A lone fire cell and a lone lava cell sit in the dark beyond a rock wall, out of the player's light, and both stay readable by their own glow.",
        durationTicks: 30,
        durationRationale: "The layout is static from tick 0; measured, the lone fire cell burns out on tick 31, so the box ends on tick 30, the last tick with both glowing cells, with no idle tail.",
        worldWidth: 128,
        worldHeight: 72,
        seed: 1,
        layout: SandboxLayout(
            shapes: [
                SandboxShape(.solid, SandboxRect(x: 0, y: 0, width: 128, height: 11)),
                // Full-height wall between the player and both glowing cells.
                SandboxShape(.solid, SandboxRect(x: 60, y: 11, width: 41, height: 61)),
                SandboxShape(.fire, SandboxRect(x: 112, y: 11, width: 1, height: 1)),
                // Inside the floor: all eight neighbours are rock.
                SandboxShape(.lava, SandboxRect(x: 122, y: 9, width: 1, height: 1)),
            ],
            player: CellPosition(x: 5, y: 11)
        ),
        inputs: [],
        camera: SandboxCamera(center: CellPosition(x: 64, y: 36), longEdgeCells: 128)
    )
}
