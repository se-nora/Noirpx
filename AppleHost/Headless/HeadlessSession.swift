#if os(macOS)
import AppKit
import CryptoKit
import GamePresentation
import SimulationCore

/// The reply to one command: one JSON object, plus the batch exit status.
struct HeadlessReply {
    var fields: [String: Any]
    /// 0 on success, else 64 (parse error), 4 (`until` timeout) or 1.
    var status: Int32

    static func success(_ fields: [String: Any] = [:]) -> HeadlessReply {
        HeadlessReply(fields: fields.merging(["ok": true]) { _, new in new }, status: 0)
    }

    static func failure(_ message: String, status: Int32 = 1) -> HeadlessReply {
        HeadlessReply(fields: ["ok": false, "error": message], status: status)
    }

    var ok: Bool { status == 0 }
    var json: String { HeadlessSession.json(fields) }
}

/// What a published bundle says about a `dig-to-exit` that began on `start`.
/// A bundle of another run generation is a different run: it counts as the
/// exit only when that run is in the sanctuary, or on a later level (a world
/// without a sanctuary goes straight there); otherwise the run was replaced.
struct DigToExitWatch {
    enum Verdict: Equatable {
        case falling
        case arrived
        case died(String)
        case replaced
    }

    private let runGeneration: UInt64
    private let level: Int

    init(start: SnapshotBundle) {
        runGeneration = start.runGeneration
        level = start.level
    }

    func verdict(_ bundle: SnapshotBundle) -> Verdict {
        guard bundle.outcome == .playing else {
            return .died(bundle.causeOfDeath?.rawValue ?? "unknown")
        }
        guard bundle.runGeneration != runGeneration else { return .falling }
        if case .inSanctuary = bundle.sanctuaryState { return .arrived }
        return bundle.level > level ? .arrived : .replaced
    }
}

/// One clickable HUD region, in capture pixels.
struct HeadlessElement {
    let tag: DisplayActionTag
    let rect: CGRect
    /// The click position: a view point inside the region that hit-tests to `tag`.
    let center: CGPoint
}

/// Executes control commands against a `HeadlessHost` and owns everything the
/// run writes besides saves: captures, recordings, `trace.jsonl` and
/// `manifest.json`.
@MainActor
final class HeadlessSession {
    /// Frames drawn after an input so the next command sees its effect.
    static let settleFrames = 3

    let host: HeadlessHost
    /// Set by `quit`, the in-game Quit, and `close`; no command runs after it.
    private(set) var isFinished = false

    private let trace: FileHandle
    private let readFootprint: () throws -> MemoryFootprint
    private let startTime = ProcessInfo.processInfo.systemUptime
    private var quitRequested = false
    private var heldButtons: Set<HeadlessHost.MouseButton> = []
    private var heldKeys: Set<String> = []
    private var recorder: HeadlessRecorder?
    private var captures: [[String: Any]] = []

    private struct CommandFailure: Error {
        let message: String
        var status: Int32 = 1
    }

    /// Claims `outputDirectory` for one run by creating its `trace.jsonl`; a
    /// folder that already holds one is rejected, so nothing is overwritten.
    static func claimTrace(in outputDirectory: URL) throws -> FileHandle {
        do {
            try FileManager.default.createDirectory(at: outputDirectory, withIntermediateDirectories: true)
        } catch {
            throw HeadlessError.io("cannot create \(outputDirectory.path): \(error.localizedDescription)")
        }
        let path = outputDirectory.appendingPathComponent("trace.jsonl").path
        let descriptor = open(path, O_WRONLY | O_CREAT | O_EXCL, 0o644)
        guard descriptor >= 0 else {
            let reason = errno == EEXIST
                ? "\(outputDirectory.path) already holds a run; use a new --out folder"
                : "cannot create \(path): \(String(cString: strerror(errno)))"
            throw HeadlessError.io(reason)
        }
        return FileHandle(fileDescriptor: descriptor, closeOnDealloc: true)
    }

