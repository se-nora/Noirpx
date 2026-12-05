import Foundation

/// Identifies one running app instance in its window title, so several
/// instances built from different worktrees or branches can be told apart
/// (by people, by profilers, and by automation that selects windows by title).
///
/// The label is resolved once at launch, first match wins:
/// 1. `--instance-label <text>` or `--instance-label=<text>` launch argument;
/// 2. `NOIRPX_INSTANCE_LABEL` environment variable;
/// 3. the git branch stamped into the built Info.plist under
///    `NoirpxGitBranch` by the "Stamp Git Branch" build phase, shown without
///    the `agent/` prefix so goal branches read as their goal name.
///
/// An explicitly empty argument or variable suppresses the label (title is the
/// bare app name); a trailing `--instance-label` with no value is reported on
/// stderr and ignored. Debug builds (compiled with the `DEBUG` condition)
/// prefix the title with `[Debug] `, so an unoptimized-config instance is never
/// mistaken for a Release one.
enum InstanceLabel {
    static let argumentName = "--instance-label"
    static let environmentKey = "NOIRPX_INSTANCE_LABEL"
    static let infoPlistBranchKey = "NoirpxGitBranch"
    static let goalBranchPrefix = "agent/"
    static let debugBuildPrefix = "[Debug] "

    /// Whether this binary was compiled in the Debug configuration.
    static var isDebugBuild: Bool {
        #if DEBUG
        return true
        #else
        return false
        #endif
    }

    /// The label for this process, or nil when none applies.
    static func resolve(
        arguments: [String],
        environment: [String: String],
        stampedBranch: String?,
        warn: (String) -> Void = { message in
            FileHandle.standardError.write(Data((message + "\n").utf8))
        }
    ) -> String? {
        if let fromArguments = labelFromArguments(arguments, warn: warn) {
            return normalized(fromArguments)
        }
        if let fromEnvironment = environment[environmentKey] {
            return normalized(fromEnvironment)
        }
        guard let branch = stampedBranch.flatMap(normalized) else { return nil }
        if branch.hasPrefix(goalBranchPrefix), branch.count > goalBranchPrefix.count {
            return String(branch.dropFirst(goalBranchPrefix.count))
        }
        return branch
    }

    /// Window title: `[Debug] <app name> — <label>`; the `[Debug] ` prefix
    /// only for Debug builds and the ` — <label>` part only with a label.
    static func windowTitle(appName: String, label: String?, isDebugBuild: Bool) -> String {
        let prefix = isDebugBuild ? debugBuildPrefix : ""
        guard let label else { return prefix + appName }
        return "\(prefix)\(appName) — \(label)"
    }

    /// Title for the current process, read from its arguments, environment
    /// and main bundle.
    static func currentWindowTitle(bundle: Bundle = .main,
                                   processInfo: ProcessInfo = .processInfo) -> String {
        let appName = (bundle.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String)
            ?? (bundle.object(forInfoDictionaryKey: "CFBundleName") as? String)
            ?? "Noirpx"
        let label = resolve(
            arguments: Array(processInfo.arguments.dropFirst()),
            environment: processInfo.environment,
            stampedBranch: bundle.object(forInfoDictionaryKey: infoPlistBranchKey) as? String
        )
        return windowTitle(appName: appName, label: label, isDebugBuild: isDebugBuild)
    }

    /// The last `--instance-label` value on the command line; "" when given
    /// explicitly empty; nil when absent or missing its value.
    private static func labelFromArguments(_ arguments: [String],
                                           warn: (String) -> Void) -> String? {
        var result: String?
        var index = arguments.startIndex
        while index < arguments.endIndex {
            let argument = arguments[index]
            if argument == argumentName {
                let next = arguments.index(after: index)
                if next < arguments.endIndex {
                    result = arguments[next]
                    index = arguments.index(after: next)
                    continue
                }
                warn("Noirpx: \(argumentName) needs a value; ignoring it.")
            } else if argument.hasPrefix(argumentName + "=") {
                result = String(argument.dropFirst(argumentName.count + 1))
            }
            index = arguments.index(after: index)
        }
        return result
    }

    private static func normalized(_ text: String) -> String? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }
}
