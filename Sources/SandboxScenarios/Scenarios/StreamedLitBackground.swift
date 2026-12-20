import SimulationCore

extension SandboxScenario {
    /// A streamed run from the guide corridor at depth 16,500, just above
    /// boundary 4 (depth 16,608 at the start column for seed 1): the character
    /// falls into the sanctuary room the boundary crosses, so the camera shows
    /// the Flooded Galleries' and the Frozen Vault's backgrounds side by side,
    /// split along the boundary's diagonal. The character's light reaches the
    /// background behind empty cells only, shadowed by the hall floor slab;
    /// walking right sweeps that light across the floor's openings, so
    /// background cells below the slab turn from shadowed to lit through soft
    /// penumbra edges.
    static let streamedLitBackground = SandboxScenario(
        id: "streamed-lit-background",
        title: "Streamed lit background",
        summary: "The character drops into the sanctuary on the boundary between two biomes and walks right; its light sweeps over both biome backgrounds and their shadows.",
        durationTicks: 130,
        durationRationale: "Both biome backgrounds are in the 160-cell camera view from tick 28, when the first background cell also turns from shadowed to lit; the character lands on the hall floor at tick 45, walks right from tick 50 and stops at tick 100, the last tick a background cell turns from shadowed to lit; 30 more ticks show the lit, still room.",
        seed: 1,
        start: .corridor(depth: 16_500),
        cameraLongEdgeCells: 160,
        inputs: [
            SandboxInput(tick: 50, action: .move(1)),
            SandboxInput(tick: 100, action: .move(0)),
        ]
    )
}
