import SimulationCore

extension SandboxScenario {
    /// A crawler chases the player to the foot of a platform and dies there
    /// to a firebolt; its corpse settles, burns to ash, and the player walks
    /// off the edge onto the pile to collect the dropped gold.
    static let corpseBurnLoot = SandboxScenario(
        id: "corpse-burn-loot",
        title: "A burning corpse drops its loot",
        summary: "A firebolt kills a crawler at the platform foot, its corpse burns to ash, and the player drops onto the pile for the gold.",
        durationTicks: 166,
        durationRationale: "The crawler halts at the platform at tick 54, the bolt kills it at tick 71, the corpse rests at tick 72, the first ash forms at tick 115, the last fire dies at tick 153, and the player, walking from tick 154, collects the gold at tick 166.",
        worldWidth: 128,
        worldHeight: 72,
        seed: 1,
        layout: SandboxLayout(
            shapes: [
                SandboxShape(.solid, SandboxRect(x: 1, y: 1, width: 126, height: 10)),
                SandboxShape(.solid, SandboxRect(x: 1, y: 11, width: 18, height: 18)),
            ],
            player: CellPosition(x: 17, y: 29),
            creatures: [
                SandboxCreature(kind: .crawler, position: CellPosition(x: 28, y: 11), direction: -1),
            ],
            spells: ["firebolt"]
        ),
        inputs: [
            SandboxInput(tick: 50, action: .cast(spell: "firebolt", aim: CellPosition(x: 19, y: 11))),
            SandboxInput(tick: 154, action: .move(1)),
            SandboxInput(tick: 159, action: .move(0)),
        ],
        camera: SandboxCamera(center: CellPosition(x: 32, y: 20), longEdgeCells: 64)
    )
}
