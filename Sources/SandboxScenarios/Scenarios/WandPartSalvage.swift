import SimulationCore

extension SandboxScenario {
    /// From beyond its detection range the player shoots down a turretmoth with
    /// one firebolt, then walks over and collects the wand parts it carried.
    static let wandPartSalvage = SandboxScenario(
        id: "wand-part-salvage",
        title: "A dead turretmoth drops wand parts",
        summary: "One firebolt kills a turretmoth from beyond its sight, and the player walks over to collect its wand parts and gold.",
        durationTicks: 112,
        durationRationale: "The firebolt cast at tick 0 kills the turretmoth at tick 55, its gold and three wand parts lie on the floor while the player walks in from tick 60, and the last part is collected at tick 112.",
        worldWidth: 128,
        worldHeight: 72,
        seed: 1,
        layout: SandboxLayout(
            shapes: [
                SandboxShape(.solid, SandboxRect(x: 1, y: 1, width: 126, height: 10)),
            ],
            player: CellPosition(x: 94, y: 11),
            creatures: [
                SandboxCreature(kind: .turretmoth, position: CellPosition(x: 40, y: 11), direction: 1),
            ],
            spells: ["firebolt"]
        ),
        inputs: [
            SandboxInput(tick: 0, action: .cast(spell: "firebolt", aim: CellPosition(x: 42, y: 13))),
            SandboxInput(tick: 60, action: .move(-1)),
        ],
        camera: SandboxCamera(center: CellPosition(x: 68, y: 18), longEdgeCells: 72)
    )
}
