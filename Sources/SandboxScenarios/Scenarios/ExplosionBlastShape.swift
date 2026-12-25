import SimulationCore

extension SandboxScenario {
    /// Two equal, round pockets of gunpowder blow inside one thick rock mass.
    /// The open pocket leaves a round, sand-floored crater; the pocket beside a
    /// crystal wall leaves the same crater cut flat at the wall, with the rock
    /// behind the wall whole. Crystal (hardness 255) survives every blast and
    /// absorbs more than a gunpowder blast's power, so it shadows like an
    /// indestructible wall, and it draws gold where a sanctuary wall would draw
    /// as rock.
    static let explosionBlastShape = SandboxScenario(
        id: "explosion-blast-shape",
        title: "Round crater, wall shadow",
        summary: "A gunpowder pocket blows a round, sand-floored crater into rock; an equal pocket beside a crystal wall leaves the rock behind the wall whole.",
        durationTicks: 99,
        durationRationale: "An 8-tick lead-in shows the rock and both pockets whole. Fire at tick 8 sets off the open pocket (measured flashes created at ticks 9, 10, 12 and 14); fire at tick 30, after that flash has faded, sets off the pocket at the wall (ticks 31 and 32, then 36 for a grain of gunpowder the blast threw), so the per-tick caps of 8 blasts and 512 cells never mix the two. Measured, the last visible change (fire burning out, sand settling) is at tick 68; a hold of just over half a second ends the box at 99.",
        worldWidth: 64,
        worldHeight: 50,
        seed: 1,
        layout: SandboxLayout(
            shapes: [
                SandboxShape(.solid, SandboxRect(x: 0, y: 0, width: 64, height: 4)),
                SandboxShape(.solid, SandboxRect(x: 4, y: 4, width: 54, height: 30)),
                // Rows 34 and up stay open air: the in-app playback panel sits there.
                // The player stands out of view in the gap right of the rock.
                // Open pocket: a disc of radius 3 around (18, 21).
                SandboxShape(.gunpowder, SandboxRect(x: 17, y: 18, width: 3, height: 1)),
                SandboxShape(.gunpowder, SandboxRect(x: 16, y: 19, width: 5, height: 1)),
                SandboxShape(.gunpowder, SandboxRect(x: 15, y: 20, width: 7, height: 3)),
                SandboxShape(.gunpowder, SandboxRect(x: 16, y: 23, width: 5, height: 1)),
                SandboxShape(.gunpowder, SandboxRect(x: 17, y: 24, width: 3, height: 1)),
                // The same pocket around (38, 21), its right edge against the wall.
                SandboxShape(.gunpowder, SandboxRect(x: 37, y: 18, width: 3, height: 1)),
                SandboxShape(.gunpowder, SandboxRect(x: 36, y: 19, width: 5, height: 1)),
                SandboxShape(.gunpowder, SandboxRect(x: 35, y: 20, width: 7, height: 3)),
                SandboxShape(.gunpowder, SandboxRect(x: 36, y: 23, width: 5, height: 1)),
                SandboxShape(.gunpowder, SandboxRect(x: 37, y: 24, width: 3, height: 1)),
                SandboxShape(.crystal, SandboxRect(x: 42, y: 15, width: 1, height: 13)),
            ],
            player: CellPosition(x: 58, y: 4)
        ),
        inputs: [
            SandboxInput(tick: 8, action: .paint(.fire, SandboxRect(x: 18, y: 21, width: 1, height: 1))),
            SandboxInput(tick: 30, action: .paint(.fire, SandboxRect(x: 38, y: 21, width: 1, height: 1))),
        ],
        camera: SandboxCamera(center: CellPosition(x: 28, y: 26), longEdgeCells: 56)
    )
}
