import SimulationCore

extension SandboxScenario {
    /// The player walks right through a strip of burning fuel and into a water
    /// trench: the water puts the fire out and leaves the player wet. A blast
    /// just past the trench stuns the player, who cannot walk while stunned
    /// although the move input stays held.
    static let playerStatusEffects = SandboxScenario(
        id: "player-status-effects",
        title: "Fire, water and a stunning blast",
        summary: "The player walks through fire, which ignites them; a water trench puts it out and wets them; a blast then stuns them and holds them in place.",
        durationTicks: 116,
        durationRationale: "The fire ignites the player at tick 6; the water puts it out and wets the player at tick 30; the blast stuns at tick 41 and the held move is blocked until tick 100; the player walks on at tick 101; the clip ends 15 ticks later, at tick 116.",
        worldWidth: 96,
        worldHeight: 48,
        seed: 1,
        layout: SandboxLayout(
            shapes: [
                SandboxShape(.sanctuaryWall, SandboxRect(x: 1, y: 1, width: 94, height: 10)),
                SandboxShape(.pitch, SandboxRect(x: 24, y: 11, width: 6, height: 1)),
                SandboxShape(.fire, SandboxRect(x: 24, y: 12, width: 6, height: 3)),
                SandboxShape(.empty, SandboxRect(x: 40, y: 10, width: 10, height: 1)),
                SandboxShape(.water, SandboxRect(x: 40, y: 10, width: 10, height: 1)),
            ],
            player: CellPosition(x: 12, y: 11)
        ),
        inputs: [
            SandboxInput(tick: 0, action: .move(1)),
            SandboxInput(tick: 40, action: .paintedBlast(center: CellPosition(x: 56, y: 13), radius: 3)),
        ],
        camera: SandboxCamera(center: CellPosition(x: 48, y: 16), longEdgeCells: 64),
        showsPlayerHealth: true
    )
}
