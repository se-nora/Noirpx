import Foundation
import XCTest

/// The files that may name platform types, by path relative to Sources/, with
/// the `#if` condition that must enclose each mention.
private let allowedGuards = [
    "InputAdapters/KeyboardMouseAdapter.swift": "os(macOS)",
    "InputAdapters/KeyboardMouseAppKit.swift": "os(macOS)",
    "InputAdapters/TouchAdapterUIKit.swift": "os(iOS)",
]

private let platformToken = try! NSRegularExpression(
    pattern: #"\b(AppKit|UIKit|GameController|NSEvent|UITouch|GCController|Cocoa|SwiftUI)\b"#)

private func platformTokens(in code: String) -> [String] {
    platformToken.matches(in: code, range: NSRange(code.startIndex..., in: code)).compactMap {
        Range($0.range, in: code).map { String(code[$0]) }
    }
}

/// `source` with comments and string literals replaced by spaces, newlines kept.
/// Interpolations are not parsed, so a quote inside one can end the literal
/// early; a comment or multiline string left open at the end is a violation.
private func blankingNonCode(_ source: String, path: String) -> (code: String, violations: [String]) {
    enum State {
        case code
        case lineComment
        case blockComment(depth: Int, openedAt: Int)
        case string
        case multilineString(openedAt: Int)
    }
    var bytes = Array(source.utf8)
    var violations: [String] = []
    var state = State.code
    var line = 1
    var index = 0

    func starts(_ text: String) -> Bool {
        bytes[index...].starts(with: text.utf8)
    }
    /// Blanks `count` bytes, but never a newline, and moves past them.
    func blank(_ count: Int) {
        for _ in 0..<count where index < bytes.count && bytes[index] != UInt8(ascii: "\n") {
            bytes[index] = UInt8(ascii: " ")
            index += 1
        }
    }

    while index < bytes.count {
        if bytes[index] == UInt8(ascii: "\n") {
            switch state {
            case .lineComment, .string: state = .code
            case .code, .blockComment, .multilineString: break
            }
            line += 1
            index += 1
            continue
        }
        switch state {
        case .code:
            if starts("//") {
                state = .lineComment
                blank(2)
            } else if starts("/*") {
                state = .blockComment(depth: 1, openedAt: line)
                blank(2)
            } else if starts("\"\"\"") {
                state = .multilineString(openedAt: line)
                blank(3)
            } else if starts("\"") {
                state = .string
                blank(1)
            } else {
                if starts("#\"") {
                    violations.append("\(path):\(line): unsupported raw string literal")
                }
                index += 1
            }
        case .lineComment:
            blank(1)
        case let .blockComment(depth, openedAt):
            if starts("/*") {
                state = .blockComment(depth: depth + 1, openedAt: openedAt)
                blank(2)
            } else if starts("*/") {
                state = depth == 1 ? .code : .blockComment(depth: depth - 1, openedAt: openedAt)
                blank(2)
            } else {
                blank(1)
            }
        case .string:
            if starts("\\") {
                blank(2)
            } else {
                if starts("\"") { state = .code }
                blank(1)
            }
        case .multilineString:
            if starts("\\") {
                blank(2)
            } else if starts("\"\"\"") {
                state = .code
                blank(3)
            } else {
                blank(1)
            }
        }
    }

    switch state {
    case let .blockComment(_, openedAt):
        violations.append("\(path):\(openedAt): unterminated block comment")
    case let .multilineString(openedAt):
        violations.append("\(path):\(openedAt): unterminated multiline string")
    case .code, .lineComment, .string:
        break
    }
    return (String(decoding: bytes, as: UTF8.self), violations)
}

/// Every platform type that `source` names outside its allowed guard, and every
/// construct the scan cannot follow. `path` is relative to Sources/.
private func violations(in source: String, path: String) -> [String] {
    var (code, found) = blankingNonCode(source, path: path)
    let required = allowedGuards[path]
    // One entry per open `#if`: its condition in the first branch, nil after
    // `#elseif` or `#else`.
    var branches: [String?] = []
    let lines = code.split(separator: "\n", omittingEmptySubsequences: false)
    for (number, line) in zip(1..., lines) {
        let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.hasPrefix("#if") {
            branches.append(trimmed.dropFirst(3).trimmingCharacters(in: .whitespaces))
        } else if trimmed.hasPrefix("#elseif") || trimmed.hasPrefix("#else") {
            if branches.isEmpty {
                found.append("\(path):\(number): #else without #if")
            } else {
                branches[branches.count - 1] = nil
            }
        } else if trimmed.hasPrefix("#endif") {
            if branches.popLast() == nil {
                found.append("\(path):\(number): #endif without #if")
            }
        }
        let guarded = required != nil && branches.contains { $0 == required }
        if !guarded {
            found += platformTokens(in: String(line)).map { "\(path):\(number): \($0)" }
        }
    }
    if !branches.isEmpty {
        found.append("\(path):\(lines.count): missing #endif")
    }
    return found
}

/// `SimulationCore` names no platform type, and `InputAdapters` only in its
/// guarded bridge code.
final class PlatformBoundaryTests: XCTestCase {
    func testSourcesKeepPlatformTypesBehindTheirBridgeFiles() throws {
        // Package root, derived from Tests/InputAdaptersTests/<file>.
        let sourcesDirectory = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Sources")
        var sources: [String: String] = [:]
        for target in ["InputAdapters", "SimulationCore"] {
            let directory = sourcesDirectory.appendingPathComponent(target)
            for file in try FileManager.default.subpathsOfDirectory(atPath: directory.path)
            where file.hasSuffix(".swift") {
                sources["\(target)/\(file)"] = try String(contentsOf: directory.appendingPathComponent(file),
                                                          encoding: .utf8)
            }
        }

        XCTAssertNotNil(sources["InputAdapters/InputSnapshot.swift"])
        XCTAssertNotNil(sources["SimulationCore/Session/Simulation.swift"])
        XCTAssertEqual(sources.keys.sorted().flatMap { violations(in: sources[$0]!, path: $0) }, [])
        for path in allowedGuards.keys.sorted() {
            let source = try XCTUnwrap(sources[path], "allowed file \(path) is missing")
            XCTAssertFalse(platformTokens(in: blankingNonCode(source, path: path).code).isEmpty,
                           "stale allowance: \(path) names no platform type")
        }
    }

    func testScannerReportsViolations() {
        let snapshot = "InputAdapters/InputSnapshot.swift"
        let macFile = "InputAdapters/KeyboardMouseAppKit.swift"
        let example = "SimulationCore/World/Example.swift"
        let cases: [(path: String, source: String, expected: String)] = [
            (macFile, "import AppKit\n", "1: AppKit"),
            (snapshot, "#if os(iOS)\nimport UIKit\n#endif\n", "2: UIKit"),
            (example, "#if os(macOS)\nimport GameController\n#endif\n", "2: GameController"),
            (macFile, "#if os(macOS)\n#else\nimport AppKit\n#endif\n", "3: AppKit"),
            (macFile, "#if os(iOS)\nimport AppKit\n#endif\n", "2: AppKit"),
            (macFile, "#if os(macOS)\nimport AppKit\n", "3: missing #endif"),
            (snapshot, "NSEvent.removeMonitor(monitor)\n", "1: NSEvent"),
        ]
        for (path, source, expected) in cases {
            XCTAssertEqual(violations(in: source, path: path), ["\(path):\(expected)"], source)
        }

        let unterminated = [
            "/* open\nimport AppKit\n",
            "let text = \"\"\"\nimport AppKit\n",
            #"let label = "\(x ?? "/*")""# + "\nimport AppKit\n",
        ]
        for source in unterminated {
            let found = violations(in: source, path: snapshot)
            XCTAssertTrue(found.contains { $0.contains("unterminated") }, "\(source): \(found)")
        }
    }

    func testScannerIgnoresCommentsStringsAndLongerNames() {
        let comments = """
        // import AppKit
        /* NSEvent /* UITouch */ GCController */
        let value = 1 /// UIKit
        """
        let strings = #"""
        let name = "AppKit \" NSEvent"
        let text = """
        GameController \""" UIKit
        """
        struct MyNSEventLike {}
        """#
        let guarded = """
        #if os(macOS)
        import AppKit
        #if DEBUG
        let event: NSEvent? = nil
        #endif
        let other: NSEvent? = nil
        #endif
        """
        for (path, source) in [("InputAdapters/InputSnapshot.swift", comments),
                               ("SimulationCore/World/Example.swift", strings),
                               ("InputAdapters/KeyboardMouseAppKit.swift", guarded)] {
            XCTAssertEqual(violations(in: source, path: path), [], path)
        }
    }
}