    init(host: HeadlessHost, trace: FileHandle,
         readFootprint: @escaping () throws -> MemoryFootprint = { try MemoryFootprint.read() }) {
        self.host = host
        self.trace = trace
        self.readFootprint = readFootprint
        host.onQuit = { [weak self] in self?.quitRequested = true }
        host.onFrame = { [weak self] in self?.recordFrame() }
    }

    // MARK: - Execution

    /// Parses and runs one line, and traces it. A line that does not parse has
    /// no side effect.
    func execute(_ line: String) async -> HeadlessReply {
        let reply: HeadlessReply
        do {
            let command = try HeadlessCommand.parse(line)
            reply = await run(command)
        } catch {
            reply = .failure(String(describing: error), status: 64)
        }
        record(line, reply)
        return reply
    }

    private func run(_ command: HeadlessCommand) async -> HeadlessReply {
        guard !isFinished else { return .failure("the session has ended") }
        do {
            var fields = try await perform(command)
            if quitRequested {
                isFinished = true
                fields["quit"] = true
                if let recording = try await stopRecording() { fields["recording"] = recording }
            }
            return .success(fields)
        } catch let failure as CommandFailure {
            return .failure(failure.message, status: failure.status)
        } catch {
            return .failure(String(describing: error))
        }
    }

    /// Ends the session for a reason that is not a command (idle timeout,
    /// signal, end of script): finalises a running recording.
    func close(reason: String) async -> HeadlessReply {
        isFinished = true
        let reply: HeadlessReply
        do {
            var fields: [String: Any] = [:]
            if let recording = try await stopRecording() { fields["recording"] = recording }
            reply = .success(fields)
        } catch {
            reply = .failure(String(describing: error))
        }
        record("(\(reason))", reply)
        return reply
    }

    private func perform(_ command: HeadlessCommand) async throws -> [String: Any] {
        switch command {
        case .size(let width, let height):
            guard recorder == nil else { throw CommandFailure(message: "size cannot change while recording") }
            host.resize(width: width, height: height)
            await settle()
            return ["width": pixelSize.width, "height": pixelSize.height]
        case .frames(let count):
            await host.step(frames: count)
            return ["frame": host.frameCount]
        case .wait(let milliseconds):
            try await sleep(milliseconds: milliseconds)
            return ["frame": host.frameCount]
        case .until(let condition, let timeout):
            return try await wait(for: condition, timeoutMilliseconds: timeout)
        case .move(let point):
            try check(point)
            move(to: point)
            await settle()
        case .click(let point, let button):
            try await click(point, button)
        case .down(let point, let button):
            try check(point)
            try press(button, at: point)
            await settle()
        case .up(let point, let button):
            try check(point)
            guard heldButtons.contains(button) else { throw CommandFailure(message: "\(button) button is not down") }
            release(button, at: point)
            await settle()
        case .drag(let from, let to, let milliseconds, let button):
            try check(from)
            try check(to)
            try await drag(from: from, to: to, milliseconds: milliseconds, button)
        case .key(let key, let hold):
            try pressKey(key)
            if let hold {
                try await sleep(milliseconds: hold)
            } else {
                await step()
            }
            releaseKey(key)
            await settle()
        case .keyDown(let key):
            try pressKey(key)
            await settle()
        case .keyUp(let key):
            guard heldKeys.contains(key.name) else { throw CommandFailure(message: "key \(key.name) is not down") }
            releaseKey(key)
            await settle()
        case .type(let keys):
            if let held = keys.first(where: { heldKeys.contains($0.name) }) {
                throw CommandFailure(message: "key \(held.name) is already down")
            }
            for key in keys where !quitRequested {
                try pressKey(key)
                await step()
                releaseKey(key)
                await step()
            }
            await settle()
        case .ui:
            return ["elements": clickableElements().map { element -> [String: Any] in
                ["tag": element.tag.jsonString,
                 "label": HUDAccessibility.label(for: element.tag),
                 "rect": ["x": Double(element.rect.minX), "y": Double(element.rect.minY),
                          "width": Double(element.rect.width), "height": Double(element.rect.height)]]
            }]
        case .clickTag(let tag):
            let elements = clickableElements()
            guard let element = elements.first(where: { Self.name(tag, matches: $0.tag) }) else {
                throw CommandFailure(message: "no clickable element with tag \(tag) on screen")
            }
            try await click(element.center, .left)
            return ["x": element.center.x, "y": element.center.y]
        case .state:
            return try state()
        case .bossArena(let seed):
            guard host.model.startHeadlessBossArena(seed: seed) else {
                throw CommandFailure(message: "boss-arena needs no sandbox open and no run loading")
            }
            await settle()
        case .digToExit:
            return try await digToExit()
        case .grantGold(let amount):
            guard host.model.grantHeadlessGold(amount) else {
                throw CommandFailure(message: "grant-gold needs a Cave Run in the sanctuary")
            }
            await settle()
        case .grantWandParts:
            guard host.model.grantHeadlessWandParts() else {
                throw CommandFailure(message: "grant-wand-parts needs a Cave Run in the sanctuary")
            }
            await settle()
        case .capture(let name):
            return try await capture(name)
        case .recordStart(let name):
            return try startRecording(name)
        case .recordStop:
            guard let recording = try await stopRecording() else { throw CommandFailure(message: "not recording") }
            return ["recording": recording]
        case .quit:
            quitRequested = true
        }
        return [:]
    }

