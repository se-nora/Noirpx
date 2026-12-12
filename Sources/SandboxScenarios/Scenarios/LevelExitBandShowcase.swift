import SimulationCore

extension SandboxScenario {
    /// The idle player stands on a rock shelf high above the cave floor. The
    /// floor's exit boundary row (y 4, the top of the bottom sixteenth) runs
    /// through rock, an empty pocket, and rock again, all in the dark, and its
    /// dotted marker stays bright over all three while its dashes step along
    /// the row with the simulation tick.
    static let levelExitBand = SandboxScenario(
        id: "level-exit-band",
        title: "Level exit band",
        summary: "A dotted bright line marks the exit boundary row across dark rock and an empty pocket; the dashes step along it with the tick.",
        durationTicks: 33,
        durationRationale: "The marker is visible from frame 0 and its pattern repeats every 32 ticks (period 4 x 8 ticks per step), so ticks 0 to 32 show one full loop and its closing frame.",
        worldWidth: 128,
        worldHeight: 72,
        seed: 1,
        layout: SandboxLayout(
            shapes: [
                SandboxShape(.solid, SandboxRect(x: 1, y: 1, width: 126, height: 10)),
                SandboxShape(.empty, SandboxRect(x: 44, y: 2, width: 40, height: 7)),
                SandboxShape(.solid, SandboxRect(x: 52, y: 20, width: 25, height: 4)),
            ],
            player: CellPosition(x: 62, y: 24)
        ),
        inputs: [],
        camera: SandboxCamera(center: CellPosition(x: 64, y: 20), longEdgeCells: 64)
    )
}
