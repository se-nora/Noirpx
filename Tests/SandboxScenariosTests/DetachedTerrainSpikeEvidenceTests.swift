import Foundation
import XCTest
@testable import CaptureComparison
@testable import SimulationCore
import WorldTestSupport

/// Opt-in evidence for the detached terrain comparison page: videos, stills,
/// timings and the count of terrain that floats in untouched worlds. Run by hand:
///
///     NOIRPX_DETACHED_TERRAIN_SPIKE=/abs/dir swift test -c release --scratch-path .build --filter DetachedTerrainSpikeEvidenceTests
///
/// The overviews and JSON files go to the directory itself, stills to `img/`
/// and videos to `video/`. The worlds depend on the day; `NOIRPX_WORLD_SEED`
/// generates those of a logged seed again.
final class DetachedTerrainSpikeEvidenceTests: XCTestCase {
    private static let videoScale = 5
    private static let ticksPerFrame: UInt64 = 2
    private static let differenceGain = 8

    private func outputDirectory() throws -> URL {
        guard let path = ProcessInfo.processInfo.environment["NOIRPX_DETACHED_TERRAIN_SPIKE"] else {
            throw XCTSkip("Set NOIRPX_DETACHED_TERRAIN_SPIKE=<absolute directory> to write the evidence.")
        }
        guard path.hasPrefix("/") else { throw OutputError.notAbsolute(path) }
        let directory = URL(fileURLWithPath: path, isDirectory: true)
        for subdirectory in ["img", "video"] {
            try FileManager.default.createDirectory(at: directory.appendingPathComponent(subdirectory),
                                                    withIntermediateDirectories: true)
        }
        return directory
    }

    private enum OutputError: Error {
        case notAbsolute(String)
    }

    // MARK: - Videos and stills

    private struct KeyTick {
        let name: String
        let label: String
        let tick: UInt64

        static func all(of scene: SpikeScene) -> [KeyTick] {
            // The beam's picture before it comes free already shows its first cut.
            [KeyTick(name: "before", label: scene.id == "beam" ? "before the second cut" : "before the cut",
                     tick: scene.detachmentTick - 1),
             KeyTick(name: "detached", label: "just cut free", tick: scene.detachmentTick),
             KeyTick(name: "falling", label: "mid-fall", tick: (scene.detachmentTick + scene.landingTick) / 2),
             KeyTick(name: "end", label: "the end", tick: SpikeScene.ticks)]
        }
    }

    func testWriteVideosAndStills() throws {
        let directory = try outputDirectory()
        let ffmpeg = try FFmpegLocator.resolve(explicit: nil, environment: ProcessInfo.processInfo.environment,
                                               pathLookup: findExecutable)
        // The stream takes over SIGINT and SIGTERM; all three are restored.
        let previousPipe = signal(SIGPIPE, SIG_IGN)
        let previousInterrupt = signal(SIGINT, SIG_DFL)
        let previousTerminate = signal(SIGTERM, SIG_DFL)
        defer {
            signal(SIGPIPE, previousPipe)
            signal(SIGINT, previousInterrupt)
            signal(SIGTERM, previousTerminate)
        }
        for scene in [SpikeScene.ledge, .boulder, .beam] {
            // Only the beam is made of wood; elsewhere both ways to crumble look the same.
            let options = SpikeOption.allCases.filter { $0 != .crumblesWoodToCoal || scene.pieceMaterial == .wood }
            let keyTicks = KeyTick.all(of: scene)
            let stills = try options.map { option in
                try writeVideo(of: scene, option: option, keyTicks: keyTicks, ffmpeg: ffmpeg, to: directory)
            }
            guard let baseline = options.firstIndex(of: .staysFloating) else {
                return XCTFail("Every scene shows today's behaviour")
            }
            for (optionIndex, option) in options.enumerated() {
                for (tickIndex, key) in keyTicks.enumerated() {
                    let still = stills[optionIndex][tickIndex]
                    let name = "img/\(scene.id)-\(option.rawValue)-\(key.name)"
                    try write(still, name: "\(name).png", tick: key.tick, to: directory)
                    guard optionIndex != baseline else { continue }
                    try write(still.difference(from: stills[baseline][tickIndex], gain: Self.differenceGain),
                              name: "\(name)-difference.png", tick: key.tick, to: directory)
                }
            }
            try writeOverview(of: scene, options: options, keyTicks: keyTicks, stills: stills, to: directory)
        }
    }

