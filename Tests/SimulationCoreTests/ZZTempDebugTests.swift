import XCTest
@testable import SimulationCore

/// TEMPORARY debug: print world grid around spawn/goal for seed 11 level 1.
final class ZZTempDebugTests: XCTestCase {
    func testDebugConnectivity() throws {
        let run = try CaveRun(seed: 11, width: 128, height: 64, level: 1)
        print("DEBUG spawn=\(run.world.spawn) goal=\(run.world.goal)")
        print("DEBUG material at spawn=\(run.world.material(at: run.world.spawn))")
        print("DEBUG material at goal=\(run.world.material(at: run.world.goal))")
        let start = run.world.spawn
        func isEmpty(_ p: CellPosition) -> Bool { run.world.material(at: p) == .empty }
        var visited: Set<CellPosition> = [start]
        var queue: [CellPosition] = [start]
        var reached = false
        while !queue.isEmpty {
            let cur = queue.removeFirst()
            if cur == run.world.goal { reached = true; break }
            for delta in [(1,0),(-1,0),(0,1),(0,-1)] {
                let nx = CellPosition(x: cur.x + delta.0, y: cur.y + delta.1)
                if !visited.contains(nx), isEmpty(nx) { visited.insert(nx); queue.append(nx) }
            }
        }
        print("DEBUG reached goal=\(reached) visited=\(visited.count)")
    }
}
