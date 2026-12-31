import SimulationCore

extension SandboxScenario {
    /// The same three lava cells on each side. Left, one ice cell lies on them: it
    /// melts and hardens nothing. Right, the lava is bedded in ice: the meltwater
    /// boils on the lava until all three cells are rock.
    static let thermalIceOnLava = SandboxScenario(
        id: "thermal-ice-on-lava",
        title: "A little ice and much ice on lava",
        summary: "One ice cell on lava hardens nothing; lava bedded in much ice turns to rock.",
        durationTicks: 1440,
        durationRationale: "The single ice cell melts on tick 1; the last of the three lava cells in the ice hardens at tick 1377; one second shows the result.",
        worldWidth: 32,
        worldHeight: 28,
        seed: 1,
        layout: SandboxLayout(
            shapes: [
                SandboxShape(.solid, SandboxRect(x: 1, y: 1, width: 30, height: 2)),
                SandboxShape(.solid, SandboxRect(x: 8, y: 3, width: 1, height: 6)),
                SandboxShape(.solid, SandboxRect(x: 15, y: 3, width: 2, height: 6)),
                SandboxShape(.solid, SandboxRect(x: 17, y: 3, width: 2, height: 6)),
                SandboxShape(.solid, SandboxRect(x: 26, y: 3, width: 2, height: 6)),
                SandboxShape(.lava, SandboxRect(x: 9, y: 3, width: 1, height: 1)),
                SandboxShape(.lava, SandboxRect(x: 11, y: 3, width: 1, height: 1)),
                SandboxShape(.lava, SandboxRect(x: 13, y: 3, width: 1, height: 1)),
                SandboxShape(.ice, SandboxRect(x: 11, y: 4, width: 1, height: 1)),
                SandboxShape(.ice, SandboxRect(x: 19, y: 3, width: 7, height: 6)),
                SandboxShape(.lava, SandboxRect(x: 20, y: 3, width: 1, height: 1)),
                SandboxShape(.lava, SandboxRect(x: 22, y: 3, width: 1, height: 1)),
                SandboxShape(.lava, SandboxRect(x: 24, y: 3, width: 1, height: 1)),
            ],
            player: CellPosition(x: 1, y: 3)
        ),
        inputs: [],
        camera: SandboxCamera(center: CellPosition(x: 17, y: 10), longEdgeCells: 36)
    )
}