    private func write(_ image: SpikeImage, name: String, tick: UInt64, to directory: URL) throws {
        try image.writePNG(to: directory.appendingPathComponent(name))
        print("wrote \(name) tick=\(tick)")
    }

    /// Runs the scene, writes one frame every other tick and returns the picture at each key tick.
    private func writeVideo(of scene: SpikeScene, option: SpikeOption, keyTicks: [KeyTick], ffmpeg: String,
                            to directory: URL) throws -> [SpikeImage] {
        let name = "video/\(scene.id)-\(option.rawValue).mp4"
        var session = SpikeSession(simulation: scene.makeSimulation(schedule: .singleWorker), option: option,
                                   limits: .chosen, script: scene.script)
        var stills: [UInt64: SpikeImage] = [:]
        var frames: UInt64 = 0
        let stream = try FFmpegStream(ffmpegPath: ffmpeg, width: SpikeScene.viewportColumns * Self.videoScale,
                                      height: SpikeScene.viewportRows * Self.videoScale, framesPerSecond: 30,
                                      outPath: directory.appendingPathComponent(name).path)
        do {
            for _ in 0..<SpikeScene.ticks {
                let tick = try session.step().tick
                let isFrame = tick.isMultiple(of: Self.ticksPerFrame)
                guard isFrame || keyTicks.contains(where: { $0.tick == tick }) else { continue }
                let image = SpikeImage(snapshot: session.simulation.snapshot, pieces: session.pieces)
                stills[tick] = image
                if isFrame {
                    try stream.write(image.scaled(by: Self.videoScale).pixels)
                    frames += 1
                }
                if let key = keyTicks.first(where: { $0.tick == tick }), option == .fallsWhole {
                    let isInFlight = key.tick >= scene.detachmentTick && key.tick < scene.landingTick
                    XCTAssertEqual(session.pieces.isEmpty, !isInFlight, "\(scene.id) \(key.name)")
                }
            }
            try stream.finish()
        } catch {
            throw stream.abort(after: error)
        }
        XCTAssertEqual(session.simulation.currentTick, SpikeScene.ticks)
        XCTAssertEqual(frames, SpikeScene.ticks / Self.ticksPerFrame)
        SpikeTable.progress("wrote \(name) ticks=\(session.simulation.currentTick) frames=\(frames)")
        return try keyTicks.map { try XCTUnwrap(stills[$0.tick], "no picture at tick \($0.tick)") }
    }

    /// One column per option, one row per key tick.
    private func writeOverview(of scene: SpikeScene, options: [SpikeOption], keyTicks: [KeyTick],
                               stills: [[SpikeImage]], to directory: URL) throws {
        let scale = 4
        let margin = 24
        let titleHeight = 120
        let labelHeight = 44
        let panelWidth = SpikeScene.viewportColumns * scale
        let panelHeight = SpikeScene.viewportRows * scale
        let canvas = try SpikeCanvas(width: margin + options.count * (panelWidth + margin),
                                     height: titleHeight + keyTicks.count * (labelHeight + panelHeight) + margin)
        canvas.text(scene.title, x: margin, baseline: 48, size: 34)
        for (column, option) in options.enumerated() {
            let x = margin + column * (panelWidth + margin)
            canvas.text(Self.title(of: option, among: options), x: x, baseline: 104, size: 28)
            for (row, key) in keyTicks.enumerated() {
                let y = titleHeight + row * (labelHeight + panelHeight)
                canvas.text("tick \(key.tick): \(key.label)", x: x, baseline: y + 32, size: 22)
                try canvas.draw(stills[column][row].scaled(by: scale), x: x, y: y + labelHeight)
            }
        }
        let name = "overview-\(scene.id).png"
        try canvas.writePNG(to: directory.appendingPathComponent(name))
        print("wrote \(name) ticks=\(keyTicks.map(\.tick))")
    }

