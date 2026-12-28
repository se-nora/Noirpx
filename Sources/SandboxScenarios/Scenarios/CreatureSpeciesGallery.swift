import SimulationCore

extension SandboxScenario {
    /// Every creature species in its own indestructible chamber, six chambers
    /// per row from the bottom and seven in the top row, in
    /// `Creature.Kind.allCases` order. The idle player fills the right chamber of
    /// the bottom row, so no species reaches the player or another species. The
    /// grid is as tight as the worms' trails and the headroom for the app's
    /// playback panel allow. A worm shows only its one dim head cell, so each
    /// head sits in a bright crystal backing. Every species starts on its chamber
    /// floor: flyers, swimmers and climbers move as ground walkers and die
    /// unsupported.
    static let creatureSpeciesGallery = SandboxScenario(
        id: "creature-species-gallery",
        title: "Creature species gallery",
        summary: "All creature species stand each in a walled chamber beside the idle player, alive and in one frame.",
        durationTicks: 60,
        durationRationale: "Nothing needs time: all species are in frame from tick 0 and stay in their chambers, so one second shows them.",
        worldWidth: 96,
        worldHeight: 54,
        seed: 42,
        layout: SandboxLayout(
            shapes: [SandboxShape(.sanctuaryWall, SandboxRect(x: 10, y: 0, width: 76, height: 45))]
                + (0..<25).map { SandboxShape(.empty, galleryChamber($0)) }
                + galleryCreatures.filter { species(for: $0.kind).movementMode == .burrower }.flatMap { worm in
                    let head = worm.position
                    return [SandboxShape(.crystal, SandboxRect(x: head.x - 2, y: head.y, width: 5, height: 3)),
                            SandboxShape(.empty, SandboxRect(x: head.x, y: head.y, width: 1, height: 1))]
                },
            player: CellPosition(x: 71, y: 1),
            creatures: galleryCreatures
        ),
        inputs: [],
        camera: SandboxCamera(center: CellPosition(x: 48, y: 27), longEdgeCells: 96)
    )

    private static let galleryCreatures = zip(Creature.Kind.allCases, (0..<25).filter { $0 != 5 }).map { kind, index in
        let chamber = galleryChamber(index)
        let body = species(for: kind)
        // A worm trails its segments to the left of its head; its head leaves
        // two columns for the backing on its right.
        let inset = body.movementMode == .burrower ? chamber.width - 3 : (chamber.width - body.width) / 2
        return SandboxCreature(kind: kind, position: CellPosition(x: chamber.x + inset, y: chamber.y), direction: 1)
    }

    /// Chamber `index`, counted along rows of six from the bottom left; the
    /// top row holds seven. The last two columns of the lower rows are wider
    /// for the worms' trails.
    private static func galleryChamber(_ index: Int) -> SandboxRect {
        let row = min(index / 6, 3)
        let column = index - 6 * row
        let widths = row < 3 ? [9, 9, 9, 9, 11, 22] : [9, 9, 9, 9, 11, 10, 11]
        return SandboxRect(x: 11 + widths.prefix(column).reduce(0, +) + column, y: 1 + 11 * row,
                           width: widths[column], height: 10)
    }
}
