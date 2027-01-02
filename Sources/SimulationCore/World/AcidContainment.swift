/// Finds how far generated acid can eat its way, and turns acid that could get
/// into a protected cell into rock.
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
        /// Gated cells its search was refused and did not reach another way.
        var refused: [Int] = []
        /// More than one connected group of acid cells.
        var isJoined = false
        /// Not searched since it got its cells, so it may reach further.
        var isStale = true
    }

    /// Replaces every acid body that can reach one of the `protected` keys
    /// (`gy * width + gx`) with rock. Does nothing without protected cells.
    func contain(grid: inout [[Material]], protected: Set<Int>) {
        guard !protected.isEmpty else { return }
        var search = Search(containment: self, grid: grid)
        for key in search.acid(reaching: protected) { grid[key / width][key % width] = .solid }
    }

    /// Whether acid can enter or dissolve each cell of `grid`, by key.
    func reach(in grid: [[Material]]) -> [Bool] {
        var search = Search(containment: self, grid: grid)
        return search.reach()
    }

    private struct Search {
        private let width: Int
        private let height: Int
        /// Cells that dissolving opens: 0 for a cell acid can enter as it is, 1
        /// for one it must dissolve, `acidProof` for one that stops it.
        private let price: [UInt16]
        private static let acidProof = UInt16.max
        private let isColumnGated: [Bool]
        private let isAcid: [Bool]
        /// Cells dissolved to get here, for the body being searched.
        private var cost: [UInt16]
        /// The fewest cells dissolved on a way that a closed gated cell refused, for
        /// the body being searched.
        private var refusedCost: [UInt16]
        /// The body whose reach holds the cell, or `none`. Acid enters a
        /// cell that a body has dissolved whatever its own column.
        private var owner: [Int]
        private static let none = -1

        init(containment: AcidContainment, grid: [[Material]]) {
            width = containment.width
            height = containment.height
            let cells = grid.flatMap { $0 }
            var price = cells.map { material -> UInt16 in
                let properties = material.properties
                if properties.phase != .static { return 0 }
                return properties.corrodibility == MaterialProperties.Corrodibility.acidProof ? Self.acidProof : 1
            }
            // Magic liquid turns the rock around it into sand and then nothing.
            for key in cells.indices where cells[key] == .magicLiquid {
                for gy in max(0, key / width - 1)...min(height - 1, key / width + 1) {
                    for gx in max(0, key % width - 1)...min(width - 1, key % width + 1) {
                        let neighbor = gy * width + gx
                        if MagicLiquidBehavior.turns(cells[neighbor]) { price[neighbor] = 0 }
                    }
                }
            }
            self.price = price
            isColumnGated = cells.map { $0.properties.corrodibility == MaterialProperties.Corrodibility.columnGated }
            isAcid = cells.map { $0 == .acid }
            cost = [UInt16](repeating: AcidContainment.unreached, count: cells.count)
            refusedCost = cost
            owner = [Int](repeating: Self.none, count: cells.count)
        }

        /// The cells of every acid body that can reach one of the `protected` keys.
        mutating func acid(reaching protected: Set<Int>) -> [Int] {
            let bodies = settledBodies()
            return Set(protected.map { owner[$0] }).subtracting([Self.none]).flatMap { bodies[$0].cells }
        }

        /// Whether any acid body can reach each cell.
        mutating func reach() -> [Bool] {
            _ = settledBodies()
            return owner.map { $0 != Self.none }
        }

        /// The acid bodies after joining every two whose reaches overlap: more
        /// acid reaches further, so joining repeats until no reaches overlap. The
        /// order of joining does not matter: a larger body, or more cells opened by
        /// others, never reaches less.
        private mutating func settledBodies() -> [Body] {
            var bodies = connectedAcid().map { Body(cells: $0) }
            for identifier in bodies.indices { settle(identifier, in: &bodies) }
            while let identifier = bodies.indices.first(where: { reachesFurther($0, in: bodies) }) {
                settle(identifier, in: &bodies)
            }
            return bodies
        }

        /// Whether another search can add to the body's reach: it has more acid
        /// than at its last one, or another body has opened a cell it was refused.
        private func reachesFurther(_ identifier: Int, in bodies: [Body]) -> Bool {
            bodies[identifier].isStale || bodies[identifier].refused.contains {
                owner[$0] != Self.none && owner[$0] != identifier
            }
        }

        /// Searches the body and joins it with every body its reach overlaps, which
        /// each leave an empty one. It keeps the cells that it and they have opened.
        private mutating func settle(_ identifier: Int, in bodies: inout [Body]) {
            let (reached, refused, met) = reach(of: bodies[identifier], as: identifier)
            bodies[identifier].reach = reached
            bodies[identifier].refused = refused
            bodies[identifier].isStale = !met.isEmpty
            for other in met {
                bodies[identifier].cells += bodies[other].cells
                bodies[identifier].reach += bodies[other].reach
                bodies[identifier].isJoined = true
                bodies[other] = Body(cells: [], isStale: false)
            }
            for key in bodies[identifier].reach { owner[key] = identifier }
        }

        /// The orthogonally connected groups of acid cells.
        private func connectedAcid() -> [[Int]] {
            var seen = [Bool](repeating: false, count: isAcid.count)
            var bodies: [[Int]] = []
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
                bodies.append(cells)
            }
            return bodies
        }

        /// Every cell the body can enter or dissolve, and the gated cells it was
        /// refused and did not reach another way. The groups of a joined body open
        /// cells for each other; a lone body does not for itself, and in rare
        /// shapes one of its cells can open rock for another that this misses.
        /// `met` names the other bodies that reach one of the cells.
        private mutating func reach(of body: Body, as identifier: Int)
            -> (reached: [Int], refused: [Int], met: [Int]) {
            let budget = UInt16(clamping: body.cells.count)
            // Cells to go on from, by the cells dissolved to get there. A cell
            // that opens late can lead back to a lower cost.
            var frontiers = [[Int]](repeating: [], count: Int(budget) + 1)
            frontiers[0] = body.cells
            var spent = 0
            var reached: [Int] = []
            var refusals: [Int] = []
            var met: [Int] = []

            func reachFirst(_ key: Int) {
                reached.append(key)
                let other = owner[key]
                if other != Self.none, other != identifier, !met.contains(other) { met.append(other) }
            }

            func arrive(at key: Int, for total: UInt16) {
                var total = total
                if cost[key] == AcidContainment.unreached {
                    reachFirst(key)
                    if body.isJoined { total = min(total, refusedCost[key]) }
                }
                cost[key] = total
                guard total <= budget else { return }
                frontiers[Int(total)].append(key)
                spent = min(spent, Int(total))
            }

            func enter(_ key: Int, for start: UInt16, dissolvesGated: Bool) {
                guard price[key] != Self.acidProof else { return }
                let total = start + price[key]
                guard total <= budget, total < cost[key] else { return }
                let isOpen = price[key] == 0 || !isColumnGated[key] || owner[key] != Self.none
                    || body.isJoined && cost[key] != AcidContainment.unreached
                guard isOpen || dissolvesGated else {
                    if refusedCost[key] == AcidContainment.unreached { refusals.append(key) }
                    refusedCost[key] = min(refusedCost[key], total)
                    return
                }
                arrive(at: key, for: total)
            }

            for key in body.cells {
                reachFirst(key)
                cost[key] = 0
            }
            while spent <= budget {
                guard let key = frontiers[spent].popLast() else {
                    spent += 1
                    continue
                }
                let start = cost[key]
                guard start == spent else { continue }
                let column = key % width
                let dissolvesGated = (column - width / 2) & 3 == 0
                if key >= width { enter(key - width, for: start, dissolvesGated: dissolvesGated) }
                if column > 0 { enter(key - 1, for: start, dissolvesGated: dissolvesGated) }
                if column < width - 1 { enter(key + 1, for: start, dissolvesGated: dissolvesGated) }
                // The cell above can be dissolved, but acid does not climb into it.
                let above = key + width
                if above < cost.count, price[above] == 1, start < budget,
                   dissolvesGated || !isColumnGated[above], cost[above] == AcidContainment.unreached {
                    arrive(at: above, for: AcidContainment.unreached - 1)
                }
            }
            let refused = refusals.filter { cost[$0] == AcidContainment.unreached }
            for key in refusals { refusedCost[key] = AcidContainment.unreached }
            for key in reached { cost[key] = AcidContainment.unreached }
            return (reached, refused, met)
        }

        private func below(_ key: Int) -> Int? { key >= width ? key - width : nil }
        private func above(_ key: Int) -> Int? { key + width < cost.count ? key + width : nil }
        private func left(_ key: Int) -> Int? { key % width > 0 ? key - 1 : nil }
        private func right(_ key: Int) -> Int? { key % width < width - 1 ? key + 1 : nil }
    }
}