    /// Numbered as the page's choices. A scene without wood shows choices 2 and 3 as one column.
    private static func title(of option: SpikeOption, among options: [SpikeOption]) -> String {
        switch option {
        case .staysFloating: "1. Today: stays floating"
        case .crumbles: "\(options.contains(.crumblesWoodToCoal) ? "2" : "2 and 3"). Crumbles to sand"
        case .crumblesWoodToCoal: "3. Wood crumbles to coal"
        case .fallsWhole: "4. Falls as one piece"
        }
    }

    // MARK: - Timings

    func testMeasureTimings() throws {
        let directory = try outputDirectory()
        let blast = try SpikeWorstCaseScene.blastDirectly()
        print("worst case blast: destroyed=\(blast.destroyed.count) debris=\(blast.debrisStarts.count)",
              "highest debris start y=\(blast.debrisStarts.map(\.y).max() ?? 0) refilled=\(blast.refilled)",
              "fragments built=\(SpikeWorstCaseScene.fingers.count)")
        XCTAssertEqual(SpikeWorstCaseScene.fingers.count, 23)
        XCTAssertEqual(blast.destroyed.count, 512)
        XCTAssertEqual(blast.debrisStarts.count, 32)
        XCTAssertTrue(blast.debrisStarts.allSatisfy { $0.y <= -5 }, "\(blast.debrisStarts)")

        let measurements = try SpikeMeasurements.measure()
        measurements.printTables()
        try SpikeTable.writeJSON(measurements, to: directory.appendingPathComponent("measurements.json"))
        print("wrote measurements.json")

        for step in measurements.worstCase.blastSteps {
            XCTAssertEqual(step.removed + blast.refilled, 512, "\(step)")
            XCTAssertGreaterThanOrEqual(step.detachedPieces, 14, "\(step)")
            XCTAssertEqual(step.cappedSearches, 1, "\(step)")
            XCTAssertEqual(step.leftoverSeeds, 0, "\(step)")
        }
        let searchingArms = measurements.worstCase.blastRows.count { $0.option != .staysFloating }
        XCTAssertEqual(measurements.worstCase.blastSteps.count, searchingArms, "samples of one arm differ")

        let leftoverSeeds = [2: 8, 4: 6, 8: 2]
        for row in measurements.budgetSweep.rows {
            XCTAssertEqual(row.visitedCells, row.limits.maximumVisitedCellsPerTick, "\(row)")
            XCTAssertEqual(row.leftoverSeeds, leftoverSeeds[row.budgetMultiple], "\(row)")
        }
    }

    // MARK: - Floating pieces

    func testCountFloatingPieces() throws {
        let directory = try outputDirectory()
        var counts: [SpikeFloatingCount] = []
        for seed in DailyWorld.seeds {
            let (cave, world) = SpikeFloatingCount.cave(seed: seed)
            XCTAssertEqual([cave.width, cave.height], [1024, 512], "seed \(seed)")
            let searched = SpikeFloatingCount.searchedTally(of: world)
            let counted = try XCTUnwrap(cave.tallies.first { $0.maximumPieceCells == SpikeTimings.candidateCaps.max() })
            XCTAssertEqual([searched.pieces, searched.cells], [counted.pieces, counted.cells],
                           "the count and the search disagree for seed \(seed)")
            let streamed = SpikeFloatingCount.streamed(seed: seed)
            counts += [cave, streamed]
            SpikeTable.progress("seed \(seed) counted: generation \(cave.generationSeconds) s and "
                                    + "\(streamed.generationSeconds) s")
        }
        SpikeFloatingCount.printTable(counts)
        try SpikeTable.writeJSON(counts, to: directory.appendingPathComponent("floating-pieces.json"))
        print("wrote floating-pieces.json")
    }
}
