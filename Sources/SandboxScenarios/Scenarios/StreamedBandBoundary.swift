import SimulationCore

extension SandboxScenario {
    /// A streamed run from the guide corridor at depth 16,200 in band 3
    /// (Flooded Galleries: water, slime): the character falls down the shaft
    /// across boundary 4 (depth 16,448...16,832) into band 4 (Frozen Vault:
    /// ice, gold), the camera following it. Seed 1 at a 160-cell long edge
    /// shows a band-3 material from tick 1 and a band-4 one from tick 156;
    /// the shaft is open the whole way, so no input is needed.
    static let streamedBandBoundary = SandboxScenario(
        id: "streamed-band-boundary",
        title: "Streamed band boundary",
        summary: "The character falls down the guide corridor from the Flooded Galleries into the Frozen Vault while the camera shows both bands' pocket materials.",
        durationTicks: 186,
        durationRationale: "Slime is in the 160-cell camera view from tick 1; the character's center crosses from band 3 into band 4 at tick 143 and ice first enters the view at tick 156; 30 more ticks show the fall continuing into the Frozen Vault.",
        seed: 1,
        start: .corridor(depth: 16_200),
        cameraLongEdgeCells: 160,
        inputs: []
    )
}
