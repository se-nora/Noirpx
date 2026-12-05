import Foundation
import GamePresentation
import SandboxScenarios
import SimulationCore

/// Headless render of one sandbox scenario: one frame every 2 ticks (30 fps
/// at the fixed 60 Hz tick), the scenario title burned in as a caption.
/// Frames go to `sink` one at a time; none are kept.
enum ScenarioRender {
    static let ticksPerFrame = 2
    static let framesPerSecond = 30

    struct Result: Equatable {
        let frameCount: Int
        /// `CaveRun.sessionDigest` after the last tick; rendering only reads state.
        let finalSessionDigest: UInt64
    }

    /// Plays `scenario` for its whole time box. A frame is captured after every
    /// second tick and after the last tick, so the count is
    /// ceil(durationTicks / 2) and the last frame shows the final state.
    static func render(_ scenario: SandboxScenario, width: Int, height: Int,
                       sink: ([UInt8]) throws -> Void) throws -> Result {
        var runner = try SandboxRunner(scenario: scenario)
        let worldBounds = FixtureViewport.CellRange(x: 0...scenario.worldWidth - 1, y: 0...scenario.worldHeight - 1)
        guard let viewport = FixtureViewport(drawableWidth: Double(width), drawableHeight: Double(height),
                                             center: scenario.camera.center,
                                             longEdgeCells: scenario.camera.longEdgeCells,
                                             worldBounds: worldBounds) else {
            throw NSError(domain: "capture", code: 1,
                          userInfo: [NSLocalizedDescriptionKey: "Failed to create viewport for \(scenario.id)"])
        }
        let caption = captionList(title: scenario.title, width: width, height: height)
        var frameCount = 0
        while !runner.isFinished {
            try runner.step()
            guard runner.tick % ticksPerFrame == 0 || runner.isFinished else { continue }
            let run = runner.run
            let (cells, _) = FixturePixels.rasterize(snapshot: run.simulation.snapshot, viewport: viewport,
                                                     character: run.character, creatures: run.creatures,
                                                     frame: UInt64(frameCount))
            var pixels = upscaleNearest(cells, fromWidth: viewport.columns, fromHeight: viewport.rows,
                                        toWidth: width, toHeight: height)
            DisplayListRaster.composite(onto: &pixels, caption)
            try sink(pixels)
            frameCount += 1
        }
        return Result(frameCount: frameCount, finalSessionDigest: runner.run.sessionDigest)
    }

    /// A translucent black band across the top with the title in white, at
    /// scale 2 when it fits the frame width and scale 1 otherwise.
    static func captionList(title: String, width: Int, height: Int) -> DisplayList {
        let text = BitmapFont.normalize(title)
        let padding = 6
        let scale = BitmapFont.textWidth(text, scale: 2) + 2 * padding <= width ? 2 : 1
        let bandHeight = BitmapFont.glyphHeight * scale + 2 * padding
        let band = DisplayRect(x: 0, y: 0, width: width, height: min(bandHeight, height))
        var list = DisplayList(width: width, height: height)
        list.append(.fillRect(rect: band, color: DisplayColor(r: 0, g: 0, b: 0, a: 160)))
        list.append(.text(rect: DisplayRect(x: padding, y: 0, width: max(0, width - 2 * padding), height: band.height),
                          runs: [DisplayTextRun(text: text, color: .white, scale: scale)],
                          baselineFromTop: BitmapFont.centeredBaseline(inHeight: band.height, scale: scale)))
        return list
    }
}

extension ScenarioCommand {
    /// Runs a parsed scenario command. Everything that can fail on arguments
    /// (catalog validity, the id, ffmpeg's presence) is checked before ffmpeg
    /// starts, so those errors create no file.
    func execute() throws {
        try SandboxCatalog.validate()
        switch self {
        case .list:
            var lines = ""
            for scenario in SandboxCatalog.all {
                lines += "\(scenario.id)\t\(scenario.title)\t\(scenario.sourceFile)\n"
            }
            FileHandle.standardOutput.write(Data(lines.utf8))
        case .render(let id, let outPath, let width, let height):
            guard let scenario = SandboxCatalog.scenario(id: id) else {
                throw ScenarioCommandError.unknownScenario(id)
            }
            guard let ffmpeg = findExecutable("ffmpeg") else {
                throw NSError(domain: "capture", code: 5,
                              userInfo: [NSLocalizedDescriptionKey: "ffmpeg not found in PATH. Install ffmpeg to render scenarios."])
            }
            signal(SIGPIPE, SIG_IGN)
            let stream = try FFmpegStream(ffmpegPath: ffmpeg, width: width, height: height,
                                          framesPerSecond: ScenarioRender.framesPerSecond, outPath: outPath)
            let result: ScenarioRender.Result
            do {
                result = try ScenarioRender.render(scenario, width: width, height: height, sink: stream.write)
                try stream.finish()
            } catch {
                stream.abort()
                throw error
            }
            let summary = "wrote \(outPath): \(scenario.id), \(result.frameCount) frames at \(ScenarioRender.framesPerSecond) fps\n"
            FileHandle.standardError.write(Data(summary.utf8))
        }
    }
}

