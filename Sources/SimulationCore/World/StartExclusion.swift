/// The `StreamedRun.Start` bodies a chunk's spawns must keep
/// `creatureSafeDistance` from: the spawn pad and gallery starts near the
/// chunk, and the guide corridor's body at every corridor start row. A
/// corridor start that moves into a sanctuary room lies inside the room's
/// `outer`, which spawns keep the same distance from, so the corridor body at
/// its row stands in for it.
struct StartExclusion {
    /// Bodies of the pad and gallery starts that can come within the safe
    /// distance of a body in the chunk: the pad first, then galleries 0...7.
    private let fixedStarts: [CellRect]
    /// Corridor start rows that can come within the safe distance of a body in
    /// the chunk, and the corridor center of the body at each, from the lowest
    /// row.
    private let corridorRows: ClosedRange<Int>?
    private let corridorCenters: [Int]

    init(generator: StreamedWorldGenerator, chunk: ChunkPosition) {
        let distance = StreamedWorldGenerator.creatureSafeDistance
        let size = SimulationGrid.chunkSize
        let minX = chunk.x * size
        let minY = chunk.y * size
        let maxX = minX + size - 1
        let maxY = minY + size - 1
        let reach = distance + 1
        var starts: [CellRect] = []
        // A pad start's body lies in x centerX - 48...centerX + 54 (the
        // room's half width plus the body), y -72...-57.
        let padCenterX = generator.corridorCenterX(atY: StreamedRun.spawnCenterRowY)
        let padRowY = StreamedRun.spawnFloorY + 1
        if minX - reach <= padCenterX + StreamedRun.spawnRoomHalfWidth + FixtureCharacter.width - 1
            && maxX + reach >= padCenterX - StreamedRun.spawnRoomHalfWidth
            && minY - reach <= padRowY + FixtureCharacter.height - 1 && maxY + reach >= padRowY {
            starts.append(Self.startBody(.spawnPad, generator: generator))
        }
        let galleryX = StreamedRun.galleryStartX
        if minX - reach <= galleryX + FixtureCharacter.width - 1 && maxX + reach >= galleryX {
            for band in 0..<StreamedWorldGenerator.bandCount {
                starts.append(Self.startBody(.gallery(band: band), generator: generator))
            }
        }
        fixedStarts = starts
        let lowestRow = max(minY - FixtureCharacter.height - distance, Self.corridorStartRows.lowerBound)
        let highestRow = min(maxY + reach, Self.corridorStartRows.upperBound)
        if lowestRow > highestRow {
            corridorRows = nil
            corridorCenters = []
        } else {
            corridorRows = lowestRow...highestRow
            corridorCenters = (lowestRow...highestRow).map {
                StreamedRun.corridorCenterX(forBodyAt: $0, generator: generator)
            }
        }
    }

    /// Rows of the corridor starts: `-1 - depth` for every accepted depth.
    static let corridorStartRows = (-1 - StreamedRun.corridorStartDepths.upperBound)
        ... (-1 - StreamedRun.corridorStartDepths.lowerBound)

    /// The lowest and highest corridor center over the start rows within the
    /// safe distance of a body of `height` rows from `bodyMinY`; nil when no
    /// start row is. The center moves at most one column per row, so every
    /// column between them is some start row's center.
    func corridorCenterRange(bodyMinY: Int, height: Int) -> ClosedRange<Int>? {
        let distance = StreamedWorldGenerator.creatureSafeDistance
        let lower = max(bodyMinY - FixtureCharacter.height - distance, Self.corridorStartRows.lowerBound)
        let upper = min(bodyMinY + height + distance, Self.corridorStartRows.upperBound)
        guard lower <= upper else { return nil }
        guard let rows = corridorRows, rows.contains(lower), rows.contains(upper) else {
            preconditionFailure("body rows \(bodyMinY)...\(bodyMinY + height - 1) outside the exclusion's chunk")
        }
        let window = corridorCenters[(lower - rows.lowerBound)...(upper - rows.lowerBound)]
        guard let low = window.min(), let high = window.max() else { return nil }
        return low...high
    }

    /// Whether `body` lies within the safe distance of a start, with the
    /// corridor centers of its rows from `corridorCenterRange`.
    func excludes(_ body: CellRect, corridorCenters: ClosedRange<Int>?) -> Bool {
        let distance = StreamedWorldGenerator.creatureSafeDistance
        if fixedStarts.contains(where: { Self.gap(body, $0) <= distance }) { return true }
        guard let centers = corridorCenters else { return false }
        let halfWidth = FixtureCharacter.width / 2
        return centers.lowerBound <= body.maxX + distance + 1 + halfWidth
            && centers.upperBound >= body.minX - distance - 1 - halfWidth
    }

    func excludes(_ body: CellRect) -> Bool {
        excludes(body, corridorCenters: corridorCenterRange(bodyMinY: body.minY,
                                                           height: body.maxY - body.minY + 1))
    }

    /// Chebyshev gap between two rects: empty cells between them along the
    /// axis that separates them most; negative when they overlap.
    static func gap(_ a: CellRect, _ b: CellRect) -> Int {
        max(a.minX - b.maxX, b.minX - a.maxX, a.minY - b.maxY, b.minY - a.maxY) - 1
    }

    /// The character body (7 × 16 from the start cell) of `start`.
    private static func startBody(_ start: StreamedRun.Start, generator: StreamedWorldGenerator) -> CellRect {
        do {
            let cell = try StreamedRun.startPosition(start, generator: generator)
            return CellRect(minX: cell.x, minY: cell.y, maxX: cell.x + FixtureCharacter.width - 1,
                            maxY: cell.y + FixtureCharacter.height - 1)
        } catch {
            preconditionFailure("start \(start) rejected: \(error)")
        }
    }
}
