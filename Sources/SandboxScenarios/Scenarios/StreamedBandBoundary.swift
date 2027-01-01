import SimulationCore

extension SandboxScenario {
    /// A streamed run from the guide corridor at depth 16,220 in band 3
    /// (Flooded Galleries: water, slime): the character falls down the shaft
    /// across boundary 4 (depth 16,448...16,832) into band 4 (Frozen Vault:
    /// ice, gold), the camera following it. The boundary lies inside its
    /// sanctuary room, so three `move` inputs take the character from the hall
    /// floor's hole to the undercroft floor's opening. Seed 1 at a 240-cell
    /// long edge shows water from tick 1 and slime from tick 83, above the
    /// room, and ice from tick 281 and gold from tick 291, below it.
    static let streamedBandBoundary = SandboxScenario(
        id: "streamed-band-boundary",
        title: "Streamed band boundary",
        summary: "The character falls from the Flooded Galleries through the sanctuary at the boundary into the Frozen Vault; the camera shows both bands' pockets.",
        durationTicks: 311,
        durationRationale: "Water is in the 240-cell camera view from tick 1 and slime enters it at tick 83; the character's center crosses from band 3 into band 4 at tick 138 inside the sanctuary and leaves the room through the undercroft floor at tick 273; ice first enters the view at tick 281, and 30 more ticks show gold too, from tick 291, and the fall continuing into the Frozen Vault.",
        seed: 1,
        start: .corridor(depth: 16_220),
        cameraLongEdgeCells: 240,
        inputs: [
            SandboxInput(tick: 145, action: .move(-1)),
            SandboxInput(tick: 214, action: .move(1)),
            SandboxInput(tick: 288, action: .move(0)),
        ]
    )
}
