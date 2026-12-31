import SimulationCore

extension SandboxScenario {
    /// A hexmage on a flat floor casts a volley of firebolts from its wand at
    /// the idle player, who loses health to each bolt and survives.
    static let hexmageVolley = SandboxScenario(
        id: "hexmage-volley",
        title: "Hexmage firebolt volley",
        summary: "A hexmage glows yellow while it winds up, then casts four firebolts from its wand, each taking health from the idle player.",
        durationTicks: 64,
        durationRationale: "The four bolts leave at ticks 9 to 12 and hit at ticks 41 to 44; 20 ticks show the aftermath and the second volley leaving at ticks 47 to 50, ending before it hits at tick 79.",
        worldWidth: 128,
        worldHeight: 72,
        seed: 1,
        layout: SandboxLayout(
            shapes: [
                SandboxShape(.solid, SandboxRect(x: 1, y: 1, width: 126, height: 10)),
            ],
            player: CellPosition(x: 80, y: 11),
            creatures: [
                SandboxCreature(kind: .hexmage, position: CellPosition(x: 46, y: 11), direction: 1),
            ]
        ),
        inputs: [],
        camera: SandboxCamera(center: CellPosition(x: 64, y: 20), longEdgeCells: 72),
        showsPlayerHealth: true
    )
}
