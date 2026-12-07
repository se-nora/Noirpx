#if os(macOS)
import AppKit

extension HeadlessHost {
    /// Frames drawn before the first command: enough for the first HUD layout,
    /// safe-area publication, and a settled title frame.
    static let titleSettleFrames = 30

    /// `Noirpx --headless --out <dir> (--script <file> | --serve) ...`. Bad
    /// arguments or a bad script exit 64 before anything starts; a missing GUI
    /// session or GPU exits 69.
    static func run(arguments: [String]) -> Never {
        let options: HeadlessOptions
        var script: [String] = []
        do {
            options = try HeadlessOptions.parse(arguments)
        } catch {
            fail(error)
        }
        if case .script(let url) = options.mode {
            do {
                let text = try String(contentsOf: url, encoding: .utf8)
                script = try HeadlessCommand.parseScript(text).map(\.line)
            } catch {
                let message = (error as? HeadlessCommand.ParseError)?.description
                    ?? "cannot read \(url.path): \(error.localizedDescription)"
                emit(HeadlessReply.failure(message, status: 64).json)
                exit(64)
            }
        }
        let app = NSApplication.shared
        // Before launch finishes: no Dock icon, never activated, no focus taken.
        app.setActivationPolicy(.prohibited)
        let lines = script
        let delegate = HeadlessAppDelegate { try await launch(options: options, script: lines) }
        app.delegate = delegate
        app.run()
        exit(0)
    }

    static func fail(_ error: Error) -> Never {
        FileHandle.standardError.write(Data("Noirpx --headless: \(error)\n".utf8))
        exit((error as? HeadlessError)?.exitStatus ?? 1)
    }

    private static func emit(_ line: String) {
        FileHandle.standardOutput.write(Data((line + "\n").utf8))
    }

    /// Builds the host and session, then runs the script (and exits) or starts
    /// serving (and returns, leaving the app's run loop in charge).
    private static func launch(options: HeadlessOptions, script: [String]) async throws {
        let trace = try HeadlessSession.claimTrace(in: options.outputDirectory)
        let host = try HeadlessHost(options: options)
        let session = HeadlessSession(host: host, trace: trace)
        host.start()
        await host.step(frames: titleSettleFrames)
        switch options.mode {
        case .script:
            await runScript(script, session: session)
        case .serve(let idleTimeoutSeconds):
            try serve(session: session, idleTimeoutSeconds: idleTimeoutSeconds)
        }
    }

    private static func runScript(_ lines: [String], session: HeadlessSession) async -> Never {
        var status: Int32 = 0
        for line in lines {
            let reply = await session.execute(line)
            emit(reply.json)
            status = reply.status
            if status != 0 || session.isFinished { break }
        }
        if !session.isFinished {
            let reply = await session.close(reason: "end of script")
            if !reply.ok {
                emit(reply.json)
                if status == 0 { status = reply.status }
            }
        }
        session.host.shutdown()
        exit(status)
    }

    private static func serve(session: HeadlessSession, idleTimeoutSeconds: Int) throws {
        let pid = ProcessInfo.processInfo.processIdentifier
        let output = session.host.options.outputDirectory
        let sessionFile = output.appendingPathComponent("session.json")
        signal(SIGPIPE, SIG_IGN)
        let server = try HeadlessServer(path: HeadlessServer.socketPath(pid: pid))
        let activity = ServeActivity()

        let end: @MainActor @Sendable () -> Void = {
            server.remove()
            try? FileManager.default.removeItem(at: sessionFile)
            session.host.shutdown()
            exit(0)
        }
        let closeAndEnd: @MainActor @Sendable (String) -> Void = { reason in
            guard !session.isFinished else { return }
            Task { @MainActor in
                let reply = await session.close(reason: reason)
                if !reply.ok { FileHandle.standardError.write(Data("Noirpx --headless: \(reply.json)\n".utf8)) }
                end()
            }
        }

        for number in [SIGTERM, SIGINT] {
            signal(number, SIG_IGN)
            let source = DispatchSource.makeSignalSource(signal: number, queue: .main)
            source.setEventHandler { MainActor.assumeIsolated { closeAndEnd("signal \(number)") } }
            source.resume()
            activity.signalSources.append(source)
        }

        server.start(handle: { line in
            activity.isBusy = true
            let reply = await session.execute(line)
            activity.isBusy = false
            activity.lastUsed = ProcessInfo.processInfo.systemUptime
            return (reply.json, session.isFinished)
        }, ended: end)

        let idleTimer = Timer(timeInterval: 0.5, repeats: true) { _ in
            MainActor.assumeIsolated {
                let idle = ProcessInfo.processInfo.systemUptime - activity.lastUsed
                if !activity.isBusy, idle >= Double(idleTimeoutSeconds) {
                    closeAndEnd("idle timeout")
                }
            }
        }
        RunLoop.main.add(idleTimer, forMode: .common)

        // Written last: its presence means the socket accepts commands.
        let info: [String: Any] = [
            "pid": pid,
            "socket": server.path,
            "out": output.path,
            "width": session.host.options.pixelWidth,
            "height": session.host.options.pixelHeight,
            "scale": session.host.options.scale,
            "idleTimeoutSeconds": idleTimeoutSeconds,
        ]
        do {
            try Data(HeadlessSession.json(info).utf8).write(to: sessionFile, options: .atomic)
        } catch {
            server.remove()
            throw HeadlessError.io("cannot write \(sessionFile.path): \(error.localizedDescription)")
        }
    }
}

/// When the served session was last used, and what must stay alive with it.
@MainActor
private final class ServeActivity {
    var isBusy = false
    var lastUsed = ProcessInfo.processInfo.systemUptime
    var signalSources: [DispatchSourceSignal] = []
}

private final class HeadlessAppDelegate: NSObject, NSApplicationDelegate {
    let launch: @MainActor () async throws -> Void

    init(launch: @escaping @MainActor () async throws -> Void) {
        self.launch = launch
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        let launch = self.launch
        Task { @MainActor in
            do {
                try await launch()
            } catch {
                HeadlessHost.fail(error)
            }
        }
    }
}
#endif