    // MARK: - Time

    /// One frame; nothing once the game has quit.
    private func step() async {
        guard !quitRequested else { return }
        await host.step(frames: 1)
    }

    private func settle() async {
        guard !quitRequested else { return }
        await host.step(frames: Self.settleFrames)
    }

    private func sleep(milliseconds: Int) async throws {
        try await Task.sleep(nanoseconds: UInt64(milliseconds) * 1_000_000)
    }

    private func wait(for condition: HeadlessCondition, timeoutMilliseconds: Int) async throws -> [String: Any] {
        let model = host.model
        let started = ProcessInfo.processInfo.systemUptime
        while true {
            let met: Bool
            switch condition {
            case .screen(let screen):
                met = model.appScreen == screen
            case .loaded:
                met = model.appScreen == .playing && model.loadingProgress == nil
                    && model.currentBundle?.renderFrame != nil
                if !met, let message = model.errorMessage {
                    throw CommandFailure(message: "the run did not load: \(message)")
                }
            case .hurt:
                met = model.appScreen == .playing
                    && model.currentBundle.map { $0.health < $0.maxHealth } == true
            case .sanctuary:
                met = model.appScreen == .playing && model.currentBundle?.inStreamedSanctuary == true
            case .depth(let depth):
                met = model.appScreen == .playing
                    && model.currentBundle.map { $0.worldSpawnY - $0.character.position.y >= depth } == true
            case .bossWindup:
                met = model.appScreen == .playing && model.loadingProgress == nil
                    && model.currentBundle?.boss.map(Self.isWindingUp) == true
            }
            let elapsed = Int((ProcessInfo.processInfo.systemUptime - started) * 1000)
            if met {
                await settle()
                return ["elapsedMs": elapsed, "screen": model.appScreen.rawValue]
            }
            guard elapsed < timeoutMilliseconds else {
                throw CommandFailure(message: "timed out after \(timeoutMilliseconds) ms (screen \(model.appScreen.rawValue))",
                                     status: 4)
            }
            await step()
        }
    }

    private static func isWindingUp(_ boss: BossEncounter) -> Bool {
        guard boss.status == .engaged, case .windup = boss.stage else { return false }
        return true
    }

