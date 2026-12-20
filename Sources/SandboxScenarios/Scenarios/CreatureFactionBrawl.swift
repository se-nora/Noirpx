import SimulationCore

extension SandboxScenario {
    /// A crawler pack and a brood pack (two broodmites and a broodmaw) meet on a
    /// flat floor. The lead crawler and the broodmaw bite each other, and the
    /// crawler's pack mate, out of sight of the fight, is alerted and locks on
    /// the attacker. Far to the right a skitter touches the idle player on a
    /// ledge and does no damage because it is neutral to the player.
    static let creatureFactionBrawl = SandboxScenario(
        id: "creature-faction-brawl",
        title: "Creature faction brawl",
        summary: "A crawler pack and a brood pack bite each other and alert their mates; a skitter touching the idle player does no damage.",
        durationTicks: 58,
        // Measured: the first bites land at tick 48 and alert the pack mate at
        // tick 48; the skitter touches the player from tick 1.
        durationRationale: "The first bites land at tick 48, when the crawler pack mate is alerted; the skitter touches the player from tick 1; 10 ticks show the aftermath.",
        worldWidth: 128,
        worldHeight: 64,
        seed: 3,
        layout: SandboxLayout(
            shapes: [
                SandboxShape(.solid, SandboxRect(x: 1, y: 1, width: 126, height: 10)),
                SandboxShape(.solid, SandboxRect(x: 100, y: 11, width: 27, height: 4)),
            ],
            player: CellPosition(x: 112, y: 15),
            creatures: [
                SandboxCreature(kind: .crawler, position: CellPosition(x: 22, y: 11), direction: 1, pack: 1),
                SandboxCreature(kind: .crawler, position: CellPosition(x: 2, y: 11), direction: 1, pack: 1),
                SandboxCreature(kind: .broodmite, position: CellPosition(x: 44, y: 11), direction: -1, pack: 2),
                SandboxCreature(kind: .broodmite, position: CellPosition(x: 48, y: 11), direction: -1, pack: 2),
                SandboxCreature(kind: .broodmaw, position: CellPosition(x: 38, y: 11), direction: -1, pack: 2),
                SandboxCreature(kind: .skitter, position: CellPosition(x: 114, y: 15), direction: -1),
            ]
        ),
        inputs: [],
        camera: SandboxCamera(center: CellPosition(x: 64, y: 20), longEdgeCells: 128),
        showsPlayerHealth: true
    )
}
