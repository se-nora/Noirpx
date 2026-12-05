import SimulationCore

extension SandboxScenario {
    /// Two firebolts cast from a high platform ignite an oil pool at two points;
    /// the fire fronts spread through the oil and burn it away.
    static let fireboltOilPool = SandboxScenario(
        id: "firebolt-oil-pool",
        title: "Firebolts ignite an oil pool",
        summary: "Two firebolts from a high platform ignite an oil pool, and the fire spreads through the oil.",
        durationTicks: 240,
        durationRationale: "Bolts hit the oil at ticks 100 and 114, the near end ignites at tick 117, and the last oil burns away at tick 210; 30 ticks show the empty basin.",
        worldWidth: 128,
        worldHeight: 72,
        seed: 1,
        layout: SandboxLayout(
            shapes: [
                SandboxShape(.solid, SandboxRect(x: 1, y: 1, width: 126, height: 10)),
                SandboxShape(.solid, SandboxRect(x: 1, y: 11, width: 18, height: 30)),
                SandboxShape(.solid, SandboxRect(x: 70, y: 11, width: 3, height: 7)),
                SandboxShape(.solid, SandboxRect(x: 115, y: 11, width: 3, height: 7)),
                SandboxShape(.oil, SandboxRect(x: 73, y: 11, width: 42, height: 6)),
            ],
            player: CellPosition(x: 12, y: 41),
            spells: ["firebolt"]
        ),
        inputs: [
            SandboxInput(tick: 10, action: .cast(spell: "firebolt", aim: CellPosition(x: 106, y: 16))),
            SandboxInput(tick: 45, action: .cast(spell: "firebolt", aim: CellPosition(x: 84, y: 16))),
        ],
        camera: SandboxCamera(center: CellPosition(x: 64, y: 36), longEdgeCells: 128)
    )
}
