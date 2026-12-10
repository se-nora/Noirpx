#if os(macOS)
import Foundation

/// Launch options of `Noirpx --headless`. Parsing is strict: a missing
/// `--out`, an unknown argument, or a bad value is an error, never a default.
struct HeadlessOptions: Equatable {
    static let flag = "--headless"

    /// How the run is driven; exactly one must be chosen.
    enum Mode: Equatable {
        /// Run a command file, then exit.
        case script(URL)
        /// Take commands on a Unix domain socket until quit or idle.
        case serve(idleTimeoutSeconds: Int)
    }

    /// Absolute folder for every file the run writes (images, saves).
    var outputDirectory: URL
    var mode: Mode
    /// Content size of the hidden window, in points.
    var width: Int = HeadlessOptions.defaultWidth
    var height: Int = HeadlessOptions.defaultHeight
    /// Pixels per point of the captured frames (the window's backing scale).
    var scale: Int = HeadlessOptions.defaultScale
    /// Start of the streamed run every run start uses (`spawn`,
    /// `corridor:<depth>`, `gallery:<band>`); nil keeps the Cave Run.
    var streamedRun: String?

    /// The windowed game's default content size and a Retina backing scale.
    static let defaultWidth = 1343
    static let defaultHeight = 767
    static let defaultScale = 2
    static let sizeRange = 64...8192
    static let scaleRange = 1...4
    static let defaultIdleTimeoutSeconds = 600
    static let idleTimeoutRange = 1...86_400

    /// The run's own save folder; `NOIRPX_SAVE_DIR` always points here, so a
    /// headless run never reads or writes the player's saves.
    var saveDirectory: URL { outputDirectory.appendingPathComponent("saves", isDirectory: true) }

    /// Capture size in pixels.
    var pixelWidth: Int { width * scale }
    var pixelHeight: Int { height * scale }

    static func isRequested(by arguments: [String]) -> Bool {
        arguments.dropFirst().contains(flag)
    }

    static let usage = """
        usage: Noirpx --headless --out <dir> [--size <width>x<height>] [--scale <1-4>] \
               [--streamed-run <start>] \
               (--script <file> | --serve [--idle-timeout <seconds>])
        """

    /// Parses the process arguments (`arguments[0]` is the executable).
    static func parse(_ arguments: [String],
                      currentDirectory: URL = URL(fileURLWithPath: FileManager.default.currentDirectoryPath,
                                                  isDirectory: true)) throws -> HeadlessOptions {
        var remaining = Array(arguments.dropFirst())
        guard let flagIndex = remaining.firstIndex(of: flag) else {
            throw HeadlessError.usage("missing \(flag)")
        }
        remaining.remove(at: flagIndex)
        var output: URL?
        var size: (Int, Int)?
        var scale: Int?
        var script: URL?
        var serve = false
        var idleTimeout: Int?
        var streamedRun: String?
        var index = 0
        func value(for name: String) throws -> String {
            index += 1
            guard index < remaining.count else { throw HeadlessError.usage("\(name) needs a value") }
            return remaining[index]
        }
        while index < remaining.count {
            let argument = remaining[index]
            switch argument {
            case "--out":
                guard output == nil else { throw HeadlessError.usage("--out given twice") }
                let path = try value(for: argument)
                guard !path.isEmpty else { throw HeadlessError.usage("--out is empty") }
                output = URL(fileURLWithPath: path, isDirectory: true, relativeTo: currentDirectory)
                    .standardizedFileURL
            case "--size":
                guard size == nil else { throw HeadlessError.usage("--size given twice") }
                let text = try value(for: argument)
                let parts = text.split(separator: "x", omittingEmptySubsequences: false)
                guard parts.count == 2, let width = Int(parts[0]), let height = Int(parts[1]),
                      sizeRange.contains(width), sizeRange.contains(height) else {
                    throw HeadlessError.usage("--size must be <width>x<height> in points, each in \(sizeRange): \(text)")
                }
                size = (width, height)
            case "--scale":
                guard scale == nil else { throw HeadlessError.usage("--scale given twice") }
                let text = try value(for: argument)
                guard let parsed = Int(text), scaleRange.contains(parsed) else {
                    throw HeadlessError.usage("--scale must be an integer in \(scaleRange): \(text)")
                }
                scale = parsed
            case "--streamed-run":
                guard streamedRun == nil else { throw HeadlessError.usage("--streamed-run given twice") }
                let text = try value(for: argument)
                guard SettingsStore.parseStreamedRunStart(text) != nil else {
                    throw HeadlessError.usage("--streamed-run must be spawn, corridor:<depth> or gallery:<band>: \(text)")
                }
                streamedRun = text
            case "--script":
                guard script == nil else { throw HeadlessError.usage("--script given twice") }
                let path = try value(for: argument)
                guard !path.isEmpty else { throw HeadlessError.usage("--script is empty") }
                script = URL(fileURLWithPath: path, relativeTo: currentDirectory).standardizedFileURL
            case "--serve":
                guard !serve else { throw HeadlessError.usage("--serve given twice") }
                serve = true
            case "--idle-timeout":
                guard idleTimeout == nil else { throw HeadlessError.usage("--idle-timeout given twice") }
                let text = try value(for: argument)
                guard let parsed = Int(text), idleTimeoutRange.contains(parsed) else {
                    throw HeadlessError.usage("--idle-timeout must be seconds in \(idleTimeoutRange): \(text)")
                }
                idleTimeout = parsed
            case AudioRouter.mutedArgument, AudioRouter.soundArgument:
                break  // Accepted for shared launch commands; headless plays no audio.
            default:
                throw HeadlessError.usage("unknown argument: \(argument)")
            }
            index += 1
        }
        guard let output else { throw HeadlessError.usage("--out <dir> is required") }
        let mode: Mode
        switch (script, serve) {
        case (let script?, false):
            guard idleTimeout == nil else { throw HeadlessError.usage("--idle-timeout needs --serve") }
            mode = .script(script)
        case (nil, true):
            mode = .serve(idleTimeoutSeconds: idleTimeout ?? defaultIdleTimeoutSeconds)
        default:
            throw HeadlessError.usage("exactly one of --script and --serve is required")
        }
        var options = HeadlessOptions(outputDirectory: output, mode: mode)
        if let size { (options.width, options.height) = size }
        if let scale { options.scale = scale }
        options.streamedRun = streamedRun
        return options
    }
}

enum HeadlessError: Error, CustomStringConvertible {
    case usage(String)
    case noGUISession
    case noMetalDevice
    case surfaceNotReady
    case noFrame
    case frameFailed(String)
    case io(String)

    var description: String {
        switch self {
        case .usage(let message): return "\(message)\n\(HeadlessOptions.usage)"
        case .noGUISession:
            return "no GUI login session: headless mode needs the logged-in user's window server session"
        case .noMetalDevice: return "no Metal device"
        case .surfaceNotReady: return "the hidden window never built its Metal view"
        case .noFrame: return "no frame has been drawn yet"
        case .frameFailed(let message): return "frame failed: \(message)"
        case .io(let message): return message
        }
    }

    /// Process exit status: 64 (EX_USAGE) for bad arguments, 69
    /// (EX_UNAVAILABLE) when the session or GPU is missing, 1 otherwise.
    var exitStatus: Int32 {
        switch self {
        case .usage: return 64
        case .noGUISession, .noMetalDevice: return 69
        case .surfaceNotReady, .noFrame, .frameFailed, .io: return 1
        }
    }
}
#endif
