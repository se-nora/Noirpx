import SimulationCore

extension SandboxScenario {
    /// A turretmoth dug into a shallow pit fires an aimed bolt at the idle
    /// player, who loses health to the creature shot and survives.
    static let turretmothBoltHitsPlayer = SandboxScenario(
        id: "turretmoth-bolt-hits-player",
        title: "Turretmoth bolt hits the player",
        summary: "A turretmoth in a shallow pit fires one bolt that takes health from the idle player.",
        durationTicks: 73,
        durationRationale: "The bolt is fired at tick 5 from near the edge of the turret's detection range and hits at tick 53; 20 ticks show the aftermath, ending before a second bolt (hit at tick 92) would kill the player.",
        worldWidth: 128,
        worldHeight: 72,
        seed: 1,
        layout: SandboxLayout(
            shapes: [
                SandboxShape(.solid, SandboxRect(x: 1, y: 1, width: 126, height: 10)),
                SandboxShape(.empty, SandboxRect(x: 40, y: 9, width: 4, height: 2)),
            ],
            player: CellPosition(x: 90, y: 11),
            creatures: [
                SandboxCreature(kind: .turretmoth, position: CellPosition(x: 40, y: 9), direction: 1),
            ]
        ),
        inputs: [],
        camera: SandboxCamera(center: CellPosition(x: 64, y: 20), longEdgeCells: 128)
    )
}
