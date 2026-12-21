/// Stamps each biome band's themed structure into solid rock: a patterned
/// interior inside a one-cell solid ring that already was rock, away from the
/// hazards that would eat through the ring. Deterministic from the coordinate
/// hash; bands without a structure kind cost no hash call.
struct StructureGenerator {
    /// Footprints stay this far (Chebyshev) from every anchor.
    private static let clearance = 6
    /// The cells within this distance (Chebyshev) of a footprint hold none of
    /// `CaveWorldGenerator.dangerous`: acid dissolves rock and magic liquid
    /// transmutes it, gunpowder blasts break it, and fire and lava ignite
    /// gunpowder and pitch and melt ice. `CaveStructureTemplateTests` checks
    /// that no structure cell changes at this margin: 120 ticks over seeds 42
    /// and 1-8 at every level, and 600 ticks for the five worlds in which acid
    /// or magic liquid ate a ring before the margin existed.
    private static let margin = 1
    /// Grids with a side below this get no structures.
    private static let minimumGridSide = 24
    private static let salt = 0x57C700
    /// Hashed centers tried before the raster scan.
    static let randomAttempts = 400

    let width: Int
    let height: Int
    let hash: (Int, Int) -> UInt64

    /// Places at most one structure per band that carries a kind, visiting the
    /// bands round-robin from a hashed start. A footprint cell is solid, in no
    /// `excluded` set, in no earlier footprint, and `clearance` from the anchors;
    /// the footprint grown by `margin` (clamped to the grid) holds no dangerous
    /// material and may otherwise hold anything. A grid narrower or shorter
    /// than `minimumGridSide` gets no structures.
    func place(grid: inout [[Material]], bands: [CaveBiomeBand], anchors: [(Int, Int)],
               excluded: [Set<Int>]) -> [CaveStructure] {
        guard width >= Self.minimumGridSide, height >= Self.minimumGridSide else { return [] }
        let candidates = bands.compactMap { band in band.structureKind.map { (band.rowRange, $0) } }
        guard !candidates.isEmpty else { return [] }
        let start = Int(hash(Self.salt, 0) % UInt64(candidates.count))
        var placed = Set<Int>()
        var structures: [CaveStructure] = []
        for index in 0..<candidates.count {
            let (rows, kind) = candidates[(start + index) % candidates.count]
            let placement = Placement(generator: self, template: kind.template, grid: grid,
                                      anchors: anchors, excluded: excluded, placed: placed)
            guard let (cx, cy) = placement.center(rows: rows, base: Self.salt + (index + 1) * 10_000) else {
                continue
            }
            structures.append(stamp(kind, cx: cx, cy: cy, grid: &grid, placed: &placed))
        }
        return structures
    }

    /// Writes the non-solid interior cells and records the footprint.
    private func stamp(_ kind: CaveStructureKind, cx: Int, cy: Int, grid: inout [[Material]],
                       placed: inout Set<Int>) -> CaveStructure {
        let template = kind.template
        var walls = Set<Int>()
        var interior: [Int: Material] = [:]
        for gy in (cy - template.halfHeight - 1)...(cy + template.halfHeight + 1) {
            for gx in (cx - template.halfWidth - 1)...(cx + template.halfWidth + 1) {
                let key = gy * width + gx
                placed.insert(key)
                if abs(gx - cx) > template.halfWidth || abs(gy - cy) > template.halfHeight {
                    walls.insert(key)
                    continue
                }
                let material = template.rows[cy + template.halfHeight - gy][gx - cx + template.halfWidth]
                interior[key] = material
                if material != .solid { grid[gy][gx] = material }
            }
        }
        return CaveStructure(
            kind: kind,
            center: CellPosition(x: cx - width / 2, y: cy - height / 2),
            wallCells: walls,
            interiorMaterials: interior
        )
    }

    /// Center search for one template on a fixed grid.
    private struct Placement {
        let generator: StructureGenerator
        let template: CaveStructureTemplate
        let grid: [[Material]]
        let anchors: [(Int, Int)]
        let excluded: [Set<Int>]
        let placed: Set<Int>

        /// The first fitting center: hashed attempts, then a raster scan from a
        /// hashed offset. Nil when the band is too short or nothing fits.
        func center(rows: ClosedRange<Int>, base: Int) -> (Int, Int)? {
            let loY = max(rows.lowerBound, 1) + template.halfHeight + 1
            let hiY = min(rows.upperBound, generator.height - 2) - template.halfHeight - 1
            let loX = template.halfWidth + 2
            let hiX = generator.width - 3 - template.halfWidth
            guard loY <= hiY, loX <= hiX else { return nil }
            let spanX = hiX - loX + 1
            let spanY = hiY - loY + 1

            for attempt in 0..<StructureGenerator.randomAttempts {
                let position = generator.hash(base, attempt)
                let cx = loX + Int(position % UInt64(spanX))
                let cy = loY + Int((position >> 24) % UInt64(spanY))
                if nextCandidate(cx: cx, cy: cy) == nil { return (cx, cy) }
            }

            let offset = generator.hash(base, StructureGenerator.randomAttempts)
            let startRow = Int(offset % UInt64(spanY))
            let startColumn = loX + Int((offset >> 24) % UInt64(spanX))
            for rowStep in 0..<spanY {
                let cy = loY + (startRow + rowStep) % spanY
                for (first, last) in [(startColumn, hiX), (loX, startColumn - 1)] {
                    var cx = first
                    while cx <= last {
                        guard let next = nextCandidate(cx: cx, cy: cy) else { return (cx, cy) }
                        cx = next
                    }
                }
            }
            return nil
        }

        /// Nil when the footprint centered at (cx, cy) fits; otherwise the next
        /// center column in this row that can fit (every center in between
        /// shares the failure). A failing footprint column gx lies in the
        /// footprint of every center up to gx + reachX, a hazard in column gx in
        /// the margin window of every center up to gx + reachX + margin; the
        /// grid clamp only trims columns left of 0 or right of the last one.
        private func nextCandidate(cx: Int, cy: Int) -> Int? {
            let reachX = template.halfWidth + 1
            let reachY = template.halfHeight + 1
            for (ax, ay) in anchors {
                let gapX = max(0, abs(ax - cx) - reachX)
                let gapY = max(0, abs(ay - cy) - reachY)
                if max(gapX, gapY) < StructureGenerator.clearance {
                    return max(cx + 1, ax + reachX + StructureGenerator.clearance)
                }
            }
            let margin = StructureGenerator.margin
            let windowRows = max(0, cy - reachY - margin)...min(generator.height - 1, cy + reachY + margin)
            let footprintRows = (cy - reachY)...(cy + reachY)
            let rightColumn = min(generator.width - 1, cx + reachX + margin)
            let leftColumn = max(0, cx - reachX - margin)
            for gx in stride(from: rightColumn, through: leftColumn, by: -1) {
                if windowRows.contains(where: { CaveWorldGenerator.dangerous.contains(grid[$0][gx]) }) {
                    return gx + reachX + margin + 1
                }
                if abs(gx - cx) <= reachX, footprintRows.contains(where: { !accepts(gx, $0) }) {
                    return gx + reachX + 1
                }
            }
            return nil
        }

        private func accepts(_ gx: Int, _ gy: Int) -> Bool {
            let key = gy * generator.width + gx
            return grid[gy][gx] == .solid && !placed.contains(key)
                && !excluded.contains { $0.contains(key) }
        }
    }
}
