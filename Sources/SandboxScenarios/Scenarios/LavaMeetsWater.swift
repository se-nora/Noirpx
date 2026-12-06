import SimulationCore

extension SandboxScenario {
    /// Lava poured into a water basin: contact turns lava to stone and water to
    /// steam, which rises and condenses back into water. Lava no longer cools
    /// on its own, so what the water does not quench stays molten and spills
    /// over the left rim; the player stands on the far right, out of its way.
    static let lavaMeetsWater = SandboxScenario(
        id: "lava-meets-water",
        title: "Lava meets water",
        summary: "Lava poured into a water basin hardens to stone where it meets water and boils it into steam; the rest stays molten.",
        durationTicks: 370,
        durationRationale: "Lava pours on ticks 0-88, the last lava hardens at tick 187 and the last steam condenses at tick 338; 32 ticks show the settled basin with molten lava left on top.",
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
        inputs: SandboxInput.repeating(.paint(.lava, SandboxRect(x: 62, y: 58, width: 3, height: 3)),
                                       from: 0, through: 88, every: 4),
        camera: SandboxCamera(center: CellPosition(x: 64, y: 36), longEdgeCells: 128)
    )
}
