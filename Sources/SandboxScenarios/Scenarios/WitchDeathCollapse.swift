import SimulationCore

extension SandboxScenario {
    /// The idle witch stands in a one-row strip of lava on a flat floor until it
    /// kills her. Her body then falls over and comes to rest.
    static let witchDeathCollapse = SandboxScenario(
        id: "witch-death-collapse",
        title: "Witch dies in lava and collapses",
        summary: "The witch stands in shallow lava until it kills her; her body falls over and comes to rest.",
        durationTicks: 216,
        durationRationale: "Measured in completed ticks: the lava kills her at 122, and her body comes to rest at 208. "
            + "Eight more ticks (four video frames) show her lying still.",
        worldWidth: 128,
        worldHeight: 72,
        seed: 1,
        layout: SandboxLayout(
            shapes: [
                SandboxShape(.solid, SandboxRect(x: 1, y: 1, width: 126, height: 10)),
                SandboxShape(.lava, SandboxRect(x: 44, y: 10, width: 40, height: 1)),
            ],
            player: CellPosition(x: 62, y: 10)
        ),
        inputs: [],
        camera: SandboxCamera(center: CellPosition(x: 64, y: 18), longEdgeCells: 64),
        showsPlayerHealth: true
    )
}
