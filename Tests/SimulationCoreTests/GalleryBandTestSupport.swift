import WorldTestSupport
import XCTest
import GamePresentation
@testable import SimulationCore

/// What the streamed run scripts share that walk a gallery away from their
/// start and back. A world's gallery may not carry such a script: its start
/// can hang over a shaft or have no ceiling, and a ledge can stop a walk. The
/// script then plays in another band. Only the gallery's shape may move it
/// there, so what the store and the paints must do on the way is asserted.
enum GalleryBandTestSupport {
    /// Why a band's gallery cannot carry a script.
    struct Unwalkable: Error {
        let reason: String

        /// A dead character stops too, and a death is not the gallery's shape:
        /// `run` has to be playing still.
        init(reason: String, in run: StreamedRun, file: StaticString = #filePath, line: UInt = #line) {
            XCTAssertEqual(run.vitals.outcome, .playing, reason, file: file, line: line)
            self.reason = reason
        }
    }

    /// The camera residency of a run, remembering the last input it gave.
    struct CameraDriver {
        private var camera = StreamedRunCamera()
        private(set) var last: StreamedRun.Residency?

        mutating func residency(focus: CellPosition) -> StreamedRun.Residency {
            let residency = camera.residency(focus: focus)
            last = residency
            return residency
        }
    }

    /// Most ticks one walk may take.
    static let walkTickLimit = 2_000

    /// The result of `script` in the first band whose gallery carries it. Only
    /// `Unwalkable` moves it on to the next band, and its reason is printed
    /// after `label` right then. Fails when no band carries the script.
    static func inFirstCarryingBand<Result>(_ label: String, seed: UInt64,
                                            _ script: (_ band: Int) throws -> Result) throws -> Result {
        var reached: Result?
        var reasons: [String] = []
        for band in 0..<StreamedWorldGenerator.bandCount where reached == nil {
            do {
                reached = try script(band)
            } catch let gallery as Unwalkable {
                reasons.append("band \(band): \(gallery.reason)")
                print("\(label) seed=\(seed) band \(band): \(gallery.reason)")
            }
        }
        return try XCTUnwrap(reached, "a band's gallery carries the script; \(reasons.joined(separator: "; "))")
    }

    /// A script measures the streaming, not survival: a drop in a gallery
    /// must not end it.
    static func keepAlive(_ run: inout StreamedRun) {
        run.testSetHealth(100_000)
    }

    /// Ends `keepAlive` ahead of a save, which takes no health above the
    /// maximum, and the maximum only from an unhurt character.
    static func restoreSavableHealth(_ run: inout StreamedRun) {
        run.testSetHealth(PlayerVitals.baseMaxHealth - (run.vitals.lastDamageCause == nil ? 0 : 1))
    }

    /// Lets `run`'s gallery start land and returns the rock cell over the
    /// character to paint (`enclosedRock`). Throws `Unwalkable` when the start
    /// is still falling after 60 ticks or has no such ceiling.
    static func landUnderCeiling(_ run: inout StreamedRun, driver: inout CameraDriver) throws -> CellPosition {
        var settleTicks = 0
        while !run.character.grounded, settleTicks < 60 {
            try run.advance(horizontal: 0, jump: false) { driver.residency(focus: $0) }
            settleTicks += 1
        }
        guard run.character.grounded else {
            throw Unwalkable(reason: "the start \(run.spawn) is still falling at \(run.character.position) "
                             + "after 60 ticks", in: run)
        }
        guard let rock = try enclosedRock(in: run, above: run.character) else {
            throw Unwalkable(reason: "no rock ceiling within 200 rows above \(run.character.position)", in: run)
        }
        return rock
    }

    /// The lowest rock cell in `character`'s centre column, within 200 rows
    /// above its head, whose eight neighbours are rock, so sand painted there
    /// cannot move.
    static func enclosedRock(in run: StreamedRun, above character: FixtureCharacter) throws -> CellPosition? {
        let column = character.position.x + FixtureCharacter.width / 2
        func isEnclosedRock(_ cell: CellPosition) throws -> Bool {
            for dy in -1...1 {
                for dx in -1...1 {
                    if try run.snapshot.material(at: CellPosition(x: cell.x + dx, y: cell.y + dy)) != .solid {
                        return false
                    }
                }
            }
            return true
        }
        let top = character.position.y + FixtureCharacter.height
        for y in top..<(top + 200) {
            let cell = CellPosition(x: column, y: y)
            if try isEnclosedRock(cell) { return cell }
        }
        return nil
    }

    /// Fails the test when the step of `report` lost one of the `painted`
    /// chunks: such a chunk is resident and flagged or else stored, comes back
    /// only from the store, is resident in the visible range and gone past the
    /// keep gap.
    static func checkPaintedChunks(_ painted: [ChunkPosition], in run: StreamedRun, driver: CameraDriver,
                                   after report: StreamedWorld.StepReport) throws {
        let visible = try XCTUnwrap(driver.last).visible
        for chunk in painted {
            let isResident = run.residentChunks.contains(chunk)
            let gap = StreamedWorld.chunkGap(chunk, to: visible)
            let place = "\(chunk) at tick \(run.currentTick)"
            XCTAssertTrue(isResident ? run.world.isExternallyModified(chunk) : run.world.store.chunk(at: chunk) != nil,
                          "the paint is kept: \(place)")
            XCTAssertEqual(report.installed.contains(chunk), report.installedFromStore.contains(chunk),
                           "installed from the store: \(place)")
            if gap == 0 { XCTAssertTrue(isResident, "resident in the visible range: \(place)") }
            if gap > StreamedWorld.priorityKeepGap {
                XCTAssertFalse(isResident, "evicted past the keep gap: \(place)")
            }
        }
    }

    /// Walks `run` with `controller` until `isDone` accepts a step and returns
    /// that step's report, or nil after `walkTickLimit` ticks. Every step
    /// checks the `painted` chunks.
    static func walk(_ run: inout StreamedRun, driver: inout CameraDriver, controller: inout GalleryController,
                     painted: [ChunkPosition],
                     until isDone: (StreamedRun, StreamedWorld.StepReport) -> Bool) throws
        -> StreamedWorld.StepReport? {
        for _ in 0..<walkTickLimit {
            let input = controller.input(for: run.character)
            let report = try run.advance(horizontal: input.horizontal, jump: input.jump,
                                         heldJump: input.heldJump) { driver.residency(focus: $0) }
            try checkPaintedChunks(painted, in: run, driver: driver, after: report)
            if isDone(run, report) { return report }
        }
        return nil
    }
}
