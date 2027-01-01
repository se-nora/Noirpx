import SimulationCore

extension SandboxScenario {
    /// Every creature species walks and attacks in one frame. A biter fights a
    /// foe of a hostile faction in an indestructible chamber of its own; every
    /// other species closes in on the idle player on the floor above, where the
    /// suicidegrub arrives last and blows up. The player outlives them because a
    /// low wall stops the shots of the spitling, the burstback and the
    /// turretmoth, which still see over it, and because the end of the hexmage's
    /// ledge stops its first volley and hides the player once it has backed away.
    /// The floor lies above the exit band: a player inside the band completes the
    /// level, which stops the run. Flyers, swimmers and climbers move as ground
    /// walkers, so they stand on floors too; worms dig through sand.
    static let creatureSpeciesGallery = SandboxScenario(
        id: "creature-species-gallery",
        title: "Creature species gallery",
        summary: "Every creature species walks and attacks: biters meet a foe in walled chambers, the others close in on the idle player.",
        durationTicks: 111,
        durationRationale: "The bounder bites at tick 77 and the suicidegrub, the last to attack, winds up at tick 81; 30 more ticks show its blast and what is left.",
        worldWidth: 128,
        worldHeight: 72,
        seed: 42,
        layout: SandboxLayout(
            shapes: [SandboxShape(.sanctuaryWall, SandboxRect(x: 1, y: 1, width: 126, height: 43))]
                + [
                    // The low wall and the hexmage's ledge.
                    SandboxShape(.sanctuaryWall, SandboxRect(x: 82, y: 44, width: 2, height: 3)),
                    SandboxShape(.sanctuaryWall, SandboxRect(x: 40, y: 53, width: 21, height: 1)),
                ]
                + galleryDuels.map { SandboxShape(.empty, $0.chamber) }
                + galleryDuels.compactMap(\.sand).map { SandboxShape(.sand, $0) },
            player: CellPosition(x: 62, y: 44),
            creatures: galleryDuels.flatMap(\.creatures) + galleryPlayerHunters
        ),
        inputs: [],
        camera: SandboxCamera(center: CellPosition(x: 64, y: 36), longEdgeCells: 128),
        showsPlayerHealth: true
    )

    /// The species that aim at the player: the hexmage on its ledge, the others
    /// on the floor, at distances that let each walk before it arrives.
    private static let galleryPlayerHunters: [SandboxCreature] = [
        (.hexmage, 50, 54, 1),
        (.chargeshade, 36, 44, 1), (.healmender, 44, 44, 1), (.cowardmite, 52, 44, 1),
        (.splitling, 72, 44, -1), (.summoner, 75, 44, -1), (.suicidegrub, 79, 44, -1),
        (.spitling, 91, 44, -1), (.burstback, 101, 44, -1), (.turretmoth, 110, 44, -1),
    ].map { (kind: Creature.Kind, x: Int, y: Int, direction: Int) in
        SandboxCreature(kind: kind, position: CellPosition(x: x, y: y), direction: direction)
    }

    /// The biters, each beside a foe of a hostile faction. A foe stands closer
    /// than any in another chamber, since a biter picks the nearest one through
    /// walls too. A splitling dies of one bite and does not bite back, so the
    /// biters that a brood bite would kill meet one.
    private static let galleryDuels: [GalleryDuel] = [
        GalleryDuel(.largeWorm, [(.broodmaw, 11), (.broodmite, 15)], column: 0, row: 0, columns: 2),
        GalleryDuel(.smallWorm, [(.splitwing, 11)], column: 2, row: 0),
        GalleryDuel(.crawler, [(.splitling, 9)], column: 3, row: 0),
        GalleryDuel(.basher, [(.splitling, 9)], column: 0, row: 1),
        GalleryDuel(.scuttler, [(.splitling, 9)], column: 1, row: 1),
        GalleryDuel(.bounder, [(.splitling, 7)], column: 2, row: 1),
        GalleryDuel(.emberwing, [(.splitling, 9)], column: 3, row: 1),
        GalleryDuel(.slimeskimmer, [(.splitling, 9)], column: 0, row: 2),
        GalleryDuel(.crystalstalker, [(.splitling, 9)], column: 1, row: 2),
        GalleryDuel(.skitter, [(.splitling, 7)], column: 2, row: 2),
        GalleryDuel(.minion, [(.splitling, 9)], column: 3, row: 2),
    ]
}

/// A biter in a walled chamber with the foes to its right that it fights.
private struct GalleryDuel {
    let chamber: SandboxRect
    let creatures: [SandboxCreature]
    /// The sand a worm digs through toward its foes, one row on the floor.
    let sand: SandboxRect?

    /// Each foe stands `distance` columns right of the biter, center to center.
    init(_ biter: Creature.Kind, _ foes: [(kind: Creature.Kind, distance: Int)], column: Int, row: Int, columns: Int = 1) {
        let chamber = SandboxRect(x: 2 + 31 * column, y: 2 + 14 * row, width: 31 * columns - 1, height: 13)
        let biterCenter = chamber.x + chamber.width - 21
        func standing(_ kind: Creature.Kind, center: Int, direction: Int) -> SandboxCreature {
            SandboxCreature(kind: kind, position: CellPosition(x: center - species(for: kind).width / 2, y: chamber.y),
                            direction: direction)
        }
        self.chamber = chamber
        creatures = [standing(biter, center: biterCenter, direction: 1)]
            + foes.map { standing($0.kind, center: biterCenter + $0.distance, direction: -1) }
        sand = species(for: biter).movementMode == .burrower
            ? SandboxRect(x: chamber.x, y: chamber.y, width: biterCenter + 5 - chamber.x, height: 1) : nil
    }
}
