import SimulationCore

extension SandboxScenario {
    /// The witch stands in shallow water that drains away to her left: the
    /// current drags her hem after it. Once she hangs still, a blast that misses
    /// her pushes her hem away from it. Her hair and the tip of her hat stay
    /// within a third of a cell of their place. The response is cosmetic: she
    /// keeps her place, her health and her hat.
    static let witchLooseParts = SandboxScenario(
        id: "witch-loose-parts",
        title: "Current and blast move her hem",
        summary: "Draining water drags the witch's hem, then a blast that misses her swings it.",
        durationTicks: 86,
        durationRationale: "Measured in completed ticks: water flows past her from 11 to 47, her hem trails "
            + "a cell behind from 17 and hangs still again from 59. The blast goes off at 61, moves her hem "
            + "a cell at 63, and her loose parts last move at 78. Eight more ticks (four video frames) show them at rest.",
        worldWidth: 64,
        worldHeight: 64,
        seed: 1,
        layout: SandboxLayout(
            shapes: [
                SandboxShape(.solid, SandboxRect(x: 1, y: 1, width: 62, height: 4)),
                SandboxShape(.water, SandboxRect(x: 1, y: 5, width: 37, height: 12)),
                // Ends the tank. Indestructible, so the blast throws no debris from it.
                SandboxShape(SandboxRunner.borderMaterial, SandboxRect(x: 38, y: 5, width: 2, height: 12)),
            ],
            player: CellPosition(x: 27, y: 5)
        ),
        // The drain at the left edge stays open to the end.
        inputs: SandboxInput.repeating(.paint(.empty, SandboxRect(x: 1, y: 5, width: 2, height: 12)),
                                       from: 10, through: 85, every: 1)
            + [SandboxInput(tick: 60, action: .paintedBlast(center: CellPosition(x: 46, y: 18), radius: 12))],
        // Close enough to see a hem move by a cell.
        camera: SandboxCamera(center: CellPosition(x: 30, y: 14), longEdgeCells: 40)
    )
}
