/// How `CaveBodyConnector.openShaftExit` left the way out of the spawn shaft.
enum ShaftExit: Equatable {
    /// The planned body gets from the spawn to the largest open part of the cave;
    /// `route` is every cell (`gy * width + gx`) it sweeps on a shortest way from
    /// the spawn to the lowest place of that part.
    case alreadyOpen(route: Set<Int>)
    /// It does now. `cells` were not empty; `route` is every cell the body sweeps
    /// on the way out, those included.
    case carved(cells: Set<Int>, route: Set<Int>)
    /// Nothing that may be carved leads there; the grid is unchanged.
    case noRoute
    /// The body does not fit at the spawn; the grid is unchanged.
    case spawnBlocked
}
