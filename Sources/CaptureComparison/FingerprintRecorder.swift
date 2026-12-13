import Foundation
import GamePresentation
import SandboxScenarios

/// Writes the committed end-state fingerprints: one `<id>.txt` per catalog
/// scenario, so goals that move different scenarios do not conflict.
enum FingerprintRecorder {
    /// Records every catalog scenario into `directory`, which must exist, and
    /// removes the fingerprint files of ids no longer in the catalog (other
    /// files are left alone). Returns the file names written or removed.
    @discardableResult
    static func record(into directory: String, scenarios: [SandboxScenario] = SandboxCatalog.all) throws -> [String] {
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: directory, isDirectory: &isDirectory), isDirectory.boolValue else {
            throw ScenarioCommandError.outDirectoryMissing(directory)
        }
        let root = URL(fileURLWithPath: directory, isDirectory: true)
        var changed: [String] = []
        var current: Set<String> = []
        for scenario in scenarios {
            let name = "\(scenario.id).txt"
            current.insert(name)
            let url = root.appendingPathComponent(name)
            let text = try scenario.endStateFingerprint(streamedResidency: StreamedRunCamera()) + "\n"
            guard (try? String(contentsOf: url, encoding: .utf8)) != text else { continue }
            try text.write(to: url, atomically: true, encoding: .utf8)
            changed.append(name)
        }
        for name in try FileManager.default.contentsOfDirectory(atPath: directory).sorted()
        where name.hasSuffix(".txt") && !current.contains(name) {
            let url = root.appendingPathComponent(name)
            guard let text = try? String(contentsOf: url, encoding: .utf8), isFingerprint(text) else { continue }
            try FileManager.default.removeItem(at: url)
            changed.append(name)
        }
        return changed
    }

    private static func isFingerprint(_ text: String) -> Bool {
        text.count == 17 && text.last == "\n" && text.dropLast().allSatisfy(\.isHexDigit)
    }
}