    /// Asks the worker to clear a shaft under the character, then runs frames
    /// until the run reaches the sanctuary (or the next level in a world without
    /// one). Fails at once while a boss seals the exit, and on death, a replaced
    /// run, or after `HeadlessCommand.digToExitTimeoutMilliseconds`.
    private func digToExit() async throws -> [String: Any] {
        let model = host.model
        guard !model.bossSealsExit else {
            throw CommandFailure(message: "dig-to-exit: the exit is sealed by the boss")
        }
        guard let start = model.currentBundle, model.digToExit() else {
            throw CommandFailure(message: "dig-to-exit needs a cave run being played")
        }
        let watch = DigToExitWatch(start: start)
        let timeoutMilliseconds = HeadlessCommand.digToExitTimeoutMilliseconds
        let started = ProcessInfo.processInfo.systemUptime
        while true {
            await step()
            guard !quitRequested else { return [:] }
            if let message = model.errorMessage {
                throw CommandFailure(message: "the run did not load: \(message)")
            }
            if let bundle = model.currentBundle {
                switch watch.verdict(bundle) {
                case .falling:
                    break
                case .arrived:
                    let elapsed = Int((ProcessInfo.processInfo.systemUptime - started) * 1000)
                    await settle()
                    return ["elapsedMs": elapsed]
                case .died(let cause):
                    throw CommandFailure(message: "dig-to-exit: the character died (\(cause))")
                case .replaced:
                    throw CommandFailure(message: "dig-to-exit: the run was replaced before the exit")
                }
            }
            let elapsed = Int((ProcessInfo.processInfo.systemUptime - started) * 1000)
            guard elapsed < timeoutMilliseconds else {
                throw CommandFailure(message: "dig-to-exit timed out after \(timeoutMilliseconds) ms", status: 4)
            }
        }
    }

    // MARK: - Mouse and keys

    private var pixelSize: (width: Int, height: Int) {
        (Int(host.view.drawableSize.width), Int(host.view.drawableSize.height))
    }

    private func check(_ point: CGPoint) throws {
        let size = pixelSize
        guard point.x < Double(size.width), point.y < Double(size.height) else {
            throw CommandFailure(message: "(\(point.x), \(point.y)) is outside the \(size.width)x\(size.height) capture")
        }
    }

    /// A move with buttons held is a drag of each of them.
    private func move(to point: CGPoint) {
        if heldButtons.isEmpty {
            host.mouseMove(x: point.x, y: point.y)
        } else {
            for button in heldButtons { host.mouseDrag(button, x: point.x, y: point.y) }
        }
    }

    private func press(_ button: HeadlessHost.MouseButton, at point: CGPoint) throws {
        guard !heldButtons.contains(button) else { throw CommandFailure(message: "\(button) button is already down") }
        heldButtons.insert(button)
        host.mouseDown(button, x: point.x, y: point.y)
    }

    private func release(_ button: HeadlessHost.MouseButton, at point: CGPoint) {
        heldButtons.remove(button)
        host.mouseUp(button, x: point.x, y: point.y)
    }

    private func click(_ point: CGPoint, _ button: HeadlessHost.MouseButton) async throws {
        try check(point)
        guard !heldButtons.contains(button) else { throw CommandFailure(message: "\(button) button is already down") }
        move(to: point)
        try press(button, at: point)
        await step()
        // The in-game Quit acts on the press; nothing is left to release.
        guard !quitRequested else { return }
        release(button, at: point)
        await settle()
    }

    private func drag(from: CGPoint, to: CGPoint, milliseconds: Int, _ button: HeadlessHost.MouseButton) async throws {
        guard heldButtons.isEmpty else { throw CommandFailure(message: "drag needs every mouse button up") }
        move(to: from)
        try press(button, at: from)
        await step()
        let started = ProcessInfo.processInfo.systemUptime
        var progress = 0.0
        while progress < 1, !quitRequested {
            progress = milliseconds == 0
                ? 1 : min(1, (ProcessInfo.processInfo.systemUptime - started) * 1000 / Double(milliseconds))
            move(to: CGPoint(x: from.x + (to.x - from.x) * progress, y: from.y + (to.y - from.y) * progress))
            await step()
        }
        guard !quitRequested else { return }
        release(button, at: to)
        await settle()
    }

    private func pressKey(_ key: HeadlessKey) throws {
        guard !heldKeys.contains(key.name) else { throw CommandFailure(message: "key \(key.name) is already down") }
        heldKeys.insert(key.name)
        host.keyDown(keyCode: key.keyCode, characters: key.characters)
    }

    private func releaseKey(_ key: HeadlessKey) {
        heldKeys.remove(key.name)
        host.keyUp(keyCode: key.keyCode, characters: key.characters)
    }

    // MARK: - HUD and state

