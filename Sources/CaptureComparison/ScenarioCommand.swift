import Foundation

/// Showcase-scenario modes of CaptureComparison. They render the current build
/// only: no `--ref`, no git checkout.
///
///     CaptureComparison --list-scenarios
///     CaptureComparison --scenario <id> --out <path.mp4> [--width <even>] [--height <even>]
///     CaptureComparison --record-fingerprints <directory>
enum ScenarioCommand: Equatable {
    case list
    case recordFingerprints(directory: String)
    case render(id: String, outPath: String, width: Int, height: Int)

    static let defaultWidth = 800
    static let defaultHeight = 450

    /// Parses `arguments` (without the executable path). Returns nil when
    /// no scenario mode is present, so the legacy
    /// `--ref` capture path handles the invocation unchanged.
    static func parse(_ arguments: [String]) throws -> ScenarioCommand? {
        let wantsScenario = arguments.contains("--scenario")
        let wantsList = arguments.contains("--list-scenarios")
        if arguments.contains("--record-fingerprints") {
            guard arguments.count == 2, arguments[0] == "--record-fingerprints", !arguments[1].hasPrefix("--") else {
                throw ScenarioCommandError.recordTakesOneDirectory
            }
            return .recordFingerprints(directory: arguments[1])
        }
        guard wantsScenario || wantsList else { return nil }
        guard !(wantsScenario && wantsList) else { throw ScenarioCommandError.conflictingModes }
        if wantsList {
            guard arguments == ["--list-scenarios"] else { throw ScenarioCommandError.listTakesNoArguments }
            return .list
        }
        guard !arguments.contains("--ref") else { throw ScenarioCommandError.scenarioWithRef }

        var values: [String: String] = [:]
        var index = 0
        while index < arguments.count {
            let option = arguments[index]
            guard ["--scenario", "--out", "--width", "--height"].contains(option) else {
                throw ScenarioCommandError.unknownArgument(option)
            }
            guard values[option] == nil else { throw ScenarioCommandError.repeatedArgument(option) }
            let valueIndex = index + 1
            let value = valueIndex < arguments.count && !arguments[valueIndex].hasPrefix("--")
                ? arguments[valueIndex] : nil
            guard let value else {
                switch option {
                case "--scenario": throw ScenarioCommandError.missingScenarioId
                case "--out": throw ScenarioCommandError.missingOut
                default: throw ScenarioCommandError.invalidSize(option, nil)
                }
            }
            values[option] = value
            index += 2
        }

        guard let id = values["--scenario"] else { throw ScenarioCommandError.missingScenarioId }
        guard let outPath = values["--out"] else { throw ScenarioCommandError.missingOut }
        guard outPath.lowercased().hasSuffix(".mp4") else { throw ScenarioCommandError.outNotMP4(outPath) }
        let directory = URL(fileURLWithPath: outPath).deletingLastPathComponent().path
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: directory, isDirectory: &isDirectory), isDirectory.boolValue else {
            throw ScenarioCommandError.outDirectoryMissing(directory)
        }
        let width = try size(values["--width"], option: "--width", default: defaultWidth)
        let height = try size(values["--height"], option: "--height", default: defaultHeight)
        return .render(id: id, outPath: outPath, width: width, height: height)
    }

    /// A frame side: positive and even (yuv420p halves both sides).
    private static func size(_ value: String?, option: String, default defaultValue: Int) throws -> Int {
        guard let value else { return defaultValue }
        guard let number = Int(value), number > 0, number % 2 == 0 else {
            throw ScenarioCommandError.invalidSize(option, value)
        }
        return number
    }
}

enum ScenarioCommandError: Error, Equatable, CustomStringConvertible {
    case missingScenarioId
    case scenarioWithRef
    case conflictingModes
    case listTakesNoArguments
    case recordTakesOneDirectory
    case missingOut
    case outNotMP4(String)
    case outDirectoryMissing(String)
    case invalidSize(String, String?)
    case unknownArgument(String)
    case repeatedArgument(String)
    case unknownScenario(String)

    var description: String {
        switch self {
        case .missingScenarioId:
            return "--scenario needs a scenario id; run --list-scenarios"
        case .scenarioWithRef:
            return "--scenario cannot be combined with --ref: scenario renders use the current build and never check out"
        case .conflictingModes:
            return "--scenario and --list-scenarios cannot be combined"
        case .listTakesNoArguments:
            return "--list-scenarios takes no other arguments"
        case .recordTakesOneDirectory:
            return "usage: --record-fingerprints <directory>, with no other arguments"
        case .missingOut:
            return "--scenario needs --out <path.mp4>"
        case .outNotMP4(let path):
            return "--out must end in .mp4: \(path)"
        case .outDirectoryMissing(let directory):
            return "--out directory does not exist: \(directory)"
        case .invalidSize(let option, let value):
            return "\(option) needs a positive even integer, got \(value ?? "nothing")"
        case .unknownArgument(let argument):
            return "unknown argument for --scenario: \(argument) (allowed: --scenario --out --width --height)"
        case .repeatedArgument(let option):
            return "\(option) given more than once"
        case .unknownScenario(let id):
            return "unknown scenario \"\(id)\"; run --list-scenarios"
        }
    }
}
