import SimulationCore

extension SandboxScenario {
    /// One pour of lava into a water basin: each lava cell boils up to ten water
    /// cells into steam before it hardens, so the basin gives off a big steam
    /// cloud that condenses back into water and leaves little stone. The pour is
    /// a single 3x3 drop: two drops still leave molten lava at tick 600, and
    /// three or more cover the water with a lid that stays mostly molten. The
    /// player stands on the far right, out of its way.
    static let lavaMeetsWater = SandboxScenario(
        id: "lava-meets-water",
        title: "Lava meets water",
        summary: "A pour of lava into a water basin boils many times its own volume of water into steam before it hardens to a little stone.",
        durationTicks: 485,
        durationRationale: "Lava pours on tick 0, steam first appears at tick 36, the last lava hardens at tick 285 and the last steam condenses at tick 455; 30 ticks show the settled basin.",
        worldWidth: 128,
        worldHeight: 72,
        seed: 1,
        layout: SandboxLayout(
            shapes: [
                SandboxShape(.solid, SandboxRect(x: 1, y: 1, width: 126, height: 10)),
                SandboxShape(.solid, SandboxRect(x: 40, y: 11, width: 4, height: 16)),
                SandboxShape(.solid, SandboxRect(x: 84, y: 11, width: 4, height: 16)),
                SandboxShape(.water, SandboxRect(x: 44, y: 11, width: 40, height: 12)),
            ],
            player: CellPosition(x: 110, y: 11)
        ),
        inputs: [SandboxInput(tick: 0, action: .paint(.lava, SandboxRect(x: 62, y: 58, width: 3, height: 3)))],
        camera: SandboxCamera(center: CellPosition(x: 64, y: 36), longEdgeCells: 128)
    )
}
