import SimulationCore

extension SandboxScenario {
    /// A Cave Run, the mode that emits the simulation's audio events: sand
    /// splashes into a pool at ticks 7 and 8, a scuttler bites the player at
    /// tick 48 (health 100 -> 94), the player casts a bomb at it on the same
    /// tick, the projectile hurts the scuttler at tick 50, and the blast kills
    /// it at tick 51 (health 94 -> 70 from the player's own bomb). The blast
    /// flash clears at tick 63 and the run ends at tick 69, after a 6-tick
    /// aftermath. Exercises the ambient bed, material contact, player hurt,
    /// spell cast and hit, explosion, creature hurt and death, and gold pickup.
    static let audioEngineFoundation = SandboxScenario(
        id: "audio-engine-foundation",
        title: "Audio engine foundation",
        summary: "Sand splashes into a pool, a scuttler bites the player and the player bombs it, emitting the bed, splash, hurt, cast, hit, explosion, death and gold events.",
        durationTicks: 69,
        durationRationale: "The sand splashes into the pool at ticks 7 and 8, the scuttler bites at tick 48 (health 100 -> 94), the bomb is cast at tick 48, hurts the scuttler at tick 50 and explodes at tick 51, killing it (health 94 -> 70), and the blast flash clears at tick 63; the run ends at tick 69, a 6-tick aftermath with no further audio event.",
        worldWidth: 128,
        worldHeight: 72,
        seed: 10,
        layout: SandboxLayout(
            shapes: [
                SandboxShape(.solid, SandboxRect(x: 1, y: 1, width: 126, height: 10)),
                SandboxShape(.solid, SandboxRect(x: 92, y: 11, width: 4, height: 12)),
                SandboxShape(.solid, SandboxRect(x: 120, y: 11, width: 4, height: 12)),
                SandboxShape(.water, SandboxRect(x: 96, y: 11, width: 24, height: 8)),
                SandboxShape(.sand, SandboxRect(x: 106, y: 31, width: 3, height: 3)),
            ],
            player: CellPosition(x: 72, y: 11),
            creatures: [SandboxCreature(kind: .scuttler, position: CellPosition(x: 58, y: 11), direction: 1)],
            spells: ["bomb"]
        ),
        inputs: [
            SandboxInput(tick: 48, action: .cast(spell: "bomb", aim: CellPosition(x: 71, y: 12))),
        ],
        camera: SandboxCamera(center: CellPosition(x: 80, y: 27), longEdgeCells: 96),
        showsPlayerHealth: true
    )
}
