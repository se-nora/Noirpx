import SimulationCore

extension SandboxScenario {
    /// A radius-40 painted blast in a rock mass destroys a crawler resting in a
    /// tunnel 30 cells from its center, while the player beyond the radius is
    /// unharmed.
    static let paintedBlastCreatureReach = SandboxScenario(
        id: "painted-blast-creature-reach",
        title: "Painted blast reaches a distant creature",
        summary: "A radius-40 explosion brush kills a crawler 30 cells from its center; the player is outside.",
        durationTicks: 90,
        durationRationale: "The blast kills the crawler in tick 31; debris, fire and remains settle by tick 84, free blood aside.",
        worldWidth: 192,
        worldHeight: 112,
        seed: 1,
        layout: SandboxLayout(
            shapes: [
                SandboxShape(.sanctuaryWall, SandboxRect(x: 1, y: 1, width: 190, height: 8)),
                SandboxShape(.solid, SandboxRect(x: 1, y: 9, width: 110, height: 56)),
                // The crawler's tunnel, open to the right so the player's light reaches it.
                SandboxShape(.empty, SandboxRect(x: 70, y: 9, width: 41, height: 6)),
            ],
            // 104 cells from the blast center: beyond its damage reach.
            player: CellPosition(x: 150, y: 9),
            creatures: [SandboxCreature(kind: .crawler, position: CellPosition(x: 74, y: 9), direction: -1)]
        ),
        inputs: [
            SandboxInput(tick: 30, action: .paintedBlast(center: CellPosition(x: 46, y: 14), radius: 40)),
        ],
        camera: SandboxCamera(center: CellPosition(x: 96, y: 54), longEdgeCells: 192),
        showsPlayerHealth: true
    )
}