/// Streams raw RGBA frames into an ffmpeg H.264 encoder one frame at a time.
/// ffmpeg writes a hidden temporary sibling of the output, which replaces the
/// output only after a clean finish; on failure or interruption the temporary
/// file is deleted and an existing output stays untouched.
final class FFmpegStream {
    private let process = Process()
    private let input = Pipe()
    private let outPath: String
    private let partialPath: String
    private let errorLogPath: String
    private var interruptSources: [DispatchSourceSignal] = []

    init(ffmpegPath: String, width: Int, height: Int, framesPerSecond: Int, outPath: String) throws {
        let outURL = URL(fileURLWithPath: outPath)
        let pid = ProcessInfo.processInfo.processIdentifier
        self.outPath = outPath
        self.partialPath = outURL.deletingLastPathComponent()
            .appendingPathComponent(".\(outURL.deletingPathExtension().lastPathComponent).partial-\(pid).mp4").path
        self.errorLogPath = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("CaptureComparison-ffmpeg-\(pid)-\(UUID().uuidString).log").path
        guard FileManager.default.createFile(atPath: errorLogPath, contents: nil),
              let errorLog = FileHandle(forWritingAtPath: errorLogPath) else {
            throw NSError(domain: "capture", code: 6,
                          userInfo: [NSLocalizedDescriptionKey: "Cannot create ffmpeg log at \(errorLogPath)"])
        }
        process.executableURL = URL(fileURLWithPath: ffmpegPath)
        process.arguments = [
            "-y", "-loglevel", "error", "-nostats",
            "-f", "rawvideo", "-pix_fmt", "rgba", "-s", "\(width)x\(height)", "-r", String(framesPerSecond),
            "-i", "pipe:0",
            "-an", "-c:v", "libx264", "-pix_fmt", "yuv420p", "-crf", "23",
            partialPath,
        ]
        process.standardInput = input
        process.standardOutput = FileHandle.nullDevice
        process.standardError = errorLog
        do {
            try process.run()
        } catch {
            try? FileManager.default.removeItem(atPath: errorLogPath)
            throw NSError(domain: "capture", code: 6,
                          userInfo: [NSLocalizedDescriptionKey: "Failed to launch \(ffmpegPath): \(error)"])
        }
        try? errorLog.close()
        installInterruptCleanup()
    }

    /// Writes one frame; blocks while ffmpeg drains the pipe.
    func write(_ frame: [UInt8]) throws {
        try frame.withUnsafeBytes { try input.fileHandleForWriting.write(contentsOf: $0) }
    }

    /// Closes the input, waits for ffmpeg, and moves the finished file into place.
    func finish() throws {
        try input.fileHandleForWriting.close()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else {
            throw NSError(domain: "capture", code: Int(process.terminationStatus),
                          userInfo: [NSLocalizedDescriptionKey: "ffmpeg failed (status \(process.terminationStatus)): \(errorLog())"])
        }
        guard rename(partialPath, outPath) == 0 else {
            throw NSError(domain: "capture", code: 7,
                          userInfo: [NSLocalizedDescriptionKey: "Cannot move \(partialPath) to \(outPath): errno \(errno)"])
        }
        cleanUp()
    }

    /// Stops ffmpeg and deletes the partial output and the log.
    func abort() {
        try? input.fileHandleForWriting.close()
        if process.isRunning { process.terminate() }
        process.waitUntilExit()
        try? FileManager.default.removeItem(atPath: partialPath)
        cleanUp()
    }

    private func errorLog() -> String {
        let text = (try? String(contentsOfFile: errorLogPath, encoding: .utf8)) ?? ""
        return text.isEmpty ? "no ffmpeg output" : text.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func cleanUp() {
        for source in interruptSources { source.cancel() }
        interruptSources = []
        try? FileManager.default.removeItem(atPath: errorLogPath)
    }

    /// On SIGINT or SIGTERM, delete the partial file and the log, then exit.
    private func installInterruptCleanup() {
        let partialPath = self.partialPath
        let errorLogPath = self.errorLogPath
        for signalNumber in [SIGINT, SIGTERM] {
            signal(signalNumber, SIG_IGN)
            let source = DispatchSource.makeSignalSource(signal: signalNumber, queue: .global())
            source.setEventHandler {
                unlink(partialPath)
                unlink(errorLogPath)
                FileHandle.standardError.write(Data("Error: interrupted; removed partial output\n".utf8))
                exit(128 + signalNumber)
            }
            source.resume()
            interruptSources.append(source)
        }
    }
}
