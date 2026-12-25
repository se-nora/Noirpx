import SimulationCore

extension SandboxScenario {
    /// A streamed run from the guide corridor at depth 16,700 in band 3
    /// (Flooded Galleries: water, slime): the character falls into the
    /// sanctuary room of boundary 4, walks across its hall floor to the exit
    /// hole and across the undercroft floor to the opening, and falls on into
    /// band 4 (Frozen Vault: ice, gold), the 509-cell camera following it.
    /// The boundary is the middle of a 128-row blend zone whose pockets belong
    /// to either band. The room keeps pockets 100 cells from its centre, so
    /// the seed is one that has both bands' pockets inside the zone just
    /// outside that.
    static let streamedBiomeTransition = SandboxScenario(
        id: "streamed-biome-transition",
        title: "Streamed biome transition",
        summary: "The character crosses a band boundary inside its blend zone: the 509-cell view shows water pockets of the Flooded Galleries and ice and gold pockets of the Frozen Vault in the same rows.",
        durationTicks: 178,
        durationRationale: "The character's center enters the 128-row blend zone at tick 22, the view holds a band-3 and a band-4 pocket material inside the zone's rows from that tick until the character leaves, and the center leaves the zone at tick 170 after the hall floor, the exit hole and the undercroft floor, which three move inputs cross without idle time; 8 more ticks show the fall continuing into the Frozen Vault.",
        seed: 20_581,
        start: .corridor(depth: 16_700),
        cameraLongEdgeCells: 509,
        inputs: [
            SandboxInput(tick: 44, action: .move(1)),
            SandboxInput(tick: 98, action: .move(-1)),
            SandboxInput(tick: 166, action: .move(0)),
        ]
    )
}
