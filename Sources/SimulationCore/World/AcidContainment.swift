/// Turns generated acid that could eat its way into a protected cell into rock.
/// The reach of acid follows from `AcidBehavior`: a cell of acid is used up by
/// each cell it dissolves, so a body of N cells opens at most N cells of rock;
/// column-gated rock dissolves only next to acid in every fourth column; and
/// acid moves down and sideways, never up.
struct AcidContainment {
    let width: Int
    let height: Int

    private static let unreached = UInt16.max

    /// Acid that can meet on the way counts as one body: its cells dissolve the
    /// same tunnel together.
    private struct Body {
        var cells: [Int]
        var reach: [Int] = []
    }

    /// Replaces every acid body that can reach one of the `protected` keys
    /// (`gy * width + gx`) with rock. Does nothing without protected cells.
    func contain(grid: inout [[Material]], protected: Set<Int>) {
        guard !protected.isEmpty else { return }
        var search = Search(containment: self, grid: grid)
        for body in search.settledBodies() where body.reach.contains(where: protected.contains) {
            for key in body.cells { grid[key / width][key % width] = .solid }
        }
    }

    private struct Search {
        private let width: Int
        private let height: Int
        /// Cells that dissolving opens: 0 for a cell acid can enter as it is, 1
        /// for one it must dissolve, nil for one that stops it.
        private let price: [UInt16?]
        private let isColumnGated: [Bool]
        private let isAcid: [Bool]
        /// Cells dissolved to get here, for the body being searched.
        private var cost: [UInt16]

        init(containment: AcidContainment, grid: [[Material]]) {
            width = containment.width
            height = containment.height
            let cells = grid.flatMap { $0 }
            var price = cells.map { material -> UInt16? in
                let properties = material.properties
                if properties.phase != .static { return 0 }
                return properties.corrodibility == MaterialProperties.Corrodibility.acidProof ? nil : 1
            }
            // Magic liquid turns the rock around it into sand and then nothing.
            for key in cells.indices where cells[key] == .magicLiquid {
                for gy in max(0, key / width - 1)...min(height - 1, key / width + 1) {
                    for gx in max(0, key % width - 1)...min(width - 1, key % width + 1) {
                        price[gy * width + gx] = 0
                    }
                }
            }
            self.price = price
            isColumnGated = cells.map { $0.properties.corrodibility == MaterialProperties.Corrodibility.columnGated }
            isAcid = cells.map { $0 == .acid }
            cost = [UInt16](repeating: AcidContainment.unreached, count: cells.count)
        }

        /// The acid bodies with the cells each can reach, after joining every
        /// two whose reaches overlap: more acid reaches further, so joining
        /// repeats until no reaches overlap.
        mutating func settledBodies() -> [Body] {
            var settled: [Int: Body] = [:]
            var owner = [Int](repeating: -1, count: cost.count)
            var pending = connectedAcid()
            var nextIdentifier = 0
            while var body = pending.popLast() {
                body.reach = reach(of: body.cells)
                let met = Set(body.reach.map { owner[$0] }).subtracting([-1])
                guard met.isEmpty else {
                    for identifier in met.sorted() {
                        guard let other = settled.removeValue(forKey: identifier) else { continue }
                        body.cells += other.cells
                        for key in other.reach { owner[key] = -1 }
                    }
                    pending.append(body)
                    continue
                }
                for key in body.reach { owner[key] = nextIdentifier }
                settled[nextIdentifier] = body
                nextIdentifier += 1
            }
            return settled.sorted { $0.key < $1.key }.map(\.value)
        }

        /// The orthogonally connected groups of acid cells.
        private func connectedAcid() -> [Body] {
            var seen = [Bool](repeating: false, count: isAcid.count)
            var bodies: [Body] = []
            for start in isAcid.indices where isAcid[start] && !seen[start] {
                seen[start] = true
                var cells = [start]
                var head = 0
                while head < cells.count {
                    let key = cells[head]
                    head += 1
                    for next in [below(key), left(key), right(key), above(key)] {
                        guard let next, isAcid[next], !seen[next] else { continue }
                        seen[next] = true
                        cells.append(next)
                    }
                }
                bodies.append(Body(cells: cells))
            }
            return bodies
        }

        /// Every cell the acid can enter or dissolve when it starts in `cells`,
        /// in order of the cells dissolved on the way.
        private mutating func reach(of cells: [Int]) -> [Int] {
            let budget = UInt16(clamping: cells.count)
            var reached = cells
            for key in cells { cost[key] = 0 }
            var frontier = cells
            var spent: UInt16 = 0
            while !frontier.isEmpty {
                var dearer: [Int] = []
                var head = 0
                while head < frontier.count {
                    let key = frontier[head]
                    head += 1
                    guard cost[key] == spent else { continue }
                    let dissolvesGated = (key % width - width / 2) & 3 == 0
                    for next in [below(key), left(key), right(key)] {
                        guard let next, let step = price[next] else { continue }
                        if step > 0, isColumnGated[next], !dissolvesGated { continue }
                        let total = spent + step
                        guard total <= budget, total < cost[next] else { continue }
                        if cost[next] == AcidContainment.unreached { reached.append(next) }
                        cost[next] = total
                        if step == 0 { frontier.append(next) } else { dearer.append(next) }
                    }
                    // The cell above can be dissolved, but acid does not climb into it.
                    if let next = above(key), price[next] == 1, spent < budget,
                       dissolvesGated || !isColumnGated[next], cost[next] == AcidContainment.unreached {
                        reached.append(next)
                        cost[next] = AcidContainment.unreached - 1
                    }
                }
                frontier = dearer
                spent += 1
            }
            for key in reached { cost[key] = AcidContainment.unreached }
            return reached
        }

        private func below(_ key: Int) -> Int? { key >= width ? key - width : nil }
        private func above(_ key: Int) -> Int? { key + width < cost.count ? key + width : nil }
        private func left(_ key: Int) -> Int? { key % width > 0 ? key - 1 : nil }
        private func right(_ key: Int) -> Int? { key % width < width - 1 ? key + 1 : nil }
    }
}
