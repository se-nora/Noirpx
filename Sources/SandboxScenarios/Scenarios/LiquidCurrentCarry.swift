import SimulationCore

extension SandboxScenario {
    /// A water-filled channel in one chunk. A drain column on the right empties
    /// every tick, so the gaps sweep left through the water and the chunk's
    /// averaged flow points to the right. The player stands upstream and only
    /// hops, never walking. The water around the player is still, but the
    /// chunk's average flow (140 to 256 Q8 to the right, taken from moves near
    /// the drain, the chunk-resolution limit) pushes the airborne player
    /// downstream.
    static let liquidCurrentCarry = SandboxScenario(
        id: "liquid-current-carry",
        title: "Current carries a swimmer",
        summary: "A hopping player with no move input is pushed downstream by the chunk's averaged water flow while a drain empties the channel's far end.",
        durationTicks: 40,
        durationRationale: "Measured in completed ticks: while the body centre is in the water the chunk flow runs 140 to 256 Q8 to the right, the first hop touches down on tick 25, and the flow has carried the player 9 cells downstream by tick 39 with no move input; the clip ends 1 tick later, before the second hop's touchdown on tick 50 and before the sideways drift stalls.",
        worldWidth: 64,
        worldHeight: 64,
        seed: 1,
        layout: SandboxLayout(
            shapes: [
                SandboxShape(.solid, SandboxRect(x: 1, y: 1, width: 62, height: 4)),
                SandboxShape(.solid, SandboxRect(x: 1, y: 5, width: 2, height: 31)),
                SandboxShape(.water, SandboxRect(x: 3, y: 5, width: 59, height: 31)),
            ],
            player: CellPosition(x: 8, y: 5)
        ),
        inputs: SandboxInput.repeating(.jump, from: 0, through: 39, every: 1)
            + SandboxInput.repeating(.paint(.empty, SandboxRect(x: 61, y: 5, width: 2, height: 31)),
                                     from: 0, through: 39, every: 1),
        camera: SandboxCamera(center: CellPosition(x: 32, y: 24), longEdgeCells: 64)
    )
}
