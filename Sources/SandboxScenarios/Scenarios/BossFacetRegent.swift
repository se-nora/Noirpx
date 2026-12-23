import SimulationCore

extension SandboxScenario {
    static let bossFacetRegent = SandboxScenario(
        id: "boss-facet-regent",
        title: "Facet Regent",
        summary: "The door seals behind the player, the three-phase boss attacks and summons, and its defeat drops the reward and opens the exit.",
        // Ten firebolts end each of the first two phases; a painted blast ends the fight.
        durationTicks: 600,
        durationRationale: "Engaged at tick 12; phase 1 shard burst at 72/108 (windup/strike), phase 2 at 121; prism beam at 181/229, summoned adds at 409, phase 3 at 426; floor eruption at 486/546; defeat, reward and exit marker at 563, held for 37 ticks.",
        worldWidth: 120,
        worldHeight: 68,
        seed: 1,
        layout: SandboxLayout(
            shapes: [
                // Rock up to the arena's top row, clear of the playback panel above it.
                SandboxShape(.solid, SandboxRect(x: 0, y: 0, width: 120, height: 57)),
                SandboxShape(.empty, SandboxRect(x: 1, y: 10, width: 11, height: 12)),
            ],
            player: CellPosition(x: 3, y: 10),
            spells: ["firebolt"],
            boss: BossArena(originX: 12, originY: 1, mirrored: false)
        ),
        // The volleys are paced so each phase shows its own attacks before the next one starts.
        inputs: [
            SandboxInput(tick: 0, action: .move(1)),
            SandboxInput(tick: 30, action: .move(0)),
        ] + facetRegentVolley(from: 76) + facetRegentVolley(from: 381) + [
            SandboxInput(tick: 562, action: .paintedBlast(center: facetRegentCenter, radius: 4)),
        ],
        camera: SandboxCamera(center: CellPosition(x: 60, y: 34), longEdgeCells: 120),
        biomeName: CaveBiomeRoster.biomeName(forLevel: CaveRun.bossLevel),
        showsPlayerHealth: true
    )

    /// Where the boss body's middle rests once it has drifted over the player.
    private static let facetRegentCenter = CellPosition(x: 35, y: 29)

    /// Ten firebolts, one every four ticks: one phase's worth of health.
    private static func facetRegentVolley(from start: Int) -> [SandboxInput] {
        (0..<10).map {
            SandboxInput(tick: start + 4 * $0, action: .cast(spell: "firebolt", aim: facetRegentCenter))
        }
    }
}
