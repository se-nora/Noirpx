@testable import SimulationCore

/// A small hand-built world in which a script cuts one piece of terrain free.
/// Every option runs the same scene.
struct SpikeScene {
    static let ticks: UInt64 = 300
    /// The cells to draw: 128 x 72, x -64...63 and y -36...35.
    static let viewportColumns = 128
    static let viewportRows = 72
    static let viewportCenter = CellPosition(x: 0, y: 0)
    /// Cells x -128...127, y -64...127.
    static let worldRect = ChunkRegion(x: -2...1, y: -1...1)

    let id: String
    let title: String
    /// Rock joined to the world's edge. None of it can ever come free.
    let anchorCells: [CellPosition]
    /// The cells that come free together, and what they are made of.
    let pieceCells: [CellPosition]
    let pieceMaterial: Material
    /// What joins the piece to the anchor until the script removes it, and any water.
    let otherCells: [(material: Material, cells: [CellPosition])]
    let script: SpikeScript
    /// The tick that cuts the piece free.
    let detachmentTick: UInt64
    /// The tick on which the piece lands under `fallsWhole`.
    let landingTick: UInt64

    func makeSimulation(schedule: SimulationSchedule) -> Simulation {
        var simulation = Simulation(seed: 7, worldRect: Self.worldRect, schedule: schedule)
        let layers = [(material: Material.solid, cells: anchorCells), (material: pieceMaterial, cells: pieceCells)]
        for (material, cells) in layers + otherCells {
            for cell in cells { simulation.set(material, at: cell) }
        }
        return simulation
    }
}

extension SpikeScene {
    /// A rock ledge of 40 x 5 on a cliff. A blast cuts its root.
    static let ledge: SpikeScene = {
        let blast = ExplosionInput(center: CellPosition(x: -36, y: 6), radius: 6, power: 1_000)
        let cells = block(x: -40...(-1), y: 4...8)
        let isBlasted = { (cell: CellPosition) in
            squaredDistance(cell, blast.center) <= blast.radius * blast.radius
        }
        return SpikeScene(
            id: "ledge", title: "Rock ledge, blast at its root",
            anchorCells: block(x: -128...(-41), y: -64...20) + block(x: -40...127, y: floorRows),
            pieceCells: cells.filter { !isBlasted($0) }, pieceMaterial: .solid,
            otherCells: [(.solid, cells.filter(isBlasted))],
            script: SpikeScript(explosions: [30: [blast]]),
            detachmentTick: 30, landingTick: 47)
    }()

    /// A round rock boulder in a rock wall. Digging a ring round it drops it
    /// down a shaft into a pool.
    static let boulder: SpikeScene = {
        let center = CellPosition(x: 0, y: 18)
        let boulderRadius = 7
        let ringRadius = 9
        let disk = block(x: -ringRadius...ringRadius, y: (center.y - ringRadius)...(center.y + ringRadius))
            .filter { squaredDistance($0, center) <= ringRadius * ringRadius }
        let isBoulder = { (cell: CellPosition) in
            squaredDistance(cell, center) <= boulderRadius * boulderRadius
        }
        let ring = disk.filter { !isBoulder($0) }
        // The shaft takes in the corners under the ring, where rock would stop the boulder early.
        let open = Set(disk + block(x: -ringRadius...ringRadius, y: -8...(center.y - 1))
                        + block(x: -24...24, y: -27...(-9)))
        return SpikeScene(
            id: "boulder", title: "Rock boulder, dug free above a pool",
            anchorCells: block(x: -128...127, y: -64...63).filter { !open.contains($0) },
            pieceCells: disk.filter(isBoulder), pieceMaterial: .solid,
            otherCells: [(.solid, ring), (.water, block(x: -24...24, y: -27...(-19)))],
            script: SpikeScript(commands: removal(of: ring, at: 20)),
            detachmentTick: 20, landingTick: 40)
    }()

    /// A wooden beam of 48 x 4 between two rock pillars, sawn off at one end and then at the other.
    static let beam: SpikeScene = {
        let rows = 10...13
        let leftCut = block(x: -24...(-23), y: rows)
        let rightCut = block(x: 22...23, y: rows)
        return SpikeScene(
            id: "beam", title: "Wooden beam, cut at both ends",
            anchorCells: block(x: -128...(-25), y: -64...20) + block(x: 24...127, y: -64...20)
                + block(x: -24...23, y: floorRows),
            pieceCells: block(x: -22...21, y: rows), pieceMaterial: .wood,
            otherCells: [(.wood, leftCut + rightCut)],
            script: SpikeScript(commands: removal(of: leftCut, at: 30) + removal(of: rightCut, at: 60)),
            detachmentTick: 60, landingTick: 80)
    }()

    /// The floor under the ledge and the beam; its top eight rows are in view.
    private static let floorRows = -64...(-29)

    private static func block(x: ClosedRange<Int>, y: ClosedRange<Int>) -> [CellPosition] {
        y.flatMap { row in x.map { CellPosition(x: $0, y: row) } }
    }

    private static func squaredDistance(_ lhs: CellPosition, _ rhs: CellPosition) -> Int {
        (lhs.x - rhs.x) * (lhs.x - rhs.x) + (lhs.y - rhs.y) * (lhs.y - rhs.y)
    }

    private static func removal(of cells: [CellPosition], at tick: UInt64) -> [SimulationCommand] {
        cells.map { SimulationCommand(tick: tick, position: $0, material: .empty) }
    }
}