    /// The HUD regions a click would reach now, top to bottom, left to right.
    /// Panel backgrounds and regions covered at their centre are left out.
    func clickableElements() -> [HeadlessElement] {
        let view = host.view
        let renderer = host.renderer
        let scale = Double(host.options.scale)
        return renderer.lastHitRegions(in: view)
            .filter { $0.tag != .hudPanel }
            .sorted { ($0.rect.y, $0.rect.x) < ($1.rect.y, $1.rect.x) }
            .compactMap { region in
                let x = region.rect.x + region.rect.width / 2
                let y = region.rect.y + region.rect.height / 2
                guard let hit = renderer.hitTest(x: x, y: y, view: view),
                      Self.control(of: hit) == Self.control(of: region.tag) else { return nil }
                let rect = CGRect(x: Double(region.rect.x) * scale, y: Double(region.rect.y) * scale,
                                  width: Double(region.rect.width) * scale,
                                  height: Double(region.rect.height) * scale)
                return HeadlessElement(tag: region.tag, rect: rect,
                                       center: CGPoint(x: Double(x) * scale, y: Double(y) * scale))
            }
    }

    /// `tag` with a slider's progress normalised, so two tags for one control
    /// compare equal whatever value or position each was made at.
    private static func control(of tag: DisplayActionTag) -> DisplayActionTag {
        tag.sliderTag(atListX: 0) ?? tag
    }

    /// Whether `click-tag name` means `tag`. A slider's progress follows its
    /// value, so a slider is also named by its case and track geometry alone.
    private static func name(_ name: String, matches tag: DisplayActionTag) -> Bool {
        if name == tag.jsonString { return true }
        // Only slider names are parsed: `from(json:)` traps on some malformed tags.
        guard tag.isSliderDrag, name.hasPrefix("adjust"),
              let named = DisplayActionTag.from(json: name) else { return false }
        return control(of: named) == control(of: tag)
    }

    private var pointerValue: Any {
        host.pointer.map { ["x": $0.x, "y": $0.y] as [String: Any] } ?? NSNull()
    }

    private var tickValue: Any {
        host.model.currentBundle.map { $0.totalSteps as Any } ?? NSNull()
    }

    private func state() throws -> [String: Any] {
        let footprint: MemoryFootprint
        do {
            footprint = try readFootprint()
        } catch {
            throw CommandFailure(message: "memory footprint: \(error)")
        }
        let model = host.model
        let inRun = [AppScreen.playing, .paused, .died].contains(model.appScreen)
        let run = inRun ? model.currentBundle : nil
        let timing = model.telemetrySummary
        return [
            "screen": model.appScreen.rawValue,
            "world": run.map { String(describing: $0.runWorldKind) as Any } ?? NSNull(),
            "position": run.map {
                ["x": $0.character.position.x, "y": $0.character.position.y] as Any
            } ?? NSNull(),
            "health": run.map { $0.health as Any } ?? NSNull(),
            "loading": model.loadingProgress.map { $0.stage.rawValue as Any } ?? NSNull(),
            "errorMessage": model.errorMessage ?? NSNull(),
            "seed": model.currentBundle.map { String($0.seed) as Any } ?? NSNull(),
            "tick": tickValue,
            "seedEntry": model.seedEntryOpen ? model.seedEntryValue as Any : NSNull(),
            "frame": host.frameCount,
            "pointer": pointerValue,
            "width": pixelSize.width,
            "height": pixelSize.height,
            "scale": host.options.scale,
            "heldKeys": heldKeys.sorted(),
            "heldButtons": heldButtons.map { String(describing: $0) }.sorted(),
            "recording": recorder.map { $0.url.lastPathComponent as Any } ?? NSNull(),
            "footprintBytes": footprint.currentBytes,
            "footprintPeakBytes": footprint.peakBytes,
            "workerTiming": [
                "tickP50Us": Int(timing.tickP50),
                "tickP95Us": Int(timing.tickP95),
                "tickWindowSamples": timing.tickSampleCount,
                "publishP50Us": Int(timing.publishP50),
                "publishP95Us": Int(timing.publishP95),
                "publishWindowSamples": timing.publishSampleCount,
            ] as [String: Any],
        ]
    }

    // MARK: - Captures

