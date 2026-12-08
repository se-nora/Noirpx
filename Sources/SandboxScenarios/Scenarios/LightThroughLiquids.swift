import SimulationCore

extension SandboxScenario {
    /// The player's light shines down on two sand beds, one dry and one under
    /// 11 cells of water, and on sand beneath a shallow lava trough. Light
    /// that crosses the water reaches the sand bluer than light on the dry
    /// bed; light under the lava reaches it orange. Everything is still
    /// except the fire the lava keeps lighting above itself.
    static let lightThroughLiquids = SandboxScenario(
        id: "light-through-liquids",
        title: "Light through water and lava",
        summary: "The player's light tints sand blue under a water pool and orange under a lava trough, next to an untinted dry sand bed.",
        durationTicks: 120,
        durationRationale: "The layout is static from tick 0 (measured) and the only motion is fire over the lava; 120 ticks hold the lit scene for the in-app capture.",
        worldWidth: 128,
        worldHeight: 72,
        seed: 1,
        layout: SandboxLayout(
            shapes: [
                SandboxShape(.solid, SandboxRect(x: 1, y: 1, width: 126, height: 10)),
                // Dry bed.
                SandboxShape(.solid, SandboxRect(x: 3, y: 11, width: 2, height: 3)),
                SandboxShape(.sand, SandboxRect(x: 5, y: 11, width: 33, height: 3)),
                // Pillar the player stands on.
                SandboxShape(.solid, SandboxRect(x: 38, y: 11, width: 5, height: 30)),
                // Water pool over a sand bed.
                SandboxShape(.sand, SandboxRect(x: 43, y: 11, width: 37, height: 3)),
                SandboxShape(.water, SandboxRect(x: 43, y: 14, width: 37, height: 11)),
                SandboxShape(.solid, SandboxRect(x: 80, y: 11, width: 2, height: 14)),
                // Lava trough over a sand receiver.
                SandboxShape(.solid, SandboxRect(x: 82, y: 11, width: 41, height: 8)),
                SandboxShape(.solid, SandboxRect(x: 91, y: 19, width: 2, height: 4)),
                SandboxShape(.solid, SandboxRect(x: 121, y: 19, width: 2, height: 4)),
                SandboxShape(.sand, SandboxRect(x: 93, y: 19, width: 28, height: 2)),
                SandboxShape(.lava, SandboxRect(x: 93, y: 21, width: 28, height: 2)),
            ],
            player: CellPosition(x: 38, y: 41)
        ),
        inputs: [],
        camera: SandboxCamera(center: CellPosition(x: 64, y: 36), longEdgeCells: 128)
    )
}
