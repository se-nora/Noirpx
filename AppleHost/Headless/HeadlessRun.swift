#if os(macOS)
import AppKit

extension HeadlessHost {
    /// Frames drawn before the title capture: enough for the first HUD
    /// layout, safe-area publication, and a settled menu frame.
    static let titleSettleFrames = 30

    /// `Noirpx --headless --out <dir> [--size WxH] [--scale S]`: draws the
    /// title screen, writes `<dir>/title.png`, and exits 0. Bad arguments,
    /// a missing GUI session, or any failure exit non-zero with a message on
    /// stderr.
    static func run(arguments: [String]) -> Never {
        let options: HeadlessOptions
        do {
            options = try HeadlessOptions.parse(arguments)
        } catch {
            fail(error)
        }
        let app = NSApplication.shared
        // Before launch finishes: no Dock icon, never activated, no focus taken.
        app.setActivationPolicy(.prohibited)
        let delegate = HeadlessAppDelegate(options: options)
        app.delegate = delegate
        app.run()
        exit(0)
    }

    static func fail(_ error: Error) -> Never {
        FileHandle.standardError.write(Data("Noirpx --headless: \(error)\n".utf8))
        exit((error as? HeadlessError)?.exitStatus ?? 1)
    }

    /// The batch body of `run`, once the app has finished launching.
    fileprivate static func captureTitle(options: HeadlessOptions) async throws {
        let host = try HeadlessHost(options: options)
        host.start()
        await host.step(frames: titleSettleFrames)
        let image = try await host.snapshot()
        try writePNG(image, to: options.outputDirectory.appendingPathComponent("title.png"))
        host.shutdown()
    }
}

private final class HeadlessAppDelegate: NSObject, NSApplicationDelegate {
    let options: HeadlessOptions

    init(options: HeadlessOptions) {
        self.options = options
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        let options = self.options
        Task { @MainActor in
            do {
                try await HeadlessHost.captureTitle(options: options)
                exit(0)
            } catch {
                HeadlessHost.fail(error)
            }
        }
    }
}
#endif