    private func newFile(_ name: String, _ pathExtension: String) throws -> URL {
        let url = host.options.outputDirectory.appendingPathComponent("\(name).\(pathExtension)")
        guard !FileManager.default.fileExists(atPath: url.path) else {
            throw CommandFailure(message: "\(url.lastPathComponent) already exists")
        }
        return url
    }

    private func capture(_ name: String) async throws -> [String: Any] {
        let url = try newFile(name, "png")
        // Frame facts are read together with the image, before any suspension.
        let frame = host.frameCount
        let screen = host.model.appScreen.rawValue
        let tick = tickValue
        let pointer = pointerValue
        let image = try await host.snapshot()
        try HeadlessHost.writePNG(image, to: url)
        let digest = SHA256.hash(data: try Data(contentsOf: url)).map { String(format: "%02x", $0) }.joined()
        let session = CGSessionCopyCurrentDictionary() as? [String: Any] ?? [:]
        let entry: [String: Any] = [
            "file": url.lastPathComponent,
            "sha256": digest,
            "width": image.width,
            "height": image.height,
            "frame": frame,
            "appScreen": screen,
            "tick": tick,
            "pointer": pointer,
            "screenLocked": session["CGSSessionScreenIsLocked"] as? Bool ?? false,
            "onConsole": session[kCGSessionOnConsoleKey] as? Bool ?? false,
        ]
        captures.append(entry)
        try writeManifest()
        return entry.merging(["path": url.path]) { _, new in new }
    }

    private func writeManifest() throws {
        #if DEBUG
        let configuration = "Debug"
        #else
        let configuration = "Release"
        #endif
        let size = host.window.contentRect(forFrameRect: host.window.frame).size
        let insets = host.view.safeAreaInsets
        let manifest: [String: Any] = [
            "appVersion": Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "unknown",
            "buildConfiguration": configuration,
            "pid": ProcessInfo.processInfo.processIdentifier,
            "size": ["width": size.width, "height": size.height],
            "scale": host.options.scale,
            "safeAreaInsets": ["top": insets.top, "left": insets.left, "bottom": insets.bottom, "right": insets.right],
            "captures": captures,
        ]
        let url = host.options.outputDirectory.appendingPathComponent("manifest.json")
        try Data(Self.json(manifest).utf8).write(to: url, options: .atomic)
    }

    // MARK: - Recording

    private func startRecording(_ name: String) throws -> [String: Any] {
        guard recorder == nil else { throw CommandFailure(message: "already recording") }
        let url = try newFile(name, "mp4")
        let size = pixelSize
        recorder = try HeadlessRecorder(url: url, width: size.width, height: size.height)
        recordFrame()
        return ["path": url.path]
    }

    private func recordFrame() {
        guard let recorder, let texture = try? host.completedFrame() else { return }
        recorder.append(texture)
    }

    /// Finalises the running recording, if any.
    private func stopRecording() async throws -> [String: Any]? {
        guard let recorder else { return nil }
        // The closing sample gives the last picture its real duration.
        recordFrame()
        self.recorder = nil
        let seconds = try await recorder.finish()
        return ["path": recorder.url.path, "seconds": seconds, "samples": recorder.sampleCount]
    }

    // MARK: - Trace

    private func record(_ command: String, _ reply: HeadlessReply) {
        let entry: [String: Any] = [
            "time": ISO8601DateFormatter().string(from: Date()),
            "elapsedMs": Int((ProcessInfo.processInfo.systemUptime - startTime) * 1000),
            "frame": host.frameCount,
            "command": command,
            "reply": reply.fields,
        ]
        do {
            try trace.write(contentsOf: Data((Self.json(entry) + "\n").utf8))
        } catch {
            FileHandle.standardError.write(Data("Noirpx --headless: cannot write trace.jsonl: \(error)\n".utf8))
        }
    }

    /// One line of JSON; every value put into a reply is a JSON type.
    nonisolated static func json(_ object: [String: Any]) -> String {
        // swiftlint:disable:next force_try
        let data = try! JSONSerialization.data(withJSONObject: object, options: [.sortedKeys, .withoutEscapingSlashes])
        return String(decoding: data, as: UTF8.self)
    }
}
#endif
