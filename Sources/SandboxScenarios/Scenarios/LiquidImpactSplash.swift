import SimulationCore

extension SandboxScenario {
    /// Sand and water dropped into two still pools, twice each. A drop's cells
    /// reach the surface over one or two ticks, and each of those ticks plays a
    /// splash sound. The player stands on the far left, out of their way.
    static let liquidImpactSplash = SandboxScenario(
        id: "liquid-impact-splash",
        title: "Liquid impact splash",
        summary: "Drops of sand and water fall into two still pools, and each landing splashes.",
        // The four drops land at ticks 7-8 (sand), 37-38 (water), 68-69 (sand)
        // and 97 (water).
        durationTicks: 127,
        durationRationale: "The four drops land at ticks 7, 37, 68 and 97; 30 ticks show the last splash settling.",
        worldWidth: 128,
        worldHeight: 72,
        seed: 1,
        layout: SandboxLayout(
            shapes: [
                SandboxShape(.solid, SandboxRect(x: 1, y: 1, width: 126, height: 10)),
                SandboxShape(.solid, SandboxRect(x: 16, y: 11, width: 4, height: 12)),
                SandboxShape(.solid, SandboxRect(x: 44, y: 11, width: 24, height: 12)),
                SandboxShape(.solid, SandboxRect(x: 92, y: 11, width: 4, height: 12)),
                SandboxShape(.water, SandboxRect(x: 20, y: 11, width: 24, height: 8)),
                SandboxShape(.water, SandboxRect(x: 68, y: 11, width: 24, height: 8)),
                SandboxShape(.sand, SandboxRect(x: 33, y: 31, width: 3, height: 3)),
            ],
            player: CellPosition(x: 4, y: 11)
        ),
        inputs: [
            SandboxInput(tick: 30, action: .paint(.water, SandboxRect(x: 81, y: 31, width: 3, height: 3))),
            SandboxInput(tick: 60, action: .paint(.sand, SandboxRect(x: 33, y: 31, width: 3, height: 3))),
            SandboxInput(tick: 90, action: .paint(.water, SandboxRect(x: 81, y: 31, width: 3, height: 3))),
        ],
        camera: SandboxCamera(center: CellPosition(x: 64, y: 36), longEdgeCells: 128)
    )
}
