import SimulationCore

extension SandboxScenario {
    /// A streamed run from the guide corridor at depth 16,200 in band 3
    /// (Flooded Galleries: water, slime): the character falls down the shaft
    /// across boundary 4 (depth 16,448...16,832) into band 4 (Frozen Vault:
    /// ice, gold), the camera following it. The boundary lies inside its
    /// sanctuary room, so three `move` inputs take the character from the hall
    /// floor's hole to the undercroft floor's opening. Seed 1 at a 240-cell
    /// long edge shows water from tick 1 and slime from tick 88, above the
    /// room, and ice from tick 271 and gold from tick 289, below it. A narrower
    /// camera shows the Frozen Vault's pockets later, too late for the time box
    /// to end before the character lands, hurt by the fall.
    static let streamedBandBoundary = SandboxScenario(
        id: "streamed-band-boundary",
        title: "Streamed band boundary",
        summary: "The character falls from the Flooded Galleries through the sanctuary at the boundary into the Frozen Vault; the camera shows both bands' pockets.",
        durationTicks: 301,
        durationRationale: "Water is in the 240-cell camera view from tick 1 and slime enters it at tick 88; the character's center crosses from band 3 into band 4 at tick 143 inside the sanctuary, leaves the room through the undercroft floor at tick 270 and ice first enters the view at tick 271; 30 more ticks show gold too, from tick 289, and the fall continuing into the Frozen Vault.",
        seed: 1,
        start: .corridor(depth: 16_200),
        cameraLongEdgeCells: 240,
        inputs: [
            SandboxInput(tick: 150, action: .move(-1)),
            SandboxInput(tick: 214, action: .move(1)),
            SandboxInput(tick: 272, action: .move(0)),
        ]
    )
}
