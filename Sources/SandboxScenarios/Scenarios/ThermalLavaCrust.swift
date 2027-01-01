import SimulationCore

extension SandboxScenario {
    /// A small pour of fresh lava into a rock basin of water: the water it touches
    /// boils to steam, the steam rises and condenses back into water under the rock
    /// lid, and every lava cell hardens to rock. The player stands to the right of
    /// the basin.
    static let thermalLavaCrust = SandboxScenario(
        id: "thermal-lava-crust",
        title: "Lava boils water and hardens",
        summary: "Fresh lava poured into a rock basin boils the water to steam, which rises and condenses, and the lava hardens to rock.",
        durationTicks: 690,
        durationRationale: "Lava pours on tick 20, steam appears at tick 23, steam first condenses at tick 255, the last lava hardens at tick 429 and the last steam condenses at tick 655.",
        worldWidth: 40,
        worldHeight: 28,
        seed: 1,
        layout: SandboxLayout(
            shapes: [
                SandboxShape(.solid, SandboxRect(x: 1, y: 1, width: 38, height: 2)),
                SandboxShape(.solid, SandboxRect(x: 8, y: 3, width: 2, height: 18)),
                SandboxShape(.solid, SandboxRect(x: 28, y: 3, width: 2, height: 18)),
                SandboxShape(.solid, SandboxRect(x: 8, y: 21, width: 22, height: 2)),
                SandboxShape(.water, SandboxRect(x: 10, y: 3, width: 18, height: 9)),
            ],
            player: CellPosition(x: 31, y: 3)
        ),
        inputs: [
            SandboxInput(tick: 20, action: .paint(.lava, SandboxRect(x: 17, y: 14, width: 3, height: 3))),
        ],
        camera: SandboxCamera(center: CellPosition(x: 20, y: 14), longEdgeCells: 48)
    )
}
